# Acknowledgments

Mythforge stands on a lot of open-source work. This file credits what the game
actually ships or runs against, and notes the licenses.

If you believe something here is mis-attributed or missing, please open an
issue — it will be corrected promptly.

## The engine and the model runtime

- **[Godot Engine](https://godotengine.org)** — the game engine. Copyright ©
  Juan Linietsky, Ariel Manzur and contributors. **MIT License.**

- **[NobodyWho](https://github.com/nobodywho-ooo/nobodywho)** — the GDExtension
  that runs a language model inside the game: chat, embeddings, reranking and
  speech-to-text. **EUPL 1.2**, shipped unchanged; its source is at that address and its
  licence is in [licenses/](licenses/NobodyWho-EUPL-1.2.txt). This is what makes the Game Master, campaign
  memory and voice input local; there is no server behind them.

- **[llama.cpp](https://github.com/ggml-org/llama.cpp)** by Georgi Gerganov and
  contributors — the inference engine underneath NobodyWho, reached here through
  its Vulkan backend. **MIT License.**

- **[stable-diffusion.cpp](https://github.com/leejet/stable-diffusion.cpp)** by
  leejet and contributors — the image engine, run as a separate local process
  serving the OpenAI image API on `127.0.0.1:8189`. **MIT License.**

- **[trellis.cpp](https://github.com/pwilkin/trellis.cpp)** by Piotr Wilkin — turns a
  painting into a 3D figure, one short-lived process per figure. **MIT License.**

## Models on the battlefield

- **[Quaternius](https://quaternius.com)** — barrels, tables, trees, rocks, crates and the
  hero's body and outfits. **CC0.**
- **[Poly Haven](https://polyhaven.com)** — the scanned stone, wood, cloth and furniture of
  the battle room (CC0).
- **[Kenney](https://kenney.nl)** — cars, cannons, gravestones, furniture and street
  objects. **CC0.**

## Music

Every track, its author, licence and source page:
[godot/assets/music/SOURCE.md](godot/assets/music/SOURCE.md). In the game: Settings,
"Music credits".

- **[Kevin MacLeod](https://incompetech.com)** — most of the score. Licensed under
  Creative Commons: By Attribution 4.0, https://creativecommons.org/licenses/by/4.0/
  Changed: silence trimmed, loudness evened out, converted to Ogg Vorbis.
- **[OpenGameArt](https://opengameart.org)** composers, credited by name in the list
  above. **CC0.**

## Start-page art

Painted for the game on a local PC with **FLUX.2 klein 4B** by Black Forest Labs
(Apache-2.0). See [godot/ui/SOURCE.md](godot/ui/SOURCE.md).

## Language, speech and image models

**Built with Llama.** Llama 3.1 is licensed under the Llama 3.1 Community License, Copyright
© Meta Platforms, Inc. All Rights Reserved.

The game fetches these for the player from their public addresses
([godot/data/kit.json](godot/data/kit.json)); their licences come with Setup, in
[licenses/](licenses/). Worth reading if you plan to distribute what you make with them:

| Model | Used for | License |
|---|---|---|
| Meta Llama 3.1 8B Instruct (GGUF) | the narrator | Llama 3.1 Community License |
| nomic-embed-text v1.5 (GGUF) | campaign memory | Apache-2.0 |
| whisper.cpp `ggml-base.en` | voice input | MIT |
| FLUX.2 klein 4B by Black Forest Labs, with its VAE | art | Apache-2.0 |
| Qwen3 4B by Alibaba Cloud (GGUF) | reads the painter its prompt | Apache-2.0 |
| TRELLIS.2 by Microsoft ([GGUF by ilintar](https://huggingface.co/ilintar/trellis2-gguf)) | 3D figures | MIT |
| DINOv3 by Meta, inside the above | shows the sculptor the painting | DINOv3 License |
| BiRefNet by Peng Zheng, inside the above | cuts the creature out of its painting | MIT |

## Python art tooling

`scripts/` holds developer tools for baking world art and fetching the engines —
a player never runs them. They use **requests**/**httpx** (Apache-2.0 /
BSD-3-Clause), **Pillow** (MIT-CMU) and **huggingface_hub** (Apache-2.0).

## History

Mythforge began as a fork of
**[Odysseus](https://github.com/pewdiepie-archdaemon/odysseus)** (Copyright ©
2025 Odysseus Contributors, **MIT License**), a self-hosted AI workspace. None of
that platform still runs — see [NOTICE](NOTICE) — but the license is preserved
because the project's history derives from it.
