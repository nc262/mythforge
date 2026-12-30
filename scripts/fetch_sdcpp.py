#!/usr/bin/env python3
"""Fetch stable-diffusion.cpp (Vulkan, Windows) — the image engine.

24 MB download, ~65 MB installed: one native binary that serves the OpenAI
image API directly, so the game POSTs to it with nothing in between.

Vulkan is the point — it needs no vendor SDK and no CUDA shim, so this works the
same on either card.

    python scripts/fetch_sdcpp.py [--dest DIR] [--release TAG]
"""
import argparse
import hashlib
import io
import os
import re
import sys
import urllib.request
import zipfile

REPO = "leejet/stable-diffusion.cpp"
RELEASE = "master-1352-400a530"      # pinned, and this is the fingerprint of its Vulkan zip
SHA256 = "8deed846e8ca3d3aff009f64bbde37b23719b9484e8fd091382640bfecce694a"
# Sibling of the repo, matching where install.ps1 and the launcher look for it.
DEFAULT_DEST = os.path.join(
    os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))),
    "stable-diffusion.cpp")


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dest", default=os.environ.get("SDCPP_DIR", DEFAULT_DEST))
    ap.add_argument("--release", default=RELEASE)
    args = ap.parse_args()

    # An older engine does not know the flags the launcher passes, and would never start.
    note = os.path.join(args.dest, "release.txt")
    have = open(note).read().strip() if os.path.exists(note) else ""
    if have == args.release and os.path.exists(os.path.join(args.dest, "sd-server.exe")):
        print("already installed: %s" % args.dest)
        return

    name = "sd-%s-bin-win-vulkan-x64.zip" % re.sub(r"^master-\d+-", "master-", args.release)
    url = "https://github.com/%s/releases/download/%s/%s" % (REPO, args.release, name)
    print("downloading %s (~24 MB)" % url)
    try:
        raw = urllib.request.urlopen(url, timeout=600).read()
    except Exception as e:
        sys.exit("download failed: %s\nCheck the release tag at "
                 "https://github.com/%s/releases" % (e, REPO))

    if args.release == RELEASE and hashlib.sha256(raw).hexdigest() != SHA256:
        sys.exit("the download is not the file we pinned; nothing was installed")

    os.makedirs(args.dest, exist_ok=True)
    z = zipfile.ZipFile(io.BytesIO(raw))
    z.extractall(args.dest)
    with open(note, "w") as f:
        f.write(args.release)
    print("installed %d files to %s" % (len(z.namelist()), args.dest))
    print("start it with: pwsh scripts/start-image-sdcpp.ps1")


if __name__ == "__main__":
    main()
