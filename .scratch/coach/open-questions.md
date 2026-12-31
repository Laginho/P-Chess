# Coach: open questions and what changed from the spec

Found on 2026-12-30 while turning `spec.md` into tickets, against `origin/main` at `4006a3a`. `spec.md` keeps its original text; the tickets follow the defaults below until Bruno says otherwise.

## Decisions for Bruno

1. **Setup command.** The spec promises one command that also raises the call limit. `codex mcp add` takes the token only through an environment variable, and neither agent's `mcp add` help shows a time limit option. COACH-001 finds out what is possible. If one command isn't enough, is a second step acceptable? **Bruno, 2026-12-30: a second step is fine. He also wants the call limit raised, not worked around.**
2. **Design A against the spec.** The approved Today design has an "Open on Lichess" button, a weekly opening against Maia, a "Talk it through" row and a side rail without Profile or Quit. Settled in COACH-003 (`docs/design/coach/README.md`). **Bruno, 2026-12-30: approved.**
3. **Where the rating lives.** Profile's rating sentence only feeds the course, which leaves the screen. Default: the coach's records own the rating, and the sentence leaves with the course. **Bruno, 2026-12-30: yes.**
4. **Review's course marker.** The spec says Review stays as it is and also that the course leaves the screen, but Review links to the rook endgame unit. Default: the marker goes too (COACH-025). **Bruno, 2026-12-30: yes.**
5. **Source texts for the guides.** Method, map and causes exist only on Bruno's PC. COACH-021 needs them and starts `blocked` until this is answered; COACH-014 already carries the little it needs. Copy them into this public repo, or hand them to that session directly? **Bruno, 2026-12-30: copy them. They are in `sources/`.**
6. **Two open course tickets.** LEARN-011 and UI-039 improve screens that are about to be hidden. Recommended: close both as `wontfix`. The recommendation was wrong: both were already done in PR #47. **Bruno, 2026-12-30: merge #47 instead. Merged the same day.**
7. **`poc/side-games`.** Its uncommitted changes to Home and main collide with COACH-013 and above all COACH-025, which starts `blocked` until this is answered. Finish, merge or drop it before then? **Bruno, 2026-12-30: wants to merge it now. Merged the same day as PR #48.**

## Gaps in the spec, filled with a default

- **Long checks (§C4, §C5, §C10).** A full search takes about 2.9 s a position, so a 12-ply line passes 30 s and a whole lesson takes minutes, while agents cut a silent call at about 60 s. Bruno wants the limit raised, so the setup does that (COACH-001) and a normal check comes back in one call. Returning what is ready stays only as the fallback when the raised limit isn't set or still runs out (COACH-004).
- **"Lost a lot" (§C9, §C11).** Default: the review's bands, 0.10 and 0.20 expected points, reported apart. The bank uses 0.20.
- **"Doesn't punish" (§C12).** Default: the tempting move loses more than 0.10, and the refutation is within 0.10 of the best reply.
- **A good move the lesson didn't list (§C15).** Default: it counts if it loses no more than 0.10, because calm positions have many good moves.
- **Checks during a game against Maia.** Default: refused, since the app already pauses analysis then.
- **"Delete it all" (§C14).** Default: records, imported games and scans go; the connection and everything else stay.
- **Glossary (§C18).** It also avoids "step", "answer", "level" and "band", not only "lesson" and "module" (COACH-002).

## From the spec's table to the tickets

| Spec | Tickets | What changed |
|---|---|---|
| 1 | COACH-001 | also tests the app covered and minimised |
| 2 | COACH-002 | |
| 3 | COACH-003 | also the record page; starts `blocked`, because Bruno chooses |
| 4 | COACH-004, COACH-005 | split: tools and HTTP are tested in different ways |
| 5 | COACH-006 | |
| 6 | COACH-007 | |
| 7 | COACH-008 | the board only, so it no longer waits for the design |
| 8 | COACH-009 | positions by id moved to COACH-020, after bank and evidence exist |
| 9 | COACH-010, COACH-011 | split: the conversation and the screen |
| 10 | COACH-012 | |
| 17, part | COACH-013 | moved before the pause: without it the lesson can't be opened |
| 15, part | COACH-014 | moved before the pause: without it an agent can't write a lesson |
| pause | COACH-015 | now a ticket, `blocked`; every later ticket waits for it |
| 11 | COACH-016 | |
| 12 | COACH-017 | |
| 13 | COACH-018 | |
| 14 | COACH-019, COACH-020 | split: building the bank and using it; the bank now waits for the map, whose items it uses |
| 15, rest | COACH-021, COACH-022 | split: guides and the full brief |
| 16 | COACH-023 | now after the bank and the map, which its rules read |
| 17, rest | COACH-024, COACH-025 | split: Today, and hiding the course |
| 18 | COACH-026 | |
| none | COACH-027, COACH-028 | the acceptance scenarios had no ticket |
