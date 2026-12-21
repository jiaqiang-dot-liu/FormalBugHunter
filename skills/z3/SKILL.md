---
name: z3
description: Z3 is an SMT solver - it searches for values that satisfy a set of constraints over integers, bit-vectors, floating point and arrays, or proves there are none. Read it when a question about a kernel can be written as constraints, such as index and bounds arithmetic, coverage of a tiling, integer overflow, or bit-exact float behaviour.
---

# Z3

Z3 decides whether constraints can be satisfied. To check a property, assert its
**negation**: `unsat` means the property holds for every value, `sat` comes with a
model, which is the counterexample.

```bash
python3 -c 'import z3; print(z3.get_version_string())'   # 4.15.4, in the pod's Python
z3 file.smt2                                             # command line, SMT-LIB input
```

```python
import z3

# Is the byte offset of element i, computed in 32 bits as the kernel does, the offset that was meant?
i, n = z3.BitVecs("i n", 32)
off32 = i * 8                                  # 32-bit arithmetic wraps
off64 = z3.ZeroExt(32, i) * 8                  # the intended offset, in 64 bits
s = z3.Solver()
s.add(z3.ULT(i, n))                            # what the caller guarantees
s.add(z3.ZeroExt(32, off32) != off64)          # the negated property
print(s.check())                               # sat: a wrap-around exists
print(s.model())                               # [n = 536870913, i = 536870912]
```

## Choosing the theory

| The code works with | Use | Note |
|---------------------|-----|------|
| Fixed-width integers, shifts, masks | `BitVec` | Exact, including wrap-around. `<` is signed; use `ULT`, `UGT`, `LShR` for unsigned. |
| Sizes and counts with no width limit | `Int` | Fast when linear. Multiplying two unknowns makes it undecidable in general. |
| Bit-exact floats | `FP` (`z3.Float32()`, `z3.fpAdd(z3.RNE(), a, b)`) | Models rounding, NaN and infinity. Slow: keep to a few operations. |
| Idealised arithmetic | `Real` | Matches tools that treat floats as reals, not the hardware. |
| Memory | `Array` | Index to value; `Select` and `Store`. |

## Habits that prevent wrong conclusions

- Check that the constraints without the negated property are `sat`. If the
  assumptions contradict each other, every property "holds".
- `unknown` is not an answer, and neither is a run that never returns. Set a
  timeout (`s.set("timeout", 60000)`), then simplify or bound the sizes, or report
  the question as undecided. Multiplying two unknown bit-vectors is the usual cause:
  fixing one of them to the values real callers use often makes the query instant.
- Replay a model outside Z3: put the values into the real expression, in Python or
  C with the same integer widths, and confirm the violation.
- Constrain inputs to what callers can pass. A counterexample with a negative
  length or a shape no caller builds is not a bug.
- For "every output index is written exactly once" questions, ask for two different
  work-items that write the same index, and separately for an index no work-item
  writes.

The model is written by hand here, so say which lines of the kernel each
constraint stands for, and test the encoding against the real index computation
on concrete values.

Documentation: https://microsoft.github.io/z3guide/ and, for the Python API,
https://z3prover.github.io/api/html/namespacez3py.html
