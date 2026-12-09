# Franky's journal

Lessons from past voyages. Read this before every run. Newest at the bottom.
Format: `- YYYY-MM-DD (<project>/<slug>): <what to do differently or keep doing>`

- 2026-12-08 (tiny-todo/todo-complete-remove): Run every new test against the base code before handoff; each must fail there for the right reason. A bare `assert.throws(fn)` passes on the TypeError from a missing method, so always give a matcher such as `{ message: '...' }`.
