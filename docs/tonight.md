# Tonight

The rules are in `AGENTS.md`, "A night". Bruno marks an item `[approved]`; agents tick it off
with its PR link, or write why it stopped.

## 1. [done] ([PR #53](https://github.com/Laginho/P-Chess/pull/53)) Are `ui/review.gd` and `ui/main.gd` worth splitting?

They hold about 23% of the game's code and have each been changed more than 90 times. That is a
reason to look, not proof of a problem. "Leave them alone" is a valid answer.

Study only: change no code. Write `docs/audits/<date>-main-review-structure.md` with:

- what each file is responsible for, in plain language;
- real past cases where a change to one of them broke something else, with commits;
- a recommendation: leave, or at most three splits, each done as its own PR. For each: the
  benefit, what could break, and which existing tests would catch it;
- which behaviour has no test today and needs one before any split.

Check open PRs and the `coach` branch first, and say if a split would collide with them.
A fresh agent on another provider's model then checks the claims against the code and the history.
No hands-on test is needed.
