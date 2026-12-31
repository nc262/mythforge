# The one download

A friend downloads `Mythforge-Setup.exe` (544 MB), clicks through, and plays. No terminal,
no account, no Python, no Git.

| File | Role |
|------|------|
| `Mythforge-Setup.iss` | Inno Setup script: the game, the storyteller's runtime, the painter's start script, the licences, and Microsoft's Visual C++ runtime if this PC lacks it |
| `before.txt` | What the player reads before it installs, with the notices the model licences ask for |
| `clean-room/` | Asks every public address, from a container that is signed in to nothing |

The other 20.6 GB is fetched by the game: [`kit.gd`](../godot/autoload/kit.gd), from the list
in [`kit.json`](../godot/data/kit.json). Why: [Creation.md](../godot/docs/Creation.md).

```
Mythforge/
├── Mythforge.exe, libnobodywho….dll, scripts/, licenses/     from Setup
├── baked/                 six worlds            ┐
├── stable-diffusion.cpp/  the painter           │ fetched by the game
└── trellis/               the sculptor          ┘
%APPDATA%\Godot\app_userdata\Mythforge\models\   the storyteller, its memory, the voice
```

## Making a release

1. `pwsh scripts/verify.ps1`, which makes `dist\Mythforge.exe`.
2. `iscc installer\Mythforge-Setup.iss` (Inno Setup 6.5 or 7).
3. Publish `installer\Output\Mythforge-Setup.exe` as the only file.
4. `pwsh installer/clean-room/run.ps1 -Release`.

**A world changed?** Publish the new zip under a new tag and give `kit.json` its address,
size and SHA-256. The six worlds of today live in release `v1.1.0-pre`; deleting that
release breaks every new install. `godot/baked/*.zip` is not in git: rebuild with
`tests/bake_worlds.tscn` and `scripts/bake_zip.py` ([AssetBake.md](../godot/docs/AssetBake.md)).

**Unsigned, on purpose.** A certificate costs a few hundred dollars a year and there is no
revenue, so the [README](../README.md#install--play) explains the SmartScreen warning.

## Trying it on a clean Windows

`pwsh installer/clean-room/sandbox.ps1` opens Windows Sandbox, runs Setup in it like a new
player, cuts the line once, kills the game once, and starts the engines. It downloads
20.6 GB each time. Notes land in `installer/Output/trial/`. `wsb exec` runs more in there.

Done on 2026-12-30, with everything working, storyteller included. **Still not proven:** an
NVIDIA or Intel card, and a card with less than 16 GB.
