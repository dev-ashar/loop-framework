# LOOPS

LOOPS installs a focused Claude Code team for repository work.
It keeps role separation without a fixed conveyor or mandatory run bureaucracy.

## Install

Prerequisites: Git, Bash, jq, Python 3, and Claude Code.

```bash
git clone <repository>
cd loops
bash install.sh
```

Preview installation without changes:

```bash
bash install.sh --dry-run
```

The installer backs up managed Claude files under `~/.claude/backups/`.
It preserves unrelated settings, plugins, hooks, marketplaces, permissions, and lessons.
It links this clone into `~/.claude`, so keep the clone in place.
Reinstall after moving the clone to repair links.

## Team

Roles: `orchestrator`, `explorer`, `worker`, `reviewer`, `merge`, optional `architect`, and `task-lead`. `planner` is deprecated. Role definitions live in `.claude/agents/<role>.md`.

Set models with `loops models set <role> <model>`. Run `loops models list` to see routes. The registry `templates/job-profiles.json` is the source of truth.

Run `job orchestrate` before dispatching parallel workers. It rejects overlapping write scopes before workers start.

## Fan-out

Use the `fanout` skill when a task needs a task-lead session to split independent work and collect results.

## Daily use

Ask Claude naturally for the change you need.
For a longer task, use:

```text
/run-loop "make the ingestion pipeline idempotent"
```

Claude maps unfamiliar code, plans only when needed, implements scoped work, and reviews it independently.
It asks before destructive actions, outward actions, or goal changes.

## Configuration

`loops session set <model>` changes the session model and its context window for this repository.
Add `--user` to change the global default in `~/.claude/settings.json`.

The role definitions live in `.claude/agents/`.
The job profiles live in `templates/job-profiles.json`.
The job DAG schema lives in `templates/job-dag.schema.json`.

## State and recovery

Current work state lives in `.loops/`.
Durable repository facts live in `.loops-mem/`.
Use `loops mem note` for branch work and `loops mem fact` for repository facts. Run `loops mem index` to regenerate `.loops-mem/MEMORY.md`, a linked summary with entry counts and latest dates.

If an installed link is missing, run `bash install.sh` from this clone.
If a model is unavailable, select an available model and retry.
If a hook fails, inspect its output and restore the latest backup before reinstalling.

Restore a managed path by copying it from `~/.claude/backups/pre-loops-*` into `~/.claude`.

# Offline evaluation fixtures are validated locally; no paid or network evaluation runs.
