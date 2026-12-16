#!/usr/bin/env bash
set -uo pipefail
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
for role in architect explorer merge planner reviewer worker; do cp "$SCRIPT_DIR/.claude/agents/$role.md" "$LOOPS_AGENTS_DIR/"; done
# Mock only gateway availability; exercise the real setter and file updates.
cat > "$mock/curl" <<'SH'
#!/usr/bin/env bash
printf '%s\n' '{"data":[{"id":"claude-sonnet-5-5"},{"id":"gpt-6-luna"},{"id":"gpt-6.1-sol"},{"id":"new-model-x"}]}'
SH
chmod +x "$mock/curl"
export PATH="$mock:$PATH"
. "$SCRIPT_DIR/lib/models.sh"
fail=0
bad(){ printf 'FAIL: %s\n' "$1" >&2; fail=$((fail+1)); }
fm(){ grep -m1 "^$2:" "$LOOPS_AGENTS_DIR/$1.md" | sed 's/^[a-z]*: *//'; }
# Unknown ids are rejected without mutation.
before=$(cksum "$LOOPS_PROFILES_FILE" "$LOOPS_AGENTS_DIR/explorer.md")
if cmd_models set explorer nope-model >/dev/null 2>&1; then bad unknown-accepted; fi
[ "$before" = "$(cksum "$LOOPS_PROFILES_FILE" "$LOOPS_AGENTS_DIR/explorer.md")" ] || bad unknown-mutated
# Interactive menu uses the live sorted list, marks the current id, and registers the new route.
out=$(printf '4\n' | cmd_models set explorer) || bad menu-failed
printf '%s\n' "$out" | grep -q '\*  *2) gpt-6-luna' || bad menu-current-mark
[ "$(fm explorer model)" = new-model-x ] || bad menu-frontmatter
[ "$(fm explorer effort)" = low ] || bad menu-effort-kept
python3 - "$LOOPS_PROFILES_FILE" <<'PY' || bad menu-registry
import json,sys
p=json.load(open(sys.argv[1])); r=p['modelRegistry']
assert p['profiles']['explorer-default']['models']['primary']=='new-model-x'
assert r['new-model-x']['provider']=='haip' and r['new-model-x']['lifecycle']=='active'
assert 'explorer' in r['new-model-x']['roles']
assert 'gpt-6-luna' not in r
PY
LOOPS_AGENTS_DIR="$LOOPS_AGENTS_DIR" bash -c '. lib/job-framework.sh; job_profiles_file="$1"; job_validate_profiles "$1"' _ "$LOOPS_PROFILES_FILE" | grep -q PROFILE_OK || bad profiles-after-menu
# Invalid menu choices are rejected.
if printf '9\n' | cmd_models set explorer >/dev/null 2>&1; then bad menu-range-accepted; fi
if printf 'x\n' | cmd_models set explorer >/dev/null 2>&1; then bad menu-nonnumeric-accepted; fi
# Explicit id and effort update one projected role while preserving shared merge routing.
cmd_models set reviewer claude-sonnet-5-5 --effort medium >/dev/null || bad explicit-failed
[ "$(fm reviewer model)" = claude-sonnet-5-5 ] || bad explicit-model
[ "$(fm reviewer effort)" = medium ] || bad explicit-effort
python3 - "$LOOPS_PROFILES_FILE" <<'PY' || bad explicit-registry
import json,sys
r=json.load(open(sys.argv[1]))['modelRegistry']
assert 'reviewer' in r['claude-sonnet-5-5']['roles'] and 'medium' in r['claude-sonnet-5-5']['efforts']
assert 'reviewer' not in r['gpt-6.1-sol']['roles'] and 'merge' in r['gpt-6.1-sol']['roles']
PY
# A live-list outage fails even with --force; the stricter guard does not bypass availability.
cat > "$mock/curl" <<'SH'
#!/usr/bin/env bash
exit 22
SH
chmod +x "$mock/curl"
if cmd_models set worker offline-model >/dev/null 2>&1; then bad offline-without-force; fi
if cmd_models set worker offline-model --force >/dev/null 2>&1; then bad force-bypassed-live-list; fi
cat > "$mock/curl" <<'SH'
#!/usr/bin/env bash
printf '%s\n' '{"data":[{"id":"claude-sonnet-5-5"},{"id":"gpt-6.1-sol"},{"id":"claude-opus-5-5"}]}'
SH
chmod +x "$mock/curl"
# Orchestrator projection updates the registry and adds a missing settings model key.
jq 'del(.model)' "$LOOPS_SETTINGS_FILE" > "$LOOPS_SETTINGS_FILE.tmp"
mv "$LOOPS_SETTINGS_FILE.tmp" "$LOOPS_SETTINGS_FILE"
cmd_models set orchestrator claude-opus-5-5 --effort high >/dev/null || bad orchestrator-set
jq -e '.model == "claude-opus-5-5" and .effortLevel == "high" and .hooks' "$LOOPS_SETTINGS_FILE" >/dev/null || bad settings-model
jq -e '.projections.orchestrator == {model:"claude-opus-5-5",effort:"high"}' "$LOOPS_PROFILES_FILE" >/dev/null || bad orchestrator-projection
# A settings write failure leaves the registry byte-identical and reports the cause.
registry_before=$(mktemp)
cp "$LOOPS_PROFILES_FILE" "$registry_before"
chmod 555 "$LOOPS_SETTINGS_FILE"
if output=$(cmd_models set orchestrator claude-opus-5-5 --effort medium 2>&1); then
  bad read-only-settings-accepted
else
  printf '%s\n' "$output" | grep -q 'settings file is read-only' || bad read-only-diagnostic
fi
cmp "$registry_before" "$LOOPS_PROFILES_FILE" || bad rollback-registry
chmod 644 "$LOOPS_SETTINGS_FILE"
rm -f "$registry_before"
# Explicit effort updates both the profile and agent frontmatter.
cmd_models set worker claude-sonnet-5-5 --effort high >/dev/null || bad effort-set
[ "$(fm worker effort)" = high ] || bad effort-frontmatter
python3 - "$LOOPS_PROFILES_FILE" <<'PY' || bad effort-registry
import json,sys
p=json.load(open(sys.argv[1])); assert p['profiles']['worker-default']['effort']['operational']=='high'
PY
if cmd_models set worker claude-sonnet-5-5 --effort --force >/dev/null 2>&1; then bad flag-looking-effort; fi
# Unknown registry ids remain rejected even with --force.
before=$(cksum "$LOOPS_PROFILES_FILE" "$LOOPS_AGENTS_DIR/worker.md")
if cmd_models set worker unknown-model --force >/dev/null 2>&1; then bad unknown-force-accepted; fi
[ "$before" = "$(cksum "$LOOPS_PROFILES_FILE" "$LOOPS_AGENTS_DIR/worker.md")" ] || bad unknown-force-mutated
# A no-op set preserves every byte, including lifecycle and route order.
cmd_models set reviewer gpt-6.1-sol --effort high >/dev/null || bad reviewer-restore
cp "$LOOPS_PROFILES_FILE" "$LOOPS_PROFILES_FILE.before-noop"
cp "$LOOPS_AGENTS_DIR/reviewer.md" "$LOOPS_AGENTS_DIR/reviewer.md.before-noop"
cmd_models set reviewer gpt-6.1-sol --effort high >/dev/null || bad noop-command
cmp "$LOOPS_PROFILES_FILE.before-noop" "$LOOPS_PROFILES_FILE" || bad noop-registry
cmp "$LOOPS_AGENTS_DIR/reviewer.md.before-noop" "$LOOPS_AGENTS_DIR/reviewer.md" || bad noop-frontmatter
rm -f "$LOOPS_PROFILES_FILE.before-noop" "$LOOPS_AGENTS_DIR/reviewer.md.before-noop"
[ "$fail" -eq 0 ] && echo MODELS_OK || { echo "MODELS_FAIL failures=$fail"; exit 1; }
