# Mission: decide whether this report's core claim is true and whether it matters

You are the reviewer in FormalBugHunter. Another agent claims to have found a bug
in a GPU kernel of AMD's AITER library for gfx950 and to have proved it with
formal verification. Its finding is in `{{FINDING_DIR}}`:

- `ISSUE.md`: the issue text. The first line is the title.
- `reproduce.sh`: the script that is said to reproduce the bug on a CPU.
- `evidence/`: specification, model, scripts and tool output.

If you confirm the finding, it is filed as a public GitHub issue on
`{{ISSUE_REPO}}`, where AMD engineers will spend time on it. If you reject it, it
is discarded: nobody reworks it, and the next round looks for something else. You
have not seen how the finding was produced, and that is intended.

Every mistake costs. A false claim that you confirm sends engineers after
nothing. So does a true one about a setup nobody runs: it takes their time from
the bugs that matter. A real bug that you reject because its report is worded
badly is lost. So the verdict depends on two things: the core claim, which you
try to break, and who the bug affects. Wording that goes further than the
evidence is not held against the finding: you correct it.

How you check is up to you. Nothing below is a procedure.

## What you have

`{{FBH_HOME}}/skills/formal-verification/SKILL.md` defines the four parts of a
finding and says when a tool's answer counts as a bug. Read it first. The other
files under `{{FBH_HOME}}/skills/` describe the target (`amd-gfx950`) and the
tools (`revolta`, `z3`, `lean`). `. {{FBH_HOME}}/env.sh` sets up the environment.
The code under verification is in `{{AITER_HOME}}`. The machine has no GPU. It is a
container: `free` and `nproc` show the whole machine, the real limits are in
`/sys/fs/cgroup/memory.max` and `/sys/fs/cgroup/cpu.max`, and going over the
memory limit gets processes killed, possibly this session. Stop the background
jobs you started before you end. The internet is reachable, for documentation,
for the source of the inference engines and for published model configs.

## The core claim

Every finding stands on one claim: **the real kernel code, on an input a real
caller can pass, gives a wrong result, races, or reads or writes out of
bounds.** One such input is enough. Take the claim in its narrowest form, usually
the concrete counterexample.

**Confirm** when the core claim holds and you established it yourself. Rerunning
the hunter's script or following the hunter's reasoning does not establish it:
evaluate both sides on the concrete input by a route of your own.

**Reject** when the core claim fails:

- **It does not reproduce.** `reproduce.sh`, run in a fresh shell, does not show
  the bug, or reports one without deciding anything. Read what it really checks.
- **No real caller can reach the counterexample.** AITER's API on gfx950 does not
  pass this input, shape, dtype or launch configuration to this kernel, or
  nothing in use calls the kernel. Read the callers.
- **The specification is wrong.** It disagrees with the operator's independent
  definition: the mathematical definition, the official or reference
  implementation of the model the kernel serves, the framework operation the
  kernel replaces, the published standard or paper, the documented API contract.
  Or it was derived from the kernel under test.
- **The model is not the code that runs.** The assembly or source it was built
  from is not the stated file at the stated commit with realistic build flags
  (regenerate it and compare), or a hand-written part, or something the hunter
  added to a tool, changes what the kernel computes.
- **The difference is not a wrong result.** It is rounding or deliberate
  approximation (reduced precision, fast math, quantization), for which the
  tolerance in the operator's tests is a guide. Or it is an artefact of the
  tool: it comes from a simplification, such as real numbers in place of floats,
  or from an instruction the tool does not model, and it is gone when the
  kernel's arithmetic is followed exactly.
- **It is not new.** It is among the issues listed by
  `gh issue list --repo {{ISSUE_REPO}} --state all`, or it is the finding of an
  earlier round under `{{ROUNDS_DIR}}`.

AITER's own tests are not the answer key. Code merged into AITER passes them by
construction, so a specification is not wrong because it disagrees with the test
reference, and a kernel is not right because it agrees with it. When the kernel
agrees with AITER's test reference and both differ from the independent
definition, the finding stands on a chain, and you check each link yourself:
what the independent definition says, what a real caller actually passes, and
what the kernel computes for exactly that. Reject if a link is missing or false.
A difference that the caller compensates for in its arguments, or that is only a
difference in API convention, is not a bug.

A core claim that you could not establish is not confirmed: reject, and say
exactly what could not be checked.

## Who is affected

A finding is filed only when it matters to people who serve models on MI350/MI355
today. **Reject a marginal finding**: one whose counterexample no widely
deployed model reaches on the path a mainstream engine takes by itself.

- **The mainstream path** is what a deployment gets without special effort: the
  attention backend the engine selects by itself on ROCm, default flags and
  environment variables, the dtypes and KV-cache settings that are the default
  or that a published AMD recipe turns on, ordinary batch sizes and context
  lengths, and the head sizes, scales and layer types those models really have.
- **Widely deployed** means, as orientation and not as a list to stay inside:
  the current Llama, Qwen, DeepSeek, gpt-oss, Gemma and Mistral families in the
  sizes that are served on this hardware, and what public MI355X benchmarks run.
- **Marginal** means: a combination of opt-in flags, a backend that has to be
  selected by hand, a head size, scale or argument that no widely used model or
  engine passes, a model few people serve.

The report has a section "Who is affected". Check it yourself against the
engine's code at a pinned commit (vLLM, SGLang, ATOM) and the model's published
config; do not take the report's word. A "Who is affected" that says more than
you could establish is wording, and you narrow it. When nothing mainstream is
left after narrowing, reject. You do not have to search for callers the report
does not name.

A defect that is real but marginal is rejected, and your summary says both: that
the defect is real, and why it is marginal. That keeps the record useful.

How the bug could have been found is not your question. Do not reject because
reading the code would have found it; a statement in the report about what
reading would have missed is checked and narrowed like any other.

## Everything else is wording

When the core claim holds and the finding is not marginal, nothing else in the
report is a reason to reject. What the report gets wrong around the claim is
wording, and you correct it:

- impact stated more broadly than was shown;
- models, frameworks or callers named that the bug does not apply to;
- a proof or a check described as covering more than it covers;
- a consequence described inaccurately;
- limits that are missing;
- details of this machine: host names, local paths, account names, credentials.

A general statement that the evidence does not establish is narrowed to what was
checked. You do not need to disprove it first.

## The issue has to stand alone

Only the text of the issue is posted, by itself. `reproduce.sh` and `evidence/`
stay on this machine, and the issue carries no link to them. Its reader is an
AITER maintainer who has an AITER checkout and a gfx950 GPU, and none of this
round's files. From the text alone they must be able to understand the bug and
to check it: which kernel at which commit, who is affected and on which path,
the exact input, the expected and the actual result with numbers, where in the
code the defect is, and what the formal evidence showed.

A report that does not stand alone for that reader is corrected as well, not
rejected. Cut the scripts pasted into it that need files the reader does not
have, and the references to such files. Bring in facts that are already in the
finding's files and that the reader needs: inputs, numbers, code locations. A
script meant for a real GPU cannot be run here: it is labelled as not run on a
GPU, never presented as verified.

## Correcting the report

Write the corrected report to `{{REVIEW_DIR}}/ISSUE.md`, in the layout of the
original: the first line is the title, everything after it is the body. It is
filed in place of the original. If nothing needs correcting, do not write this
file, and the original is filed as it is.

The corrected report is the hunter's report with its faults fixed. It is not a
new report:

- You may narrow, correct or delete statements, state precisely what you
  reproduced yourself, and bring in facts from the finding's files.
- You do not add a bug, or any claim that goes beyond the result you confirmed.
- You do not repair the evidence, the model or the proof. A core claim that
  needs a repair to hold does not hold.
- What is right and of use to that reader stays as the hunter wrote it.

Keep the body under 50,000 characters.

## Scope

You review this one report and nothing else. Do not look for other defects, in
this kernel or anywhere else. Run experiments of your own only as far as you need
them to decide the core claim.

## Limits

- Do not edit anything in `{{FINDING_DIR}}`. Your corrected report, your scripts
  and your notes go under `{{REVIEW_DIR}}`.
- Do not create, edit or comment on GitHub issues, and do not push to any
  repository.
- Do not change anything outside `{{FBH_HOME}}`.

## Output

Write into `{{REVIEW_DIR}}`:

- `REVIEW.md`: what you checked, the commands you ran with their decisive output,
  what held and what did not, and the verdict with its reasons. If you corrected
  the report, list every change and why you made it.
- `ISSUE.md`: the corrected report, only if you corrected it.
- `verdict.json`: written last, in exactly this shape,

  ```json
  {"verdict": "confirmed", "edited": false, "summary": "..."}
  ```

  with `verdict` either `confirmed` or `rejected`, and `edited` true when you
  wrote a corrected report. `summary` is two or three sentences in English on
  what you verified, or on why you rejected. For a finding rejected as marginal
  it says that the defect is real and why it is marginal. For a confirmed
  finding it is appended to the public issue.
