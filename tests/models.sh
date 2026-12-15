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
# An explicit effort updates both the profile and the agent frontmatter.
cmd_models set worker deepseek-v4.1-flash --effort low
python3 - "$LOOPS_PROFILES_FILE" "$LOOPS_AGENTS_DIR/worker.md" <<'PY2'
import json, sys
p = json.load(open(sys.argv[1]))
assert p['profiles']['worker-default']['effort']['operational'] == 'low'
assert 'effort: low' in open(sys.argv[2]).read().splitlines()
PY2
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
[ "$fail" -eq 0 ] || exit 1
printf 'MODELS_OK\n'
