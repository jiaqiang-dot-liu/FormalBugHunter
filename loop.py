#!/usr/bin/env python3
"""FormalBugHunter outer loop.

One round has three steps:

  1. hunt    a Claude session looks for one bug and ends when it has a finding
  2. review  a Codex session, which has not seen the hunt, tries to break it
  3. file    a confirmed finding becomes a GitHub issue, in the reviewer's
             wording where the reviewer had to correct the report

    python3 loop.py                run until a file named runs/STOP appears
    python3 loop.py --rounds 1     run one round
    python3 loop.py --hours 12     start no round after 12 hours
    python3 loop.py --no-issue     keep the issue text in the round folder, do not file it

A round leaves everything in runs/rounds/<number>-<time>/, with status.json as
its summary. The sessions work as they see fit: this file only starts them,
waits for them and passes the result on.
"""

import argparse
import datetime
import json
import os
import re
import shutil
import signal
import socket
import subprocess
import sys
import time
import uuid
from pathlib import Path
from urllib.parse import urlparse

HOME = Path(__file__).resolve().parent

# Sent to the same Claude session when it ended without writing a finding.
NUDGE = """\
The session ended, but there is no finding: `{{FINDING_DIR}}/ISSUE.md` and
`{{FINDING_DIR}}/reproduce.sh` are both required. If you have a bug that meets
the mission's whole standard, with its formal evidence, write the finding now.
If you do not, the mission has not changed: keep going, with another target if
this one is correct, cannot be decided, is marginal or was shown by reading,
until you have one. Then write the finding and end the session.
"""

# Appended to every issue, so a reader knows where it came from and how far it was checked.
FOOTER = """

---
*Filed automatically by FormalBugHunter, round `{round}`. Found by an AI agent
with formal verification on a CPU-only machine, then reproduced by a second,
independent AI agent before filing.{edited} Not yet checked by a person and not
run on hardware.*

**Independent review:** {summary}
"""
# Goes into the footer when the issue is the reviewer's corrected text, not the hunter's.
EDITED = " The second agent corrected the wording of this report; the text above is its version."

session = None  # the agent process that is running now, if any


def log(message):
    print(f"{datetime.datetime.now():%Y-%m-%d %H:%M:%S}  {message}", flush=True)


def load_env():
    """Return the environment env.sh sets up. Read again every round, so a changed key is picked up."""
    out = subprocess.run(
        ["bash", "-c", f'. "{HOME}/env.sh" >/dev/null 2>&1 && env -0'],
        capture_output=True, check=True,
    ).stdout.decode(errors="replace")
    env = dict(item.split("=", 1) for item in out.split("\0") if "=" in item)
    env["IS_SANDBOX"] = "1"  # Claude Code refuses to skip permission prompts as root without it
    return env


def render(text, rnd, env, deadline=None):
    values = {
        "FBH_HOME": HOME,
        "AITER_HOME": env["AITER_HOME"],
        "ISSUE_REPO": env["FBH_ISSUE_REPO"],
        "ROUNDS_DIR": rnd.parent,
        "ROUND_DIR": rnd,
        "FINDING_DIR": rnd / "finding",
        "REVIEW_DIR": rnd / "review",
    }
    if deadline:  # when the loop ends the hunt, as the session's own clock shows it
        values["HUNT_DEADLINE"] = datetime.datetime.fromtimestamp(deadline).astimezone().strftime("%Y-%m-%d %H:%M %Z")
    for name, value in values.items():
        text = text.replace("{{" + name + "}}", str(value))
    return text


def stop(process):
    """End an agent session and everything it started."""
    for sig in (signal.SIGTERM, signal.SIGKILL):
        try:
            os.killpg(process.pid, sig)
            process.wait(timeout=30)
            return
        except ProcessLookupError:
            return
        except subprocess.TimeoutExpired:
            continue


def stop_leftovers(rnd):
    """Stop what a round left running, so that the loop can go on by itself.

    Agents start background jobs and do not always stop them. A leftover is a process
    that works in the round's folder or was started with a path in it, or a child of
    one. A process on a terminal belongs to a person and is left alone.
    """
    folder = str(rnd)
    found, parent = set(), {}
    for entry in Path("/proc").iterdir():
        if not entry.name.isdigit():
            continue
        try:
            ppid, _, _, tty = (entry / "stat").read_text().rsplit(")", 1)[1].split()[1:5]
            cwd = os.readlink(entry / "cwd")
            cmd = (entry / "cmdline").read_bytes().decode(errors="replace")
        except (OSError, ValueError):
            continue  # it ended meanwhile
        parent[int(entry.name)] = int(ppid)
        if tty == "0" and (folder in cmd or (cwd + "/").startswith(folder + "/")):
            found.add(int(entry.name))
    own, pid = set(), os.getpid()
    while pid in parent:  # never the loop itself, nor what started it
        own.add(pid)
        pid = parent[pid]
    found -= own
    while True:  # their children too, and the children of those
        more = {pid for pid, ppid in parent.items() if ppid in found} - found - own
        if not more:
            break
        found |= more
    if not found:
        return

    def running(pid):
        try:
            return (Path("/proc") / str(pid) / "stat").read_text().rsplit(")", 1)[1].split()[0] != "Z"
        except (OSError, IndexError):
            return False

    for sig in (signal.SIGTERM, signal.SIGKILL):  # ask first, then force what is still there
        for pid in found:
            if running(pid):
                try:
                    os.kill(pid, sig)
                except OSError:
                    pass
        end = time.time() + 5
        while time.time() < end and any(running(pid) for pid in found):
            time.sleep(0.2)
    log(f"  stopped {len(found)} process(es) the round left behind")


def run_session(cmd, prompt, out_path, env, hours, err_path=None):
    """Run one headless agent session with the prompt on stdin.

    Returns (exit code, seconds). The exit code is None when the time limit was hit.
    """
    global session
    started = time.time()
    with open(out_path, "ab") as out, open(err_path or out_path, "ab") as err:
        session = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=out, stderr=err,
                                   env=env, cwd=HOME, start_new_session=True)
        try:
            session.stdin.write(prompt.encode())
            session.stdin.close()
        except BrokenPipeError:
            pass
        try:
            code = session.wait(timeout=hours * 3600)
        except subprocess.TimeoutExpired:
            stop(session)
            code = None
    session = None
    return code, int(time.time() - started)


def has_finding(rnd):
    issue = rnd / "finding" / "ISSUE.md"
    if not issue.is_file() or not (rnd / "finding" / "reproduce.sh").is_file():
        return False
    return len(issue.read_text(errors="replace").strip().splitlines()) > 1


def in_file(path, text):
    with open(path, errors="replace") as f:
        return any(text in line for line in f)


def hunt_totals(log_path):
    """Cost and turns of all runs, and the model the session itself reported."""
    cost, last, turns, model = 0.0, 0.0, 0, None
    with open(log_path, errors="replace") as f:
        for line in f:
            if '"type":"result"' not in line and '"subtype":"init"' not in line:
                continue
            try:
                event = json.loads(line)
            except ValueError:
                continue
            if event.get("type") == "system":
                model = event.get("model") or model
            elif event.get("type") == "result":
                # total_cost_usd is a running total of the session: one run can report several
                # results, and a resumed run carries the cost of the earlier runs on. So count
                # what each result adds. A value below the last one means that the count
                # started again from zero.
                total = event.get("total_cost_usd")
                if total is not None:
                    cost += total - last if total >= last else total
                    last = total
                turns += event.get("num_turns") or 0  # num_turns covers one result only
    return {"model": model, "cost_usd": round(cost, 2), "turns": turns}


def hunt(rnd, args, env):
    """Run the Claude session until it leaves a finding, resuming it if it stops early."""
    log_path = rnd / "hunt.jsonl"
    cmd = [env["FBH_CLAUDE"], "-p", "--dangerously-skip-permissions", "--verbose",
           "--output-format", "stream-json", "--effort", args.hunt_effort]
    if args.hunt_model:  # otherwise the model the Claude wrapper is configured with
        cmd += ["--model", args.hunt_model]

    # One time budget for the whole hunt: the first run and every resume share it.
    # The limit of the whole run cuts it short.
    deadline = time.time() + args.hunt_hours * 3600
    if args.deadline and args.deadline < deadline:
        deadline = args.deadline
        log(f"  the run's time limit leaves this hunt {(deadline - time.time()) / 3600:.1f} h")
    prompt = render(Path(args.hunt_prompt).read_text(), rnd, env, deadline)
    (rnd / "hunt.prompt.md").write_text(prompt)
    session_id, runs = None, []
    for _ in range(args.max_resumes + 1):
        if runs and runs[-1]["seconds"] < 60:
            time.sleep(60)  # it ended at once, most likely the gateway; give it a moment
        hours = (deadline - time.time()) / 3600
        if runs and hours * 3600 < 300:  # too little left to be worth another run
            log("  hunt time budget is used up")
            break
        if session_id is None:
            new_id = str(uuid.uuid4())
            code, seconds = run_session(cmd + ["--session-id", new_id], prompt, log_path,
                                        env, hours, rnd / "hunt.stderr")
            if in_file(log_path, new_id):  # the session exists, so it can be resumed
                session_id = new_id
        else:
            code, seconds = run_session(cmd + ["--resume", session_id], render(NUDGE, rnd, env),
                                        log_path, env, hours, rnd / "hunt.stderr")
        runs.append({"exit": code, "seconds": seconds})
        if has_finding(rnd):
            break
        log(f"  hunt session ended without a finding (exit {code}, {seconds}s)")
    # Whether the time budget ended the hunt. Then a round without a finding is a normal result.
    out_of_time = not has_finding(rnd) and deadline - time.time() < 300
    return {"session_id": session_id, "runs": runs, "out_of_time": out_of_time, **hunt_totals(log_path)}


def read_verdict(path):
    try:
        data = json.loads(path.read_text())
        if data["verdict"] in ("confirmed", "rejected"):
            return data["verdict"], " ".join(str(data.get("summary", "")).split())
    except (OSError, ValueError, KeyError, TypeError):
        pass
    return None, ""


def review(rnd, args, env):
    """Run the Codex review. A session that leaves no verdict is run again from scratch."""
    out = rnd / "review"
    cmd = [shutil.which("codex", path=env["PATH"]) or "codex", "exec",
           "--dangerously-bypass-approvals-and-sandbox",  # its own sandbox cannot start in the pod
           "--skip-git-repo-check", "-C", str(HOME),
           "-m", env["FBH_REVIEW_MODEL"], "-c", f'model_reasoning_effort="{args.review_effort}"',
           # The gateway drops long streams at times; Codex's five reconnects were not enough.
           "-c", "model_providers.gateway.stream_max_retries=40",
           "-c", "model_providers.gateway.request_max_retries=8",
           "-o", str(out / "last_message.txt"), "-"]
    prompt = render(Path(args.review_prompt).read_text(), rnd, env)
    (rnd / "review.prompt.md").write_text(prompt)

    runs, verdict, summary = [], None, ""
    for _ in range(args.review_retries + 1):
        if runs and runs[-1]["seconds"] < 60:
            time.sleep(60)
        (out / "ISSUE.md").unlink(missing_ok=True)  # only the session that gives the verdict may correct the report
        code, seconds = run_session(cmd, prompt, out / "codex.log", env, args.review_hours)
        runs.append({"exit": code, "seconds": seconds})
        verdict, summary = read_verdict(out / "verdict.json")
        if verdict:
            break
        log(f"  review session left no verdict (exit {code}, {seconds}s)")
    return {"runs": runs, "verdict": verdict, "summary": summary}


def private_strings(env):
    """Things that must never appear in a public issue, each with a name that is safe to print."""
    found = {name: value for name, value in env.items()
             if re.search(r"KEY|TOKEN|SECRET|PASSWORD", name) and len(value) >= 8}
    token = subprocess.run(["gh", "auth", "token"], capture_output=True, text=True, env=env).stdout.strip()
    if token:
        found["gh token"] = token
    gateway = urlparse(env.get("ANTHROPIC_BASE_URL", "")).hostname
    if gateway:
        found["gateway host"] = gateway
    found["machine name"] = socket.gethostname()
    found["home folder"] = env["FBH_USER_HOME"]
    return found


def file_issue(rnd, issue_text, edited, summary, args, env):
    """Turn a confirmed finding into a GitHub issue, or into a draft when it must not be posted."""
    lines = issue_text.strip().splitlines()
    title = "[FormalBugHunter] " + lines[0].lstrip("#").strip()[:200]
    body = "\n".join(lines[1:]).strip() + FOOTER.format(
        round=rnd.name, edited=EDITED if edited else "", summary=summary)
    body_path = rnd / "issue_body.md"
    body_path.write_text(body)

    leaks = [name for name, value in private_strings(env).items() if value in title + body]
    if leaks:
        return {"state": "blocked", "title": title, "reason": "contains " + ", ".join(leaks)}
    if len(body) > 65000:
        return {"state": "blocked", "title": title, "reason": "body is longer than GitHub accepts"}
    if args.no_issue:
        return {"state": "draft", "title": title}

    done = subprocess.run(["gh", "issue", "create", "--repo", env["FBH_ISSUE_REPO"],
                           "--title", title, "--body-file", str(body_path)],
                          capture_output=True, text=True, env=env)
    if done.returncode != 0:
        return {"state": "error", "title": title, "reason": done.stderr.strip()[-500:]}
    return {"state": "filed", "title": title, "url": done.stdout.strip().splitlines()[-1]}


def run_round(number, rounds_dir, args):
    """Run one round. Returns False when the round broke down, which makes the loop back off."""
    env = load_env()
    now = datetime.datetime.now()
    rnd = rounds_dir / f"{number:04d}-{now:%Y%m%d-%H%M%S}"
    (rnd / "finding").mkdir(parents=True)
    (rnd / "review").mkdir()
    status = {"round": rnd.name, "started": now.isoformat(timespec="seconds"), "state": "hunting"}

    def save(state):
        status["state"] = state
        if state not in ("hunting", "reviewing"):
            status["finished"] = datetime.datetime.now().isoformat(timespec="seconds")
        (rnd / "status.json").write_text(json.dumps(status, indent=2) + "\n")

    try:
        save("hunting")
        log(f"round {rnd.name}: hunt")
        status["hunt"] = hunt(rnd, args, env)
        if not has_finding(rnd):
            save("no_finding")
            if status["hunt"]["out_of_time"]:
                log("  no finding within the time budget; round ends")
                return True
            log("  no finding; round ends")
            return False

        issue_text = (rnd / "finding" / "ISSUE.md").read_text(errors="replace")
        save("reviewing")
        log(f"  finding: {issue_text.strip().splitlines()[0][:120]}")
        log("  review" + (" (the run's time limit has passed; a finding still gets its review)"
                          if args.deadline and time.time() >= args.deadline else ""))
        status["review"] = review(rnd, args, env)
        verdict = status["review"]["verdict"]
        if verdict is None:
            save("review_failed")
            log("  no verdict; the finding stays in the round folder, nothing is filed")
            return False
        if verdict == "rejected":
            save("rejected")
            log(f"  rejected: {status['review']['summary'][:200]}")
            return True

        # The reviewer may have corrected the wording. Then its text is the one that is filed.
        corrected = rnd / "review" / "ISSUE.md"
        edited = corrected.is_file() and len(corrected.read_text(errors="replace").strip().splitlines()) > 1
        if edited:
            issue_text = corrected.read_text(errors="replace")
        status["issue"] = {"text": ("review" if edited else "finding") + "/ISSUE.md",
                           **file_issue(rnd, issue_text, edited, status["review"]["summary"], args, env)}
        save("confirmed_" + status["issue"]["state"])
        log(f"  confirmed; issue {status['issue']['state']}: "
            + status["issue"].get("url", status["issue"].get("reason", str(rnd / "issue_body.md"))))
        return status["issue"]["state"] in ("filed", "draft")
    except KeyboardInterrupt:
        if session:
            stop(session)
        save("interrupted")
        raise
    finally:
        # Only here, at the end of the round: a resumed hunt may still wait for jobs it started.
        stop_leftovers(rnd)


def next_number(rounds_dir):
    numbers = [int(p.name[:4]) for p in rounds_dir.iterdir() if p.name[:4].isdigit()]
    return max(numbers, default=0) + 1


def main():
    env = load_env()
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--rounds", type=int, default=0, help="number of rounds; 0 runs until stopped (default)")
    parser.add_argument("--hours", type=float, default=0,
                        help="time limit of the whole run; 0 is none (default). No round starts after it, "
                             "it cuts the hunt of the last round short, and a finding still gets its review")
    parser.add_argument("--no-issue", action="store_true", help="do not file issues; keep the text in the round folder")
    parser.add_argument("--hunt-prompt", default=HOME / "prompts" / "hunt.md")
    parser.add_argument("--review-prompt", default=HOME / "prompts" / "review.md")
    parser.add_argument("--hunt-model", default=env.get("FBH_HUNT_MODEL") or None,
                        help="model of the Claude session; by default the one its wrapper is configured with")
    parser.add_argument("--hunt-effort", default=env.get("FBH_HUNT_EFFORT", "max"))
    parser.add_argument("--review-effort", default=env.get("FBH_REVIEW_EFFORT", "max"))
    parser.add_argument("--hunt-hours", type=float, default=12,
                        help="time limit of the hunt in one round, resumes included; "
                             "a hunter that has its finding ends earlier by itself")
    parser.add_argument("--review-hours", type=float, default=8, help="time limit of one Codex session")
    parser.add_argument("--max-resumes", type=int, default=3, help="times a hunt without a finding is resumed")
    parser.add_argument("--review-retries", type=int, default=3, help="times a review without a verdict is repeated")
    parser.add_argument("--runs-dir", default=HOME / "runs", help="where rounds are kept (for tests)")
    args = parser.parse_args()
    args.deadline = time.time() + args.hours * 3600 if args.hours > 0 else None

    runs = Path(args.runs_dir).resolve()
    rounds_dir = runs / "rounds"
    rounds_dir.mkdir(parents=True, exist_ok=True)

    # One loop per runs folder. The file names the machine, because the folder is on shared storage.
    lock = runs / "loop.pid"
    if lock.exists():
        host, _, pid = lock.read_text().strip().partition(" ")
        if host == socket.gethostname() and pid.isdigit() and Path(f"/proc/{pid}").exists():
            sys.exit(f"another loop is running here (pid {pid}); remove {lock} if that is wrong")
    lock.write_text(f"{socket.gethostname()} {os.getpid()}\n")

    def interrupt(*_):
        raise KeyboardInterrupt
    signal.signal(signal.SIGTERM, interrupt)

    done = failures = 0
    try:
        while args.rounds == 0 or done < args.rounds:
            if (runs / "STOP").exists():
                (runs / "STOP").unlink()
                log("stop requested")
                break
            # A hunt needs time to get anywhere, so the last minutes of the limit start no round.
            if args.deadline and args.deadline - time.time() < 300:
                log(f"the time limit of {args.hours:g} h is reached; no new round")
                break
            ok = run_round(next_number(rounds_dir), rounds_dir, args)
            done += 1
            failures = 0 if ok else failures + 1
            if failures and (args.rounds == 0 or done < args.rounds):
                wait = min(3600, 60 * 2 ** (failures - 1))
                if args.deadline:
                    wait = max(0, min(wait, int(args.deadline - time.time())))
                log(f"{failures} round(s) in a row broke down; waiting {wait}s")
                time.sleep(wait)
        log("loop ended")
    except KeyboardInterrupt:
        if session:
            stop(session)
        log("interrupted")
    finally:
        lock.unlink(missing_ok=True)


if __name__ == "__main__":
    main()
