---
name: formal-verification
description: The method and the evidence standard FormalBugHunter uses to find and to review bugs - what a specification, a model, a property and a counterexample are, where each may come from, and which results count as a bug. Read it before starting a hunt or a review.
---

# Formal verification as a bug-finding method

A test runs the code on the inputs someone chose. A formal check asks a solver or
a prover about **every** input in a stated range, and answers with a proof, a
counterexample, or "cannot decide". That is why this project exists: a
counterexample found this way is a concrete input on which the code is wrong,
found without running the code on a GPU.

## The four parts of a finding

| Part | Question it answers | Where it must come from |
|------|--------------------|-------------------------|
| Specification `S` | What should the operator compute? | A source independent of AITER (see below). **Not** the code under test, and **not** AITER's own tests. |
| Model `K` | What does the implementation compute? | The implementation itself, by the most mechanical route available (see below). |
| Property | What exactly is claimed? | One statement, such as "for all inputs in `D`, `K(x) = S(x)`", with `D` written out. |
| Evidence | Why is the claim false? | A counterexample produced or checked by a tool, plus a replay anyone can rerun. |

A finding is the statement "this property is false". All four parts have to be
written down, and each has to survive a reader who distrusts it.

## Where the model comes from

The model is where a formal result most easily goes wrong: if the model is not the
code, a counterexample is a bug in the model. Prefer, in this order:

1. A tool derives the model from what actually runs: symbolic execution of the
   compiled gfx950 assembly, or of compiler IR.
2. The real source is given to the tool unchanged, for example index arithmetic
   compiled and run on the CPU, or translated to solver terms line by line by a
   script.
3. A model written by hand. Then say so and tie it to the code: cite the lines
   each part of the model stands for, and test the model against the real code on
   concrete inputs wherever the real code can run on a CPU.

## Where the specification comes from

The specification has the mirror problem. A specification copied from the kernel
repeats the kernel's mistake and proves nothing. Take it from a source that is
independent of AITER:

- the operator's mathematical definition;
- the official or reference implementation of the model the kernel serves;
- the framework operation the kernel replaces;
- the published standard or paper;
- the documented API contract.

AITER's own tests are not such a source. Code merged into AITER passes them by
construction, because CI enforces it. So agreement between a kernel and its test
reference proves nothing, and a specification that had to agree with the test
reference could never catch what the tests cannot. The tests and their reference
implementations show what the maintainers intended and are worth reading. They
are neither the specification nor a check on it.

When the kernel agrees with AITER's test reference and both differ from the
independent definition, that is a finding, on one condition: the whole chain is
shown.

1. What the independent definition says, with its source.
2. What a real caller actually passes to the kernel.
3. What the kernel computes for exactly that.

A difference that the caller compensates for in its arguments, or that is only a
difference in API convention, is not a bug.

## What counts as a bug

| Tool result | Meaning | A finding? |
|-------------|---------|------------|
| Property proved | It holds for the stated range and model | No. Move on. |
| Counterexample | A concrete input where `K` and `S` differ | A candidate. Validate it. |
| Unknown, timeout | Nothing was established | No. |
| Unsupported instruction or construct | The tool could not model the code | No. |
| Build or parse failure | Nothing was checked | No. |

A candidate becomes a finding only after these checks:

- **The input is legal.** Shapes, dtypes, launch configuration and value ranges are
  ones real callers can produce. Read the callers. A precondition every caller
  guarantees is part of the contract, not a bug.
- **The difference is a wrong result, not rounding.** Kernels approximate on
  purpose (reduced precision, fast math, quantization). The tolerance the
  operator's tests accept is a guide for telling rounding and deliberate
  approximation from a wrong result, and no more than a guide.
- **The difference is not made by the model's simplifications.** If the tool treats
  floats as real numbers, a difference that is only rounding, overflow, NaN or
  infinity cannot be claimed with that tool.
- **The counterexample replays.** Evaluate both sides on the concrete input by a
  route that does not reuse the tool's own reasoning: the independent definition
  on the CPU for `S`, and for `K` whatever independent route exists (an interpreter
  for the relevant instructions, the same source compiled for the CPU, a second
  tool).
- **Someone would fix it.** Wrong values in real outputs, a missed or duplicated
  element, a race, an out-of-bounds access. Not padding bytes nobody reads.

## Say what was shown and what was not

Every result holds for one configuration: a commit, a compiler and its flags, a
kernel variant, shapes, a launch configuration, an arithmetic model. State them.
"Wrong for `M=4096, N=1024`, bf16, under real-number arithmetic" is a result. "The
kernel is wrong" is not. There is no GPU here, so say plainly that the behaviour
was not observed on hardware.

## Extending a tool

Adding support for an instruction, writing a converter or building a small checker
is allowed. Whatever is added becomes part of the model, so it needs its own
justification: the reference for the semantics it encodes (ISA documentation, LLVM
source) and tests showing it agrees with something already trusted.
