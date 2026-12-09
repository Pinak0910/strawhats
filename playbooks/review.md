# Playbook: review

Reviewing an existing pull request or branch. The crew writes no code and opens no PR.
This replaces steps 2–10 of the run loop.

1. **Luffy:** `strawhats start review-<pr-or-branch>`. In the crew worktree, check out the target read-only:
   - for a PR: `gh pr checkout <n> --detach` if gh is available
   - otherwise: `git checkout --detach origin/<branch>`

   Find the base branch: the PR's base, or the default branch.
2. **Chopper (checkup):** run the project's tests and lint on the target, and report the results.
3. **Robin:** do a full review of `git diff <base>...HEAD`, with ACs taken from the PR description.
4. **Zoro (final):** give an adversarial pass.
5. **Luffy:**
   - merge Robin's and Zoro's reports into `RUN/REVIEW.md`: a ranked list, deduplicated, with a verdict
   - run `strawhats state done-local`, then do the retro (step 12) and finish
   - tell the user where the review is

The crew never posts the review on GitHub unless the user explicitly asked for that in the requirement. If they did, post it with `gh pr review <n> --comment --body-file RUN/REVIEW.md`.
