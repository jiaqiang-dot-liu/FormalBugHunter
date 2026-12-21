---
name: revolta
description: Revolta symbolically executes GPU kernel assembly on the CPU, including AMD gfx950 assembly, and checks it for data races and for equivalence with a written specification. Read it when a kernel's compiled assembly is available and the question is whether it races or whether its outputs match a formula.
---

# Revolta

Revolta (https://github.com/francois141/revolta, installed at `$REVOLTA_HOME`)
takes the assembly of one kernel plus a launch configuration, executes it
symbolically, and answers two questions:

- **Races.** Can two work-items touch the same memory without an ordering between
  them?
- **Equivalence.** Is every output element, as an expression over the inputs,
  equal to what a specification says?

It works on what the compiler produced, so the model is derived by a tool rather
than written by hand. It is one tool among several; use it where it fits.

## Running it

```bash
. "$FBH_HOME/env.sh"
cd "$REVOLTA_HOME" && uv run --no-sync python /path/to/check.py   # Python API
revolta verify-kernel --help                                      # command line
revolta verify-race --help
```

```python
import revolta

config = {
    "block": 64,                       # work-items per workgroup
    "arrays": [                        # the memory the kernel sees
        {"name": "a",   "kind": "in",  "dtype": "f32", "shape": [64]},
        {"name": "b",   "kind": "in",  "dtype": "f32", "shape": [64]},
        {"name": "out", "kind": "out", "dtype": "f32", "shape": [64]},
    ],
    "params": [{"ptr": "a"}, {"ptr": "b"}, {"ptr": "out"}],   # kernel arguments, in order
}
result = revolta.verify_kernel("add.s", spec="add.spec", config=config, dims={"N": 64})
print(result.race_verdict, result.spec_verdict)   # PASS EQUIVALENT
```

The specification is a small formula language:

```
dim N;
array a[N];
array b[N];
array out[N];

out[i] = a[i] + b[i];
```

Other entry points: `revolta.verify_race(path, config)` checks races only, and
`verify_kernel(..., backend="lean", output_dir=..., tolerance="1/1000")` states the
equivalence as a Lean proposition and has Claude Code write the proof, which Lean
then checks. That backend is for formulas the built-in solver cannot settle, such
as `exp`.

## Reading the answer

| Outcome | Meaning |
|---------|---------|
| `race_verdict == "PASS"` and `spec_verdict == "EQUIVALENT"` | Proved for this assembly, this launch configuration and these shapes. |
| `GraphCheckError` | A graph check failed. The message names the events, for example a write-write race with the two instructions and their work-items. |
| `EquivalenceError` | Outputs are not proved equal to the spec. Read the message: "refuted by a numeric counterexample" is a disproof with a concrete element, "not proved" alone is not. |
| `RevoltaError`, anything else | The kernel could not be modelled (unsupported instruction, unrecognised layout, bad configuration). Nothing was established. |

## What to keep in mind

- **Arithmetic is over real numbers.** Rounding, overflow, NaN and infinity are not
  modelled. Revolta can show that a kernel computes the wrong formula or the wrong
  element; it cannot show a rounding or overflow bug.
- **A result covers one launch configuration**: concrete shapes, block and grid
  sizes. Pick configurations real callers use, and keep them small enough to
  finish.
- **AMD input is compiler output**: a `.s` file with
  `.amdgcn_target "amdgcn-amd-amdhsa--gfx950"`. See the `amd-gfx950` skill for
  producing it.
- **Instruction coverage is partial.** The gfx950 lowering lives in
  `crates/frontend/revolta_amd_analysis/`, and the kernels it is known to handle
  are the `.cl`/`.s` pairs under `crates/revolta_pipeline/tests/amd/success/`. An
  unsupported instruction stops the run. It can be added (the repository's
  `AGENTS.md` and each crate's `README.md` explain the structure), and anything
  added needs its semantics justified from the ISA documentation.

## Learning more

The authors have not published detailed documentation yet. What exists:

- `$REVOLTA_HOME/README.md`: overview and the examples below.
- `$REVOLTA_HOME/examples/quickstart/`: the same addition kernel on three
  instruction sets, with a wrong variant and a racy variant.
- `$REVOLTA_HOME/examples/lean/`: the sigmoid proof through Lean.
- `$REVOLTA_HOME/crates/backend/revolta_equivalence/tests/specs/`: the
  specification language by example (`sum`, padded arrays, several dimensions).
- The paper: arXiv 2612.14258.
