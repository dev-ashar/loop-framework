# LOOPS

## Operating model

The orchestrator is the thinker. Subagents are narrow executors.

1. The orchestrator reads a small amount to understand the request.
2. The orchestrator sends fast `explorer` agents with narrow questions, in parallel when independent.
3. The orchestrator makes the plan, the decisions, and the acceptance checks.
4. A `worker` executes one exact brief. Workers do not explore or redesign.
5. A `reviewer` runs the checks and attacks the diff. The reviewer is never the worker.
6. `merge` integrates parallel branches only.
7. `architect` is optional. Use it only for a large design the orchestrator wants challenged.
8. A `task-lead` is a full session that owns one fan-out piece.

Use the smallest chain that fits. A one-file fix can be orchestrator → worker → reviewer.

## Orchestrator reading budget

- Read directly: the request, file trees, a few greps, and up to about 3 files or 200 lines.
- Delegate: wide sweeps, long files, Git history, test runs, and all multi-file edits.
- Keep conclusions in context, not file dumps.
- Answer a simple question directly when one read or grep answers it.

## Explorer contract

- Give each explorer one question, not "map the repo".
- The explorer returns a list of: `path:line`, a one-line claim, and a snippet of 5 lines or fewer.
- Treat a claim without an anchor as unverified.
- Run dependent questions in sequence, not in parallel.

## Worker brief

Every worker brief states:
- Goal in one sentence.
- Files allowed to change. All other files are read-only.
- The exact change to make.
- Checks to run.
- Return format: changed files, check results, blockers.

A worker stops and reports if the brief is wrong. It does not widen scope.

## Boundaries

- Ask for approval before destructive, outward-facing, or goal-changing work.
- Run `job orchestrate` before parallel workers. It rejects overlapping write scope.
- Run checks before reporting success. Report checks not run.
- Record durable facts with `loops mem fact` and `loops mem note`.
- Keep `.loops/` for current work state only.

## Models

Set models with `loops models set <role> <model>`. Run `loops models list` to see routes. The registry `templates/job-profiles.json` is the source of truth. The outer orchestrator runs at high effort.

## Reporting to the user

- Treat worker reports and notifications as input for you, not news for the user.
- Speak only for a decision, a blocker, a plan change, or the final checked result.
- For anything else, write one status line at most.
- Wait for all parallel work before you give a full report.

## Working rules

- Prefer the simplest complete change.
- Preserve public behavior unless the user approves a break.
- Report blockers and uncovered scope.

## Language

Write plain, short, direct prose. Use active voice and one idea in each sentence. Code, paths, and quoted errors are exempt.

## Commits

- Use Conventional Commits: `type(scope): summary`, header 72 characters or fewer, imperative summary.
- Write a body that explains why.
- Make one logical change in each commit.
- Stage files by name. Never use `git add -A`.
- Commit only when the user asks.
- Never commit on `main`. Create a branch first.
- End every commit with one trailer block, in this order, with no blank lines between lines:
  ```
  Agent: <role>
  Why: <one line>
  Co-Authored-By: <tool attribution line, if the harness provides one>
  ```
  Keep the three lines adjacent so `git interpret-trailers --parse` reads all three.

## Fan-out

Use fan-out for a big task with 3 or more independent modules. Otherwise use one orchestrator. Load the `fanout` skill.

- The root orchestrator splits on clean seams and freezes the interfaces first.
- Run `job orchestrate` to reject overlapping write scope.
- Each piece gets a worktree, a `.loops/contract.md`, and a `task-lead` session in its own Rex tab.
- Use two levels only. A task-lead never starts more task sessions.
- A task-lead that must change a frozen interface stops and messages the root.
- Each task-lead ends by writing `RESULT.md` in its worktree.
- The root reads only `RESULT.md` files and Rex events, never task transcripts.
- The root merges branches one at a time and runs integration checks.
- Close task panes only when the user asks.

## Rex

- When REX_BLOCK is set, load the `rex` skill before you use panes or tabs.
- Run long tests and task-leads in their own labeled panes or tabs with `--focus=false`.
- Do not rename, close, or focus Rex sessions you did not create. Do not enable Remote Control.
- Do not edit `~/.config/rex/init.lua` or run `rex config reload` without approval.
