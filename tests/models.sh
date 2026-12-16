#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd "$(dirname "$0")/.." && pwd)
export SCRIPT_DIR
mock=$(mktemp -d)
trap 'rm -rf "$mock"' EXIT
export LOOPS_PROFILES_FILE="$mock/profiles.json" LOOPS_AGENTS_DIR="$mock/agents"
export ANTHROPIC_BASE_URL=https://haip.test ANTHROPIC_AUTH_TOKEN=fake
mkdir -p "$LOOPS_AGENTS_DIR"
cp "$SCRIPT_DIR/templates/job-profiles.json" "$LOOPS_PROFILES_FILE"
cp "$SCRIPT_DIR/.claude/settings.json" "$mock/settings.json"
export LOOPS_SETTINGS_FILE="$mock/settings.json"
cp "$SCRIPT_DIR/.claude/agents/worker.md" "$SCRIPT_DIR/.claude/agents/reviewer.md" "$LOOPS_AGENTS_DIR/"
# Mock only gateway availability; exercise the real setter and file updates.
curl() {
  printf '%s\n' '{"data":[{"id":"deepseek-v4.1-flash"},{"id":"gpt-6.2-sol"},{"id":"claude-opus-5"}]}'
}
. "$SCRIPT_DIR/lib/models.sh"
fail=0
for pair in worker:deepseek-v4.1-flash reviewer:gpt-6.2-sol; do
  role=${pair%%:*}; model=${pair#*:}
  if ! cmd_models set "$role" "$model"; then
    printf 'FAIL: select %s for %s\n' "$model" "$role"
    fail=$((fail+1))
    continue
  fi
  python3 - "$LOOPS_PROFILES_FILE" "$LOOPS_AGENTS_DIR/$role.md" "$role" "$model" <<'PY'
import json, sys
path, agent, role, model = sys.argv[1:]
p = json.load(open(path))
projection = p['projections'][role]
profile, tier = projection['profile'], projection['tier']
assert p['profiles'][profile]['models'][tier] == model
assert {'profile': profile, 'tier': tier} in p['modelRegistry'][model]['routes']
assert 'model: ' + model in open(agent).read().splitlines()
PY
  cmd_models set "$role" "$model"
done
# Orchestrator projection updates the registry and adds a missing settings model key.
jq 'del(.model)' "$LOOPS_SETTINGS_FILE" > "$LOOPS_SETTINGS_FILE.tmp"
mv "$LOOPS_SETTINGS_FILE.tmp" "$LOOPS_SETTINGS_FILE"
cmd_models set orchestrator claude-opus-5 --effort high
jq -e '.model == "claude-opus-5" and .effortLevel == "high" and .hooks' "$LOOPS_SETTINGS_FILE" >/dev/null
jq -e '.projections.orchestrator == {model:"claude-opus-5",effort:"high"}' "$LOOPS_PROFILES_FILE" >/dev/null
# A settings write failure leaves the registry byte-identical and reports the cause.
registry_before=$(mktemp)
cp "$LOOPS_PROFILES_FILE" "$registry_before"
chmod 555 "$LOOPS_SETTINGS_FILE"
if output=$(cmd_models set orchestrator claude-opus-5 --effort medium 2>&1); then
  printf 'FAIL: read-only settings accepted\n'
  fail=$((fail+1))
else
  printf '%s\n' "$output" | grep -q 'settings file is read-only' || fail=$((fail+1))
fi
cmp "$registry_before" "$LOOPS_PROFILES_FILE"
chmod 644 "$LOOPS_SETTINGS_FILE"
rm -f "$registry_before"
# An explicit effort updates both the profile and the agent frontmatter.
cmd_models set worker deepseek-v4.1-flash --effort low
python3 - "$LOOPS_PROFILES_FILE" "$LOOPS_AGENTS_DIR/worker.md" <<'PY2'
import json, sys
p = json.load(open(sys.argv[1]))
assert p['profiles']['worker-default']['effort']['operational'] == 'low'
assert 'effort: low' in open(sys.argv[2]).read().splitlines()
PY2
if cmd_models set worker deepseek-v4.1-flash --effort --force; then
  printf 'FAIL: accepted flag-looking effort\n'; fail=$((fail+1))
fi
cmd_models set worker claude-opus-5 --force
python3 - "$LOOPS_PROFILES_FILE" <<'PY2'
import json, sys
p = json.load(open(sys.argv[1]))
assert p['profiles']['worker-default']['models']['operational'] == 'claude-opus-5'
PY2
before=$(cksum "$LOOPS_PROFILES_FILE" "$LOOPS_AGENTS_DIR/worker.md")
if cmd_models set worker unknown-model --force; then
  printf 'FAIL: accepted unknown model\n'; fail=$((fail+1))
fi
[ "$before" = "$(cksum "$LOOPS_PROFILES_FILE" "$LOOPS_AGENTS_DIR/worker.md")" ]
# A no-op set must preserve every byte, including lifecycle and route order.
cp "$LOOPS_PROFILES_FILE" "$LOOPS_PROFILES_FILE.before-noop"
cp "$LOOPS_AGENTS_DIR/reviewer.md" "$LOOPS_AGENTS_DIR/reviewer.md.before-noop"
cmd_models set reviewer gpt-6.2-sol --effort max
cmp "$LOOPS_PROFILES_FILE.before-noop" "$LOOPS_PROFILES_FILE"
cmp "$LOOPS_AGENTS_DIR/reviewer.md.before-noop" "$LOOPS_AGENTS_DIR/reviewer.md"
rm -f "$LOOPS_PROFILES_FILE.before-noop" "$LOOPS_AGENTS_DIR/reviewer.md.before-noop"
[ "$fail" -eq 0 ] || exit 1
printf 'MODELS_OK\n'
