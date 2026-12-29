# The battlefield's objects — all CC0

Downloaded 2026-12-28 from opengameart.org. No attribution required, commercial use
fine; each folder keeps the licence it came with. Only the models that
`scenes/combat/board_props.gd` names are here.

| Folder | Pack | By |
|---|---|---|
| `fantasy/` | Fantasy Props MegaKit (standard) | Quaternius |
| `nature/` | Stylized Nature MegaKit (standard) | Quaternius |
| `scifi/` | Sci-Fi Essentials Kit | Quaternius |
| `pirate/` `grave/` `car/` `urban/` `survival/` `home/` | Pirate, Graveyard, Car, Retro Urban, Survival and Furniture kits | Kenney |

The archives are in `assets-cc0/battlefield/` (gitignored, 371 MB).

- Quaternius textures are shrunk from 2048 to 512 px: a barrel is 50-90 px wide on
  the board. Every texture needs `mipmaps/generate=true` or the board shimmers.
- Kenney's toy colours are worn down by `board_prop.gdshader` when they load.
- The plain bush came with red leaves; its `.gltf` now points at the green ones.
- To add a model: drop it in, name it in `MODEL`, run `self_check`.

`ground.webp` is not from a pack: 24 floor, wall and roof materials painted on this PC with
FLUX.2 klein 4B (Apache-2.0) by `scripts/paint_ground.py`, which also cuts them so they tile.
