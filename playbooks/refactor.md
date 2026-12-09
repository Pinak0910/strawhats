# Playbook: refactor

Behaviour must not change. That is the whole contract.

- **Nami:** state the target structure, why it's better (concrete: duplication removed, coupling cut, a testability gain), and the slices. Include an AC: "all characterisation and existing tests pass unchanged".
- **Developers:** first add characterisation tests that pin the current behaviour of everything being touched; they must pass before any change. Then move in small, behaviour-preserving commits. No feature changes, no "while I'm here" fixes; note those under "Later" in DISCUSSION.md.
- **Robin:** hunt for behaviour changes: error messages, ordering, defaults, side effects, public API signatures.
- **Zoro (final cut, only after Robin APPROVE):** was the refactor worth its risk? Is anything left half-migrated?
- **Brook:** usually no user-facing docs. Update developer docs or architecture notes if the structure they describe changed.
