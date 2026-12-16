#!/usr/bin/env bash
# Regression: the pre-tool hook must exist and block subagent Git mutations.
# An empty hook once let subagents commit without approval.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$ROOT/.claude/hooks/pre-tool-use.sh"
fail() { echo "HOOK_FAIL: $1" >&2; exit 1; }

[ -s "$HOOK" ] || fail "hook file is missing or empty"
jq -e '.hooks.PreToolUse | length > 0' "$ROOT/.claude/settings.json" >/dev/null \
  || fail "settings.json has no PreToolUse hook entry"

run() { # $1 command, $2 agent_id (empty = main session)
  jq -cn --arg c "$1" --arg a "$2" \
    '{tool_name:"Bash",tool_input:{command:$c}} + (if $a=="" then {} else {agent_id:$a} end)' \
    | bash "$HOOK" >/dev/null 2>&1
}

g="git"
for verb in "push origin x" "commit -m x" "reset --hard"; do
  run "$g $verb" "sub1"; rc=$?
  [ "$rc" -eq 2 ] || fail "subagent '$g $verb' exit $rc, want 2"
done
run "$g status" "sub1" || fail "subagent '$g status' was blocked"
run "$g commit -m x" "" || fail "main-session commit was blocked"

echo HOOK_OK
