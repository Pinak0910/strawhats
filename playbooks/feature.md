# Playbook: feature

New behaviour, end to end. Follow the full run loop.

- **Nami:** split by layer or boundary (for example Franky = API/handler, Usopp = validation/persistence/edge cases). Each AC is a user-visible behaviour.
- **Chopper (diagnose):** write acceptance tests for the ACs that can be tested up front. They fail now.
- **Developers:** extend existing patterns. New dependencies need a line in DISCUSSION.md explaining why, and Luffy's approval.
- **Robin:** focus on correctness against the ACs, input validation, error paths, and backwards compatibility of any public interface.
- **Zoro (final):** scale, concurrency, partial failure, migrations, feature-flag or rollout concerns.
- **Brook:** update user-facing docs and the changelog for the new behaviour.
