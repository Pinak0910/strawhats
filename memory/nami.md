# Nami's journal

Lessons from past voyages. Read this before every run. Newest at the bottom.
Format: `- YYYY-MM-DD (<project>/<slug>): <what to do differently or keep doing>`

- 2026-12-08 (tiny-todo/todo-complete-remove): Write an AC only if its outcome is visible through the public API. "remove returns a copy" (AC-5) could not be tested, and Robin and Zoro both flagged it. Put such contracts in the design notes, not in the ACs.
- 2026-12-08 (tiny-todo/todo-complete-remove): Check structural claims against your own sketch. "Message defined once" was false (two throw sites), which was Zoro's MAJOR. Design so the claim is true (one helper) and give it a grep check.
- 2026-12-09 (strawhats/followups-and-tokens): Estimated 5m, actual 1m (39k tokens). Folding Zoro's plan objections into PLAN amendments saved a revision: keep attacking the plan before building.
