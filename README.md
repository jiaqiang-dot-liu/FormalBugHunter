# FormalBugHunter

An agent loop that runs on a CPU-only machine and uses formal verification to
find bugs in AMD's GPU software stack. The first target is the gfx950 (Instinct
MI350 series) kernels of [AITER](https://github.com/ROCm/aiter).

## Why formal verification

A test shows that a kernel is right on the inputs somebody chose, and it needs a
GPU. A formal check states what the operator must compute and what the kernel
computes, and asks a tool about every input in a stated range. The tool answers
with a proof, with "cannot decide", or with a counterexample: a concrete input on
which the kernel is wrong, found without running anything on hardware.

## How it works

```
        one round
 ┌────────────────────────────┐            ┌─────────────────────┐
 │ hunt: one Claude session   │  finding   │ review: one Codex   │ confirmed   GitHub      checked by
 │                            ├───────────▶│ session that has    ├───────────▶ issue  ───▶ a person
 │  choose a kernel           │            │ not seen the hunt   │
 │  specification S(x)        │            │                     │ rejected:
 │  model K(x) of the kernel  │            │  tries to break the │ recorded only
 │  ask a tool: K(x) = S(x)   │            │  core claim, fixes  │
 │  for all x in D?           │            │  wording itself     │
 │                            │            └─────────────────────┘
 │  holds or undecided:       │
 │  choose another kernel     │◀──────────── next round
 └────────────────────────────┘
```

- **Hunt.** One session looks for one bug. The agent chooses the kernel itself and
  works as it sees fit. It ends the session when it has a finding, and not before.
- **Review.** A different model decides, from scratch, whether the finding's core
  claim is true: the real kernel code, on an input a real caller can pass, gives
  a wrong result, races, or reads or writes out of bounds. It reruns the
  reproduction, checks the specification and the model against the code, and
  re-derives the counterexample by its own route. It reviews this one report and
  does not look for other bugs.
- **File.** A confirmed finding is filed as an issue on the AITER fork named in
  `env.sh`: the hunter's text, or the reviewer's corrected version of it. Only
  that text is posted, so it has to give an AITER maintainer with a gfx950 GPU
  everything needed to understand the bug and to check it. The reproduction
  script and the evidence files stay in the round folder on the machine, for
  the reviewer and for whoever verifies the finding by hand. A rejected finding
  stays in its round folder and the next round starts.

A finding has four parts: the **specification** (what the operator must compute,
taken from a definition that is independent of AITER), the **model** (what the kernel
computes, derived as mechanically as possible, preferably from its gfx950
assembly), the **property** that connects them, and the **evidence**: a
counterexample from a tool and a script that reruns the check on a CPU.

## Design choices

- **Formal first.** Reading code and suspecting something is not evidence. A
  finding needs a tool's verdict that someone else can rerun.
- **A light harness.** `loop.py` starts the sessions, waits for them and passes
  the result on. Everything the agents are told is in two mission texts and five
  short skills; there are no prescribed steps.
- **No input from the user.** Choosing a kernel that matters is part of the hunt.
- **No fixed tool.** Revolta, Z3 and Lean are installed and introduced. The agent
  may use others, write its own, or extend one.
- **AITER's tests are not the answer key.** Merged code passes them by
  construction, so a kernel that agrees with its test reference can still be
  wrong. The specification comes from outside AITER: the operator's mathematical
  definition, the reference implementation of the model the kernel serves, the
  framework operation the kernel replaces, the standard or paper, the documented
  API contract. When the kernel and the tests agree and both differ from that
  definition, the finding has to show the whole chain: what the definition says,
  what a real caller passes, and what the kernel computes for it.
- **A real bug is not rejected over wording.** The review rejects a finding only
  when its core claim fails. A report that says more than the evidence shows is
  corrected by the reviewer, who may narrow, correct or delete statements and
  adds nothing of its own.
- **Rejected findings are not reworked.** The review is recorded and the next
  round can read it.

## Layout

| Path | Content |
|------|---------|
| `loop.py` | The outer loop |
| `prompts/hunt.md`, `prompts/review.md` | The missions of the two sessions |
| `skills/formal-verification` | The method and the standard a finding must meet |
| `skills/amd-gfx950` | The target: AITER's layout, getting gfx950 assembly without a GPU |
| `skills/revolta`, `skills/z3`, `skills/lean` | Introductions to the tools |
| `env.sh` | Environment for everything in this project |
| `setup/` | Installer, GitHub login, environment check ([setup/README.md](setup/README.md)) |
| `tests/` | Plumbing test of the loop |
| `runs/` | Round folders and logs (not tracked) |
| `third_party/`, `tools/` | AITER, Revolta, Lean, Codex CLI (not tracked; installed by `setup/install.sh`) |

## Running it

Set up once, as described in [setup/README.md](setup/README.md). Then, from this
folder:

```bash
nohup setsid python3 loop.py >> runs/loop.log 2>&1 < /dev/null &   # start
tail -f runs/loop.log                                              # watch
touch runs/STOP                                                    # stop after the current round
```

`python3 loop.py --no-issue` keeps the issue text in the round folder and files
nothing. `python3 loop.py --help` lists the other options.

The hunt of one round has a time budget, 12 hours unless `--hunt-hours` says
otherwise. A session that ends without a finding is resumed, and the first run
and every resume share that one budget.

The loop is meant to run for days by itself, so it cleans up after each round.
Agents start background jobs and do not always stop them. When a round ends, the
loop stops the processes that round left behind: those working in the round's
folder or started with a path in it, and their children. It logs how many.

Each round has a folder `runs/rounds/<number>-<time>/`:

| File | Content |
|------|---------|
| `status.json` | Summary of the round; `state` is one of the values below, `issue.text` names the file that was filed |
| `hunt.jsonl` | Everything the Claude session did, as a stream of events |
| `finding/` | `ISSUE.md`, `reproduce.sh`, `evidence/` |
| `review/` | `REVIEW.md`, `verdict.json`, the Codex log, and `ISSUE.md` when the reviewer corrected the report |
| `issue_body.md` | The issue as filed, or as it would have been filed |

| `state` | Meaning |
|---------|---------|
| `hunting`, `reviewing` | In progress |
| `confirmed_filed` | Confirmed and filed; `issue.url` has the link |
| `confirmed_draft` | Confirmed, not filed because of `--no-issue` |
| `confirmed_blocked` | Confirmed, not filed: the text contains something private or is too long |
| `confirmed_error` | Confirmed, but filing failed |
| `rejected` | The review rejected the finding |
| `no_finding` | The hunt ended without a finding: resumes or the time budget ran out |
| `review_failed` | The review left no verdict |
| `interrupted` | The loop was stopped during the round |

## Tests

`bash tests/plumbing.sh` runs eight rounds with tiny prompts in place of the real
missions: confirmed, confirmed with a report the reviewer corrected, resumed,
rejected, blocked (once for the hunter's text, once for the reviewer's), out of
time, and one where the hunter leaves a background job that the loop has to
stop. It uses real sessions at low effort, files nothing and takes a few minutes.

## Limits

- Nothing is run on hardware. A filed issue is a formally derived claim that a
  person still has to confirm.
- Both sessions run as root without a sandbox, because neither CLI's sandbox works
  inside the pod. The pod is the only isolation boundary.
- Across sessions the hunter has Claude Code's built-in memory, the round folders
  and the filed issues. Memory notes are written before a session's review, so
  the round folders and the issue list are the record of what happened to a
  finding. Tools an agent writes stay in its round folder.
- The kernels AITER ships prebuilt (`hsa/gfx950/*.co`) come without source, so a
  model of them has to start from disassembly.
