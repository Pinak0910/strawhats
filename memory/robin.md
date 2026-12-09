# Robin's journal

Lessons from past voyages. Read this before every run. Newest at the bottom.
Format: `- YYYY-MM-DD (<project>/<slug>): <what to do differently or keep doing>`

- 2026-12-08 (tiny-todo/todo-complete-remove): Keep asking "can this assertion fail?" for each AC test. It exposed the unfalsifiable AC-5 copy check, and the lower confidence score (80) told Luffy how far to trust it.
- 2026-12-09 (strawhats/crew-tracking-and-flow): When a test passes only because it is narrow (AC-15 tested just `tsk`), probe the spirit with a stub and score confidence low (50) instead of PASS. The one-line probe (`strawhats merg franky`) found the BLOCKING.
- 2026-12-09 (strawhats/followups-and-tokens): Round 1 caught that Luffy's task exempted the stop-guard: test guards against the orchestrator's own rows, not just members'.
- 2026-12-09 (strawhats/followups-r2): Round 2 on a narrow diff (a98b705...HEAD) cost 13.8k tokens vs 19.9k in round 1; keep re-gates scoped to the delta.
