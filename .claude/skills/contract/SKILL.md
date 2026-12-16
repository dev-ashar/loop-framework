---
name: contract
description: Define a bounded goal, file scope, and executable acceptance checks before a significant change.
---

# Contract

Use this skill when a request needs a written boundary.

1. The orchestrator reads lightly and writes `.loops/contract.md` itself. A light write is allowed.
2. Use `explorer` conditionally for unknown behavior or narrow questions.
3. Use `architect` conditionally for big designs or an explicit design challenge.
4. Record these fields: `goal`, `non-goals`, `allowed files`, `frozen interfaces`, `checks`, and `return format`.
5. Ask the user to approve destructive, outward-facing, or goal-changing work.
6. Give each worker its exact files and verification command.

Keep the contract short and testable.
A fresh reviewer tests completed work against the contract.
