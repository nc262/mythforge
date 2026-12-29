#!/usr/bin/env python3
"""Paint the start pages: a picture for every button, and the plates every button is struck from.

    python scripts/paint_menu.py            all of them that are not there yet
    python scripts/paint_menu.py hero:7     one again, with another seed

Needs the ComfyUI and FLUX.2 klein 4B (Apache-2.0) that paint_foe.py uses. Originals land in
assets-cc0/menu/ (gitignored); the game gets godot/ui/menu/<name>.webp and godot/ui/plates/<name>.png.

A plate is not a picture. It is only the light and dark of a surface, as see-through white and
black, so Ui can lay it over any world's own colour. See plate_tex in autoload/skin.gd.
"""
import json
import os
import sys
import time
import urllib.parse

from PIL import Image, ImageFilter
import numpy as np

import paint_foe

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = os.path.join(ROOT, "assets-cc0", "menu")
STYLE = ("%s, on the right half of the picture. The left half is quiet deep shadow. Wide cinematic high fantasy oil "
         "painting, candlelit, warm golden light against dark blue-violet shadow, rich visible brushwork, "
         "beautifully detailed. No text, no letters, no writing, no border.")
# A place asked for with a dark left half comes back as half a picture beside a black slab.
SCENE = STYLE.replace("on the right half of the picture. The left half is quiet deep shadow.",
                      "standing right of the middle. One unbroken scene from edge to edge, growing dim towards the left.")
PLACES = ("exit", "hero", "companion", "table", "road")
PICTURES = {
    "begin": "A tavern table set for an adventure seen from close by: an unrolled hand-drawn map, a brass compass, polyhedral dice, a lit candle and a sheathed dagger",
    "forge": "A blacksmith's anvil with a glowing white-hot sword blade on it, hammer resting beside it, sparks flying, a roaring forge fire behind",
    "campaigns": "A war table with rolled parchment scrolls, wax seals, small carved wooden figurines of a knight and a dragon, and a brass lamp",
    "chronicles": "An old library shelf of thick leather-bound tomes with gilded spines, one huge open book on a stand lit by candles",
    "table": "Two pewter mugs and a small lantern on a little round table beside a crackling hearth, two empty armchairs, rain on the window",
    "settings": "A great brass astrolabe and clockwork of engraved rings and gears, glowing softly, on a workbench",
    "exit": "A heavy arched oak door standing half open onto a moonlit snowy night road, a lantern hanging beside it",
    "hero": "A lone armoured adventurer seen from behind, cloak in the wind, sword on the back, standing on a cliff before a sunrise valley with a distant castle",
    "world": "A miniature living world of mountains, forests, rivers and a tiny city floating inside a sphere of golden light above a sorcerer's table",
    "gm": "A dungeon master's place at a table: a tall carved folding screen, many polyhedral dice, a stack of old books, an hourglass and candles, an empty high-backed chair",
    "companion": "Two adventurers seen from behind, a ranger and a dwarf, sitting together at a campfire under huge trees and a starry sky",
    "import": "An open iron-bound treasure chest with a glowing rolled map and a small globe inside it",
    "road": "A winding road through golden hills and old standing stones towards far blue mountains at dawn, a signpost with blank boards",
    "campaign": "A sealed letter with a red wax seal, a quill, an ink pot and a dagger lying across a map of a kingdom, candle burning low",
}
SURFACE = ("Seamless surface texture of %s, photographed straight on from directly above, filling the whole frame edge to "
           "edge, flat even light, no objects, no border, no text.")
PLATES = {
    "steel": "dark brushed steel sheet, fine horizontal brushing running left to right, a few faint scratches",
    "oak": "old dark oak planks, horizontal boards running left to right, deep wood grain, a few small knots",
    "leather": "worn dark brown leather with fine creases and pebbled grain",
    "brass": "old brushed brass sheet, horizontal brushing, faint tarnish and small dents",
    "copper": "hammered copper sheet with a dark patina and soft dents",
    "carbon": "black carbon fibre twill weave, fine diagonal weave",
    "glass": "dark tinted glass panel with faint horizontal scan lines and tiny scratches",
    "stone": "dark slate stone slab, rough chiselled surface with fine cracks",
    "parchment": "aged parchment paper with mottled fibres and faint stains",
}
PLATE_SIZE = (288, 96)


def paint(jobs: list) -> None:
    """[(name, words, (width, height), seed)] -> RAW/<name>.png"""
    sent = []
    for name, words, (w, h), seed in jobs:
        g = paint_foe.graph(words, seed)
        for node in ("blank", "steps"):
            g[node]["inputs"].update(width=w, height=h)
        sent.append((name, json.loads(paint_foe.ask("/prompt", {"prompt": g}))["prompt_id"]))
    for name, job in sent:
        t = time.time()
        while True:
            done = json.loads(paint_foe.ask("/history/" + job)).get(job)
            if done and done["status"]["status_str"] == "error":
                sys.exit("%s: %s" % (name, done["status"]["messages"][-1]))
            if done and done.get("outputs"):
                break
            if time.time() - t > 300:
                sys.exit(name + ": no picture after five minutes")
            time.sleep(0.5)
        pic = done["outputs"]["show"]["images"][0]
        with open(os.path.join(RAW, name + ".png"), "wb") as f:
            f.write(paint_foe.ask("/view?" + urllib.parse.urlencode(pic)))
        print("painted %s in %.0fs" % (name, time.time() - t), flush=True)
    paint_foe.ask("/free", {"unload_models": True, "free_memory": True})


def relief(name: str) -> None:
    """The light and dark of a painted surface: tileable, no colour, white or black at some strength."""
    w, h = PLATE_SIZE
    im = Image.open(os.path.join(RAW, "plate-%s.png" % name)).convert("L").resize((768, 768), Image.LANCZOS)
    a = np.asarray(im, float)
    a -= np.asarray(im.filter(ImageFilter.GaussianBlur(24)), float)       # grain only: a stain would show at every repeat
    a = a[72:, 72:]                                                       # the blur is wrong along the picture's own edge
    o = 48                                                                # the far edge melts into the near one
    k = np.linspace(0, 1, o)
    a = np.concatenate([a[:, :o] * k + a[:, w * 2:w * 2 + o] * (1 - k), a[:, o:w * 2]], axis=1)
    a = np.concatenate([a[:o] * k[:, None] + a[h * 2:h * 2 + o] * (1 - k[:, None]), a[o:h * 2]], axis=0)
    a = np.asarray(Image.fromarray(a.astype(np.float32)).resize((w, h), Image.LANCZOS))
    a = np.clip(a / (a.std() * 3), -1, 1)
    a *= 0.55 if name == "steel" else 1.0        # small words stand on steel
    out = np.zeros((h, w, 4), np.uint8)
    out[..., :3] = np.where(a[..., None] > 0, 255, 0)
    out[..., 3] = np.where(a > 0, a * 50, -a * 105)      # light a little, dark a lot: the ink on top is pale
    Image.fromarray(out).save(os.path.join(ROOT, "godot", "ui", "plates", name + ".png"), optimize=True)


def main(args: list) -> int:
    for d in (RAW, os.path.join(ROOT, "godot", "ui", "menu"), os.path.join(ROOT, "godot", "ui", "plates")):
        os.makedirs(d, exist_ok=True)
    seeds = {a.split(":")[0]: int(a.partition(":")[2] or 1) for a in args}
    todo = [(n, (SCENE if n in PLACES else STYLE) % t, (1024, 592), seeds.get(n, 2 if n in PLACES else 1)) for n, t in PICTURES.items()] \
        + [("plate-" + n, SURFACE % t, (512, 512), seeds.get("plate-" + n, 1)) for n, t in PLATES.items()]
    todo = [j for j in todo if (j[0] in seeds if seeds else not os.path.exists(os.path.join(RAW, j[0] + ".png")))]
    if todo:
        paint(todo)
    for n in PICTURES:
        Image.open(os.path.join(RAW, n + ".png")).convert("RGB").resize((1024, 592), Image.LANCZOS) \
            .save(os.path.join(ROOT, "godot", "ui", "menu", n + ".webp"), quality=84, method=6)
    for n in PLATES:
        relief(n)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
