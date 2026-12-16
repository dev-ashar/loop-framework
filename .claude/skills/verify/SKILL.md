---
name: verify
description: Verify a completed change with executed evidence.
---

# Verify

Run the acceptance checks for the change.

1. Read the stated scope and verification command.
2. Fail if no check was given.
3. The orchestrator may inspect the diff stat and check output directly.
4. Run each check command and capture its exit status.
5. Use a fresh `reviewer` for any substantive change. Substantive means any change to code, config, or tests.
6. Report each check command and exit status, plus uncovered scope.

Do not approve work from a diff alone.
