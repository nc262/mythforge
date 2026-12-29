#!/usr/bin/env python3
"""Paint what the battle board is made of: one sheet of floors, walls and roofs for every world.

    python scripts/paint_ground.py            all that are not there yet, then the sheet
    python scripts/paint_ground.py brick:7    one again, with another seed

Needs the ComfyUI and FLUX.2 klein 4B (Apache-2.0) that paint_foe.py uses. Originals land in
assets-cc0/ground/ (gitignored); the game gets godot/assets3d/battlefield/ground.webp, imported as
an array of COLS x ROWS pictures. The order here is MATS in scenes/combat/board_props.gd.
"""
import os
import sys

import numpy as np
from PIL import Image

import paint_menu

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = os.path.join(ROOT, "assets-cc0", "ground")
OUT = os.path.join(ROOT, "godot", "assets3d", "battlefield", "ground.webp")
COLS, SIZE = 6, 768
LOOK = ("Seamless game texture of %s. Photographed straight on, perfectly flat, filling the whole frame edge to edge, "
        "even overcast light with no cast shadows, realistic, richly detailed, sharp focus. No objects, no plants in pots, "
        "no border, no text.")
MATS = {
    "grass": "short trampled meadow grass seen from directly above, varied greens with a few dry blades, small clover and bare specks of earth",
    "dirt": "packed brown earth path seen from directly above, small pebbles, fine cracks, faint footprints",
    "planks": "old worn oak tavern floorboards seen from directly above, long narrow planks running left to right, visible nails, scratches, dark gaps between them",
    "flagstone": "worn grey castle flagstones seen from directly above, irregular large slabs with dark mortar joints and chipped edges",
    "cobble": "rounded grey and brown cobblestones of an old street seen from directly above, packed closely, dirt in the joints",
    "leaves": "forest floor seen from directly above, fallen brown and dull orange leaves, twigs and dark soil",
    "mud": "wet dark brown mud seen from directly above, ripples and small puddles",
    "snow": "wind-packed white snow seen from directly above, soft ripples and faint blue hollows",
    "sand": "pale golden beach sand seen from directly above, soft wind ripples, a few tiny shells",
    "gravel": "broken grey rubble and gravel seen from directly above, sharp angular stones of mixed sizes",
    "scrub": "dense wild undergrowth seen from directly above, ferns, tall grass and low dark green leaves",
    "deck": "worn dark steel deck plating seen from directly above, square bolted panels, scuffs and scratches",
    "stonewall": "a castle wall of large rough-cut grey stone blocks laid in level courses, pale mortar, weathered",
    "brick": "an old wall of dark red bricks laid in level courses, pale crumbling mortar, soot stains",
    "boards": "a wall of rough weathered brown timber boards running left to right, knots and cracks, iron nails",
    "plaster": "an old cream lime plaster wall, hairline cracks, stains and a few chipped patches",
    "steel": "a wall of grey-blue spaceship hull panels, rivets and thin seams, light wear at the edges",
    "concrete": "a dirty poured concrete wall, faint form lines, water stains and small pits",
    "rock": "a natural cave rock face, rough grey-brown stone, ledges and cracks",
    "slate": "a roof of overlapping dark grey slate tiles laid in level rows, a little moss",
    "clay": "a roof of overlapping weathered terracotta tiles laid in level rows",
    "thatch": "a thatched roof of thick golden brown straw, the straw running up and down",
    "asphalt": "old dark city asphalt seen from directly above, cracks and faint oil stains",
    "crypt": "ancient dark dungeon floor of square stone tiles seen from directly above, cracked, damp and dusty",
}


def seamless(pic: np.ndarray) -> np.ndarray:
    """Cut the picture where its far edge looks most like its near one, a plank or a course of
    bricks further on, and melt the last strip of it into the first."""
    for _ in range(2):      # rows, then the same thing on its side
        n, strip = pic.shape[0], pic.shape[0] // 24
        head = pic[:strip]
        ends = range(int(n * 0.72), n - strip)
        cut = min(ends, key=lambda y: float(((pic[y:y + strip] - head) ** 2).mean()))
        keep = np.linspace(0.0, 1.0, strip)[:, None, None]
        out = pic[:cut].copy()
        out[:strip] = pic[cut:cut + strip] * (1 - keep) + head * keep
        pic = out.transpose(1, 0, 2)
    return pic


def sheet() -> None:
    rows = -(-len(MATS) // COLS)
    out = Image.new("RGB", (COLS * SIZE, rows * SIZE))
    for i, name in enumerate(MATS):
        pic = seamless(np.asarray(Image.open(os.path.join(RAW, name + ".png")).convert("RGB"), dtype=np.float32))
        pic = Image.fromarray(pic.clip(0, 255).astype(np.uint8)).resize((SIZE, SIZE), Image.LANCZOS)
        out.paste(pic, (i % COLS * SIZE, i // COLS * SIZE))
    out.save(OUT, quality=84, method=6)
    print("%s  %dx%d  %.1f MB" % (OUT, *out.size, os.path.getsize(OUT) / 1e6))


if __name__ == "__main__":
    os.makedirs(RAW, exist_ok=True)
    paint_menu.RAW = RAW
    asked = dict((a.split(":") + ["11"])[:2] for a in sys.argv[1:])
    jobs = [(n, LOOK % MATS[n], (SIZE, SIZE), int(asked.get(n, 11))) for n in MATS
            if n in asked or not (asked or os.path.exists(os.path.join(RAW, n + ".png")))]
    if jobs:
        paint_menu.paint(jobs)
    sheet()
