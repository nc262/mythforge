> **Archive.** Kept word for word for its bug histories. Nothing here is open work
> and nobody needs to read it before starting. Search it when an old bug returns.

## PL-5 — SOLVED 2026-08-24, and how

Nine wrong diagnoses over a year, four more disproven in one day. It was never a
leaked signal connection. It was **the only deferred lambda in the codebase**:
`skin.gd:_cap_panel_content` ended with `apply.call_deferred()`, and `apply`
captured `dlg` and `content` — the index-0/index-1 PAIR every report described.
Free the dialog before the next idle and both captures are dead when Godot
rebinds them.

**Why nine people looked straight at it and saw nothing.** `apply` opens with
`if not is_instance_valid(dlg) or not is_instance_valid(content): return`. That
guard reads as correct and is useless here: Godot validates captures when the
Callable is INVOKED, before any body runs. A guard inside the lambda can never
prevent this error. The fix had to move to the call site, into a method taking
the nodes as ARGUMENTS — arguments are checkable, captures are not.

**What found it, after four theories that could not:** elimination by
measurement, in this order.

1. Count every autoload signal's connections at the start and end of a
   playthrough. **None grew** — so the whole "an unowned lambda stays connected
   and later fires" family is false, not merely unproven.
2. Add the root `Window`, which outlives every scene and is not an autoload.
   **Still none.**
3. Therefore the lambda is invoked by something that is NOT a connection.
   `grep` for deferred lambdas returned exactly one line.
4. Build the scenario on purpose: dress five dialogs, free each in the frame it
   was dressed. **10 errors, 10/10 runs, indices alternating 0,1** — the first
   deterministic reproduction in the bug's life. Zero after the fix.

**The lesson worth more than the fix.** Every earlier attempt, mine included,
proposed a mechanism and then looked for agreement. Twenty-plus clean runs were
read as evidence on both sides of every theory. What worked was ruling mechanisms
OUT with a census that could not lie, until only one candidate remained — and
then making it fail on demand before fixing it.

`pl5_probe` stays in the gate. It exists to fail.

