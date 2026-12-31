# The player's own agent is the coach

After building the staged course (`docs/adr/0001-pivot-to-a-staged-learning-app.md`), P-Chess shifts to a coach model specified in `.scratch/coach/spec.md`. The player's own local AI agent (Claude Code or Codex) connects to P-Chess over local MCP and teaches through it, while P-Chess serves as the board, engine and record store.

This supersedes ADR 0001 in part:

- the staged course as the product;
- Home led by Continue (replaced by Today);
- players with neither a chess.com nor a Lichess rating being out of scope (coach spec, user story 7: they can start anyway, from positions at their level).

## Consequences

- The app owns facts and state: the board, engine results, records, dates and counts. The agent owns judgement: the cause, the focus, the lesson, and whether an explanation is right.
- There is no LLM call and no API key in the app.
- The old course leaves the screen while its code and saved progress stay.
- Play against Maia, History, review and repertoire stay.
- Guided practice keeps ADR 0001's rule of attempting before seeing the answer, and adds one written sentence about the idea.
