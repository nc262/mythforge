# Terrain — tiles in the cells, walls on the borders

Design for the battle map rewrite (R10). Replaces `Combat.bake_terrain()`, the
colour heuristic that guessed mechanics from a generated painting.

## Why the old model cannot be repaired

The pipeline ran backwards: paint a picture, then infer mechanics from pixels.
Three failures, all structural:

1. **Ambiguity.** A 3×3 colour average cannot tell a snowfield from a stone
   wall — they have nearly the same mean colour. On Fimbulreach the rule
   `avg.s < 0.14 and luma > 0.2` classified *open snow* as impassable.
2. **Coordinate mismatch.** `battle_grid._draw()` draws the painting
   **cover-fit** (scaled to fill, overflow cropped, centred) while
   `bake_terrain()` sampled the **whole image stretched** across 16×10. At the
   measured play size (~1155×370 widget, 1024×1024 map) the player saw only
   source rows ~347–675 while the baker sampled rows 0–1024. The overlay was
   describing part of a painting that was not on screen.
3. **Walls are not cells.** A wall occupies the *border between* two squares.
   A cell-fill model can only approximate it by eating a whole 5 ft square,
   which makes rooms unbuildable and corners meaningless.

Assembling from tiles inverts the pipeline: choose the layout, then render it.
Every cell and every edge knows what it is **because it was placed**. The
heuristic is deleted, not tuned, and the coordinate mismatch cannot exist
because there is no separate painting to align against.

## The one place a colour read is still allowed

The Atlas routes its roads with an A* over a cost grid sampled from the chart
plate, so a road bends around a bay instead of ruling straight across it
(`world_map._ensure_land`). That is this same rejected heuristic, and it is
allowed there for reasons that do **not** generalise back to the board:

- **It decides nothing.** Travel cost, peril and passability come from
  `Rules.ROAD` and `GameState.roads()`. A misread bends a drawn line and cannot
  change what a journey costs. `self_check` asserts the three `travel_*`
  functions never touch a pixel — if that ever fails, the heuristic is back in
  the place that mattered.
- **The coordinates cannot drift.** Failure 2 above was cover-fit drawing against
  stretched sampling. The chart is drawn `draw_texture_rect(art, Rect2(ZERO,
  size))` and sampled the same way. Change either and you must change both.
- **Nothing is impassable.** The worst land is expensive, never solid, so a road
  always exists between two places the engine says you may travel between. An
  unroutable pair would be a pin with no line to it, which reads as a bug.

## The two layers

### Cells — what is *in* the square

| Field | Meaning |
|---|---|
| `role` | tile identity (`snowdrift`, `stone_floor`, `boulder`…) |
| `move` | `1` normal · `2` difficult · `0` impassable |
| `cover` | `none` / `half` / `three_quarters` granted to an occupant |
| `blocks_los` | a pillar or dense thicket fills the square *and* the sight line |
| `hazard` | optional: on-enter or start-of-turn effect |
| `variant` | which painted variant of the role to draw |

### Edges — what is *between* two squares

Stored on the **north** and **west** edge of each cell only, so every border has
exactly one owner, with no duplicates to keep in sync.

Key form: `"x,y,N"` and `"x,y,W"`.

| Kind | Blocks move | Blocks sight | Cover | Note |
|---|---|---|---|---|
| `wall` | yes | yes | — | the common case |
| `low_wall` | no (costs 1 extra) | no | half | vaultable |
| `railing` | no (costs 1 extra) | no | half | |
| `window` | yes | no | three_quarters | shoot through, cannot pass |
| `arrow_slit` | yes | no | three_quarters | |
| `door` | when `closed` | when `closed` | — | stateful; openable, lockable, breakable |
| `curtain` | no | yes | — | the inverse of a window |
| `fence` | no (costs 1 extra) | no | half | |
| `cliff` | one-way | no | — | descend freely, climb costs |
| `breach` | no (costs 1 extra) | no | half | a hole a blast left in a wall, with its rubble |
| `open` | no | no | none | the default; not stored |

### What a wall is made of, and what breaks it

`Combat.wall_stuff` names it: timber where the floor is boards, else what that family of
worlds builds in (`WALL_STUFF`). Doors and fences are timber or steel, a window glass, a
curtain cloth. The board draws the same stuff, so what you see is what you must break.

A wall gives when the damage an area spell **rolled**, times how that kind of damage bites
this stuff (`BITE`: thunder shakes masonry, fire eats timber, acid eats steel), reaches its
toughness (`TOUGH`):

| cloth | glass | timber | brick | stone | concrete | steel |
|---|---|---|---|---|---|---|
| 4 | 6 | 16 | 26 | 32 | 40 | 52 |

- In the outer half of a ball the blast counts for half. So a stronger cast breaks harder
  walls, and a wider one breaks more of them. Near its middle
  a plain Fireball always opens timber, brick two times in three and stone one in four; cast
  two circles up it opens stone three times in four. Shatter, a circle cheaper, opens stone
  one time in three. Steel wants the greatest spells there are.
- A wall, slit or window becomes a `breach`; a door, fence or curtain is gone; a house,
  pillar or rock becomes `rubble`, and a table or crate `debris`. You can walk, see and shoot through all of it.
- Whoever the wall was hiding is caught by what comes through, for half.
- The preview names each material in the blast and its odds of breaking. You may cast an
  area spell with nobody in it if there is something to break.
- Foes' breath and bursts do the same. Poison, psychic, necrotic and radiant harm no wall,
  nor does a spell that stays.

## Mechanics this requires

Replacing "is this cell blocked" with an edge model touches more than movement.
The full list, so none of it is discovered late:

- **`can_step(from, to)`** — destination cell passable **and** the shared edge
  passable **and** unoccupied. Replaces every `terrain_at(c) == "block"` test.
- **Diagonal corner-cutting** — nobody steps or strikes diagonally past a corner that is
  solid on *either* side, be it a wall or a square filled to the ceiling (rock, a house, a
  pillar). The eye is stopped only when both sides are. The board walks a figure along
  `Combat.trails`, never in a straight line.
- **`move_cost(cell, edge)`** — difficult terrain doubles; vaulting a low wall
  or fence adds. Water already doubles today and must keep doing so.
- **`has_los(a, b)`** — a ray that tests **edge crossings**, not cell contents.
  Endpoints exempt: standing in rubble gives you cover, it does not blind you.
- **`cover_between(a, b)`** — 5e's real rule is corner-to-corner: trace from
  each corner of the attacker's square to each corner of the target's. All four
  clear → none. Some blocked → half. Most blocked → three-quarters. This
  replaces today's `in_cover()`, which only asks "am I next to foliage".
- **Adjacency** — "next to" must mean *reachable*, not merely neighbouring. Two
  cells either side of a wall are **not** adjacent: no melee, no opportunity
  attack. Today `adjacent()` is pure Chebyshev distance and would let a hero
  stab through a wall.
- **Opportunity attacks** — follow from the corrected adjacency, free.
- **Pathfinding** — `enemy_approach()` currently steps toward the hero and will
  walk into walls. Needs an edge-aware A*, or it will look stupid immediately.
- **Doors as state** — open/close/lock/break are actions, which means an edge
  can change mid-fight and any cached sight must invalidate.
- **Elevation** (deferred) — high ground and ranged sight over low walls. Noted
  so the schema leaves room; not in the first pass.

## Rendering

The board is a lit 3D table, not a painted plate. `board_3d.gd` renders it once
into a `SubViewport` and again only when something on it changes, so it costs
nothing while the player thinks. `battle_grid.gd` draws the path, health and names
over that picture.

- **The table and the room** (`table_room.gd`): the field is a slab standing on a map, on
  a table with candles, books and dice, in the player's battle room. One square is an inch,
  and everything there keeps to that. Only
  the lamp over the field is bright; walls and table are on light layers of their own.
- **A room for each kind of world** (`room_sets.gd`): a tower, a longhouse, a loft on a corner, a
  starship's bridge, a works, a ship's great cabin, a living room, a library. `KINDS` holds the
  floor plan, the roof, what hangs on each wall, what stands on the floor and what it is all made
  of; what the player chose for walls, wood, cloth or flames goes over that. A made-up world gets
  the one its family has. Every wall of a plan must face the table, or `see` cannot tell when it
  is in the way: the playthrough checks that, and that every model named is there. The walls keep
  their distance from the table whatever the size of the field (`on_floor`).
- **Out of the windows** (`outside.gdshader`): hills, a neon city in the rain, a planet, chimneys, a
  rolling sea, a street, the northern lights, a moor; and the television and the radar. All
  drawn, none painted, and they slide behind the frame as you walk. `Room.move` turns gears and fans.
- **The battle room**: each wall is one node, put away (`see`) when
  the camera looks through it from behind. What hangs there, and the choices for walls, wood,
  cloth, windows and flames, is `scripts/battle_room.gd`: closed lists, won by fighting, kept in
  `user://trophies.json` for the player and not for one hero. `BattleRoom.after` is called once,
  when a fight ends. `scenes/ui/battle_room_view.gd` is the same room with nobody fighting in it.
- **What it is made of** (`assets3d/room`, Poly Haven, CC0): fifteen scanned materials on three sheets
  (colour, bumps, and shade/roughness/metal), drawn by `room_solid.gdshader`, and sixty scanned
  models in metres (x39.37 to inches) that `Props.put("../room/...")` places unpainted. `file#part`
  takes one thing out of a file. `Props.MATS` from `r_blocks` on are those materials, in the order
  of the sheets; `self_check` compares the numbers.
- **Its light**: every flame is a card (`flame.gdshader`) with a lamp in it, and the picture is
  redrawn 30 times a second while it is seen. `_process` stops for `Art.hold`, so the narrator has
  the card to itself, and for Reduce motion. Settings, "Rich light" turns off the bounced light,
  reflections, haze and candle shadows.
- **Walking round**: middle button or Shift with the right one, the right stick, or the buttons
  over the board. The camera is aimed in `_draw`, after the engine has passed on this frame's
  moves, so `aim` pushes its own on at once or the picture is one step behind the names.
- **The camera** has perspective. `on_page` and `under` in `board_3d.gd` are the two ways
  between the table and the page, plain arithmetic, so clicks work headless too. It looks
  down at 29 degrees from the end of the table and 45 close by. A fight opens on the whole
  table and leans in.
- **The board is the whole page.** The log, the panel and the message box float over it;
  `battle_grid.clear` is the part nothing covers, and the fight is kept inside it.
- Measured on an RX 7900 GRE at 1920x1080: about 5 ms of graphics card for a new picture,
  drawn only while something moves.

- **Ground and walls** come off one sheet, `ground.webp`: 24 painted materials
  (`Props.MATS`), made by `scripts/paint_ground.py`. `board_ground.gdshader` draws the
  floor from it at full sharpness, grows wild ground into its neighbour, and adds relief,
  water and the grid. What the board builds itself carries its material in the alpha of
  its vertex colour (`Props.of`), and `board_solid.gdshader` reads it.
- **Objects** are `board_props.gd`. A role is the rule; what stands there is the
  world's: `KIT` maps role and world family to objects, `MODEL` maps an object to
  CC0 models in `assets3d/battlefield/`. A few with no good model are drawn in code.
- **Edges** have a body too. The far wall of a hall stands full height; near walls
  are cut low so nobody is hidden behind one.
- **What a place is cut out of** is `solid` (low dark rock or bulkhead) and `building`
  (houses whose far eave is low, so the alley behind stays in view). Rock and woods are
  drawn two or three squares deep; past that there is only the dark.
- **Figures** are models too. A foe is `assets3d/sculpts/<slug>.res` (`<slug>-cyber.res` in a
  world of that family, named as its painting is), sculpted from
  its painting by `scripts/sculpt.py` (5 to 14 minutes of GPU each, about 2 MB in the game), which first peels off the body it makes under the clothes, or thinning pushes skin through the coat. A person the story named ("Weathered Thug") finds theirs by what they are called: `FOLK` in `board_3d.gd`;
  the hero (`hero_figure.gd`) is a sculpt for the kind of armour they wear, painted with
  blue skin and green hair that `hero_skin.gdshader` swaps for their own, with their weapon
  and shield sculpted apart and put in its fists. No sculpt for that armour, or a hero with
  horns or a tail, and the paper doll stands in. They face their nearest enemy but never
  show you their back, lean back a little so you see faces, topple when they fall, and have
  a lamp of their own. Whoever has no sculpt still stands as a painted card.
- **The camera** shows 32 squares across and glides to whoever's turn it is. Right-drag
  looks around, the wheel zooms, the pad cursor pulls the view along, and an arrow at the
  edge names anyone off the page.
- **The board must not lie.** `self_check` holds every object, in every world, to
  its rule: what blocks sight is tall, and everything stays inside its square.

## The bake — ~1,000 tiles

Roles × worlds × variants, the same shape as the item bake's form × material
grid. **40 roles × 6 worlds × 4 variants = 960**, plus ~60 edge material
swatches ≈ **1,020**.

Four variants per role is the point: a snowfield that repeats one tile reads as
wallpaper.

**Open ground (10)** — grass_short · grass_wild · dirt · sand · snow ·
ice_smooth · stone_floor · wood_floor · cobble · leaf_litter

**Difficult (8)** — mud · scree · snowdrift · undergrowth · shallow_water ·
rubble_field · reeds · bog

**Impassable fills (7)** — boulder · rock_outcrop · chasm · deep_water ·
hazard_pool · dense_thicket · wreck

**Cover objects (7)** — crates · pillar · statue · cart · table · brazier ·
debris_pile

**Features (8)** — stairs_up · stairs_down · bridge · shore_edge · grate ·
well · pit_trap · rune_circle

**Edge materials (10 × 6 worlds)** — stone · timber · ice · brass · low_wall ·
railing · door · window · curtain · cliff

## Layouts

`field_layout.gd` grows a new field for every fight; no two have the same size or
outline. 22 to 67 squares wide, 20 to 48 deep, more ground for more and bigger bodies. A
fight keeps its own `size` beside its `cells`; one saved without it is 24×12.

| Stencil | How it is grown |
|---|---|
| `hall` | a great hall, a hallway, side rooms of different depths, a yard round it |
| `dungeon` | rooms of four shapes cut into `solid`, each joined to the nearest, two loops |
| `cave` | cellular rock, a few chambers, winding ways dug between them |
| `street` | uneven blocks of `building`, alleys (half are dead ends), courtyards, shops to enter |
| `clearing` `ridge` `shore` | open ground eaten into by woods, by crags with ledges, by a noise coastline |

Two promises, both held by `self_check` on 84 fields: nobody can stand anywhere that
is cut off from the rest, and the two sides start 8 or more squares' walk apart with a
way between them. `_scatter` asks `_spare` before it puts anything solid down, and
leaves the squares at a door alone.

The place is read from the room, then the name, then the kind of place
(`Combat.stencil_for`); a name that says nothing gets that world's usual ground.

The narrator does not lay ground: the `[[terrain]]` tag is gone from the engine and
from the prompt. Narration, not adjudication.

## Order of work

1. **Engine model first, no art.** Cells + edges, `can_step`, corner rule,
   `has_los`, `cover_between`, edge-aware adjacency and pathfinding, all under
   `self_check` assertions. The art must serve a spec that is already proven.
2. **Placeholder renderer** — flat colours per role, walls as lines. Confirms
   the map is legible before any GPU time is spent.
3. **One stencil, one world, ~12 roles** — the seam test. Look at it.
4. Full bake across six worlds if the seams hold.
5. Delete `bake_terrain()` and the colour heuristic.
6. **Ship the tiles in the world package**, not the runtime cache.

Steps 1–3 cost no GPU and are where the risk actually lives.

## Where tiles live

`worlds/<world>/art/tiles/<role>-<variant>.png` — 136 per world, beside
`creatures/`, `npc/`, `maps/` and `icons/`, zipped by `scripts/bake_zip.py` and
extracted on first run. The world is implied by the package, so it is not in the
filename. `Compiler.tile_art()` resolves them; `battle_grid` asks the package
first and falls back to the global art cache only for a world compiled at
runtime.

This is not a new idea — it is the rule the project already had, in
`art_cache.gd`: *"the worlds ship pre-baked and runtime art is now reserved for
what the player invents."* The tile system was written against the older
generate-on-demand pattern and had to be brought in line. `art_cache.beast_tex`
carries an RCA for the identical mistake with creatures.

Cost: packages roughly double, ~250 → ~500 MB each, ~3 GB for the six.
Deliberate. If that ever needs to come down, the lever is **WebP q90 inside the
package** — measured 6.5x smaller at identical 1024 resolution — not shrinking
the masters.

**A world id is `world.json`'s `id`, never the display name.** "Saltmarsh Reach"
is `saltmarsh`. Keyed as `saltmarsh-reach`, `WORLD_GROUND` silently fell through
to embervale's default and 136 tiles were baked under a world that does not
exist at runtime. `self_check` now asserts every `WORLD_GROUND` entry names real
roles and that `open` is move-1 — the second half catching `open: "mud"`, which
made 90% of a saltmarsh clearing difficult ground.

## What the bake taught us

Two prompt shapes, not one. Surfaces want *"seamless tileable top-down overhead
texture of X"*. Objects want the opposite — asking for "one boulder, seamless
tileable" returns a pebble field, because the tiling instruction wins and turns
the object into wallpaper.

Objects then failed twice more before working:

- *"a single boulder … no horizon, no sky"* returned a **landscape photograph**,
  mountains and sea included. The negatives sat at the tail and lost to the noun
  at the head. Leading with the camera fixed it: *"top-down orthographic game
  asset sprite, camera directly overhead pointing straight down, single isolated
  X centred on a plain flat dark grey background"*.
- **Tall objects still failed.** A statue came back as a wall plaque with a face;
  a column came back as five scattered blocks; a table came back as decking that
  reads as the `bridge` role. Overhead, a tall thing has no top face worth
  seeing, so the model either tilts it upright or multiplies it to fill the
  square. The squat objects — boulder, brazier, firepit, chasm, crates — had no
  such trouble. **Rule: a top-down object tile must describe something squat or
  fallen.** `pillar`, `statue` and `table` are now toppled.

All three failures reported success in the log. The only thing that told them
apart was opening the PNG — and at 64 px, the cell size that actually ships,
some 1024 px "failures" read fine and one apparent success (`table`) read as the
wrong role entirely. **Judge tiles at cell size, not at bake size.**

## RCA: the pour that could never finish

The full pour ran for hours and stalled at ~434 tiles of 816. It was not slow —
it was producing a tile every 17 s the whole time. It was being eaten.

`art_cache.gd` is an LRU with a 700 MB budget. 816 tiles at ~1.6 MB is ~1.3 GB,
so once the directory hit 700 MB every finished tile evicted an older one. Net
growth went to zero and `has_art()` kept going false for evicted keys, so the
wait loop could never reach 816. It would have run to its 6-hour timeout.

Two things made this hard to see:

- **The obvious metric lied.** Counting files showed +1 in three minutes, which
  reads as "slow GPU". Counting *writes* in the same window showed 10. Growth
  and production are different measurements, and only the second one was true.
- **An early count was wrong in the other direction.** `grep -c '^tile-'` counts
  the `.json` sidecars too, so 782 "tiles" was really 417 PNGs. That inflated
  figure is why the pour looked nearly done when it was barely half.

Collateral: before reaching equilibrium the pour evicted **every other painting
in the game** — hero portraits, battle maps, item art. Eviction deletes the
sidecar as well as the PNG, so regenerated art comes back with a fresh seed and
a different face. That art is not recoverable.

Fix: tiles are a fixed library that must be present all at once, which is the
opposite of what an LRU is for. They now live in `user://tiles/`, outside the
manifest and the budget. That fix is independent of tile size — it works at any
resolution, because tiles no longer count against the budget at all.

Tiles are kept at the model's native 1024, ~1.3 GB for the full set. An earlier
pass downsampled them to 256 ("~3x a grid cell, under 100 MB") and that was a
false economy: disk is the cheapest thing in this stack, a 4K fullscreen cell is
~150 px so the headroom is worth having, and resizing is a one-way door — the
detail only comes back with another GPU pour. The 395 tiles shrunk during that
pass were re-poured at full resolution.
