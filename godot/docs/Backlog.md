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

BT-1 to BT-8 are the battle overhaul in order; the rules so far are in
[Combat.md](Combat.md). BT-1 comes first because the rest builds on it.

| # | What the player gets | Kind | E |
|---|---|---|---|
| BT-1 | **A fight where position matters.** Rough and playable: a new field every fight with its own size and shape (buildings with hallways, dungeons, winding caves, streets with alleys), a camera that moves over it, real objects to hide behind, creature sizes and speeds, cover, sight, range, free strikes, Dash / Break away / Guard, odds shown before the click. Seen on screen in eight kinds of world. If kept: tune the numbers, show each foe's reach on hover, and keep the preview card off other foes | feature | L |
| BT-2 | **Spells with a shape.** Fireball and Lightning Bolt hit one target today. Show the blast, cone or line on the board before casting, and hit everyone in it, friends too | feature | M |
| BT-3 | **Healing and control in a fight.** Cure Wounds, Bless, Misty Step, Sleep and Hold Person cannot be cast in combat. Needs BT-5's conditions for the control half | feature | M |
| BT-4 | **Mana and stamina.** One mana pool replaces the spell slot table; one stamina pool, back on a short rest, replaces the separate use counters on martial features and pays for shoves, power attacks and a second Dash. Same two pools everywhere, named per world family (cyber: charge) | feature | L |
| BT-5 | **Being hurt changes what you can do.** Prone, slowed, held and frightened as a closed list that the forecast reads, plus a shove that puts foes there, or off a ledge | feature | M |
| BT-6 | **Class features that do what they say.** Sneak Attack, Rage's resistance, Reckless Attack, Arcane Ward, Cutting Words and Wild Shape do nothing in a fight today | bug | M |
| BT-7 | **Fights that end other ways.** Foes break and run when the fight turns; you flee by reaching the edge, which replaces the free "End combat" link | feature | M |
| BT-8 | **Height and flanking.** High ground and a foe with an enemy behind it are worth something; doors open and shut; companions take a simple order | feature | L |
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
| DI-1 | Is there a clean Windows PC to try the ~10 GB first install on? `scripts/install.ps1` has never run on one | wait |

## From play

Notes from the last session, in the player's own words. No measurement needed to
write one down. Sorting them into the tables above is the first job of a batch.

*(Empty. The last recorded session was 2026-08-17.)*
