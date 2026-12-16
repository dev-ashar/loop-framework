#!/usr/bin/env bash

models_registry_file() {
  printf '%s\n' "${LOOPS_PROFILES_FILE:-$SCRIPT_DIR/templates/job-profiles.json}"
}

# Print selectable model ids, marking the current id when supplied.
models_menu_options() {
  local current="${1-}" available id mark
  if ! available=$(cmd_models available); then
    return 1
  fi
  while IFS= read -r id; do
    [ -n "$id" ] || continue
    if [ "$id" = "$current" ]; then mark='>'; else mark=' '; fi
    printf '%s\t%s\n' "$mark" "$id"
  done <<EOF
$available
EOF
}

cmd_models() {
  local subcommand="${1-}"
  shift || true
  local profiles_file
  profiles_file=$(models_registry_file)

  case "$subcommand" in
    list)
      [ "$#" -eq 0 ] || { printf 'usage: cmd_models list\n' >&2; return 2; }
      python3 - "$profiles_file" "${LOOPS_AGENTS_DIR:-$SCRIPT_DIR/.claude/agents}" <<'PY'
import json, os, sys
p = json.load(open(sys.argv[1], encoding='utf8'))
agents = sys.argv[2]
for role, projection in p['projections'].items():
    if role == 'orchestrator':
        print('%s\t%s\t%s' % (role, projection['model'], projection['effort']))
        continue
    path = os.path.join(agents, role + '.md')
    if not os.path.isfile(path):
        continue
    profile = p['profiles'][projection['profile']]
    tier = projection['tier']
    print('%s\t%s\t%s' % (role, profile['models'][tier], profile['effort'][tier]))
PY
      ;;

    available)
      [ "$#" -eq 0 ] || { printf 'usage: cmd_models available\n' >&2; return 2; }
      local response curl_status
      if response=$(curl -fsS --connect-timeout 3 --max-time 10 "$ANTHROPIC_BASE_URL/v1/models" \
        -H "x-api-key: $ANTHROPIC_AUTH_TOKEN"); then
        curl_status=0
      else
        curl_status=$?
      fi
      if [ "$curl_status" -ne 0 ]; then
        printf 'cmd_models: unable to fetch available models\n' >&2
        return 1
      fi
      if ! printf '%s\n' "$response" | jq -e '(.data | type == "array") and all(.data[]; (.id | type == "string"))' >/dev/null 2>&1; then
        printf 'cmd_models: received unparseable model response\n' >&2
        return 1
      fi
      printf '%s\n' "$response" | jq -r '.data[].id' | sort
      ;;

    menu)
      [ "$#" -le 1 ] || { printf 'usage: cmd_models menu [current-model]\n' >&2; return 2; }
      models_menu_options "${1-}"
      ;;

    set)
      local usage='usage: cmd_models set <role> [model-id] [--force] [--effort <level>]'
      local set_role='' set_model='' force='' set_effort='' target
      while [ "$#" -gt 0 ]; do
        case "$1" in
          --force)
            force=--force
            ;;
          --effort)
            [ "$#" -ge 2 ] || { printf '%s\n' "$usage" >&2; return 2; }
            set_effort="$2"
            shift
            ;;
          --*)
            printf 'cmd_models: unknown option %s\n' "$1" >&2
            return 2
            ;;
          *)
            if [ -z "$set_role" ]; then
              set_role="$1"
            elif [ -z "$set_model" ]; then
              set_model="$1"
            else
              printf '%s\n' "$usage" >&2
              return 2
            fi
            ;;
        esac
        shift
      done
      [ -n "$set_role" ] || { printf '%s\n' "$usage" >&2; return 2; }
      case "$set_role" in
        .|..|*/*)
          printf 'cmd_models: unknown role %s\n' "$set_role" >&2
          return 1
          ;;
      esac
      case "$set_model$set_effort" in
        *$'\n'*|*$'\r'*)
          printf 'cmd_models: invalid model id\n' >&2
          return 2
          ;;
      esac
      case "$set_effort" in
        ''|low|medium|high|xhigh|max) ;;
        *)
          printf 'cmd_models: invalid effort\n' >&2
          return 2
          ;;
      esac
      local agents_dir="${LOOPS_AGENTS_DIR:-$SCRIPT_DIR/.claude/agents}"
      target="$agents_dir/$set_role.md"
      if [ "$set_role" != orchestrator ] && [ ! -f "$target" ]; then
        printf 'cmd_models: unknown role %s\n' "$set_role" >&2
        return 1
      fi

      local settings_path=''
      if [ "$set_role" = orchestrator ]; then
        settings_path="${LOOPS_SETTINGS_FILE:-$SCRIPT_DIR/.claude/settings.json}"
        [ -f "$settings_path" ] && jq -e 'type == "object"' "$settings_path" >/dev/null 2>&1 || {
          printf 'cmd_models: settings file is missing or invalid\n' >&2
          return 1
        }
      fi

      local ids
      if [ -z "$set_model" ]; then
        # Interactive: numbered menu of live ids, current one marked.
        local current n=0 id choice mark
        if [ "$set_role" = orchestrator ]; then
          current=$(ROLE_ID="$set_role" python3 - "$profiles_file" <<'PY'
import json, os, sys
p = json.load(open(sys.argv[1], encoding='utf8'))
print(p['projections'][os.environ['ROLE_ID']]['model'])
PY
) || return 1
        else
          current=$(ROLE_ID="$set_role" python3 - "$profiles_file" <<'PY'
import json, os, sys
p = json.load(open(sys.argv[1], encoding='utf8'))
pr = p['projections'].get(os.environ['ROLE_ID'])
if pr:
    print(p['profiles'][pr['profile']]['models'][pr['tier']])
PY
) || return 1
        fi
        ids=$(cmd_models available | grep -v '^$') || return 1
        [ -n "$ids" ] || { printf 'cmd_models: no models available\n' >&2; return 1; }
        printf 'Models for %s:\n' "$set_role"
        while IFS= read -r id; do
          n=$((n + 1))
          if [ "$id" = "$current" ]; then mark='*'; else mark=' '; fi
          printf '%s %2d) %s\n' "$mark" "$n" "$id"
        done <<IDS
$ids
IDS
        printf 'Choose 1-%d: ' "$n"
        IFS= read -r choice || { printf '\ncmd_models: no selection\n' >&2; return 1; }
        case "$choice" in
          ''|*[!0-9]*) printf 'cmd_models: invalid selection\n' >&2; return 1 ;;
        esac
        if [ "$choice" -lt 1 ] || [ "$choice" -gt "$n" ]; then
          printf 'cmd_models: invalid selection\n' >&2
          return 1
        fi
        set_model=$(printf '%s\n' "$ids" | sed -n "${choice}p")
      else
        ids=$(cmd_models available) || return 1
        if ! printf '%s\n' "$ids" | grep -Fxq -- "$set_model"; then
          printf 'cmd_models: model %s is not available\n' "$set_model" >&2
          return 1
        fi
      fi

      MODEL_ID="$set_model" ROLE_ID="$set_role" EFFORT="$set_effort" AGENTS_DIR="$agents_dir" PROFILES_FILE="$profiles_file" TARGET="$target" SETTINGS_PATH="$settings_path" python3 - <<'PY'
import json
import os
import re
import stat
import tempfile

profiles_path = os.environ['PROFILES_FILE']
role = os.environ['ROLE_ID']
model = os.environ['MODEL_ID']
requested_effort = os.environ['EFFORT']
target = os.environ['TARGET']
settings_path = os.environ.get('SETTINGS_PATH', '')

with open(profiles_path, 'rb') as handle:
    original_profiles = handle.read()
profiles = json.loads(original_profiles.decode('utf8'))
original_settings = None
settings = None
settings_mode = None
if role == 'orchestrator':
    try:
        with open(settings_path, 'rb') as handle:
            original_settings = handle.read()
        settings = json.loads(original_settings.decode('utf8'))
        if not isinstance(settings, dict):
            raise ValueError('settings must be a JSON object')
        settings_mode = os.stat(settings_path).st_mode
        if not (settings_mode & 0o222):
            raise PermissionError('settings file is read-only')
    except Exception as exc:
        raise SystemExit('cmd_models: settings validation failed: ' + str(exc))

projections = profiles.get('projections', {})
projection = projections.get(role)
if not isinstance(projection, dict):
    raise SystemExit('cmd_models: role is not in the central projection registry')
registry = profiles.setdefault('modelRegistry', {})

entry = registry.get(model)
if entry is None:
    entry = {
        'provider': 'haip', 'lifecycle': 'active', 'roles': [],
        'efforts': [], 'routes': [],
    }
    registry[model] = entry
if entry.get('provider') != 'haip':
    raise SystemExit('cmd_models: model provider is not routable')
if entry.get('lifecycle') not in ('active', 'trial'):
    raise SystemExit('cmd_models: model lifecycle is not routable')
entry.setdefault('roles', [])
entry.setdefault('efforts', [])
entry.setdefault('routes', [])
if role not in entry['roles']:
    entry['roles'].append(role)

if role == 'orchestrator':
    if set(projection) != {'model', 'effort'}:
        raise SystemExit('cmd_models: orchestrator projection is invalid')
    old_model = projection['model']
    effort = requested_effort or projection['effort']
    if effort not in entry['efforts']:
        entry['efforts'].append(effort)
    projection['model'] = model
    if requested_effort:
        projection['effort'] = effort
    route_profiles = []
else:
    profile_name = projection.get('profile')
    tier = projection.get('tier')
    if not profile_name or not tier:
        raise SystemExit('cmd_models: role projection is invalid')
    role_profiles = [
        (name, profile) for name, profile in profiles.get('profiles', {}).items()
        if profile.get('role') == role
    ]
    if not role_profiles:
        raise SystemExit('cmd_models: role profile is missing')
    old_routes = []
    for name, profile in role_profiles:
        for route_tier in profile.get('tiers', []):
            old_model = profile['models'][route_tier]
            old_routes.append((old_model, {'profile': name, 'tier': route_tier}))
            effort = requested_effort or profile['effort'][route_tier]
            if requested_effort:
                profile['effort'][route_tier] = requested_effort
            if effort not in entry['efforts']:
                entry['efforts'].append(effort)
            profile['models'][route_tier] = model
            route = {'profile': name, 'tier': route_tier}
            if route not in entry['routes']:
                entry['routes'].append(route)
    role_profile_names = {name for name, _ in role_profiles}
    for old_model, route in old_routes:
        if old_model == model:
            continue
        old_entry = registry.get(old_model)
        if not old_entry:
            continue
        old_entry['routes'] = [r for r in old_entry.get('routes', []) if r != route]
        if not any(r.get('profile') in role_profile_names for r in old_entry['routes']):
            old_entry['roles'] = [r for r in old_entry.get('roles', []) if r != role]
        if not old_entry.get('roles') and not old_entry.get('routes'):
            del registry[old_model]

settings_bytes = None
if role == 'orchestrator':
    settings['model'] = model
    settings_bytes = (json.dumps(settings, indent=2, ensure_ascii=False) + '\n').encode('utf8')

agent_bytes = None
original_agent = None
agent_mode = None
if role != 'orchestrator':
    with open(target, 'rb') as handle:
        original_agent = handle.read()
    lines = original_agent.splitlines(keepends=True)
    if not lines or lines[0].rstrip(b'\r\n') != b'---':
        raise SystemExit('cmd_models: missing frontmatter')
    closing = next((i for i in range(1, len(lines)) if lines[i].rstrip(b'\r\n') == b'---'), None)
    if closing is None:
        raise SystemExit('cmd_models: unterminated frontmatter')
    updated = list(lines)
    model_replaced = effort_replaced = False
    model_line = re.compile(rb'^([ \t]*model:[ \t]*)[^\r\n]*(\r?\n)?$')
    effort_line = re.compile(rb'^([ \t]*effort:[ \t]*)[^\r\n]*(\r?\n)?$')
    desired_effort = profiles['profiles'][projection['profile']]['effort'][projection['tier']]
    if requested_effort:
        desired_effort = requested_effort
    for i in range(1, closing):
        match = model_line.match(updated[i])
        if match and not model_replaced:
            updated[i] = match.group(1) + model.encode() + (match.group(2) or b'\n')
            model_replaced = True
        match = effort_line.match(updated[i])
        if match and not effort_replaced:
            updated[i] = match.group(1) + desired_effort.encode() + (match.group(2) or b'\n')
            effort_replaced = True
    if not model_replaced or not effort_replaced:
        raise SystemExit('cmd_models: projection frontmatter is missing model or effort')
    agent_bytes = b''.join(updated)
    agent_mode = os.stat(target).st_mode

profiles_bytes = (json.dumps(profiles, indent=2, ensure_ascii=False) + '\n').encode('utf8')
if profiles_bytes == original_profiles and (settings_bytes is None or settings_bytes == original_settings) and (agent_bytes is None or agent_bytes == original_agent):
    raise SystemExit(0)

def stage(path, data, mode=None):
    fd, tmp = tempfile.mkstemp(prefix='.models.', dir=os.path.dirname(path))
    with os.fdopen(fd, 'wb') as handle:
        handle.write(data)
        handle.flush()
        os.fsync(handle.fileno())
    if mode is not None:
        os.chmod(tmp, stat.S_IMODE(mode))
    return tmp

staged = [(profiles_path, profiles_bytes, os.stat(profiles_path).st_mode)]
if agent_bytes is not None:
    staged.append((target, agent_bytes, agent_mode))
if settings_bytes is not None:
    staged.append((settings_path, settings_bytes, settings_mode))
temps = []
replaced = []
try:
    temps = [(path, stage(path, data, mode)) for path, data, mode in staged]
    for path, tmp in temps:
        os.replace(tmp, path)
        original = original_profiles if path == profiles_path else original_agent if path == target else original_settings
        mode = next(item[2] for item in staged if item[0] == path)
        replaced.append((path, original, mode))
except Exception as exc:
    for _, tmp in temps:
        if os.path.exists(tmp):
            os.unlink(tmp)
    for path, original, mode in reversed(replaced):
        try:
            restore = stage(path, original, mode)
            os.replace(restore, path)
        except Exception:
            pass
    raise SystemExit('cmd_models: write failed: ' + str(exc))

print('%s -> %s (%s)' % (role, model, projection.get('effort', desired_effort if role != 'orchestrator' else '')))
PY
      ;;

    *)
      printf 'usage: cmd_models {list|available|menu|set}\n' >&2
      return 2
      ;;
  esac
}
