#!/usr/bin/env python3
"""A painting of a creature in, a miniature for the battle map out.

    python scripts/sculpt.py goblin path/to/goblin.png [slug path ...]

trellis.cpp (MIT, Vulkan) sculpts it in about 300,000 faces; tools/slim_sculpt.gd then
thins that to what a figure two inches tall needs. The result is
godot/assets3d/sculpts/<slug>.res, named by bestiary slug, which is all the board asks.

The program and its models are not in git: assets-cc0/trellis/ (see SOURCE.md).
One at a time, with the game and the painter closed: it wants most of the card.
"""
import json
import os
import subprocess
import sys

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KIT = os.path.join(ROOT, "assets-cc0", "trellis")
OUT = os.path.join(ROOT, "godot", "assets3d", "sculpts")
GODOT = os.environ.get("GODOT") or os.path.expandvars(
    r"%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe"
    r"\Godot_v4.7-stable_win64_console.exe")

TURN = {"giant-spider": 180, "stalker-rig-cyber": 90, "combat-drone-cyber": 180, "horror": 270}      # degrees; came out facing elsewhere: look at every new one from the front


def peel(raw: str, out: str) -> None:
    """Drop every face nobody can see from anywhere. The sculptor makes a whole body under
    the clothes, and thinning pushes the two through each other: skin all over the coat."""
    b = open(raw, "rb").read()
    n = int.from_bytes(b[12:16], "little")
    doc, data = json.loads(b[20:20 + n]), bytearray(b[28 + n:])
    prim = doc["meshes"][0]["primitives"][0]

    def read(i: int, kind, wide: int):
        a = doc["accessors"][i]
        at = doc["bufferViews"][a["bufferView"]].get("byteOffset", 0) + a.get("byteOffset", 0)
        return np.frombuffer(bytes(data[at:at + 4 * a["count"] * (wide if a["type"] == "VEC3" else 1)]), kind).reshape(-1, wide), at
    v, _ = read(prim["attributes"]["POSITION"], np.float32, 3)
    ix = doc["accessors"][prim["indices"]]
    assert ix["componentType"] == 5125, "the sculptor writes 32-bit corners"
    f, at = read(prim["indices"], np.uint32, 3)
    a, c, d = v[f[:, 0]], v[f[:, 1]], v[f[:, 2]]
    turn = np.cross(c - a, d - a)
    area = np.linalg.norm(turn, axis=1) / 2
    size, tall = 640, float(np.ptp(v, axis=0).max())
    # Points sprinkled over every face, thick enough to leave no gap to peep through.
    rng = np.random.default_rng(1)
    who = np.repeat(np.arange(len(f)), np.clip(np.ceil(area * (size / tall) ** 2 * 6), 5, 400).astype(int))
    r = np.sqrt(rng.random((len(who), 1))), rng.random((len(who), 1))
    dots = (a[who] * (1 - r[0]) + c[who] * r[0] * (1 - r[1]) + d[who] * r[0] * r[1] - (v.max(0) + v.min(0)) / 2) / tall
    seen = np.zeros(len(f), int)
    for i in range(48):                 # from all round, evenly
        y = 1 - 2 * (i + 0.5) / 48
        s, t = np.sqrt(1 - y * y), i * 2.39996
        look = np.array([s * np.cos(t), y, s * np.sin(t)])
        side = np.cross(look, [0.0, 1.0, 0.0])
        side /= np.linalg.norm(side)
        px = ((dots @ side + 0.9) / 1.8 * size).astype(int) * size + ((dots @ np.cross(side, look) + 0.9) / 1.8 * size).astype(int)
        near = np.argsort(dots @ look, kind="stable")
        top = np.full(size * size, -1)
        top[px[near]] = who[near]
        won = top[top >= 0]
        seen += np.bincount(won[turn[won] @ look > 0], minlength=len(f))
    keep = seen > 0
    _, same = np.unique(v.round(6), axis=0, return_inverse=True)
    f2 = same.reshape(-1)[f]
    for _ in range(2):                  # and their neighbours, so no pinhole is left
        lit = np.zeros(f2.max() + 1, bool)
        lit[f2[keep].reshape(-1)] = True
        keep = lit[f2].any(axis=1)
    left = f[keep]
    data[at:at + left.nbytes] = left.tobytes()
    ix["count"] = int(left.size)
    j = json.dumps(doc).encode()
    j += b" " * (-len(j) % 4)
    with open(out, "wb") as o:
        o.write(b"glTF" + (2).to_bytes(4, "little") + (28 + len(j) + len(data)).to_bytes(4, "little")
                + len(j).to_bytes(4, "little") + b"JSON" + j + len(data).to_bytes(4, "little") + b"BIN\0" + data)
    print("PEEL %d -> %d faces" % (len(f), len(left)))


def main(args: list) -> int:
    if len(args) < 2 or len(args) % 2:
        sys.exit(__doc__)
    os.makedirs(os.path.join(KIT, "out"), exist_ok=True)
    for slug, picture in zip(args[::2], args[1::2]):
        raw = os.path.join(KIT, "out", slug + ".glb")
        if not os.path.exists(raw):
            subprocess.run([os.path.join(KIT, "bin", "trellis-cli.exe"), "-i", picture, "-o", raw,
                            "-m", os.path.join(KIT, "models"), "--res", "1024", "--require-gpu"], check=True)
            if not os.path.exists(raw):      # it prints its help and calls that success
                sys.exit("no sculpt came out for %s" % slug)
        peel(raw, raw + ".peeled.glb")
        dst = os.path.join(OUT, slug + ".res")
        subprocess.run([GODOT, "--headless", "--log-file", raw + ".slim.log", "--path", os.path.join(ROOT, "godot"),
                        "res://tools/slim_sculpt.tscn", "--", raw + ".peeled.glb", dst] + [str(TURN.get(slug, 0))], check=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
