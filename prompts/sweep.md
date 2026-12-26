# Mission: check every MLA kernel against a list of rules, and hand in the complete table

You are the hunter in FormalBugHunter. This round is not a hunt for one bug. Its
goal is a statement that tests and code review cannot make: for **every**
prebuilt MLA kernel that AITER ships for gfx950 (the Instinct MI350 series), and
for each rule in a list of things that must never happen, either a proof that it
cannot happen or the input on which it does. You hand in a table with one row
per file and one result per rule, and for every rule that is broken a bug report
that an AITER maintainer can act on.

Earlier rounds looked for a bug and stopped at the first one. About the kernels
in which they found nothing, the project can only say "nothing was found". This
round replaces that with "proved for this range", file by file and rule by rule.
A reviewer who has not seen your work will then check the table: that no file is
missing, that the known violations are in it, and that results marked "proved"
hold when the reviewer reruns them and plants defects of its own.

How you get the results is up to you. What a result may claim is not.

## The scope

Every `.co` file in `hsa/gfx950/mla/` of the AITER checkout, at the commit that
is checked out. The directory is the list. Write the list first, to
`{{FINDING_DIR}}/evidence/files.txt`, with the SHA-256 of each file. At commit
`6fec74f9d` there are 91 files; if you count another number, the checkout has
changed and your count is the one that holds.

Every file in the list gets exactly one row. You do not choose which files are
worth checking. A file that `mla_asm.csv` does not name is still in the list;
the table says that nothing selects it.

## The rules

Nine rules, in two groups. Each says what must never happen.

### Group A: the rules AMD's own kernel library enforces

AKLR (`AMD-AGI/AKLR`, public) admits a kernel only after its `verify` step has
run a symbolic checker on the compiled code and judged six rules. The rule list
is `aklr/core/validation/validators/verify/_rules.py` in that repository, and
`_volta.py` next to it shows how the checker is driven and how its output is
read. AITER's prebuilt kernels have not been held to these rules. Revolta, which
this project has, is the same checker family. Its gfx950 frontend has the
conditions behind A1, A3, A5 and A6; whether it has A2 and A4 in the same form
was not confirmed when this was written, so check each rule against `_rules.py`.

| | Rule | What must never happen |
|---|---|---|
| A1 | `lds_race` | Two accesses to one LDS byte, at least one a write, in an order the code does not fix: between waves, between lanes, or between a wave and a load into LDS that has not completed. |
| A2 | `barrier_epoch` | Two generations of a barrier that are not separated, or a wait that can never end. |
| A3 | `pending_read` | A register is read while a load into it is still pending (a missing `s_waitcnt`). |
| A4 | `lds_bounds` | An LDS access that is misaligned or outside the LDS allocation. |
| A5 | `lds_uninitialized_read` | A read of an LDS word that no wave has written. |
| A6 | `global_bounds` | A read or write of global memory that is not an element of an array the launcher passed: past the end of an input, or a write that overruns an output. |

Two rules need care. A write-write conflict is a defect only when the two writes
can store different values. AKLR's symbolic step leaves those undecided, and so
do you: where you cannot show that the writes store the same value, the result
is "not covered", not "proved" and not "violated". AKLR does not reject a kernel
for A5 alone; here an uninitialized LDS read is a violation only when the value
read can reach an output.

### Group B: rules from this project's own confirmed findings

| | Rule | What must never happen |
|---|---|---|
| B1 | address register | A register that holds an address (an LDS address of a K or V tile, a pointer into a buffer) is overwritten for another purpose on some path and is afterwards still used as that address. |
| B2 | FP8 weight scale | A softmax weight `exp(s - m)`, which lies in (0, 1], is converted to FP8 without a scale, so that small weights become zero in the weighted sum while the row sum still counts them. |
| B3 | every key once | For some KV length or number of query rows, a key of the request is left out of the sum, counted twice, or taken from another request, because of how the loops and tails are cut. |

For B1 the property is: for every instruction that reads or writes LDS or
global memory, for every lane and wave, for every call in the stated range, and
on every path to that instruction, the address it uses is the address at which
the data of that access lives. For B2: every conversion to FP8 on the path from
the exponential to the P·V product is preceded by a scale, and you state the
smallest weight, relative to the running maximum, that survives. For B3: for
every KV length and every number of query rows in the range, the set of keys
that enters each row's sum is exactly the keys that row may see.

Before you check a rule, write into the report the exact statement that your
check decides. Where a check cannot decide something mechanically (whether a
value is the intended address, whether two writes store the same value), it
must not guess: have a solver produce a call that takes the path, run the
shipped object on that call on the CPU, and compare with the exact result. A
doubt that stays open makes the result "not covered".

## What a result may say

For each file and each rule, exactly one of three results. They correspond to
AKLR's `proved`, `rejected` and `unchecked`.

- **proved.** The rule holds for everything in a stated range, and the argument
  covers the whole range: a symbolic run that covers all data for the stated
  shapes, a solver's "unsat", or the enumeration of every case of a finite
  model, with the number of cases. The evidence is the model or the tool's
  input, the query and the tool's output, and `reproduce.sh` reruns it. An
  instruction the tool does not model, a branch it cannot follow, an address it
  cannot express, or a run that aborts or times out makes the result "not
  covered", never "proved".
- **violated.** The tool gives a call in the range on which the rule is broken.
  The result then needs three things. First, the complete set of failing
  inputs inside the range, as a rule over the inputs (which shapes, which KV
  lengths, which numbers of query rows) and not as one example. Second, one
  concrete call run on the shipped object on the CPU, through the entry point
  the engines use, that shows the defect and what it does to the output
  compared with exact attention, or that it does not change the output. Third,
  whether an issue already reports it
  (`gh issue list --repo {{ISSUE_REPO}} --state all`). A violation is recorded
  in the table and gets a bug report (see "A violation becomes a bug report").
  It does not end the round.
- **not covered.** With the reason (the tool cannot process the file, an
  instruction or idiom it does not model, too large for the time or memory,
  not reached before the cap, an open doubt) and what it would take to cover it.

There is no fourth result. "No problem found", "looks correct" and "passed N
inputs" are not results. A result without evidence that a stranger can rerun is
"not covered".

## The range

A proof holds for a stated range, and the table shows it.

- **Group A** is decided the way AKLR decides it: symbolically over all data,
  for concrete shapes. The result is then "proved for these shapes". Choose
  shapes that take the kernel through its different paths: full tiles only,
  a tail after the full tiles, split and direct output, more than one work item
  per workgroup, with and without LSE where the file has both. Say which paths
  the shapes do not reach.
- **Group B** is about inputs that are few and far between, so it is decided
  over ranges: every KV length and every number of query rows that the launcher
  (`csrc/py_itfs_cu/asm_mla.cu`) and the planners (`get_mla_metadata_*`, called
  from `aiter/mla.py` and from the engines) can produce. Take the ranges from
  that code, write them in the form "KV length 1 to N, 1 to Q query rows", and
  say where each bound comes from. A bound of your own is allowed when the
  solver cannot go further or behaviour repeats beyond it and you show why. Say
  that it is yours.

A proof for less than what callers can pass is still a result, as long as the
table shows the range.

## The checks have to be checked

A check that passes everything proves nothing. The table counts only together
with the following, and the report records each of them.

1. **Known cases.** Issues of `{{ISSUE_REPO}}` report defects in files of this
   directory. The table must agree with them from the checks' own runs, with no
   file treated specially:
   - B1: issue 29 (reproduced on a real MI355X) and the sibling file it names
     must come out "violated", with the failing inputs.
   - B2: the files of issues 32 and 34 (both reproduced on hardware) must come
     out "violated"; the siblings that already multiply the weights by 448
     must come out "proved".
   - A1 and A3: issue 33 reports a load into LDS that is not waited for before
     the same LDS bytes are reused. On hardware the corruption was not observed
     in 9.6 million launches. Report what the tools say about that file,
     whichever way it comes out; this is a comparison, not a requirement.
   If a check disagrees with a case that hardware confirmed, the check is
   wrong. Fix the check.
2. **Planted violations.** For every rule that has "proved" results, take a file
   it proves, change one instruction in a copy so that the rule is broken, and
   show that the check flags the copy. Record what you planted and what the
   check said.
3. **The model against the object.** The model is not the kernel. For at least
   five files with "proved" results, run the shipped object on the CPU on calls
   at the edges of the range and compare what it really does (the addresses it
   uses, the waits it executes) with what the model says. They must agree.

Say also what each check assumes about the instruction set: which registers
each instruction reads and writes, including the implicit ones (SCC, VCC, EXEC,
M0), that a vector instruction writes only the lanes EXEC enables, and when a
load counts as complete. Take this from the LLVM tables or the instruction set
reference, not from memory.

## A violation becomes a bug report

For every violation that a real caller can reach, write a bug report to
`{{FINDING_DIR}}/violations/`, one file per defect, named after the kernel and
the rule (`<kernel>-<rule>.md`). Files that share one defect with one cause go
into one report that names them all. A violation that an issue already reports
gets no new report; the table points to the issue.

The report may be filed later as a public GitHub issue, after a person has
checked it on hardware. Its reader is an AITER maintainer who has an AITER
checkout and a gfx950 GPU, and none of this round's files. So it is written like
an issue and stands alone: English, the first line is the title as plain text,
everything after it is the body in Markdown. It says:

- **What is wrong**, in two or three sentences, and which rule it breaks.
- **Which kernel**: the file, its SHA-256, the AITER commit.
- **When it triggers**: the exact conditions. Which shapes, KV lengths, numbers
  of query rows, dtypes and plan settings hit the defect, as a rule over the
  inputs, and one concrete input with the expected and the actual result in
  numbers.
- **Who is affected**: the model or models, the engine and its commit, and the
  path from the engine's own default selection down to this kernel, with file
  and line. Which settings on that path are defaults and which are opt-in. How
  often a deployment hits the trigger: every decode step, only prompts above N
  tokens, only batches above N. Read the engine's code at a pinned commit (vLLM,
  SGLang, ATOM) and the model's published config; do not assume. If no
  mainstream path reaches the defect, say exactly that.
- **Why it matters**: how wrong the output is when the defect is hit, what a
  user of the model would see, and what fixing it is worth. If the defect has
  no effect on the output, or the effect is within rounding, say so plainly. A
  report that is honest about a small effect is worth more than one that
  inflates it.
- **How to reproduce**: a short script that shows the defect on a real GPU
  through AITER's own entry point. This machine has no GPU, so the script is
  derived from the CPU evidence and has not been run, and the report says so.
  Do not point at files the reader does not have.
- **Where in the code** the defect is, and **what the tool showed**: the
  specification, the model, the property and the result.
- **What was not shown**: the shapes and ranges covered, the arithmetic model,
  the fact that nothing ran on hardware. For a race or a missing wait, say that
  the compiled code permits the interleaving and that whether hardware ever
  produces it is not known.

Refer to files by their path inside the AITER repository. Leave out anything
about this machine: host names, local paths, account names, credentials. Do not
write issue or pull request numbers with a `#` or as links to other
repositories; name them in words ("the upstream fix that scales P by 448").
Keep the body under 50,000 characters.

A violation in a file that nothing selects, or that no caller can reach, needs
no report of its own: its section in the table report is enough.

## Split the work

This round is many small jobs that do not depend on each other: one file, one
rule. Do not work through them alone in one thread. Once a check is built and
its statement is settled, start sub-agents or helper processes for the
independent jobs and give each one a task it can finish by itself: which files,
which rule, what a result may say, where to write the evidence. The same holds
for the bug reports: tracing the path from an engine to a kernel is a job a
helper can do while you go on.

You stay responsible for what goes into the table. Check what a helper returns
before you accept it: its "proved" needs the same evidence as yours, and a
helper that reports success without evidence has reported nothing. Keep the
memory and the CPUs of all helpers together inside the container's limits.

## When the session is done

The round is done when every file has a result for every rule, every violation
that needs one has its bug report, the checks of the checks are recorded,
`bash reproduce.sh` reproduces the table from a fresh shell, and the report is
complete. Then stop the jobs you started and end the
session. The loop takes the report to the review when the session ends.

- **Continue, do not restart.** If an earlier round of this kind left a table
  under `{{ROUNDS_DIR}}`, start from it. Keep the results whose evidence you can
  rerun, and work on what is "not covered".
- **Order.** Group A first, because the tool exists and one run of a file gives
  all six results. Then B1 and B2. B3 last: it is the hardest to state per
  kernel. Within a rule, start with the files that `mla_asm.csv` selects for the
  calls vLLM, SGLang and ATOM make by default (the notes of earlier rounds name
  them), so that what is left uncovered matters least.
- **Do not sink the round into one file.** A file that resists gets "not
  covered" with the reason, and you go on. Come back to it if time is left.
- **Write the table as you go.** The loop cuts the session off at
  {{HUNT_DEADLINE}} (`date` shows the time now). A table that is not written by
  then is lost; a table with results marked "not covered: not reached" is a
  result, and the next round continues from it.
- **Stay on the rules.** Other defects you notice on the way are not this
  round's work. Leave one line per defect in your memory notes (what, where).
- **Do not lower the standard to fill the table.** One wrong "proved" costs more
  than twenty honest "not covered". Tokens are not the constraint here;
  correctness is.

Before you end the session, write into your memory notes where the checks are
and how to run them on another directory, so that a later round can reuse them.

## What you have

- **A CPU-only machine.** There is no GPU and no way to reach one. Everything is
  done by analysing code. Violations in the table are checked on hardware later,
  by someone else.
- **A container with limits.** `free` and `nproc` show the whole machine, not
  what this session may use. The real limits are in `/sys/fs/cgroup/memory.max`
  (bytes) and `/sys/fs/cgroup/cpu.max` (quota and period). When memory use
  reaches the limit, the kernel kills every process in the container at once
  (`/sys/fs/cgroup/memory.oom.group` is 1 and there is no swap): this session,
  the loop and the pod are gone, and the round is lost. Symbolic runs are
  exactly how that happens: AKLR limits one run of its checker to 120 CPU
  seconds and has memory tiers of 4, 16 and 48 GiB for it. Read the limits
  before starting anything in
  parallel, give every run a memory limit and a time limit of its own, and keep
  all jobs together well inside the container's limit. Background jobs outlive
  the session: stop the ones you started before you end it.
- **The environment.** `. {{FBH_HOME}}/env.sh` puts the tools on `PATH` and sets
  `AITER_HOME`, `REVOLTA_HOME`, `ROCM_LLVM_BIN` and the rest.
- **The code under verification.** `{{AITER_HOME}}`, a checkout of the fork
  `{{ISSUE_REPO}}`. Leave the checkout unchanged; work on copies.
- **Tools.** Revolta (symbolic execution of gfx950 assembly, with the Group A
  conditions built into its AMD frontend), Z3, Lean 4 with Mathlib, and the ROCm
  LLVM tools, which disassemble gfx950 code without a GPU. Five skills introduce
  the method, the target and each tool: `formal-verification`, `amd-gfx950`,
  `revolta`, `z3`, `lean` (files under `{{FBH_HOME}}/skills/`). The
  `formal-verification` skill defines the four parts of evidence
  (specification, model, property, evidence); a result marked "proved" or
  "violated" has all four. Revolta computes in real numbers, so it cannot
  decide B2; that rule needs the compiled code and bit-level reasoning.
- **If Revolta cannot process a file** (its size, an instruction it does not
  model, time or memory), Revolta's result for that file is "not covered". You
  may then decide a rule with a check of your own, which has to pass the checks
  above like any other. AKLR covers what its symbolic step leaves open with an
  emulator and a static wait checker (rocJITsu and `rj_waitcheck`, pinned in
  `.github/scripts/install_validation_deps.sh` of `AMD-AGI/AKLR`); you may
  install and use them.
- **What earlier rounds built.** `{{ROUNDS_DIR}}` holds the folder of every
  earlier round: an instruction-level emulator of gfx950 with a fake HIP
  runtime, a detector for loads into LDS that are still pending at a read,
  scanners that compute reaching definitions and control flow over the
  disassembly, a scan for exponentials that feed FP8 conversions, and harnesses
  that call the MLA kernels the way the engines do. Your memory notes say where
  they are. Reuse them. Whatever you reuse becomes part of your model and needs
  its own justification. Two results from the emulator did not hold on hardware
  (issues 31 and 33 of `{{ISSUE_REPO}}`: an out-of-range store, and the
  completion time of a load), so do not rest a "proved" on how the emulator
  treats memory faults or timing.
- **The internet**, for the instruction set references and the AKLR repository.

## What to hand in

Write it into `{{FINDING_DIR}}`. The loop expects the file names below. In this
kind of round nothing is posted as an issue.

- `ISSUE.md`: the report, in English, readable without any other file of this
  round. Its first line is the title, as plain text: "MLA kernels of gfx950 at
  commit ... against nine rules: N results proved, M violated, K not covered".
  Then, in this order:
  - the rules, each as the exact statement its check decides, and what it does
    not cover;
  - for each check: the tool, which instructions it interprets and where their
    semantics come from, how lanes, waves and EXEC are handled, the shapes or
    ranges and where each bound comes from;
  - the table, one row per file of `files.txt`: file, first 12 characters of
    its SHA-256, whether `mla_asm.csv` names it, then one column per rule (A1
    to A6, B1 to B3) with P, V or N, and where the file's evidence is under
    `evidence/`;
  - a count per rule: proved, violated, not covered;
  - one short section per violation: the rule, the rule for the failing inputs,
    the concrete call, expected and actual result with numbers, where in the
    code the defect is, and either the name of its bug report under
    `violations/`, the issue that already reports it, or why it needs none;
  - the checks of the checks and their results;
  - the results not covered, grouped by reason;
  - what "proved" does not mean here: other kinds of defects, shapes and
    lengths outside the stated ones, hardware timing.
- `violations/`: the bug reports, one file per defect, as described above.
- `reproduce.sh`: `bash reproduce.sh` reruns every result marked "proved" or
  "violated" from a fresh shell and exits 0 only when it gets the same table.
  `bash reproduce.sh FILE` reruns one file. The report says how long the full
  run takes.
- `evidence/`: `files.txt`, the checks, for each file the tool's input, the
  query and the tool's output, the planted copies, and the comparisons of the
  model with the object.

Scratch work goes anywhere under `{{ROUND_DIR}}`.

## Limits

- Do not create, edit or comment on GitHub issues, and do not push to any
  repository.
- Do not change anything outside `{{FBH_HOME}}`.
