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
| AT-21 | **An unsolved trouble costs something different each time.** The town's price for ignoring one was `prices` in 5 of 6 reads and `trade` in the other, never a dangerous road or a lawless street. Cheapest idea, untested: the engine picks the least used of the four when the read says `prices` | feel | S |
| AT-22 | **The day you arrive is calm in the story too.** The engine starts no trouble that day, but the narrator still described one on 2 of 4 turns that asked for news. Default: leave it, since it reads as a rumour, and judge it in play | feel | S |

## Next

The rules of the battle overhaul are in; AT-24 and AT-25 are its art. How it works:
[Combat.md](Combat.md).

| # | What the player gets | Kind | E |
|---|---|---|---|
| AT-24 | **Every foe a sculpted figure.** Forty-six of 84 have their own; the rest borrow the nearest one's. For each: describe it in `scripts/paint_foe.py` (no holes, no long shaggy fur, nothing hanging from the belt: they sculpt badly), paint, count its legs and heads at full size, `scripts/sculpt.py`, then look at it from four sides. 5 to 15 minutes of GPU each. A forged world's own creatures are AT-29 | feature | L |
| AT-25 | **The hero and companions as good as the foes.** A hero in cloth, leather, mail or plate is a sculpt now, man or woman, with their own skin, hair colour, weapon and shield. Left: helmets, hair styles, horns, tails and dragonborn; companions, who are still cards; the other worlds | feature | L |
| AT-28 | **Forged worlds painted as well as the shipped ones.** The game's painter is FLUX.2 klein now. The public files paint on a clean PC too. Left: a world map made from inside the game, and a repaint of a real hero. Step 2 of [Creation.md](Creation.md) | feature | S |
| AT-29 | **A creature you invented becomes its own 3D figure.** Built: *Finish my world* on a world's page. Left: play it and keep, change or cut; the same button at the end of the World Forge. A PC only has it with the sculptor's files, which the game fetches itself | feature | S |
| AT-30 | **The Beast Forge.** Built: *Forge a beast* on a world's page. Left: play it and keep, change or cut; a way in from the title screen | feature | S |
| AT-33 | **The battle room.** Kept by the player: the fight on a table in a room. Now four walls, a camera that walks round, trophies for kills and wins, and a screen to dress it. Scanned stone, wood and furniture, live flames and moonlight since. Left: play it and say what is dull; the field and its trees are plainer than the room round them now; furniture of their own for neon and space worlds; more to win | feature | S |
| AT-34 | **The others round the table.** When there is co-op, each player has one of the chairs: their figure or portrait in it, their own view of the board, and whose turn it is by who leans in. Waits for multiplayer; the chairs stand there now | feature | M |
| AT-32 | **The neon scrapyard is still coloured boxes.** Its containers are flat pink, orange and blue blocks beside sculpted enemies. Look: neonspire, `clearing` | feature | S |
| AT-26 | **A download 1.3 GB smaller.** The board paints its ground from one 4 MB sheet now, so the ~220 MB of tiles in each of the six world packages is read by nobody but `bake_tiles.gd` and `stencil_sheet.gd`. Take them out of the packages and retire those two | feature | S |
| PY-19 | **Screens that use their space.** The chat log leaves the middle ~40 % of the window empty; the Record and the Appearance rune have the same problem. Default: anchor the chat to the bottom, and make the body render larger | feel | M |
| AT-20 | **City pins and menu icons that fit the world.** Places on the map have pictures of their own now (`map_place.gd`), but the round pins in the three city maps and the marks in `MythIcon` are still one shared set: a Capsule Hotel and a coaching inn share one tankard | feature | S |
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
| DI-1 | Does anybody have a PC with an NVIDIA or Intel card, or one with 8 GB, to try the install on? A clean Windows with this PC's own card is done | wait |

## From play

Notes from the last session, in the player's own words. No measurement needed to
write one down. Sorting them into the tables above is the first job of a batch.

*(Empty. The last recorded session was 2026-08-17.)*
