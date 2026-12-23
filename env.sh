#!/usr/bin/env bash
# FormalBugHunter environment. Source it before running anything in this project:
#
#     . /path/to/FormalBugHunter/env.sh
#
# /root is lost when the pod is replaced, so everything the project installs
# lives under this folder on NFS and is found again through the paths set here.
# Python (with torch and z3), Rust and the ROCm compiler come from the pod image.

FBH_HOME="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export FBH_HOME
# The owner's persistent home: the folder this project sits in. It holds the
# gateway settings (set_env.sh) and the Claude Code install shared by all projects.
export FBH_USER_HOME="${FBH_USER_HOME:-$(dirname "$FBH_HOME")}"

# --- LLM gateway -------------------------------------------------------------
# set_env.sh holds the gateway address and key for Claude. The same key is valid
# on the gateway's OpenAI-compatible endpoint, which is what the Codex CLI uses.
. "$FBH_USER_HOME/set_env.sh"
export OPENAI_BASE_URL="${ANTHROPIC_BASE_URL%/}/v1"
export OPENAI_API_KEY="$ANTHROPIC_AUTH_TOKEN"
# Sent by Codex as the gateway's per-user accounting header (see tools/codex-home/config.toml).
export FBH_GATEWAY_USER="${FBH_GATEWAY_USER:-$(basename "$FBH_USER_HOME")}"

# Models and reasoning effort. The hunt model is whatever the Claude wrapper is
# configured with (set_env.sh: claude-opus-5-5, which the project runs on),
# unless FBH_HUNT_MODEL or `loop.py --hunt-model` names another; the effort is
# passed by loop.py.
export FBH_CLAUDE="${FBH_CLAUDE:-$FBH_USER_HOME/.local/bin/claude}"
export FBH_HUNT_EFFORT="${FBH_HUNT_EFFORT:-max}"
export FBH_REVIEW_MODEL="${FBH_REVIEW_MODEL:-gpt-6.3-astra}"
export FBH_REVIEW_EFFORT="${FBH_REVIEW_EFFORT:-max}"

# --- Tools kept on NFS --------------------------------------------------------
export CODEX_HOME="$FBH_HOME/tools/codex-home"            # Codex CLI config and sessions
export ELAN_HOME="$FBH_HOME/tools/elan"                   # Lean toolchains
export UV_PYTHON_INSTALL_DIR="$FBH_HOME/tools/uv-python"  # Python builds managed by uv
export UV_PYTHON_PREFERENCE=only-managed                  # do not tie venvs to the pod image's Python
export UV_TOOL_DIR="$FBH_HOME/tools/uv-tools"
export UV_TOOL_BIN_DIR="$FBH_HOME/tools/bin"
export UV_CACHE_DIR="$FBH_HOME/tools/uv-cache"

# --- Sources under verification and verification tools ------------------------
export AITER_HOME="$FBH_HOME/third_party/aiter"
export REVOLTA_HOME="$FBH_HOME/third_party/revolta"
export REVOLTA_LEAN_PROJECT="$FBH_HOME/tools/mathlib-project"
export REVOLTA_CLAUDE="$FBH_CLAUDE"   # used by Revolta's Lean backend to write proofs
export ROCM_LLVM_BIN=/opt/rocm/llvm/bin                   # clang, llvm-objdump, llvm-mc with gfx950 support
# Rust builds go to the pod's local disk: cargo build scripts fail on NFS when
# they remove their scratch directories. Finished binaries are copied back to NFS.
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-/root/.cache/fbh-cargo-target}"

# --- GitHub -------------------------------------------------------------------
# The project keeps its own gh login, so switching accounts here never changes
# the account other projects on this NFS home are using.
export GH_CONFIG_DIR="$FBH_HOME/tools/gh-config"
export FBH_GH_ACCOUNT="${FBH_GH_ACCOUNT:-jiaqiang-dot-liu}"       # account that files the issues
export FBH_ISSUE_REPO="${FBH_ISSUE_REPO:-jiaqiang-dot-liu/aiter}" # where confirmed findings are filed

PATH="$FBH_HOME/tools/bin:$FBH_HOME/tools/npm/bin:$ELAN_HOME/bin:$FBH_USER_HOME/.local/bin:$HOME/.cargo/bin:$PATH:$ROCM_LLVM_BIN"
export PATH
