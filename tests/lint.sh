#!/usr/bin/env bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/loops-lint-test.XXXXXX")
trap 'rm -rf "$work"' EXIT

mkdir -p "$work/.loops" "$work/agents"
cat > "$work/.loops/contract.md" <<'EOF'
## Goal
Test lint.
## Constraints
Keep the fixture small.
## Acceptance criteria
- [ ] Lint checks agent projections.
## Verify
```bash
true
```
EOF

cp "$root/templates/job-profiles.json" "$work/profiles.json"
for role in architect worker reviewer merge explorer planner; do
  cp "$root/.claude/agents/$role.md" "$work/agents/$role.md"
done
# The current tree may contain an intentionally pending sync. Build a matching
# fixture from the registry so this test isolates lint behavior.
python3 -I - "$work/profiles.json" "$work/agents" <<'PY2'
import json, re, sys
from pathlib import Path
registry = json.loads(Path(sys.argv[1]).read_text())
agents = Path(sys.argv[2])
for role, projection in registry['projections'].items():
    profile = registry['profiles'][projection['profile']]
    tier = projection['tier']
    path = agents / (role + '.md')
    text = path.read_text()
    text = re.sub(r'^model: .*$', 'model: ' + profile['models'][tier], text, flags=re.M)
    text = re.sub(r'^effort: .*$', 'effort: ' + profile['effort'][tier], text, flags=re.M)
    path.write_text(text)
PY2

if ! (
  cd "$work"
  LOOPS_PROFILES_FILE="$work/profiles.json" LOOPS_AGENTS_DIR="$work/agents" \
    bash "$root/run.sh" lint
); then
  printf 'LINT_TEST_FAIL: matching frontmatter rejected\n' >&2
  exit 1
fi

sed -i.bak 's/^effort: .*/effort: mismatched/' "$work/agents/worker.md"
rm -f "$work/agents/worker.md.bak"
if (
  cd "$work"
  LOOPS_PROFILES_FILE="$work/profiles.json" LOOPS_AGENTS_DIR="$work/agents" \
    bash "$root/run.sh" lint >"$work/out" 2>&1
); then
  printf 'LINT_TEST_FAIL: mismatched frontmatter accepted\n' >&2
  exit 1
fi
grep -q 'worker.md effort differs from registry' "$work/out"
printf 'LINT_TESTS_OK\n'
