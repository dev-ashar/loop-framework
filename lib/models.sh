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
import json,os,sys
p=json.load(open(sys.argv[1],encoding='utf8'))
agents=sys.argv[2]
for role,projection in p['projections'].items():
 if role == 'orchestrator':
  print('%s\t%s' % (role, projection['model']))
  continue
 path=os.path.join(agents,role+'.md')
 if not os.path.isfile(path):
  continue
 profile=p['profiles'][projection['profile']]
 print('%s\t%s' % (role,profile['models'][projection['tier']]))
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
      if [ "$#" -lt 2 ]; then
        printf 'usage: cmd_models set <role> <model-id> [--effort <level>] [--force]\n' >&2
        return 2
      fi
      local set_role="$1" set_model="$2" set_effort="" force=0 target
      shift 2
      while [ "$#" -gt 0 ]; do
        case "$1" in
          --effort)
            [ "$#" -ge 2 ] || { printf 'cmd_models: --effort needs a value\n' >&2; return 2; }
            case "$2" in
              low|medium|high|xhigh|max) ;;
              *) printf 'cmd_models: invalid effort\n' >&2; return 2 ;;
            esac
            set_effort="$2"
            shift 2
            ;;
          --force)
            force=1
            shift
            ;;
          *)
            printf 'cmd_models: unknown option %s\n' "$1" >&2
            return 2
            ;;
        esac
      done
      case "$set_role" in
        ''|.|..|*/*)
          printf 'cmd_models: unknown role %s\n' "$set_role" >&2
          return 1
          ;;
      esac
      case "$set_model" in
        ''|*$'\n'*|*$'\r'*)
          printf 'cmd_models: invalid model id\n' >&2
          return 2
          ;;
      esac
      case "$set_effort" in
        *$'\n'*|*$'\r'*)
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
      if [ "$set_role" = orchestrator ]; then
        target=""
        local settings_path="${LOOPS_SETTINGS_FILE:-$SCRIPT_DIR/.claude/settings.json}"
        [ -f "$settings_path" ] && jq -e 'type == "object"' "$settings_path" >/dev/null 2>&1 || {
          printf 'cmd_models: settings file is missing or invalid\n' >&2
          return 1
        }
      fi

      # The server model list is authoritative. Keep --force for compatibility,
      # but reject every model ID that is not in the available list.
      local response curl_status found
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
      found=$(printf '%s\n' "$response" | jq -r --arg wanted "$set_model" '.data[].id | select(. == $wanted)')
      if [ -z "$found" ]; then
        printf 'cmd_models: model %s is not available\n' "$set_model" >&2
        return 1
      fi

      local settings_path=""
      if [ "$set_role" = orchestrator ]; then
        settings_path="${LOOPS_SETTINGS_FILE:-$SCRIPT_DIR/.claude/settings.json}"
      fi
MODEL_ID="$set_model" ROLE_ID="$set_role" SET_EFFORT="$set_effort" PROFILES_FILE="$profiles_file" TARGET="$target" SETTINGS_PATH="$settings_path" python3 - <<'PY2'
import json, os, re, stat, tempfile
profiles_path = os.environ['PROFILES_FILE']
target = os.environ['TARGET']
role = os.environ['ROLE_ID']
model = os.environ['MODEL_ID']
requested_effort = os.environ['SET_EFFORT']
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
projection = profiles.get('projections', {}).get(role)
if not isinstance(projection, dict):
    raise SystemExit('cmd_models: role is not in the central projection registry')
if role == 'orchestrator':
    if set(projection) != {'model', 'effort'}:
        raise SystemExit('cmd_models: orchestrator projection is invalid')
    old_model = projection['model']
    old_effort = projection['effort']
    effort = requested_effort or old_effort
    entry = profiles.setdefault('modelRegistry', {}).get(model)
    if entry is None:
        entry = {'provider': 'haip', 'lifecycle': 'active', 'roles': [], 'efforts': [], 'routes': []}
        profiles['modelRegistry'][model] = entry
    if entry.get('provider') != 'haip':
        raise SystemExit('cmd_models: model provider is not routable')
    if old_model != model:
        entry['lifecycle'] = 'active'
    entry.setdefault('roles', [])
    if role not in entry['roles']:
        entry['roles'].append(role)
    entry.setdefault('efforts', [])
    if effort not in entry['efforts']:
        entry['efforts'].append(effort)
    projection['model'] = model
    if requested_effort:
        projection['effort'] = effort
else:
    profile_name = projection.get('profile')
    tier = projection.get('tier')
    profile = profiles.get('profiles', {}).get(profile_name)
    if not profile:
        raise SystemExit('cmd_models: role profile is missing')
    old_model = profile['models'][tier]
    old_effort = profile['effort'][tier]
    effort = requested_effort or old_effort
    entry = profiles.setdefault('modelRegistry', {}).get(model)
    if entry is None:
        entry = {'provider': 'haip', 'lifecycle': 'active', 'roles': [], 'efforts': [], 'routes': []}
        profiles['modelRegistry'][model] = entry
    if entry.get('provider') != 'haip':
        raise SystemExit('cmd_models: model provider is not routable')
    if old_model != model:
        entry['lifecycle'] = 'active'
    entry.setdefault('roles', [])
    if role not in entry['roles']:
        entry['roles'].append(role)
    entry.setdefault('efforts', [])
    if effort not in entry['efforts']:
        entry['efforts'].append(effort)
    route = {'profile': profile_name, 'tier': tier}
    if old_model != model:
        old_entry = profiles['modelRegistry'].get(old_model)
        if old_entry:
            old_entry['routes'] = [route for route in old_entry.get('routes', []) if route != {'profile': profile_name, 'tier': tier}]
        entry.setdefault('routes', [])
        if route not in entry['routes']:
            entry['routes'].append(route)
        profile['models'][tier] = model
    if requested_effort:
        profile['effort'][tier] = effort

settings_bytes = None
if role == 'orchestrator':
    settings['model'] = model
    settings_bytes = (json.dumps(settings, indent=2, ensure_ascii=False) + '\n').encode('utf8')
if profiles == json.loads(original_profiles.decode('utf8')) and settings_bytes == original_settings:
    raise SystemExit(0)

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
    for i in range(1, closing):
        match = model_line.match(updated[i])
        if match and not model_replaced:
            updated[i] = match.group(1) + model.encode() + (match.group(2) or b'\n')
            model_replaced = True
        match = effort_line.match(updated[i])
        if match and requested_effort and not effort_replaced:
            updated[i] = match.group(1) + effort.encode() + (match.group(2) or b'\n')
            effort_replaced = True
    if not model_replaced or (requested_effort and not effort_replaced):
        raise SystemExit('cmd_models: projection frontmatter is missing model or effort')
    agent_bytes = b''.join(updated)
else:
    agent_bytes = None

def stage(path, data, mode=None):
    fd, tmp = tempfile.mkstemp(prefix='.models.', dir=os.path.dirname(path))
    with os.fdopen(fd, 'wb') as handle:
        handle.write(data)
        handle.flush()
        os.fsync(handle.fileno())
    if mode is not None:
        os.chmod(tmp, stat.S_IMODE(mode))
    return tmp

reg_bytes = (json.dumps(profiles, indent=2, sort_keys=False, ensure_ascii=False) + '\n').encode('utf8')
staged = [(profiles_path, reg_bytes, original_profiles, os.stat(profiles_path).st_mode)]
if agent_bytes is not None:
    staged.append((target, agent_bytes, original_agent, os.stat(target).st_mode))
if settings_bytes is not None:
    staged.append((settings_path, settings_bytes, original_settings, settings_mode))
temps = []
replaced = []
try:
    temps = [(path, stage(path, data, mode), original, mode) for path, data, original, mode in staged]
    for path, tmp, original, mode in temps:
        os.replace(tmp, path)
        replaced.append((path, original, mode))
except Exception as exc:
    for _, tmp, _, _ in temps:
        if os.path.exists(tmp):
            os.unlink(tmp)
    for path, original, mode in reversed(replaced):
        try:
            restore = stage(path, original, mode)
            os.replace(restore, path)
        except Exception:
            pass
    raise SystemExit('cmd_models: write failed: ' + str(exc))
PY2
      ;;

    *)
      printf 'usage: cmd_models {list|available|menu|set}\n' >&2
      return 2
      ;;
  esac
}
