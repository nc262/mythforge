# Combat

Engine-owned and turn-based. Rules: `autoload/combat.gd`. Board:
`scenes/combat/battle_grid.gd`. Round flow: `_run_round` in `scripts/game.gd`.
Ground, tiles and walls: [Terrain.md](Terrain.md).

## One forecast
`Combat.forecast(attacker, target, spell, from_square)` is the only place that
says whether an attack is legal, its odds and its damage. The board's preview
shows it, `player_attack`/`player_spell` roll it, and `plan` uses it to choose
where every foe and companion stands. **Add a combat rule there and all three
have it; add it to one caller and the other two lie.** `self_check` rolls 4,000
forecasts and compares.

## The rules
- **Field** a new one each fight, 22 to 67 squares of 5 ft across: buildings, dungeons,
  caves, streets, wild country ([Terrain.md](Terrain.md#layouts)). The sides open 40 to
  65 ft of walking apart, shooters behind, and a crowd comes from two directions.
  The seed is random, so the same place is not the same map twice.
- **Size** small and medium fill 1 square, large 2×2, huge 3×3. A body that does
  not fit through a gap cannot use it.
- **Speed** foes are slow 20, steady 30 or fast 40 ft; the hero's comes from
  heritage, features, feats and plate too heavy for them. The fallen block nothing.
- **Reach and range** by weapon (`RANGES`, `weapon_props`), spell (`range` in
  `spells.json`, default 60 ft) and creature. Past range: disadvantage, out to 3×
  for the hero and 2× for foes. A foe beside you: disadvantage on ranged attacks.
- **Cover** is what the target stands behind *on the side facing the shot*, or in:
  half +2, heavy +5. A big attacker or target uses its best angle.
- **Sight** walls, pillars and thickets stop weapons and spells, both ways.
- **Leaving a melee foe's reach** lets it strike once. Everyone has one reaction a
  round, shared with Shield, Uncanny Dodge and Parry.
- **Dash, Break away, Guard** cost the action (the first two are a bonus action
  with Cunning Action).

Creature size, speed and range are closed lists (`SIZES`, `SPEEDS`) read from the
words of its bestiary entry, so a forged creature works without numbers. Name
`size`, `speed` or `range` (feet) in the entry when the words mislead.

Pointing at a foe tints in red every square it can strike next turn (`Combat.threat`);
for a shooter, every square it can walk to. The rest of the time the tint is gold and
is where you can walk.

## Area spells
A spell with a `shape` in `spells.json` is aimed at a square, not at a foe: `ball`
(`size` feet round the square), `line` (one square wide) or `cone`, the last two from
the hero for the spell's `range`. `Combat.blast` answers which squares and who is in
them; the board draws that and `player_blast` rolls it. One roll of damage, a save
each, friends and the hero included. Walls stop it, cover from where it bursts helps a
DEX save, and one that would catch no enemy costs nothing. If the blast that wins the
fight would also drop the hero, they are left on 1 HP.

On a pad the shoulder buttons go through the spells you can cast and B puts one away.

## Spells that stay, and spells that split
Rough: simulated and looked at, not played. A spell's `stays` in `spells.json` makes it a
zone on the fight (`Combat.zones`) for as long as its caster keeps it up; `rays` splits it.

| | What it does |
|---|---|
| Wall of Fire (`cloud`, shape `wall`) | 60 ft of fire across your line of sight, burning a square to either side: 5d8, DEX for half |
| Insect Plague (`cloud`) | a 20 ft ball that stays where you put it: 4d10, CON for half. In both, you and your friends burn too |
| Spirit Guardians (`around`, shape `aura`) | 15 ft round you, wherever you go; spares your side: 2d8, WIS for half, or slowed |
| Call Lightning (`calls`) | 3d10 on a 5 ft burst, and another each turn for your action and no mana. 4d10 outdoors in a storm |
| Spiritual Weapon (`calls`, `bonus`) | a spell attack within 60 ft for 1d8 + your modifier, and another each turn for your bonus action and no mana. Not a spell you have to keep up, and a foe on top of you does not spoil its aim |
| Guiding Bolt, Vicious Mockery (`leaves`) | `outlined`: the next attack on it has advantage, whoever makes it, until your next turn ends. `mocked`: its next attack has disadvantage |
| Scorching Ray (`rays`: 3) | a roll and a target for each click, paid for once, one ray more for each stronger circle. What you have not thrown is lost with the turn |

- **It burns** (`Combat.burn`) whoever it is cast on, whoever steps or is shoved into it, and
  whoever ends their turn in it: once in any one turn. Cover is no help.
- **Everyone walks round it** while there is a way (`_walk_from`'s `fire`), you included. A foe
  the burn would take half its health from goes the long way about, over several turns, and
  only runs through when there is no other. `best_stance` counts the burn against a square.
- Being raised over nobody is allowed for the first three: a wall is worth having empty.
- The board draws them in `board_3d.show_zones`; the hover card warns you off your own.

A caster and two companions, 22 to 61 simulated fights a row, always the one spell and then
cantrips (the cleric: a mace). Share won:

| | Cantrips only | With the spell |
|---|---|---|
| Level 5, ogre and 2 bandits | cleric 33%, wizard 33%, druid 22% | Spirit Guardians 70%, Call Lightning 63%, Scorching Ray 76%, Fireball 42% |
| Level 7, the same | druid 28% | Wall of Fire 82%, Spirit Guardians 78%, Call Lightning 71%, Scorching Ray 78%, Fireball 63% |
| Level 9, ogre and 3 bandits | | Insect Plague 50% |

Spirit Guardians is 2d8 and not the 3d8 of the book: at 3d8 one cast won 88% of those fights
at level 5, for a quarter of the day's mana.

## Mending, blessing, stepping, holding
A spell's `does` in `spells.json` says what it does besides damage: `heal`, `step`, or
a condition from `condition_fx` in `tables.json`. `many` finds its own people, `bonus`
costs the bonus action, `people` stops at anything bigger than one square.

| Condition | On the board | What it means |
|---|---|---|
| `paralyzed` | held | no turn, no steps, advantage against it, every hit from beside it is critical |
| `unconscious` | asleep | the same, until something hurts it |
| `incapacitated` | entranced | no turn, no steps, until something hurts it |
| `restrained` | tangled | no steps, fights and dodges at disadvantage, advantage against it |
| `prone` | prone | easy to hit from beside it, hard from further off, fights at disadvantage; gets up at the start of its turn for half its walk |
| `slowed` | slowed | half its walk, until the end of its next turn |
| `frightened` | frightened | fights at disadvantage and will not step nearer to what scared it; a foe with nobody to hit backs away |
| `bless` | blessed | +1d4 to attacks and saves |

`forecast` reads both sides' conditions, so the card, the dice and the enemy agree. A
grip sits on the combatant and ends with the fight. Its victim saves at the end of each
of its turns (`shake_off`), or is free after ten. You keep up one `conc` spell at a time;
being hurt asks a CON save for it, going down ends it. Your own grip never takes you, but
it does take a friend.

**Who does it.** A foe's blow can leave one of `Combat.LEAVES` behind: down (STR save),
slowed (CON) or frightened (WIS), against 8 + its attack bonus. `leaves` in
`bestiary.json` says which (wolves drag you down, spiders slow you, demons frighten you);
a creature without the field is read from its own words, as its size and speed are. Point
at a foe and its card says so. The hero saves against fear at the end of each turn, it
lasts three at most, and a fear you have shaken off does not take you again that fight.
Ray of Frost slows, Dissonant Whispers and Fear frighten, a shove knocks down.

A foe or companion that can reach a sleeping or entranced friend without being struck for
it spends its turn shaking it awake (`_sleeper_for`). The hero cannot yet.

## Haste, vanishing, banishing, new shapes
Rough: simulated and looked at, not played. All four need keeping up.

| Spell | Condition | What it means |
|---|---|---|
| Haste, 30 ft, you or a friend | `haste` | twice the walk (from this moment, if it is you), +2 AC, one more weapon attack a turn. When it ends, `weary`: a turn lost |
| Greater Invisibility, you or by touch | `invisible` | you strike with advantage, they at disadvantage, no parting blows. The figure is see-through |
| Banishment, CHA, 60 ft | `banished` | off the board (`was_at` remembers the square) until you let go, then back beside whoever stands there. With only banished foes left you may leave |
| Polymorph on a foe, WIS, 60 ft | `turned` | a rat: no turn, until anything hurts it. Friends leave it alone while there is another target |
| Polymorph on a friend (`friend` in `spells.json`) | `beast` | a wolf: 10 + 4 a level of hit points before their own, fast, 2d8 jaws that knock down. Never yourself |

One save when it is cast and none after, for `banished` and `turned`. What ends is told to
`Combat._over`, whether time, pain or another spell ended it.

A level 7 wizard and two companions against an ogre and 2 bandits, 18 to 44 fights a row:
cantrips 15%, Haste 24% (on yourself 27%), Greater Invisibility on a friend 21%, on
yourself 67%, Banishment 61%, Polymorph on the ogre 66%, on a friend 45%.

## Foes that cast
Rough, as above. Some foes have one thing besides their blow, a word of `Combat.CASTS`:

| Word | What it does | Who |
|---|---|---|
| `breath` | a cone, 15 ft or 30 ft from a large one: twice its blow, DEX for half | Young Dragon, Hellhound, Chimera, Ankheg |
| `burst` | a 10 ft ball within 60 ft: its blow and a die, DEX for half | Demon, Deathless Scholar, Spider Tank, mages |
| `bind` | `restrained` until a STR save, or until whoever cast it falls | Night Hag, Dryad, Net Phantom, witches, druids |
| `mend` | a blow's worth of hit points to a friend at half or less | Cultist, priests, shamans, medics |

- `casts` in `bestiary.json` says which; anyone else, a forged world's creatures too, is read
  from their name, and a breath from their story (`_casts_of`).
- Used once, it comes back on a 5 or 6 as its turn begins (`recharge`). The card says which.
- `_cast_for` weighs it in hit points against the blow it would strike instead, and counts a
  friend caught in it one and a half times against. A bind is worth more with friends beside you.
- **Counterspell** asks when a foe within 60 ft that you can see begins: your reaction and its
  mana, and the spell is spent. Not against a breath or a machine.

A level 5 to 9 fighter and two companions, 57 to 200 fights, share won and health left with
their magic and without: hellhound 100% / 72% and 100% / 98%, young dragon 80% / 39% and
98% / 95%, scholar and 2 skeletons 66% / 45% and 94% / 81%, 2 cultists and an ogre 24% / 59%
and 38% / 60%.

## Mana
One pool per character, on that character's sheet (`mana`). Its size is worked out, never
stored: `Rules.mana_max(sheet)` = caster level × (caster level + 6) / 2, so 4, 28 and 80 at
levels 1, 5 and 10; a paladin or ranger counts half. Circles 1 to 5 cost 2, 4, 8, 13 and 20
(`MANA_COST`). Cantrips are free. A long rest fills it; a short rest gives half back to
Pact Magic, a quarter to Arcane Recovery and the Circle of the Land.

- **Stronger** each circle above a spell's own costs that circle's price and adds half its
  dice again (rounded up). Only spells with dice, only up to the highest circle you can
  cast (`Combat.powers`). It is `power` on the combatant, read in `attack_of`, so the card,
  the dice and the bill agree. The link in the fight panel, or Y on a pad.
- **Its name** is the world's own (`GameState.mana_word`): the `slots` word of its reskins.
- **Old saves** open with the same share of mana as they had of their slots (`GameState.sheet`).

Tuned on simulated days of three fights with no long rest, 16 to 40 days a row. Share of
fights won:

| Wizard | Spell slots | Mana, plain | Mana, always strongest |
|---|---|---|---|
| Level 3 and a friend, 2 goblins and a bandit | 48% | 53% | 49% |
| Level 5 and a friend, 2 bandits and a goblin | 74% | 72% | 71% |
| Level 5 and 2 friends, ogre and 2 bandits | 37% | 34% | 40% |
| Level 7 and a friend, ogre and 2 bandits | 14% | 15% | 23% |
| Level 10 and 2 friends, 2 ogres and a bandit | 26% | 27% | 27% |

Spending it all at once wins the first fight more often (level 5: 86% against 59%) and
leaves nothing for the others, so how easily you can sleep decides what mana is worth.

## Stamina
One pool per character, on that character's sheet (`stamina`), for everybody. Size:
`Rules.stamina_max(sheet)` = 4 + CON modifier + levels of Fighter, Barbarian, Rogue or Monk
(half for Ranger and Paladin). An hour's rest fills it. Prices are `STAMINA_COST`.

| | Costs | What it does |
|---|---|---|
| Hard blow | 2 | one more weapon die, paid for hit or miss; stays chosen until your turn ends |
| Shove | 2 and your bonus action | STR save (8 + proficiency + your STR) or driven back 10 ft, less if something is in the way, and knocked down. Down a ledge it also takes 1d6 for each 5 ft, into a fire 1d6 (`HAZARDS`); nobody is shoved up one. Not a huge foe |
| Sprint | 3 | move again and keep your action, once a turn |
| Second Wind, Rage | 4 | as before, for your bonus action |
| Action Surge | 4 | as before, once a turn |
| Parry (Combat Maneuver) | 2 | as before, on the foe's turn |

- The way you swing is `way` on the combatant, read in `attack_of`, so the card, the dice
  and the bill agree. The links in the fight panel, or Y on a pad with no spell in hand.
- `GameState.feature_why` says why a feature cannot be used. Second Wind works only in a
  fight, or an hour's rest would be worth several of them.
- **Its name** is the world's own if its reskins have a `stamina` word (Neon Spire:
  adrenaline). Forged worlds do not write one yet, so there it is "stamina".
- **Old saves** open with a full pool.

A fighter, 80 to 174 simulated fights a row, an hour's rest before each. Share won:

| Fighter | Old use counters | All on hard blows | Surge first |
|---|---|---|---|
| Level 2 alone, orc and bandit | 36% | 46% | 43% |
| Level 5 alone, ogre and bandit | 43% | 48% | 49% |
| Level 5 and a friend, ogre and bandit | 88% | 95% | 91% |
| Level 9 and a friend, troll and ogre | 69% | 69% | 78% |

A surge gives a whole action, and casting, Dash or Lay on Hands uses one of the two. Until
BT-6 it gave nothing when it was the first thing done in a round.

A shove cost an attack at first, and no way of using it came near a hard blow (level 5
alone, ogre and bandit: 7% and 40% against 46%). For a bonus action it is level with one:
48% there, and 93% against 95% with a friend against the same two, no ledges
counted. Measured before ledges had a low side.

## Class features
Rough: the numbers below have been simulated, not played.

| | What it does in a fight |
|---|---|
| Sneak Attack | its dice once a round, with a light or ranged weapon, if you have advantage, a friend stands beside the target, or nobody on your side is left standing; never at disadvantage |
| Rage | foes' blows do half (the Bear totem: everything does), you cannot be knocked down, and it ends with the fight |
| Reckless | a way to swing, free: advantage on your melee blows this turn, and on every blow at you until your next |
| Smite | a way to swing: +2d8, 3d8 on undead and fiends, for a first level spell's mana, paid only if it lands |
| All-out | a way to swing, for Great Weapon Master and Sharpshooter: -5 to hit, +10 damage |
| Arcane Ward | takes damage before you do (`soak` on the condition, spent in `GameState.apply_hp`) |
| Wild Shape | a wolf: jaws on WIS that knock down, +10 ft, `soak` of 2 x level + 5, no spells. It falls away when the soak is gone, or shed it for free. Circle of the Moon: twice the soak, one more die, a bonus action |
| Cutting Words | asked for when a blow comes in, like a parry: a die off its roll, or off the damage if it still lands |
| Bardic Inspiration | a die on your own next attack |
| Channel Divinity | undead within 30 ft save (WIS) or are frightened of you |
| Colossus Slayer, Brutal Critical, Savage Attacks, Relentless Endurance, Assassin, Sculpt Spells, Disciple of Life, War Caster, Alert, Feral Instinct | as their names promise, with nothing to press |

| Martial Arts | hands and any weapon that is neither heavy nor shot: DEX if it is better, a d6 at least, d8 from level 5, d10 from 11, d12 from 17. When your action is spent, one more blow with bare hands for your bonus action: just click again. Not in anything heavier than leather, nor with a shield (`martial()`) |
| Ki | stamina, not a pool of its own. For 2 and your bonus action: Flurry (two blows with the hands instead of one), Patient guard, or Step of the wind (move again, no parting blows). And 10 ft more of walk |
| Stunning Strike | a way to swing: 2 stamina if it lands, once a turn. CON save or the foe loses its next turn, with advantage against it until then |
| Open Hand, Shadow | a flurry's blows knock down (STR save); Shadow Step, 3 stamina and your bonus action: 60 ft to ground you can see, and advantage on your next blow |
| Deflect Missiles | asked for when a shot lands: 1d10 + DEX + level off it |
| Evasion, Danger Sense, Stillness of Mind | DEX saves for half cost you nothing, or half if you fail; advantage on them; fear is gone at the end of your turn |
| Frenzy, War strike | in a rage, or for the War Domain: 2 stamina and your bonus action for one more blow |
| Vow of Enmity | bonus action, once a rest: whoever you strike at next, you have advantage against until it falls (`_vow`) |
| Sacred Weapon | bonus action, once a rest: your CHA to hit, for ten rounds |
| Guided Strike, Lucky | ways to swing: +10 to hit for a Channel Divinity, or the die again for one of three luck. Paid only when it changes a miss. Luck also makes a blow at you roll again, when asked |
| Aura of Protection | your CHA on every save of yours, and of friends within 10 ft (`aura`) |
| Indomitable | works by itself: the first save you fail is rolled again, once a long rest |
| Fey Presence | an action, once a rest: foes within 10 ft save on WIS or are frightened for two of their turns |
| Tides of Chaos | costs no action: advantage on your next attack. Your next spell with a price then surges (`_surged`), for good, for ill or for a frog, and the tides are yours again |
| Metamagic | with a spell in hand: Quicken it for 3 mana (bonus action), or Twin it for its price again (a second target, never the same one). Right stick on a pad. `META`, `bends` |
| Hex, Hunter's Mark | bonus action, no save, kept up: a d6 on every hit of yours, spells too for Hex. When the one that has it falls, moving it costs no mana |
| Bardic Inspiration | in a fight it is given like a spell, to a friend or to yourself, within 60 ft. From the College of Valor the die is on the damage too |
| Aura of Courage, Oath of Devotion | no blow frightens you, or a friend within 10 ft of you, while you are up (`fearless`) |
| Preserve Life | an action, for a Channel Divinity: 5 HP a level to whoever within 30 ft is worst hurt, nobody past half (`preserve_life`) |
| Misty Escape | Archfey, level 6, asked for when a blow lands, once a rest: you take it, then stand up to 60 ft off, furthest from them and out of sight if there is such a place, unseen to the end of your next turn (`_to_mist`) |
| Slow Fall | does nothing: no fight has anything to fall from |

- Dice on top of a weapon's are `extras` on the attack (`_add_extras`), so the card's range,
  the roll and a critical all count them. `ways()` lists the swings this hero has right now.
- A gift of blood is not in `features`: ask `GameState.has_trait`, which looks at both.

At level 5 with a friend against an ogre and a bandit, 30 to 137 simulated fights a row, no
spells cast:

| | Without its features | With them |
|---|---|---|
| Rogue | 28% | 54% |
| Barbarian | 73% | 100% |
| Druid | 0% | 24%, Circle of the Moon 91% |
| Paladin | 97% | 100% |
| Hunter | 76% | 94% |
| Monk | 12% | 81% spending nothing, 92% on flurries, 97% on stuns |

The same way of playing (every attack used) gives a fighter 78%, 89% on hard blows. At level
9 with a friend against a troll and an ogre: monk 97%, fighter 73%. That is the one to watch.

One ally, level 5, an ogre and a bandit, before and after (about 90 fights each; those marked
* only 20 to 35, so within ten points or so):

| | without | with |
|---|---|---|
| Vengeance, vow | 76% | 90% |
| Devotion, sacred weapon | 76% | 85% |
| Berserker, frenzy | 98% | 100% |
| War cleric swinging a mace, war strike and guided | 7% | 27% |
| Fighter, lucky | 77% | 94% |
| Ranger, Hunter's Mark * | 72% | 85% |
| Warlock, Hex * | 28% | 39% |
| Sorcerer, quickened * | 24% | 60% |
| Sorcerer against three bandits, twinned * | 47% | 78% |

## Height, flanking, doors and orders
Rough: simulated and looked at, not played.

- **High ground.** The field keeps a height for every square (`high`, in steps of 5 ft).
  Ridges climb up to three steps, woods and caves have a rise or two; halls, dungeons,
  streets and shores are flat. `field_layout._rise` puts a ledge wherever the land steps,
  with stretches you can simply walk up. Climbing a ledge costs a step more, dropping off
  one nothing.
- **From above, +2 to hit** (`EDGE`), with any attack roll. The lip of a ledge is half cover
  for whoever stands on it and none for whoever is below.
- **Flanked, +2 to hit:** a melee blow at someone with an able friend of yours straight
  across from you, close, and not an archer. It works against you too. Both bonuses are in
  `forecast`, so the card names them and foes and companions go looking for them.
- **Doors** are in halls and town buildings, about a third of them shut. A shut one stops eyes,
  arrows and blows. Anyone may walk through, which opens it for 10 ft more; you can shut
  or open the one beside you from the panel (5 ft, 10 ft). Foes never shut one.
- **Orders.** Each companion has their own, clicked through in the panel on your turn:
  fights as they like, stays by you (within 10 ft), hits who you hit, holds still. It lasts
  the fight.

On the board, `board_3d.corners` lifts the ground and `battle_grid._cell_at` undoes it for
the cursor; `ui_playthrough` → `_up_the_hill` checks every square of a ridge is where it is
drawn, or is behind a ledge that answers for it. A new rule about height belongs in `Combat.level`. Rules: `self_check` → `_high_ground`.

| Simulated, both sides using all of it | Hilly | Same ground, flat |
|---|---|---|
| Fighter 2 alone, 3 goblins | 92% of 137 | 94% of 142 |
| Fighter 3 alone, 2 bandits | 81% of 138 | 78% of 132 |
| Archer 3 alone, 3 goblins | 88% of 42 | 79% of 34 |
| Rogue 3 and two friends, 3 orcs | 84% of 72 | 85% of 69 |
| Fighter 5 and a friend, 2 ogres and a bandit | 47% of 59 | 52% of 59 |

Height favours neither side. Flanking favours whoever has company: that last fight was
33% before it.

## Getting out of it
Rough: simulated, not played.

- **Every field has a way out.** `field_layout._ways_out` cuts two or three gaps three
  squares wide in the rim of a cave, dungeon, wood or ridge; streets, shores and the yard
  round a building are open anyway. `self_check` finds one from every seat of 84 fields,
  12 squares off as a rule.
- **A foe's nerve** (`lose_heart`, as its turn begins): a WIS save when it is down to a
  quarter of its health, and one when half its side is gone. DC 10; 15 for a coward, who
  asks at the first friend to fall; at advantage while you are nearly down yourself.
  `nerve` in the bestiary is "none" or "low", and an invented foe's is read off its words.
  Undead, machines, orcs and fanatics never run.
- **Routed**, it runs twice its walk a turn for the nearest rim that is not past you,
  strikes nobody, and gives you a free blow as it goes. With no way out it turns and fights.
  Gone, it is worth the same XP as dead. When only runners are left you can let them go.
- **You** run by the link in the panel, as far as your legs go each turn, and are out with a
  step to spare at the rim. Sprint and Dash help; whoever you turn your back on strikes. You
  keep the XP for whoever is already beaten. It replaced "End combat", which was free.
- The narrator's `[[combat-end]]` is ignored while it is only telling a round and a foe is
  still fighting: hearing that one goblin ran, it could send them all home. It still works
  when you talk your way out.

A fighter, 69 to 139 simulated fights a row:

| | Nobody runs | Foes can break |
|---|---|---|
| Level 2 alone, 3 goblins | 86% won, 4.9 rounds | 96%, 3.0 rounds |
| Level 3 alone, 2 bandits | 63%, 6.5 rounds | 83%, 4.6 rounds |
| Level 5 and a friend, 2 ogres and a bandit | 21%, 7.9 rounds | 33%, 7.9 rounds |

Running from a hopeless fight alone (3 orcs, 3 wolves, or 2 ogres and a bandit): at once,
216 of 246 got away; at 70% health 64 of 90; at 40% 88 of 249.

## Cantrips and whole fights
A cantrip gains a die at levels 5, 11 and 17, since foes gain 20% health a level.

Whole fights, 60 each, both sides on `Combat.plan`. A cleric of level 5 and two companions
against an ogre and two bandits: 20% won with weapons alone, 30% with Bless, 28% with Hold
Person, 43% with Hold Person and Healing Word. Alone against two goblins: 95% with a
sword, 100% with Sleep, and Bless does not repay the turn it costs. Fire Bolt alone
against two bandits: 5% before cantrips grew, 31% after; a fighter wins 93%.

Seen once with the real narrator: 13 casts in 14 told as they happened, no sleeper killed.

## Telling it
The narrator keeps no memory between turns. `Composer.fight_text` (in every envelope
while a fight is on) says who stands and who is down, and `fight_turn` wraps what the
dice settled. Measured on the real model: without them 10 turns in 18 told the fight and
only 2 finishing blows in 8, the rest opened on a morning at the market; with them 17 in 17,
and 9 in 9 for the blow that ends it.

**While it happens.** `game._tell_live` hands each line the dice settle to a second, short
question (`Composer.live_beat`), and the answer, one sentence or two, comes up along the
foot of the board and in the tale. It takes 0.5 to 1.1 s on an RX 7900 GRE and nobody
waits for it: play goes on, and lines that pile up are told together. What it hears has no
dice in it (`plain_blow` turns "d20 4 +3 = 7 vs AC 14" into "it misses" and 10 fire damage
into "a deep fire wound"). Shown the numbers it told a blow that landed as one that went
wide; shown its own last sentences whole, it kept a dead foe stumbling about, so it is
only told how not to begin. The full page is kept for a finishing blow and for the end.

## Pace
Measured with both sides playing `Combat.plan`, 30 fights on each of four layouts
against a goblin, a wolf, an ogre and a bandit: the first blow lands in round 1 and a
foe gets its own first blow in round 2 or 3 on average. A big body is seated where it
can walk to you; before that rule 5 ogres in 120 could never reach the hero.

## A round
Clicking a foe walks up to it and strikes, if the preview says so. End turn runs
`_sweep`: each other combatant plans, walks, strikes, with a short pause between.
Whoever beat your initiative acts before you. The narrator tells it as it goes, and
never holds up the round; a killing blow stops the table and gets a page of its own.

Entry is `[[combat-start foes="goblin x3, boss"]]` or the prose fallback. The last foe
falling pays XP and ends it. Companions carry their wounds until a rest.

## Dying, and coming back
At 0 HP you and your companions are dying, and roll a death save each time your turn
comes (`Combat.death_save(id)`): three failures kill, three successes steady you, a 20
gets you up. Beside a dying friend, "steady" in the panel costs your action and rolls
Medicine against 10; companions do it for you and each other when they can get there
unharmed, and healing gets anyone up who is not dead. Foes leave the fallen alone. While
a friend stands, the fight goes on without you. Win it and the dying are seen to; run or
lose, and their saves decide it (`finish(tended)`).

The dead leave the party (`GameState.lay_low`). Until the end of the seventh day a quest
can bring them back: go to the place it names, pay 40 gold a level, and beat what holds
on to them. The buttons for it stand above the box you type in. They come back on half
their health. `rites` in `tables.json` has the keeper, the rite and the guards for each
kind of world. Raise Dead lets you hold it anywhere, Revivify on the day itself. Your own
death is the same quest, on borrowed time: you wake on half your health and can have no
more until it is won. Fall again and it costs two of the days.

When the days run out, the dead are gone. If that is you, the world goes on: "Make a new
hero for this world" starts somebody else at level 1, with a new pack, the friends who are
left and everything as it stood (`GameState.make_way`). One time in three the dead turn
out to have a twin (`TWIN_CHANCE`): the same person in all but name, level, pack and gold
included for your own, taken in or not as you like. A twin's twin is a triplet. The old
hero is remembered under their own name. A permadeath table has none of this: the dead
are gone at once, and your death ends the save.

The dead are in every envelope (`fallen_text`) and the narrator cannot recruit them back.

Measured with `Combat.plan` playing the friends: of 400 left alone 36% died. In fights a
party should win (92-98% won) somebody died in 0-8% of them; against two ogres and a
bandit at level 5 (40% won) in 53%. The guards are set so a fighter wins 83-100% of
those fights on full health and 55-91% on half; a lone level 1 rogue on half wins 32%.

## Alone
Foes have 55, 75, 95 and 115% of their written health at levels 1 to 4, 180% at 5 (when
fighters get a second attack) and 20% more each level (`_foe_pace`); XP makes up for the
softer start. No blow takes the hero from full health to the ground: it leaves 1 HP.

Won, alone against two bandits at arm's length, 200 simulated fights each (* = not run):

| Level | 1 | 2 | 3 | 4 | 5 | 8 |
|---|---|---|---|---|---|---|
| Fighter, before | 54% | 58% | 45% | 56% | 94% | 99% |
| Fighter | 57% | 66% | 74% | 80% | 94% | * |
| Rogue, before | 14% | * | 7% | * | 12% | * |
| Rogue | 62% | * | 71% | 76% | 82% | 94% |

The fighter and the later rogue use hard blows; the earlier rogue did not, and with them
it won 44% at level 3 and 26% at 5. An ogre alone: a fighter wins 51-58% at levels 2 to 4
(27-38% before).

A simulated caster that throws one spell over and over wins 0-50% of these and says nothing
about casters. One that weighs every spell it can pay for each turn, with one new spell a
level, Shield, Sleep, healing, a cleric's mace, and a step back when it is free:

| Level | 1 | 2 | 3 | 4 | 5 | 8 |
|---|---|---|---|---|---|---|
| Wizard (12 to 64 fights) | 62% | 68% | 88% | 100% | 100% | 100% |
| Cleric (18 to 94 fights) | 42% | 48% | 71% | 92% | 100% | 100% |
| Cleric without Spiritual Weapon | | | | 77% | 88% | |

With a friend at level 5 against an ogre and a bandit: cleric 97% (83% without), wizard 97%.

`combat` and `bmap` kinds persist mid-round. A save from the old 16×10 field is
laid again at the new size when it opens.

## Checks
`self_check` → `_battle_rules` (each rule, and 84 seated fields), `_area_spells`,
`_class_features`, `_running_away`, `_high_ground` and `_dying_and_back`.
`ui_playthrough` → `_fight_it_out` (a whole fight by clicking, a Fireball first),
`_run_for_it`, `_up_the_hill` and `_down_and_out` (both die, both are earned back).
Neither says how it looks or whether it is fun.
