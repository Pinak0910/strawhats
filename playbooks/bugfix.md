# Playbook: bugfix

The crew fixes the cause, not the symptom, and proves it.

- **Chopper (diagnose)** comes first and is mandatory:
  1. reproduce the bug
  2. commit a regression test that fails for the right reason
  3. report the suspected root cause with file:line
- **Nami:** keep the plan small. Often one slice is enough: Usopp fixes, Franky pair-reviews. Include an AC "regression test passes" plus "no existing test regresses".
- **Developers:** fix the root cause Chopper identified. If the root cause turns out different, say so in DISCUSSION.md. Look for the same bug pattern elsewhere (Grep) and list the other hits. Fix them only if they are in scope.
- **Robin:** confirm from Chopper's diagnose evidence that the regression test failed before the fix, check that it now passes, and check that the fix addresses the root cause instead of masking the symptom.
- **Zoro (final):** what other inputs or paths hit the same root cause?
- **Brook:** add a changelog "Fixed" entry. Update docs only if the documented behaviour was wrong.
