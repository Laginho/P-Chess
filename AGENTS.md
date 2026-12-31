# AGENTS.md

## Agent skills

### Issue tracker

Issues live as local markdown files under `.scratch/<feature>/`. See `docs/agents/issue-tracker.md`.

### Triage labels

The five default triage roles, each label equal to its name. See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `CONTEXT.md` + `docs/adr/` at the repo root. See `docs/agents/domain.md`.

## How work is done here

Bruno does not read code: he judges behaviour. Report in plain language, with evidence he
can check himself (a screenshot, a position to play, a before/after). Never ask him to judge a diff.

This replaces `ticket-flow`, `sweatshop` and `foreman`, which are frozen here: use them only
if Bruno names them. A bare ticket ID means "do this ticket with the flow below".

**A feature.** One thread, one branch off `main`, one PR.
1. Agree on 3-5 plain examples of the expected behaviour before building. Bug: reproduce it first.
2. Build the smallest version that meets them, with tests. Prefer a source of truth no AI
   wrote (Stockfish, tablebases, known perft counts) over expected values you made up.
3. Run the gate once, at the end. Never weaken or delete a test to make it pass.
4. Review: every code change, by a fresh agent on another provider's model (Claude builds,
   GPT Sol reviews; Codex builds, Claude Opus reviews). Use `pr-review-loop` section 2, capped
   at 3 rounds. The reviewer also answers: do the tests prove the examples, and does this make
   the project harder to change?
5. Hands-on test, for anything the player can notice: a fresh agent gets only the examples and
   the branch, uses the real app, and returns pass/fail with screenshots.
6. Hand over: what changed, proof, what was not checked, and in plain words what data is saved,
   what happens if it fails and how to undo it. Only Bruno merges.

**A night.** Work through `docs/tonight.md`, in order, only items marked approved (start with
at most 3). Each item gets its own branch and PR through steps 2-6. Needs a decision, or fails
twice: push what exists as a draft PR, write why, go to the next item, and skip whatever depends
on it. End with one line per item.

**Audit.** Before each release, or every 2-4 weeks: a fresh agent runs the `audit` skill
(`~/.claude/skills/audit/SKILL.md`) on the whole repo, reproduces each bug it reports, and adds
a health section compared with the last audit: largest files, most-changed files, fixes vs.
features, bugs that came back. At most three cleanups, each with a concrete benefit. A size is a
reason to look, never a target. Two measures getting worse: clean up before new features.

**Repeated mistake.** Turn it into a test. Only if that is impossible, add one line here.

## Bindings do fluxo (skill `ticket-flow`)

- Gate: `godot --headless -s tests/run.gd`
- Godot: on Windows, `godot` is `C:\Users\bruno\AppData\Local\Programs\Godot\godot.cmd` (Godot 4.7 console exe beside it). On the Linux box, `godot` is `~/.local/bin/godot`, a link to Godot 4.7.2 in `/run/media/lage/New Volume/Tools/godot/`. It is installed on both: if a sandbox denies reading it or writing `.git`, escalate the command; never download Godot again.
- Disk space on the Linux box: the SSD (`/`, home, this repo) is nearly full. Put anything large that does not have to live in the repo (tools, downloads, engine builds, captures, caches, scratch data) on the hard disk at `/run/media/lage/New Volume/` instead, e.g. under `Tools/` or `Scratch/`. Never touch its `Migration/` folder.
- Base branch: `main`
- Windowed runs by agents (captures, live checks, anything not `--headless`): open the window off Bruno's screen with `--position 3000,3000`, e.g. `godot --path . --position 3000,3000`, so it does not cover what he is using. Commands handed to Bruno to play the game himself keep the default position.
