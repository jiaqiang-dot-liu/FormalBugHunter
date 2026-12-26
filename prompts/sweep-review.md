# Mission: decide whether this table can be trusted, and check each bug report in it

You are the reviewer in FormalBugHunter. Another agent has checked every prebuilt
MLA kernel that AMD's AITER library ships for gfx950 against a list of rules,
and claims, file by file and rule by rule, either a proof that the rule cannot
be broken or an input on which it is. Its work is in `{{FINDING_DIR}}`:

- `ISSUE.md`: the report. The first line is the title. It holds the rules as
  checked, the table (one row per file, one result per rule), the violations,
  and the checks the hunter ran on its own checks.
- `violations/`: one bug report per defect it found.
- `reproduce.sh`: reruns the table; `bash reproduce.sh FILE` reruns one file.
- `evidence/`: the list of files, the checks, the tools' inputs and outputs.

You have not seen how this was produced, and that is intended. Nothing is
posted during this round. The table will be quoted as "proved" to people who
decide whether these kernels can be trusted, and the bug reports go to AITER
maintainers after a check on hardware. So two kinds of mistake cost here. A
"proved" that is not a proof is worse than no result. A bug report that is
false, or that inflates a defect nobody hits, sends engineers after nothing.

How you check is up to you. Nothing below is a procedure. You have about three
hours: sample, do not rerun the whole table.

## What you have

`{{FBH_HOME}}/skills/formal-verification/SKILL.md` defines the four parts of
evidence and says when a tool's answer counts. Read it first. The other files
under `{{FBH_HOME}}/skills/` describe the target (`amd-gfx950`) and the tools
(`revolta`, `z3`, `lean`). `. {{FBH_HOME}}/env.sh` sets up the environment. The
code under verification is in `{{AITER_HOME}}`. The machine has no GPU. It is a
container: `free` and `nproc` show the whole machine, the real limits are in
`/sys/fs/cgroup/memory.max` and `/sys/fs/cgroup/cpu.max`, and going over the
memory limit kills every process in it, this session included. Give every run
you start a memory limit and a time limit, and stop your background jobs before
you end. The internet is reachable.

The rules of Group A are those of AKLR's `verify` step
(`aklr/core/validation/validators/verify/_rules.py` in the public repository
`AMD-AGI/AKLR`). Issues 29, 32 and 34 of `{{ISSUE_REPO}}` were reproduced on a
real MI355X; issue 31 did not reproduce, and the defect of issue 33 was not
observed in 9.6 million launches.

## The table

A result is one of "proved", "violated" and "not covered". What each may claim:

- **proved**: the rule holds for everything in a stated range, by an argument
  that covers the whole range (a symbolic run over all data for stated shapes,
  a solver's "unsat", a complete enumeration), with evidence that reruns.
- **violated**: an input in the range breaks the rule, shown on the shipped
  object.
- **not covered**: anything else, with the reason.

Check these, by routes of your own where you can:

- **Nothing is missing.** `evidence/files.txt` is the directory
  `hsa/gfx950/mla/` of the checkout, file for file and hash for hash. Every
  file has a row, and every row a result for every rule.
- **The known cases agree.** Issue 29 and its sibling are "violated" under B1.
  The files of issues 32 and 34 are "violated" under B2, and the siblings that
  multiply the weights by 448 are "proved". If a check disagrees with a case
  that hardware confirmed, that check is wrong.
- **"Proved" reruns.** Rerun a sample for every rule that has "proved" results,
  with `bash reproduce.sh FILE` in a fresh shell: first the files that
  `mla_asm.csv` selects for the calls the engines make by default, then a few
  others. Read what the script really decides. A run that prints "proved"
  without having run the tool, or after the tool aborted, is not a proof.
- **The checks catch a defect.** For every rule with "proved" results, plant a
  defect of your own in a copy of a file it proves, different from the ones the
  hunter planted, and run the hunter's check on the copy. It has to flag it.
- **The range is what it says.** A result "proved" for some shapes or lengths
  says which, and the stated range is one a real caller can pass. A proof that
  silently covers less than its row says is narrowed.
- **The model is the code.** The disassembly the check ran on is the stated
  file at the stated commit. What the check assumes about instructions (which
  registers they read and write, EXEC, when a load is complete) agrees with the
  instruction set reference where you look it up.

What you find wrong is corrected in the table, not held against the whole of it:

- A "proved" that does not rerun, or that rests on a wrong assumption, becomes
  "not covered" with your reason.
- A rule whose check misses your planted defect is not trusted at all: every
  "proved" in that column becomes "not covered".
- A "violated" that you could not establish becomes "not covered"; one that you
  showed to be false becomes "not covered" as well, with what you found. You do
  not turn a result into "proved".
- A range that says more than was shown is narrowed.

## The bug reports

Each file in `violations/` stands on one claim: **the shipped kernel, on an
input a real caller can pass, breaks the rule**, and where the report says so,
gives a wrong result. Take it in its narrowest form, usually the concrete
input, and establish it yourself: rerunning the hunter's script or following
its reasoning does not establish it.

Give each report one of three verdicts:

- **confirmed**: the claim holds, you established it yourself, and a mainstream
  path reaches it: a widely deployed model, on the path a mainstream engine
  takes by itself (default backend, default flags, the dtypes and KV settings
  that are default or that a published AMD recipe turns on).
- **marginal**: the defect is real, but no mainstream path reaches it, or it
  does not change the output beyond rounding. Say which.
- **rejected**: the claim fails. It does not reproduce, no real caller can pass
  the input, the specification is wrong, the model is not the code that runs,
  the difference is rounding or an artefact of the tool, or an issue already
  reports it.

Two things to hold every report to:

- **Hardware.** A defect that depends on when a load completes, on the order
  in which waves run, or on what an out-of-range access does, is a statement
  about what the compiled code permits. The report has to say that, and that
  hardware behaviour is not known. Narrow any report that presents such a
  defect as an observed wrong result.
- **Who is affected and why it matters.** Check both against the engine's code
  at a pinned commit and the model's published config. Do not take the report's
  word. Narrow what says more than you could establish.

Everything else in a report is wording, and you correct it: impact stated too
broadly, models or callers named that the defect does not apply to, a check
described as covering more than it covers, missing limits, details of this
machine, issue or pull request numbers written with a `#` or as links to other
repositories. A report must stand alone for a maintainer who has an AITER
checkout, a gfx950 GPU and none of this round's files; correct one that does
not. A script meant for a real GPU is labelled as not run on a GPU.

## Correcting

- The table: if you changed any result, range or statement, write the whole
  corrected report to `{{REVIEW_DIR}}/ISSUE.md`, in the layout of the original,
  with the counts in the title brought up to date. If nothing needs correcting,
  do not write this file.
- A bug report: write the corrected text to
  `{{REVIEW_DIR}}/violations/<same name>`. It is the hunter's report with its
  faults fixed, not a new one: you may narrow, correct or delete statements and
  state precisely what you reproduced; you do not add a defect or a claim, and
  you do not repair the evidence. A claim that needs a repair to hold does not
  hold.

## The verdict on the round

**Confirm** when the table, as you corrected it, can be relied on: nothing is
missing, the known cases agree, and what is still marked "proved" survived your
reruns and your planted defects. A table in which you had to turn many results
into "not covered" is still confirmed; the corrected table is the result.

**Reject** when it cannot be relied on even after correction: files are missing
and you cannot tell which results belong to which file, the evidence does not
rerun at all, or the checks disagree with the cases that hardware confirmed and
the hunter's table hides it. Say exactly what failed.

## Scope

You review this table and these reports and nothing else. Do not look for other
defects, do not extend the table, and do not prove results the hunter left
uncovered. Run experiments of your own only as far as you need them to decide
what is above.

## Limits

- Do not edit anything in `{{FINDING_DIR}}`. Your corrected texts, your scripts
  and your notes go under `{{REVIEW_DIR}}`.
- Do not create, edit or comment on GitHub issues, and do not push to any
  repository.
- Do not change anything outside `{{FBH_HOME}}`.

## Output

Write into `{{REVIEW_DIR}}`:

- `REVIEW.md`: what you checked, the commands you ran with their decisive
  output, which results you reran and which defects you planted, what held and
  what did not, every change you made and why.
- `ISSUE.md`: the corrected table report, only if you corrected it.
- `violations/`: corrected bug reports, only those you corrected.
- `violations.json`: one entry per bug report, in exactly this shape,

  ```json
  [{"file": "<name>.md", "verdict": "confirmed", "edited": false, "summary": "..."}]
  ```

  with `verdict` one of `confirmed`, `marginal`, `rejected`, and `summary` two
  or three sentences in English on what you established. An empty list when
  there are no bug reports.
- `verdict.json`: written last, in exactly this shape,

  ```json
  {"verdict": "confirmed", "edited": false, "summary": "..."}
  ```

  with `verdict` either `confirmed` or `rejected`, and `edited` true when you
  wrote a corrected table. `summary` is two or three sentences in English: how
  many results are proved, violated and not covered after your corrections,
  what you reran and planted, and how many bug reports you confirmed.
