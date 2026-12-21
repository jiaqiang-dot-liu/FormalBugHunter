#!/usr/bin/env bash
# Check that everything FormalBugHunter needs is present and working on this pod.
#
#   bash setup/check_env.sh           all checks (two of them make one small LLM call each)
#   bash setup/check_env.sh --quick   skip the LLM calls and the Lean check
#
# Prints one line per check and exits with the number of failed checks.

set -u
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/../env.sh"

quick=0
[ "${1:-}" = "--quick" ] && quick=1
failed=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

ok()   { printf '[ ok ] %-20s %s\n' "$1" "$2"; }
bad()  { printf '[FAIL] %-20s %s\n' "$1" "$2"; failed=$((failed + 1)); }
skip() { printf '[skip] %-20s %s\n' "$1" "$2"; }

# --- machine -------------------------------------------------------------------
ok "machine" "$(nproc) CPUs, $(free -g | awk '/^Mem:/{print $2}') GB memory, no GPU needed"

# --- LLM gateway ---------------------------------------------------------------
if [ $quick -eq 1 ]; then
    skip "claude via gateway" "--quick"
    skip "codex via gateway" "--quick"
else
    out="$(cd "$tmp" && timeout 180 claude -p 'Reply with the single word: ok' 2>&1 | tail -1)"
    if printf '%s' "$out" | grep -qi '^ok'; then
        ok "claude via gateway" "$(claude --version 2>/dev/null | head -1), model $ANTHROPIC_MODEL"
    else
        bad "claude via gateway" "$out"
    fi

    (cd "$tmp" && timeout 180 codex exec --skip-git-repo-check -o "$tmp/codex.txt" \
        'Reply with the single word: ok' </dev/null >"$tmp/codex.log" 2>&1)
    if grep -qi '^ok' "$tmp/codex.txt" 2>/dev/null; then
        ok "codex via gateway" "$(codex --version 2>/dev/null), model $(awk -F'"' '/^model =/{print $2}' "$CODEX_HOME/config.toml")"
    else
        bad "codex via gateway" "$(tail -2 "$tmp/codex.log" | tr '\n' ' ')"
    fi
fi

# --- GitHub --------------------------------------------------------------------
login="$(gh api user -q .login 2>/dev/null)"
if [ "$login" = "$FBH_GH_ACCOUNT" ]; then
    ok "gh login" "$login"
else
    bad "gh login" "expected $FBH_GH_ACCOUNT, got '${login:-not logged in}' (run setup/gh_login.sh)"
fi
if [ "$(gh api "repos/$FBH_ISSUE_REPO" -q .has_issues 2>/dev/null)" = "true" ]; then
    ok "issue target" "$FBH_ISSUE_REPO accepts issues"
else
    bad "issue target" "$FBH_ISSUE_REPO: issues are turned off, or the repository cannot be read"
fi

# --- AITER and the gfx950 toolchain --------------------------------------------
n_co="$(find "$AITER_HOME/hsa/gfx950" -name '*.co' 2>/dev/null | wc -l)"
if [ "$n_co" -gt 0 ]; then
    ok "aiter checkout" "$(git -C "$AITER_HOME" log -1 --format='%h %ad' --date=short), $n_co shipped gfx950 kernels"
else
    bad "aiter checkout" "no hsa/gfx950/*.co under $AITER_HOME"
fi

cat > "$tmp/add.cl" <<'CL'
__kernel void add(__global const float* a, __global const float* b, __global float* out) {
    size_t i = get_global_id(0);
    out[i] = a[i] + b[i];
}
CL
if "$ROCM_LLVM_BIN/clang" -x cl -Xclang -finclude-default-header -target amdgcn-amd-amdhsa \
        -mcpu=gfx950 -O3 -S "$tmp/add.cl" -o "$tmp/add.s" 2>"$tmp/cc.log" && grep -q gfx950 "$tmp/add.s"; then
    ok "compile to gfx950" "$("$ROCM_LLVM_BIN/clang" --version | head -1)"
else
    bad "compile to gfx950" "$(head -2 "$tmp/cc.log" | tr '\n' ' ')"
fi

co="$(find "$AITER_HOME/hsa/gfx950" -name '*.co' 2>/dev/null | head -1)"
if [ -n "$co" ] && [ "$("$ROCM_LLVM_BIN/llvm-objdump" -d --mcpu=gfx950 "$co" 2>/dev/null | wc -l)" -gt 20 ]; then
    ok "disassemble .co" "llvm-objdump reads the shipped kernels"
else
    bad "disassemble .co" "llvm-objdump could not read ${co:-any .co file}"
fi

# --- verification tools ----------------------------------------------------------
# The Revolta example raises when the kernel is not proved equal to its spec.
if (cd "$REVOLTA_HOME" && timeout 600 uv run --no-sync python examples/quickstart/verify_add_amd.py) >"$tmp/revolta.log" 2>&1; then
    ok "revolta (gfx950)" "$(git -C "$REVOLTA_HOME" log -1 --format='%h %ad' --date=short), AMD addition example verified"
else
    bad "revolta (gfx950)" "$(tail -2 "$tmp/revolta.log" | tr '\n' ' ')"
fi

if python3 - >/dev/null 2>"$tmp/z3.log" <<'PY'
import z3
x = z3.Int("x")
s = z3.Solver()
s.add(x > 2, x < 4)
assert s.check() == z3.sat and s.model()[x].as_long() == 3
PY
then
    ok "z3" "$(python3 -c 'import z3; print(z3.get_version_string())')"
else
    bad "z3" "$(tail -1 "$tmp/z3.log")"
fi

if [ $quick -eq 1 ]; then
    skip "lean + mathlib" "--quick"
else
    printf 'import Mathlib.Data.Real.Basic\nimport Mathlib.Tactic.NormNum\nexample : (2 : ℝ) + 2 = 4 := by norm_num\n' > "$tmp/t.lean"
    if [ -d "$REVOLTA_LEAN_PROJECT" ] && (cd "$REVOLTA_LEAN_PROJECT" && timeout 900 lake env lean "$tmp/t.lean") >"$tmp/lean.log" 2>&1; then
        ok "lean + mathlib" "$(cd "$REVOLTA_LEAN_PROJECT" && lake env lean --version 2>/dev/null | cut -d, -f1)"
    else
        bad "lean + mathlib" "$(head -2 "$tmp/lean.log" 2>/dev/null | tr '\n' ' ')"
    fi
fi

if command -v cargo >/dev/null; then
    ok "rust (pod image)" "$(cargo --version)"
else
    bad "rust (pod image)" "cargo not found; only needed to rebuild Revolta"
fi

echo
if [ $failed -eq 0 ]; then echo "All checks passed."; else echo "$failed check(s) failed."; fi
exit $failed
