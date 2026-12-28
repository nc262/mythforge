# Backlog

**The open work, and nothing else.** Finished rows are deleted; the code and the
git log are the record. A row is what the player gets and what is left to do, in
three sentences or fewer. Old bug histories are in
[archive/Backlog-2026-12.md](archive/Backlog-2026-12.md), filed under the same ids.

Not here: limits that will stay ([KnownIssues.md](KnownIssues.md)), deliberate
shortcuts ([TechnicalDebt.md](TechnicalDebt.md)), someday ideas
([FutureIdeas.md](FutureIdeas.md)).

**Kind** decides how it is worked (see [/next](../../.claude/skills/next/SKILL.md)):
`feature` and `feel` get built rough and played; `bug` gets measured first;
`tooling` is limited to one item in four.

## Now: the current goal

[Roadmap.md](Roadmap.md) says what the goal is and what finishing it means.

| # | What the player gets | Kind | E |
|---|---|---|---|
| PL-16 | **Every forged world has a town.** 2 of 6 test worlds came back with no `settlement`, though the prompt requires one. Cheapest idea, untested: the engine promotes the likeliest place | bug | S |
| AT-17 | **A town has one tavern, not two.** An authored tavern beside a town (The Ember & Oak by Hearthwood Market) and the town's own tavern both exist | bug | S |
| AT-18 | **Trouble arrives at a good pace.** Asking for news started a trouble on 6 of 8 calm turns. Default: a calm town stays calm for its first day, then play it | feel | S |
| AT-16 | **You can pin a note to a place.** Default: one "your notes" box on the place's Lore Book entry, shown on the map card too | feature | M |

## Next

| # | What the player gets | Kind | E |
|---|---|---|---|
| PY-19 | **Screens that use their space.** The chat log leaves the middle ~40 % of the window empty; the Record and the Appearance rune have the same problem. Default: anchor the chat to the bottom, and make the body render larger | feel | M |
| AT-20 | **Map icons that fit the world.** A Capsule Hotel and a coaching inn share one tankard. Six marks need a version per world family, drawn in `MythIcon` | feature | M |
| PY-23 | **Weapons and armour that fit the world.** Non-fantasy worlds still get medieval gear. Cyber is written but not painted; steam, norse, pirate, everyday and space are unwritten. Needs the names approved first, then ~1.2 h of GPU per world. Includes PY-29 | feature | L |

## Waiting on you

Asked together, at the end of a batch. Where there is a default, it goes ahead
unless you say otherwise.

| # | The question | Default |
|---|---|---|
| PY-23 | Are the ~30 cyber item names right? They are Claude's words, listed in `FAMILY_FORMS["cyber"]` in `world_compiler.gd`. Renaming after painting wastes the hour | none: needs your read |
| PY-8 | In the character forge, does "Envision this hero" show a portrait now? It worked headless; the screen itself was never re-checked | none: needs a look |
| PY-20 | Does the titlebar maximize button respond to a single click? | none: needs a look |
| AT-15 | Does a fully explored ruin look sparse? Its rooms cover 6-10 % of the sheet | leave as is |
| GT-2 | Delete the old test saves in `user://saves`? They are not in the adventure list: `dm-ask-probe`, `dm-fog`, `dm-geo-probe`, `dm-new-trouble`, `dm-probe`, `dm-shots`, `dm-site`, `dm-town-gm-probe`, `godot-playthrough`, `godot-selfcheck` | keep them |
| DI-1 | Is there a clean Windows PC to try the ~10 GB first install on? `scripts/install.ps1` has never run on one | wait |

## From play

Notes from the last session, in the player's own words. No measurement needed to
write one down. Sorting them into the tables above is the first job of a batch.

*(Empty. The last recorded session was 2026-08-17.)*
