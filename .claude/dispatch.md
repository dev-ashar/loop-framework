# Capability dispatch

Use the smallest team that can complete the work.
Use `.claude/agents/<role>.md` for role definitions.

Set models with `loops models set <role> <model>`. Run `loops models list` to see routes. The registry `templates/job-profiles.json` is the source of truth.

## Route selection

1. Use `explorer` before changing an unfamiliar repository.
2. Keep `explorer` on locating and mapping. Route full schema extraction,
   multi-file summary, and cross-pull-request synthesis to a read-only `worker`.
3. The orchestrator may read about 3 files or 200 lines. Delegate sweeps, long files, history, tests, and multi-file edits.
4. Use `architect` for big designs or an explicit design challenge.
5. Give each `worker` exact files, acceptance checks, and one verify command.
6. Dispatch a fresh `reviewer` after correctness-critical or multi-file work.
7. Use `merge` only after workers and reviewers approve parallel branches.
8. Before dispatching two or more workers at once, write the assignments and run
   `bash run.sh job orchestrate "<goal>" <assignments.json>`. It rejects overlapping
   `writeScope` before any worker starts. One worker needs no DAG.

The common route is `explorer → worker → reviewer`.
The direct route is `worker → reviewer` when the repository and scope are already clear.
The design route is `explorer → architect → worker → reviewer`.
The parallel route adds `merge` after each branch passes review.

## Role boundaries

- `explorer` performs bounded, read-only research. It may run read-only Git and GitHub commands.
- `architect` defines boundaries. It does not implement the plan it approves.
- `worker` implements one scoped assignment. It does not review its own work.
- `reviewer` runs the stated checks and tries to find failures. It does not fix the work.
- `merge` integrates only reviewer-approved branches. It stops on conflicts.

## Job configuration

Job profiles map each role to supported capabilities and model tiers.
The DAG schema validates declared roles and explicit dependencies.
Workers require an exact `writeScope` and `verify` command.
Reviewers require one or more evaluation lenses.

Return the formats defined in each agent file. Do not require fixed stages, envelopes, traces, correlation identifiers, or report validators.
