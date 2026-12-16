---
name: fanout
description: Use for a big task with 3+ independent modules, or when the user asks for fan-out or parallel task sessions.
---

# Fan-out

## When to use

Use fan-out for a big task with 3 or more independent modules.
Use it when the user asks for fan-out or parallel task sessions.
Use one orchestrator when fewer than 3 modules need independent work.

## Split

Split the work on clean seams between independent modules.
Freeze the interfaces before task-leads start.
Run `job orchestrate` to reject overlapping write scope.

## Start a task

Create one worktree for each task:

```sh
git worktree add ../<repo>-<task> -b task/<task>
```

In each worktree, write `.loops/contract.md` with these fields:

- goal
- non-goals
- allowed files
- frozen interfaces
- checks
- return format in `RESULT.md`:
  ```
  RESULT: implemented change | BLOCKED
  BRANCH: <branch>
  FILES: <changed files>
  CHECKS: <command> — PASS|FAIL — <result>
  BLOCKERS: <none or blocker>
  OPEN QUESTIONS: <none or questions>
  ```

Start each task-lead in a new labeled tab without focus:

```sh
rex run --cwd ../<repo>-<task> --label <task> --focus=false --json -- claude --agent task-lead 'Read .loops/contract.md and execute it.'
```

## Layout

Keep the root orchestrator and a status pane in the main tab.
Use one tab for each task.
Use splits only for 3 or fewer tasks.

## Long tests

Run long tests in a split pane below.
Wait for the test block, then capture its output.
Use only verified Rex flags:

```sh
b=$(rex split -b "$REX_BLOCK" --split=below --ratio 30 --label Tests --focus=false --json --keep-open -- sh -c '<cmd>; rc=$?; printf '\''\nTEST_EXIT=%s\n'\'' "$rc"; exit "$rc"' | jq -er '.block_ids[0]')
rex wait "$b" --for 10m
rex capture -b "$b" --trim --unwrap
```

## Monitor

Use one event stream instead of polling each pane:

```sh
rex events --all --json
```

Watch for `bell`, `desktop_notification`, `program_status_changed`, and `child_exited` events.
A bell usually means a permission prompt.
Tell the user which tab has the prompt.

## Send input

Capture the target pane first.
Send the input next.
Send the Enter key last:

```sh
rex capture -b "$b" --trim
rex send -b "$b" '<input>'
rex send-key -b "$b" enter
```

This Rex version has no verified `--submit` flag.

## Status pane

Run a short shell loop in a status pane.
Read the event stream and each worktree's `RESULT.md` file.
Print a table with task, state, last event, and blocked columns.

## Finish

Read each `RESULT.md` file.
Send the approved work to `merge`.
Run the integration checks.
Keep the panes open.

Do not rename, close, or focus Rex sessions you did not create.
Do not enable Remote Control.
