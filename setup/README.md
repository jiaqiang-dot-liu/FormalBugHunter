# Environment setup

FormalBugHunter runs on a CPU-only pod. Everything the project installs lives
under this folder on NFS, because `/root` is lost when the pod is replaced.

## Bringing up a pod

```bash
. ./env.sh                 # every shell, from the project folder
bash setup/install.sh      # first time only; skips what is already there
bash setup/gh_login.sh     # once; logs in the account that files issues
bash setup/check_env.sh    # one line per check, exit code = failures
```

`check_env.sh --quick` skips the two LLM calls and the Lean check.

A replacement pod (same NFS, fresh `/root`) needs no reinstall. On 2026-12-21 the
only step taken was the owner's `init-devbox.sh`, which sits beside the shared
Claude Code install on NFS and wires it into the new `/root`; all twelve checks
passed after it. A loop that was running on the old pod is gone with the pod. Its
round keeps the state it had, and a loop started on the new pod opens the next
round: the lock file names the machine, so a lock from another pod does not block.

## What lives where

| Path | Content |
|------|---------|
| `env.sh` | Gateway settings, tool locations and `PATH` for this project |
| `third_party/aiter` | The AITER fork under verification, with the Composable Kernel submodule |
| `third_party/revolta` | Revolta; its Python module is in `third_party/revolta/.venv` |
| `tools/bin` | `uv`, `just`, and a copy of the `revolta` command line tool |
| `tools/npm`, `tools/codex-home` | Codex CLI, its configuration and its sessions |
| `tools/elan`, `tools/mathlib-project` | Lean toolchain and Mathlib with its prebuilt cache (about 11 GB) |
| `tools/gh-config` | gh login used only by this project |
| `runs/` | Logs and outputs |

`third_party/`, `tools/` and `runs/` are not tracked by git.

From the pod image, not from this folder: Python 3.12 with torch and z3
(`/opt/venv`), Rust (`/root/.cargo`), and the ROCm LLVM toolchain
(`/opt/rocm/llvm`, exported as `ROCM_LLVM_BIN`). Node, the Claude Code CLI and the
gateway settings (`set_env.sh`) are shared on NFS in the folder this project sits
in (`FBH_USER_HOME`).

## Getting gfx950 assembly without a GPU

- From source: `"$ROCM_LLVM_BIN/clang++" -x hip --offload-arch=gfx950 --cuda-device-only -S ...`
  for HIP, or `clang -x cl -target amdgcn-amd-amdhsa -mcpu=gfx950 -S ...` for OpenCL.
  Each kernel needs its own include paths and macros.
- From the kernels AITER ships prebuilt: `"$ROCM_LLVM_BIN/llvm-objdump" -d --mcpu=gfx950 <file>.co`
  on the files under `third_party/aiter/hsa/gfx950/`. Their source is not in the repository.

## Things that were not obvious

- **Rust builds fail on NFS.** Cargo build scripts cannot remove their scratch
  directories there, so `env.sh` sends `CARGO_TARGET_DIR` to the pod's local disk.
  After a pod replacement Revolta's Python module still works; only a rebuild
  needs to compile again.
- **Headless Claude as root.** `claude --dangerously-skip-permissions` is refused
  for root unless `IS_SANDBOX=1` is set.
- **Headless Codex.** Its built-in sandbox cannot start inside the pod, so it can
  run commands only with `--dangerously-bypass-approvals-and-sandbox`. The pod is
  then the only isolation boundary.
- **GitHub API.** Anonymous calls to `api.github.com` are refused from the
  cluster; use `gh`. Enterprise-managed accounts are blocked by the enterprise IP
  allow list, so the issue-filing account has to be a personal one.
