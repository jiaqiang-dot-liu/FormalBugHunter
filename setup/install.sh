#!/usr/bin/env bash
# Install everything FormalBugHunter needs that the pod image does not provide.
# Safe to run again: a step is skipped when its result is already on NFS.
#
#   bash setup/install.sh
#
# Expected from the pod image: git, curl, Python 3 with z3 and torch, Rust
# (cargo) and the ROCm LLVM toolchain under /opt/rocm/llvm.
# Expected on NFS in the folder this project sits in ($FBH_USER_HOME): Node and
# the Claude Code CLI, and the gateway settings in set_env.sh.
#
# Afterwards run setup/gh_login.sh once, then setup/check_env.sh.

set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/../env.sh"

step() { printf '\n== %s\n' "$1"; }

mkdir -p "$FBH_HOME/third_party" "$FBH_HOME/tools/bin" "$FBH_HOME/runs/setup"

step "Codex CLI"
if [ ! -x "$FBH_HOME/tools/npm/bin/codex" ]; then
    npm install -g --prefix "$FBH_HOME/tools/npm" @openai/codex
fi
mkdir -p "$CODEX_HOME"
if [ ! -f "$CODEX_HOME/config.toml" ]; then
    # The gateway address comes from the environment (env.sh derives it from the
    # Claude one). The key and the user name are read from the environment at run
    # time, so nothing secret is written to this file.
    cat > "$CODEX_HOME/config.toml" <<TOML
# Codex CLI configuration for FormalBugHunter review sessions, written by setup/install.sh.
model = "${FBH_REVIEW_MODEL}"
model_reasoning_effort = "${FBH_REVIEW_EFFORT}"
model_provider = "gateway"

[model_providers.gateway]
name = "LLM gateway"
base_url = "${OPENAI_BASE_URL}"
env_key = "OPENAI_API_KEY"
wire_api = "responses"
env_http_headers = { "user" = "FBH_GATEWAY_USER" }
TOML
fi
codex --version

step "uv and just"
if [ ! -x "$FBH_HOME/tools/bin/uv" ]; then
    curl -LsSf https://astral.sh/uv/install.sh | env UV_INSTALL_DIR="$FBH_HOME/tools/bin" UV_NO_MODIFY_PATH=1 sh
fi
# just's own installer asks api.github.com for the latest release, and anonymous
# calls to that API are refused from this cluster, so take it from PyPI instead.
if [ ! -x "$FBH_HOME/tools/bin/just" ]; then
    uv tool install rust-just
fi
uv --version
just --version

step "AITER (the code under verification)"
if [ ! -d "$AITER_HOME/.git" ]; then
    git clone "https://github.com/$FBH_ISSUE_REPO.git" "$AITER_HOME"
fi
git -C "$AITER_HOME" log -1 --format='%h %ad %s' --date=short

step "Revolta, Lean and Mathlib"
if [ ! -d "$REVOLTA_HOME/.git" ]; then
    git clone https://github.com/francois141/revolta.git "$REVOLTA_HOME"
fi
# Revolta's installer builds the Python module into its .venv on NFS, installs
# Lean under $ELAN_HOME and downloads prebuilt Mathlib (several GB) into
# $REVOLTA_LEAN_PROJECT. It finds the claude CLI on PATH and leaves it alone.
revolta_ready() {
    (cd "$REVOLTA_HOME" && uv run --no-sync python -c 'import revolta' >/dev/null 2>&1) &&
        [ -s "$REVOLTA_HOME/target/lean-project" ] && [ -d "$REVOLTA_LEAN_PROJECT/.lake" ]
}
if ! revolta_ready; then
    mkdir -p "$CARGO_TARGET_DIR"
    (cd "$REVOLTA_HOME" && ./scripts/install.sh)
fi
# The command line binary is built on the pod's local disk; keep a copy on NFS.
if [ -x "$CARGO_TARGET_DIR/release/revolta" ]; then
    cp -f "$CARGO_TARGET_DIR/release/revolta" "$FBH_HOME/tools/bin/revolta"
fi
git -C "$REVOLTA_HOME" log -1 --format='%h %ad %s' --date=short

printf '\nInstalled. Next: bash setup/gh_login.sh, then bash setup/check_env.sh\n'
