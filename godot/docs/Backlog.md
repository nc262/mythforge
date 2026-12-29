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
| PY-31 | **The narrator remembers what it just said.** Each turn it gets only the first 240 letters of a few past beats, so after a bare dice roll it put the player back in town in 4 of 12 replies, and in 0 of 12 with its own last reply in the prompt (`Composer.envelope`, just above LANGUAGE). Check that turns stay fast and that it does not repeat itself | bug | S |
| BT-14 | **Saying you attack starts the fight.** 6 of 24 ordinary sentences open the board: not "I attack him", "I swing my sword at", "I shoot an arrow at", nor any spell (`Tags.detect_player_attack`). The narrator then asks for one loose roll, which should open the fight too | bug | S |
| PY-32 | **The game knows where you are.** In a played session 21 replies went by, through a market, a wood, a road and a tavern, and none moved the pin, so a tavern brawl was laid out in a forest. Read the place from the player's words and the reply, not only from [[scene]] | bug | M |
| BT-15 | **The fight begins where the story left it.** Three thugs at the bar became one token named "Thugs" 50 ft away; fights open 40 to 50 ft apart on every map, and in a hall nobody is in sight 30 % of the time. Count the foes, start close when you were talking, let an ambush go first, and make a tavern smaller than 175 x 145 ft | feel | M |
| BT-16 | **Words count in a fight.** An offer to let a bandit live was ignored once and answered well once, and nothing can come of it. A threat or an offer as an action: a roll against their nerve, and they yield, run or laugh | feature | M |
| BT-17 | **Winning and losing leave something behind.** A won fight gives XP and no loot; being left for dead costs nothing at all | feature | M |
| BT-18 | **Small things that broke the spell in one played hour.** "Roll PER check +0" and a check with no name; `[check Perception=...]` and `[spell-attack +7]` on the page; typing while a die spins loses your words and says the engine cannot be reached; `cmp0fights as they like` in the panel (`%.0s` does not hide a string in Godot, game.gd:2845); "Thug 1" in the telling | bug | S |
| BT-19 | **A first fight you can win.** A level 1 fighter alone beats one bandit in 62 % of 200 simulated fights and two in 26 %; a goblin in 96 %. Bandits have 20 hp and hit for 7 against your 12 | feel | S |
| AT-21 | **An unsolved trouble costs something different each time.** The town's price for ignoring one was `prices` in 5 of 6 reads and `trade` in the other, never a dangerous road or a lawless street. Cheapest idea, untested: the engine picks the least used of the four when the read says `prices` | feel | S |
| AT-22 | **The day you arrive is calm in the story too.** The engine starts no trouble that day, but the narrator still described one on 2 of 4 turns that asked for news. Default: leave it, since it reads as a rumour, and judge it in play | feel | S |

## Next

The rules of the battle overhaul are in; AT-24 and AT-25 are its art. How it works:
[Combat.md](Combat.md).

| # | What the player gets | Kind | E |
|---|---|---|---|
| AT-24 | **Every foe a sculpted figure.** Twenty-two of 84 are done, all for fantasy worlds; the rest stand as painted cards. For each: describe it in `scripts/paint_foe.py` (no holes, no long shaggy fur, nothing hanging from the belt: they sculpt badly), paint, count its legs and heads at full size, `scripts/sculpt.py`, then look at it from four sides. About 7 minutes of GPU each. Foes a story or a forged world invents need it too, or the nearest one that exists | feature | L |
| AT-25 | **The hero and companions as good as the foes.** A hero in cloth, leather, mail or plate is a sculpt now, man or woman, with their own skin, hair colour, weapon and shield. Left: helmets, hair styles, horns, tails and dragonborn; companions, who are still cards; the other worlds | feature | L |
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
