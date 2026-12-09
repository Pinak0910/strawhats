# Luffy's journal

Lessons from past voyages. Read this before every run. Newest at the bottom.
Format: `- YYYY-MM-DD (<project>/<slug>): <what to do differently or keep doing>`

- 2026-12-08 (tiny-todo/todo-complete-remove): A background agent resumed with SendMessage has Bash denied, because nobody can answer the approval prompt. Spawn devs who need Bash in the foreground, or expect to respawn them (Franky had to be respawned).
- 2026-12-08 (tiny-todo/todo-complete-remove): Keep two round-savers. Run Brook's docs before the checkup when the docs are an AC, so the README is in the diff the gate sees. Skip the huddle critique swap when the proposals already agree on the interface.
- 2026-12-09 (strawhats/crew-tracking-and-flow): The user's stated flow wins over an optimisation. I moved Brook before the gate (against Robin → Zoro → Brook) and had to revert (c30fa91); this overrides the 2026-12-08 "docs before the checkup" saver whenever the user has fixed an order.
- 2026-12-09 (strawhats/crew-tracking-and-flow): Don't accept a "convenience" fallback into a command dispatcher. Usopp's NIT 8 (unquoted requirement falls through to `go`) became Robin's round-1 BLOCKING (a typo launched a headless run). Ask "what does a typo do?" before accepting.
- 2026-12-09 (strawhats/followups-and-tokens): The stop-guard ping-pong was the biggest token leak (B1). Your own task must not exempt the stop-guard (Robin caught it); keep bundling spawns (release+retro, gate rounds), it worked.
- 2026-12-09 (strawhats/followups-r2): The user wants the full flow every run (no quick lane, no skipped phases). I skipped the pair review once and it had to be restored; never skip it.
