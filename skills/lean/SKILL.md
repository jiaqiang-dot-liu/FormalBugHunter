---
name: lean
description: Lean 4 with Mathlib is a proof assistant - a proof it accepts is checked by a small trusted kernel. Read it when a claim needs a general proof rather than a search, for example an algebraic identity or an error bound over real numbers for all sizes, or when a tool hands back a proposition it could not decide.
---

# Lean 4 and Mathlib

Lean checks proofs. Its use here is narrower than a solver's: a solver finds a
counterexample, Lean establishes that a statement is true for all values,
including ones no bounded search covers. Typical uses:

- Proving that a kernel's formula and the specification's formula are the same
  function when a solver cannot decide it (`exp`, `tanh`, sums of any length).
- Proving a bound, such as an approximation staying within a tolerance on a range.
- Confirming a suspected disagreement: a proved theorem that the two sides differ
  at a specific input is evidence a reader can check without trusting the search
  that found it.

## Running it

A project with Mathlib already built is at `$REVOLTA_LEAN_PROJECT` (Lean
4.38.0-rc2). Check a file inside that project's environment:

```bash
. "$FBH_HOME/env.sh"
cd "$REVOLTA_LEAN_PROJECT" && lake env lean /path/to/Claim.lean
```

No output and exit code 0 means every proof in the file was accepted.
`import Mathlib` loads the whole library and costs about a minute per check on
this machine; importing only the modules a file needs cuts that by more than half.

```lean
import Mathlib.Analysis.SpecialFunctions.Exp
import Mathlib.Tactic.FieldSimp

-- The kernel computes x * (1 / (1 + exp (-x))); the specification says x / (1 + exp (-x)).
example (x : ℝ) : x * (1 / (1 + Real.exp (-x))) = x / (1 + Real.exp (-x)) := by
  field_simp
```

Tactics that close most arithmetic goals: `norm_num` (numerals), `ring` and
`field_simp` (algebra), `linarith` and `nlinarith` (inequalities), `positivity`,
`omega` (integers and naturals), `decide` (finite checks), `simp`. `exact?`
searches Mathlib for a lemma that closes the goal.

## What a proof does and does not show

- **`sorry` proves nothing.** A file containing `sorry` or a new `axiom` is not
  evidence. Search for both before citing a proof, and run
  `#print axioms <theorem>` to see what a theorem depends on.
- **The statement is the claim.** Lean guarantees the proof matches the statement,
  not that the statement says what the kernel does. Tie each definition to its
  source: the specification to the operator's definition, the kernel side to the
  expression a tool extracted or to the cited lines.
- **`ℝ` is not `float`.** A theorem over real numbers says nothing about rounding,
  overflow or NaN. Mathlib has no ready model of IEEE arithmetic; bit-exact
  questions about a few operations are better put to Z3's floating-point theory.
- **A failed proof attempt is not a counterexample.** It may only mean the proof
  was not found.

Revolta can produce the proposition itself: `verify_kernel(..., backend="lean")`
writes the Lean statement for a kernel and has Claude Code prove it. See the
`revolta` skill.

Documentation: https://lean-lang.org/theorem_proving_in_lean4/ and
https://leanprover-community.github.io/mathlib4_docs/
