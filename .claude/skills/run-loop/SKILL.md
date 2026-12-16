---
name: run-loop
description: Run a bounded multi-role change from mapping through independent review.
argument-hint: "<goal>"
---

# Run loop

Use this skill for a nontrivial repository change.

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
7. Dispatch a fresh `reviewer` after workers complete. The reviewer runs the checks and challenges the result.
8. Dispatch `merge` only for independently reviewed parallel branches.

Use the smallest route that fits.
Stop when the reviewer approves, the user declines, or a blocker needs a decision.
