# CLAUDE.md: Mythforge

A desktop RPG in Godot 4.7 whose Game Master is a local LLM. No account, no cloud.
Success is *"it feels like a finished game I want to keep playing."*

**One player today; online co-op is planned.** Everyone installs the game, the best
PC hosts, and the others' PCs share the load. Nothing is networked yet, so until it
is: every rule belongs to a character, never to "the hero", and one machine decides.

**The goal right now is in [Roadmap.md](godot/docs/Roadmap.md); the open work is in
[Backlog.md](godot/docs/Backlog.md).** `/next` works a batch of it. Read those two,
then look up the rest only when a task touches it.

## How it fits together

`Mythforge.exe` runs llama.cpp in its own process through the **NobodyWho**
GDExtension (Vulkan, AMD RX 7900 GRE): narrator, campaign memory, quests, world
tick, the forges, speech-to-text. Saves are JSON under `user://`. The one other
process is **stable-diffusion.cpp** on `:8189`, which paints. More in
[Architecture.md](godot/docs/Architecture.md).

**The engine decides, the model narrates.** Dice, HP, gold and time are code. The
model proposes changes through typed `[[tags]]` that the engine can refuse.
Anything it invents fits a closed list the engine owns, worded per world.

## How to work

- **Features are built to be played.** Smallest playable version, look at it, then
  keep, change or cut. Finish and test it properly once it is kept.
- **Bugs are measured before they are fixed.** Name the number, log line or
  screenshot that shows the cause. A fix that does not move it gets reverted.
- **Decide, don't ask.** Research or measure what you do not know. Save questions
  for one list at the end of a batch.
- **If it renders, look at it.** Reading the code has told the wrong story often.

The global "review architecture, security, operations and cost" steps are for
infrastructure. Here they apply only to a new dependency, a download, the
installer, or anything that would leave the PC.

## Checking a change

```
pwsh scripts/verify.ps1          # offline checks, export, Desktop shortcut
pwsh scripts/verify.ps1 -Full    # + the real model; use when a prompt or model call changes
pwsh scripts/verify.ps1 -Audit   # + the windowed body check (~4 min)
```

It refuses to export when red. The Desktop shortcut opens the build it makes, so a
`godot/**` change is not playable until this has run. What each check can and
cannot prove: [Testing.md](godot/docs/Testing.md). Before and after publishing a
release: `pwsh installer/clean-room/run.ps1`.

## Traps that have already cost days

- **Never let one model call both invent and fill in a format.** A grammar
  replaces the sampler in NobodyWho. Write prose first, then copy it into fields.
  Read [LocalLLM-Tuning.md](godot/docs/LocalLLM-Tuning.md) before touching a call.
- **The narrator needs ~5.9 GB of VRAM free when it loads.** With less, part of it
  runs on the CPU until restart: 19.3 s a turn instead of 3.7 s.
- **Never paint while the narrator talks.** Turns climb to 6.1 s. `Art.hold`
  prevents it. The painter takes 5.1 GB and gives it back 20 s after its last
  picture. Numbers in [Performance.md](godot/docs/Performance.md).
- **`--vae-tiling` on every image engine launch,** or an image takes 50 s instead
  of 20 (measured on the old painter). The engine ignores `steps` in a request; set it at launch.
- **Godot's RegEx has no `\uXXXX`.** It compiles and matches nothing. Use the
  literal character.
- **Models are matched by name, not position.** The wrong one fails silently.
- **An image engine you did not start is being supervised,** by pm2 or a logon
  script. Find that before believing a kill worked.
- **Harnesses run by hand need `--log-file`,** or they push the player's own logs
  out of `user://logs`. The gate already passes it.

## Where things go

| | |
|---|---|
| [Roadmap.md](godot/docs/Roadmap.md) | The one current goal, and what done means |
| [Backlog.md](godot/docs/Backlog.md) | Open work only |
| [FutureIdeas.md](godot/docs/FutureIdeas.md) | Ideas, not commitments |
| [Invariants.md](godot/docs/Invariants.md) | Repo-wide rules and their checks. Search it for the system you are changing |
| [troubleshooting.md](docs/troubleshooting.md) | Symptom, cause, fix. Search it when something breaks |
| [DesignSystem.md](godot/docs/DesignSystem.md) | How anything on screen must look |
| [code-style.md](docs/code-style.md) | Code conventions |
| [KnownIssues.md](godot/docs/KnownIssues.md) · [TechnicalDebt.md](godot/docs/TechnicalDebt.md) | Limits that stay · deliberate shortcuts |
