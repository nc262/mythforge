#!/usr/bin/env python3
"""A painting of a creature in, a miniature for the battle map out.

    python scripts/sculpt.py goblin path/to/goblin.png [slug path ...]

trellis.cpp (MIT, Vulkan) sculpts it in about 300,000 faces; tools/slim_sculpt.gd then
thins that to what a figure two inches tall needs. The result is
godot/assets3d/sculpts/<slug>.res, named by bestiary slug, which is all the board asks.

The program and its models are not in git: assets-cc0/trellis/ (see SOURCE.md).
One at a time, with the game and the painter closed: it wants most of the card.
"""
import os
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KIT = os.path.join(ROOT, "assets-cc0", "trellis")
OUT = os.path.join(ROOT, "godot", "assets3d", "sculpts")
GODOT = os.environ.get("GODOT") or os.path.expandvars(
    r"%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe"
    r"\Godot_v4.7-stable_win64_console.exe")

BACKWARDS = {"giant-spider"}      # came out facing away: look at every new one from the front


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
        dst = os.path.join(OUT, slug + ".res")
        subprocess.run([GODOT, "--headless", "--log-file", raw + ".slim.log", "--path", os.path.join(ROOT, "godot"),
                        "res://tools/slim_sculpt.tscn", "--", raw, dst] + (["backwards"] if slug in BACKWARDS else []), check=True)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
