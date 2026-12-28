---
name: next
description: Work a batch of Mythforge items toward the current goal, building features to be played and fixing bugs with proof, then bring back one list of questions. Use when the user says "next", "/next", "keep going", "continue", "what's next", or asks for the development loop to run itself. Also the body of `/loop /next` for unattended runs.
---

# /next: a batch of work toward the current goal

The goal is a game worth playing again. A batch is **3-5 items**. Do not stop to
ask between them, not even "shall I continue?". Questions are collected and asked
once, at the end.

## 1. Start

- `git worktree list`, and check that no branch other than the known-old `wip/`
  one is ahead of `master`. If one is, say so and stop: its backlog is the real one.
- Read [Roadmap.md](../../../godot/docs/Roadmap.md) for the goal and
  [Backlog.md](../../../godot/docs/Backlog.md) for the rows. Do not read the other
  docs up front. Look up what an item touches when you get to it.
- Sort anything under **From play** into the tables first. If that section is
  empty and features have shipped since the last session, ask for a
  half-hour of play in the end-of-batch list.

## 2. Pick

"Now" rows first, in the order that most helps the goal. Then "Next".

- **At most one item in four is tooling**: tests, gate, docs, refactors. The
  exception is something broken that stops the game being built or played.
- A bug that loses a save, crashes, or blocks play goes ahead of everything.
- If the open rows do not serve the goal, **propose a feature that does** and
  build its rough version. Do not fill the batch with small repairs instead.
- Skip a row waiting on the user. If it has a default, take the default.

## 3. Work it, by kind

### Feature or feel: build it rough, then play it

1. Say in one line what the player will notice.
2. Build the smallest version that can be played, reusing what exists.
3. Look at it. Headless proves it runs, not that it is good.
4. Leave one test for the part that would break silently. No mutation test, no
   invariant row, no write-up. It may be cut tomorrow.
5. Ask **keep, change or cut** in the end-of-batch list. When it is kept, finish
   it: edge cases, every world family, tests for its rules.

"This felt slow" or "I got bored here" is a valid reason to change something. It
needs no number.

### Bug: measure, fix, prove

1. **Name the measurement that shows the cause** before writing a fix. If there
   is none, getting one is the task. Check that the instrument itself runs.
2. Fix the cause. If the number does not move, revert.
3. Leave a test that fails if the bug returns.

**Go further only for lost saves, crashes, model calls, or a bug that has come
back before:** break the fix on purpose and watch the test fail, write the cause
in [troubleshooting.md](../../../docs/troubleshooting.md), and add a row to
[Invariants.md](../../../godot/docs/Invariants.md) if the rule reaches past one file.

After three failed attempts, note what was ruled out in the row and move on.

### Unknowns

Read the code, measure it, or send an outside question to the `researcher` agent.
Do not ask the user something a search can answer.

## 4. Prove and commit, per item

```bash
pwsh scripts/verify.ps1
```

About 35 s, plus the export. Run it with the sandbox disabled, because it writes to
the Desktop. Add `-Full` when a model call or prompt changed, `-Audit` when a body
render changed. A docs-only change needs only `-NoExport`.

One commit per item, saying what changed for the player and what was not checked.
Delete the finished row. **Do not push**; that is asked once, at the end.

If the gate is red for a reason that is not yours, that comes next, ahead of the
batch.

## 5. End of batch: one message

- **What to try:** what is new in the Desktop build and where to find it.
- **Keep, change or cut:** each rough feature.
- **Your calls:** open questions, each with a recommended answer.
- **Push?** the commits, listed.

## What always waits for a yes

- Publishing, pushing, changing a release, or deleting anything in the save folder
- Money, a new dependency, a multi-GB download
- A windowed GPU render, asked once per batch and never alongside another heavy
  job: this machine has frozen doing both
- Killing a process you did not start

Whether something is *good* is also the user's call, but it is not a reason to
stop: build it and ask at the end. Work that needs one of the yeses above is
parked, and the batch carries on with the next item.

Under `/loop /next`, end the loop after one batch and leave the message waiting.
