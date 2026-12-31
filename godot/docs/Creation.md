# Creation: painting and sculpting inside the game

*Researched 2026-12-30. Status: all five steps are in, tried once on a clean Windows (2026-12-30). The player's rule: **one download, and anything
they imagine gets made**: words, paintings and 3D figures, on their own PC.*

## What the player sees

1. **Forge a world.** The story, places, people and creatures appear in a minute, as now.
2. **It is playable at once.** Every creature already stands on the board in 3D, wearing
   the nearest finished figure, tinted and sized for this world.
3. **Then it becomes itself.** Paintings arrive first, then each creature's own sculpt
   replaces its stand-in. A small line says what is being made and how many are left.
4. **The Beast Forge.** Describe a creature, see its painting, *Keep* or *Paint again*;
   then see the sculpt turn on a plinth, *Keep* or *Sculpt again*. The player is the
   judge of a wrong leg, because no cheap automatic check is.

## The parts

| Part | Choice | Licence | Size |
|---|---|---|---|
| Narrator, memory, voice | as today | Llama 3.1 · Apache · MIT | 5.1 GB |
| Painter | stable-diffusion.cpp + **FLUX.2 klein 4B** (Q4) + Qwen3 4B (Q4) + its VAE. Replaces DreamShaper XL (6.9 GB) | MIT · Apache | 5.1 GB |
| Sculptor | trellis.cpp + TRELLIS.2, **light set only** (8 of its 10 files) | MIT · MIT, one part DINOv3 | 7.2 GB |
| Game and six worlds | as today; AT-26 takes 1.3 GB off | | 3.6 GB |
| **Everything** | today it is 15.6 GB | | **about 21 GB** |

- FLUX.2 klein is what already paints every sculpt's picture, in ComfyUI on the
  developer's PC. FLUX.3 klein is newer, but its licence limits commercial use, so no.
- DINOv3 may be shipped if its licence goes with it. It forbids weapons and military use.
- TRELLIS' published files come in half-size versions (5.1 GB instead of 7.2). Try them
  once everything works.

## How it runs

- **Same shape as today's painter.** Both engines are small programs the game starts,
  watches and stops: `services.gd` for the painter, `sculptor.gd` for the sculptor. A crash
  in one cannot take the game down. The sculptor is `trellis-cli`, one process per figure,
  so there is no port to guard and nothing left running between figures.
- **One tenant on the card at a time.** Order: narrator writes, painter paints, sculptor
  sculpts. A sculpt cannot be paused, so it runs only while nobody waits on the
  narrator: in the forges, at the menu, or when the player presses *Finish my world*.
  Starting to play stops the current one and puts it back in the queue.
- **The painter gives its memory back**, 20 s after its last picture (`--weight-residency-ttl`).
- **The engine owns the body, the model owns the words.** `shape_of` reads the creature's
  description and picks the stand-in from a closed list, so the model has no field to get
  wrong. The same shape can pick the pose its picture is painted in. All 79 creatures in
  the worlds forged so far got a body this way, nearly all of them sensible.
- **Making a figure for the game** is `figure_maker.gd`: read the `.glb`, stand it on the
  table, shrink its skin, save `figures/<slug>.res` into the world's package. The light
  figures are small enough to keep whole, so nothing is thinned and no hidden skin shows.
- **Which way it faces** is the sculptor's doing: right for 45 of the first 50 and 4 of 4
  since. Comparing the figure with its painting from 72 sides was built and taken out: it
  turned good ones round as often as it saved bad ones. Animals are stood straight
  (`straighten`). A backward one is the player's to turn, in the Beast Forge.
- **Checked without a person:** only that one readable figure came out. If not, it is painted
  and sculpted again, twice, then keeps the stand-in. Nothing counts legs.
- **Small things that hang loose get lost.** A stag painted with a lantern on each antler came
  back with one small one, and with white patches the painting did not have. The raw sculpt
  already had both faults. *Sculpt again* is the answer for now.
- **The storyteller has to be told.** A world's creatures were never in its instructions, so
  they turned up only by luck. A list of them did nothing: 0 of 6 scenes that wanted a
  monster named one. Now the engine picks one when the player's words want it (`beast_near`)
  and says what happens, last thing before the player's line: 2 of 6 name it, against 0 of 6
  without. Three more seemed to show it or its traces unnamed, judged by eye from the end of
  each reply. Six replies a side, one creature: a direction, not a rate. Quiet lines are
  offered nothing. What the player forged is favoured on half the days.
- **Later, with friends:** a figure is ~2 MB, so the host sends it, and another player's
  PC can do the sculpting.

## Measured on the RX 7900 GRE

One figure, from its picture to the finished `.glb`:

| | High detail (what the shipped figures use) | Light (what the game would use) |
|---|---|---|
| Neon hound | 337 s with clean-up | **92 s** |
| A person, the razor ganger | not timed | **70 s** |
| Taser drone | 715 s | not timed |
| Graphics memory while sculpting | not measured | about 2.1 GB, sampled every second or two, so a short spike could be missed |

The difference is one stage: 258 s against 10 s for the shape. High detail builds 14 million
faces and then crushes them to 60 thousand. Side by side the light ones lose a little
sharpness in faces and small parts. They ran with only the 8 light model files, so the other two need not ship.

A whole world, made by the game itself (Saltmarsh, 7 creatures): **947 s**, 135 s each. The
sculpts took 77 to 200 s, a painting 6 s, finishing about 1 s and no dropped frames. A figure is about 3 MB.

The painter, stable-diffusion.cpp master-1352 with FLUX.2 klein 4B squeezed to Q4 on
loading, asked through the same address the game uses today (`/sdapi/v1/txt2img`):

| | |
|---|---|
| A 1024 x 1024 picture | **5.7 s** (DreamShaper today: about 20 s) |
| A 512 x 512 portrait | 1.6 s |
| Graphics memory while painting | 5.1 GB |
| 13 s after the last picture | **0.2 GB** (`--weight-residency-ttl 8`; today it keeps 6.6 GB) |
| The first picture | 14 s with ready-made Q4 files (71 s when it had to convert full-size ones) |

So eight creatures are about **15 minutes** per world, nearly all of it sculpting. At
about 2 GB the sculptor might even run beside the narrator (5.9 GB) on a big card.
Untested, like every card but this one.

Counting limbs is still the painter's weak spot: a crab asked for six legs and two claws
got neither. Hence *Paint again*.

## One download

`Mythforge-Setup.exe`, 544 MB, carries the game and the storyteller's runtime. The game
opens at once and fetches the other 20.6 GB itself, behind one bar on the title screen
(`autoload/kit.gd`, list in `data/kit.json`).

- **Why the game and not Setup:** the download has to survive a broken line and a closed
  lid. Nothing in Inno Setup's notes says its downloads do. Windows' own `curl` does, and
  the player can play while it runs.
- **In playing order:** storyteller (5.0 GB), then a first world; from there a tale can
  start. Then the other worlds, voice, painter, sculptor.
- **A file that exists is a file that works.** It grows as `.part`, is checked against its
  SHA-256, and only then takes its name. Damaged twice, it is skipped and said so.
- **Every address names one version,** so a file cannot change under us. The six worlds are
  the ones already published with `v1.1.0-pre`: that release must stay up.
- **What the old installer got wrong:** its launcher looked for the game in the wrong
  folder, the storyteller's runtime was never published, and nothing brought Microsoft's
  Visual C++ runtime, which all three engines need. Setup now fetches that one from
  Microsoft when it is missing.
- **Tried on a clean Windows** (Windows Sandbox, this PC's card, 2026-12-30): from a
  double-click to the storyteller's first words with nothing there before. All 20.6 GB came
  in 7 minutes, through one cut line and one killed game. It also showed that the first
  "Begin a new adventure" stood still for half a minute, unpacking six worlds at once; they
  are now unpacked as they arrive (longest standstill 7 ms). Again: `clean-room/sandbox.ps1`.
- **Half-size sculptor files** (5.1 GB instead of 7.2) are published too. Untried.
- **Steam would be simpler:** the same folder as one ordinary 21 GB download. Steam
  allows live AI if the store page says so and describes the guardrails; adult content
  made live is not allowed.
- **Weaker PCs get the same download.** No strong card means stand-ins and the shipped
  paintings, never a missing creature. Which cards manage which part is **unmeasured**;
  the only card tested has 16 GB, and 8 GB is the most common size.

## Order of work

| # | Step | Playable result |
|---|---|---|
| 1 ✓ | The nearest figure for every invented creature, read from its words (`shape_of` in `board_3d.gd`), so the model is asked nothing new | no flat cards in a forged world, on any PC |
| 2 ✓ | FLUX.2 klein in the game's own painter | forged worlds as good-looking as the shipped ones |
| 3 ✓ | The sculptor in the game, with its queue and checks | a forged creature becomes itself in 3D |
| 4 ✓ | The Beast Forge | make a monster on purpose, and judge it |
| 5 ✓ | The one download | a friend with nothing installed can do all of it |

## Sources

[stable-diffusion.cpp server](https://github.com/leejet/stable-diffusion.cpp/blob/master/examples/server/README.md) ·
[its FLUX.2 page](https://github.com/leejet/stable-diffusion.cpp/blob/master/docs/models/flux2.md) ·
[FLUX.2 klein 4B](https://huggingface.co/black-forest-labs/FLUX.2-klein-4B) ·
[klein GGUF](https://huggingface.co/leejet/FLUX.2-klein-4B-GGUF) ·
[Qwen3 4B GGUF](https://huggingface.co/unsloth/Qwen3-4B-GGUF) ·
[trellis.cpp](https://github.com/pwilkin/trellis.cpp) ·
[TRELLIS.2](https://huggingface.co/microsoft/TRELLIS.2-4B) ·
[its GGUF files](https://huggingface.co/ilintar/trellis2-gguf) ·
[DINOv3 licence](https://ai.meta.com/resources/models-and-libraries/dinov3-license) ·
[FLUX.3 licence](https://www.eesel.ai/blog/flux-3-klein) ·
[Inno Setup 6.5](https://jrsoftware.org/files/is6.5-whatsnew.htm) ·
[GitHub release limits](https://docs.github.com/en/repositories/releasing-projects-on-github/about-releases) ·
[Steam and live AI](https://pcgamer.com/valve-updates-its-steam-policy-on-ai-so-it-can-release-the-vast-majority-of-games-that-use-it)
