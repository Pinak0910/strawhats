# Playbook: feature

New behaviour, end to end. Follow the feature flow in the go skill. Chopper is not in the feature flow.

- **Nami:** prefer independent, separately reviewable slices; split by layer or boundary (for example Franky = API/handler, Usopp = validation/persistence/edge cases). Each AC is a user-visible behaviour.
- **Developers:** write the tests first (Franky the happy paths, Usopp the edge cases). Extend existing patterns. New dependencies need a line in DISCUSSION.md explaining why, and Luffy's approval.
- **Robin:** run the tests and lint yourself. Focus on correctness against the ACs, input validation, error paths, and backwards compatibility of any public interface.
- **Zoro (final cut, only after Robin APPROVE):** scale, concurrency, partial failure, migrations, feature-flag or rollout concerns.
- **Brook:** update user-facing docs and the changelog for the new behaviour.
