# Playbook: bugfix

The crew fixes the cause, not the symptom, and proves it. This is the bugfix flow: the feature flow with Chopper and one dev.

- **Luffy picks** the dev (Usopp for edge-case-heavy causes, Franky for straightforward ones) and logs why in DISCUSSION.md. The other dev is not spawned.
- **Chopper and the dev huddle** (proposals of at most 10 lines), then Chopper goes first and it is mandatory:
  1. reproduce the bug
  2. commit a failing test (a regression test that fails for the right reason), and `strawhats merge chopper`
  3. report the suspected root cause with file:line
- **Nami:** keep the plan small: one dev slice plus Chopper's test files, each with an `Owns:` line. Include an AC "regression test passes" plus "no existing test regresses".
- **The dev** fixes the root cause Chopper identified; Chopper and the dev review each other; the dev combines with `strawhats merge <self>`. Rework rounds include Chopper. If the root cause turns out different, say so in DISCUSSION.md. Look for the same bug pattern elsewhere (Grep) and list the other hits. Fix them only if they are in scope.
- **Robin:** run the tests yourself, confirm the regression test fails on the base code and passes now, and check that the fix addresses the root cause instead of masking the symptom.
- **Zoro (final cut, only after Robin APPROVE):** what other inputs or paths hit the same root cause?
- **Brook:** add a changelog "Fixed" entry. Update docs only if the documented behaviour was wrong.
