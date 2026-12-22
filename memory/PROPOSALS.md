# Proposals

Soul and playbook changes Brook proposes during retros, with the reason for each. They take effect only when the owner approves them; new proposals are kept on each machine (`strawhats lessons proposals`).

## 2026-12-08 (tiny-todo/todo-complete-remove): `skills/go/SKILL.md` step 5.2, devs and Bash
- Proposed: respawn a dev in the foreground when a background resume gets Bash denied.
- Status: **superseded**. A stronger rule was applied by hand on the same day: members always run in the foreground, and steps that need Bash always get a fresh spawn (SKILL.md, steps 0.5–0.6 and 5).

## 2026-12-09 (strawhats/crew-tracking-and-flow): `user-skills/strawhats/SKILL.md` (and README), run CLI subcommands
- Proposed: if the first word after `/strawhats` is a CLI subcommand (`board`, `status`, `doctor`, `task`, `say`, `scope`, `active`), run `strawhats <args>` in Bash and print the output. Do not start a Luffy kickoff. Free text and `--local` keep the current behaviour.
- Why: the user typed `/strawhats board` twice this run and got a kickoff discussion instead of the board. Zero-token tracking is wasted if the user must leave the session to read it.
- Status: proposed, once (not yet a repeat pattern). Small change: a short paragraph at the top of the user skill.
