---
name: run-loop
description: Run a bounded multi-role change from mapping through independent review. Routes big multi-module tasks to the fanout skill (task-lead sessions in Rex tabs).
argument-hint: "<goal>"
---

# Run loop

Use this skill for a nontrivial repository change.

## Step 0: choose the route

Read the goal and the repo tree first. Pick one route:

- **Fan-out:** the task splits into 3 or more independent modules with clean seams, and `REX_BLOCK` is set. Load the `fanout` skill and follow it. Each piece runs as a `task-lead` session in its own worktree and Rex tab. Stop this skill there.
- **Single loop:** anything smaller, or no `REX_BLOCK`. Continue with step 1.
- If the split is unclear, ask the user one question: fan-out or single loop.

## Single loop

1. The orchestrator reads lightly, about 3 files or 200 lines.
2. Dispatch explorers for narrow questions. Run independent explorers in parallel.
3. The orchestrator plans from the findings. Use `architect` only for big designs or an explicit design challenge.
4. Ask the user for approval before destructive, outward-facing, or goal-changing work.
5. For a substantive change, dispatch worker(s) with exact briefs. A substantive change is any change to code, config, or tests. Each brief includes:
   - goal
   - allowed files
   - exact change
   - checks
   - return format
6. Before dispatching 2+ parallel workers, run `bash run.sh job orchestrate "<goal>" <assignments.json>`.
7. When `REX_BLOCK` is set, run long tests or builds (over about 1 minute) in a labeled Rex split pane with `--focus=false`, as the `fanout` skill shows. The user can then watch them.
8. Dispatch a fresh `reviewer` after workers complete. The reviewer runs the checks and challenges the result.
9. Dispatch `merge` only for independently reviewed parallel branches.

Use the smallest route that fits.
Stop when the reviewer approves, the user declines, or a blocker needs a decision.
