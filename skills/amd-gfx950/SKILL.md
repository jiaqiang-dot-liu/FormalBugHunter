---
name: amd-gfx950
description: Facts about the verification target - how the AITER repository is laid out, which gfx950 kernels it contains and how to tell which ones matter, how to obtain gfx950 assembly on a machine without a GPU, and where the instruction set is documented. Read it when choosing a kernel or when turning a kernel into something a tool can analyse.
---

# AITER kernels for AMD gfx950

gfx950 is the LLVM name for the GPU architecture of the AMD Instinct MI350 series
(MI350X, MI355X). AITER is AMD's library of inference operators for it. The
checkout under verification is `$AITER_HOME`; findings are filed against
`$FBH_ISSUE_REPO`, a fork of `ROCm/aiter`.

The paths below were true of the checkout on 2026-12-21. The repository moves
fast, so check before relying on one.

## Where the kernels are

| Kind | Location | How it reaches the GPU |
|------|----------|------------------------|
| Prebuilt kernels | `hsa/gfx950/<family>/*.co` (about 1700 files) | ELF code objects loaded at run time by `csrc/py_itfs_cu/asm_*.cu`. **Their source is not in the repository.** Each family has a `.csv` mapping operator parameters to a kernel name and a `.co` file; `hsa/codegen.py` turns the CSVs into a C++ lookup table. |
| HIP C++ kernels | `csrc/kernels/*.cu`, `csrc/include/*.cuh`, `csrc/cpp_itfs/` | Compiled by AITER's JIT (`aiter/jit/core.py`; build list in `aiter/jit/optCompilerConfig.json`). |
| Composable Kernel | `csrc/ck_*`, `csrc/py_itfs_ck/`, with `3rdparty/composable_kernel` | C++ templates instantiated per configuration. |
| Triton kernels | `aiter/ops/triton/` | Python DSL compiled through Triton's AMD backend. |
| FlyDSL kernels | `aiter/ops/flydsl/` | Python DSL with its own compiler. |

A prebuilt kernel computes what its launcher tells it to. The launcher picks the
`.co` through the lookup table and fills the kernel's packed argument struct, for
example `KernelArgs` in `csrc/py_itfs_cu/asm_pa.cu`. A model of such a kernel
needs the disassembly and the argument bytes the launcher really passes.

Families under `hsa/gfx950`: GEMM in several precisions (`bf16gemm`, `i8gemm`,
`a16w8gemm`, `f4gemm`, `f6gemm`, `fp8gemm_blockscale`, ...), attention
(`fmha_v3_fwd`, `fmha_v3_bwd`, `fmha_v4_fwd`, `mla`, and `pa` for paged
attention), mixture of experts (`fmoe`, `fmoe_2stages`), `reduce`, `topksoftmax`.

## Telling which kernels matter

Signals to combine; none is enough alone.

- **Reachability.** Start from the Python entry points in `aiter/` and `aiter/ops/`
  and follow them down to a kernel name. A kernel that no entry point selects on
  gfx950 is not worth the session.
- **Users.** Inference engines call AITER on AMD GPUs: vLLM, SGLang and AMD's own
  ATOM, for attention, mixture of experts, GEMM and normalization. What matters
  is the path an engine takes by itself: the backend it selects on ROCm, its
  default flags, and the head sizes, dtypes and scales that widely deployed
  models bring. Read the selection code in the engine's repository at a pinned
  commit. The same AITER function can be the default route of one engine and an
  opt-in route of another. Two examples, read from source on 2026-12-22 and to
  be rechecked:
  - SGLang (commit `21bfcfa5`, `python/sglang/srt/arg_groups/model_override_base.py`):
    on AMD GPUs the default attention backend of models without MLA is `aiter`.
  - vLLM (commit `b2cafa2a`, `_get_backend_priorities` in `vllm/platforms/rocm.py`):
    the priority list on ROCm starts with vLLM's own `ROCM_ATTN`. The AITER
    attention backends come after it or depend on environment switches, so
    check which of those switches AMD's published recipes turn on.
- **Tests.** `op_tests/test_*.py` show how each operator is called, with which
  shapes and dtypes, and what the maintainers intended: a reference
  implementation (usually plain PyTorch, so it runs on the CPU) and the
  tolerances they accept. They are not the oracle. Merged code passes them by
  construction, so the specification has to come from outside AITER; the
  `formal-verification` skill says from where.
- **History.** `git log -- <path>` shows what is being worked on. Recently changed
  kernels have had less time to be exercised; untouched ones may be stable or dead.

## Getting gfx950 assembly without a GPU

The ROCm compiler in `$ROCM_LLVM_BIN` cross-compiles; no device is needed.

```bash
# HIP source -> assembly (add the include paths and macros the kernel needs)
"$ROCM_LLVM_BIN/clang++" -x hip --offload-arch=gfx950 --cuda-device-only -O3 -std=c++20 \
    -I "$AITER_HOME/csrc/include" -S kernel.cu -o kernel.s

# OpenCL C -> assembly, handy for a small reproduction of one code pattern
"$ROCM_LLVM_BIN/clang" -x cl -Xclang -finclude-default-header \
    -target amdgcn-amd-amdhsa -mcpu=gfx950 -O3 -S kernel.cl -o kernel.s

# Prebuilt kernel -> disassembly, symbols and kernel descriptor
"$ROCM_LLVM_BIN/llvm-objdump" -d --mcpu=gfx950 "$AITER_HOME/hsa/gfx950/pa/<name>.co"
"$ROCM_LLVM_BIN/llvm-readelf" --symbols --notes "$AITER_HOME/hsa/gfx950/pa/<name>.co"
```

- AITER assembles its real flags in `aiter/jit/core.py`. Use the flags of the real
  build when the claim is about the real build: optimisation level and macros
  change the code.
- The JIT cannot detect the architecture without a GPU. Set `GPU_ARCHS=gfx950` if
  you drive it, or call the compiler directly as above.
- A disassembly listing is not assembler input. Giving a prebuilt kernel to a tool
  that expects compiler output needs a conversion (labels for branch targets, the
  kernel descriptor, directives), and that conversion is then part of the model.
- Triton and Gluon kernels compile to gfx950 code on this machine: Triton 3.8.0
  accepts `GPUTarget("hip", "gfx950", 64)` without a device (done in round 0004).
  FlyDSL has not been tried.

## How a gfx950 kernel executes

Enough vocabulary to read the assembly. The references below are the authority.

- A kernel is launched over a grid of **workgroups**. A workgroup is split into
  **waves** of 64 lanes. One wave executes one instruction stream, and a 64-bit
  `EXEC` mask selects the lanes an instruction applies to.
- `s*` registers (SGPR) hold one value per wave, `v*` registers (VGPR) one value
  per lane. `a*` registers (AccVGPR) are used by the matrix instructions
  (`v_mfma_*`).
- The waves of one workgroup share **LDS** (local data share) memory, and
  `s_barrier` synchronises them. Memory operations are asynchronous: `s_waitcnt`
  waits for outstanding loads and stores before their results are used.
- Kernel arguments are read from the kernel argument segment through a pointer
  held in scalar registers; the kernel descriptor (`.amdhsa_kernel` in compiler
  output) says which registers are preloaded.

## References

- Machine-readable ISA (XML with encodings, operands and descriptions):
  https://gpuopen.com/machine-readable-isa/
- MI350 architecture reference:
  https://rocm.docs.amd.com/en/latest/reference/gpu-arch/mi350.html
- LLVM AMDGPU backend guide: https://llvm.org/docs/AMDGPUUsage.html
- The source of the ROCm compiler (https://github.com/ROCm/llvm-project,
  `llvm/lib/Target/AMDGPU`) settles what an instruction does when the documents
  are silent.
