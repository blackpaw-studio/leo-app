# Per-turn diff + Undo Turn (Mac)

Date: 2026-12-21 · Status: draft · Platforms: **Mac only** (v1). iOS is deferred to the autopilot backlog.

## Goal

Show what an agent changed during each of its recent turns, and let the user undo the newest turn in one click.

## Decisions (Evan, 2026-12-21)

- Mac only for v1. iOS has no diff view today.
- The scope menu lists the last N turns (N = 10). Any of them can be viewed; only the newest not-yet-undone turn can be undone. Undos stack: after undoing turn N, turn N-1 becomes undoable.
- Undo restores **files only**. It never moves HEAD or rewrites commits. The revert shows up as uncommitted changes.

## Split of ownership

- **Daemon (leo repo, owned by the `leo` agent):** takes the snapshots, computes the diffs, performs the undo. It writes its own spec against the contract below.
- **App (this repo):** renders the turns and diffs, and calls the routes. For the diff it reuses its existing git commit-range path on `baseline_commit..end_commit`, which the daemon exposes per turn.

## Daemon contract (what the app relies on)

1. **Snapshots.** At each turn end (Stop / Interrupt / StopFailure), the daemon writes a tree snapshot of tracked plus untracked non-ignored files. It uses a temp index and never touches the user's index or stash, and stores it at `refs/leo/turns/<agent-id>/<seq>`. A best-effort snapshot at the first UserPromptSubmit after idle becomes that turn's baseline, so the user's edits between turns aren't blamed on the agent. The daemon keeps the last 10 turns per agent and prunes older ones.
2. **List turns:** returns, per agent and newest first: seq, prompt preview, start and end time, outcome, files changed, +/−, an `undoable` flag, an `undone` flag, and a `shared` flag. `shared` is set when another agent or a non-isolated dispatch was active in the same workspace during the turn.
3. **Turn commits:** each turn exposes `baseline_commit` and `end_commit` (the snapshot commits, kept reachable by the refs) so the app can diff them with its existing git path. Final routes and JSON: the leo spec `docs/specs/2026-12-21-turn-snapshots.md`.
4. **Undo turn N:** allowed only when N is the newest non-undone turn. It refuses with `drifted` and the list of conflicting paths if any of the turn's paths changed since end(N); it never forces. Before writing, it snapshots the current tree as a pre-undo ref. On success it restores the turn's paths to baseline(N), including deleting files the turn created and recreating files it deleted.
5. **Redo:** restores the pre-undo ref. Available until the agent's next turn starts.
6. **Unsupported:** the routes report `unsupported` with a reason for non-git workspaces, repos with no commits, and harnesses without turn hooks (pi, agy). Ignored files are never captured or touched.
7. Git runs through the daemon's hardened runner (no textconv/extdiff/fsmonitor). The app reaches remote agents through the existing per-host routing.

## App behavior (Mac)

- **Scope menu** (Changes): a "Turns" section under All / Uncommitted, with up to 10 entries labeled with the prompt preview and relative time. It is hidden when the daemon reports `unsupported`.
- **Turn view:** reuses the existing diff UI. A banner shows "Shared workspace: other agents were active during this turn" when `shared` is set. Per-hunk Revert works as it does today.
- **Undo Turn** button in the turn view's header, enabled only when `undoable`. It opens a confirmation listing the file count and paths. On `drifted` it shows the conflicting paths and changes nothing. After an undo the turn is marked "Undone" with a **Redo** button.
- **Refresh:** the turn list refreshes on `agent_turns_changed` (sent after the refs are written), `agent_turn_completed` and working→idle.
- **Unsaved edits:** Undo and Redo refuse up front when any of the turn's paths has unsaved edits in an open tab ("Save or undo your edits first"), as Discard already does.
- **Partial failure:** on `partial`, show the paths that weren't restored and offer Redo.
- **Root:** turn paths resolve against the daemon's `root`, never the Files browser root.
- No iOS changes.

## Out of scope

Undoing older turns out of order, resetting commits, iOS UI, ignored files, a tool-call timeline.

## Testing

- **Daemon:** owned by the leo spec. Covers snapshot correctness (untracked files, deletes, renames), drift refusal, redo, pruning, and the `shared` flag.
- **App (LeoKit):** decode the routes; map turns into scope-menu models; `undoable` gating; drift and unsupported states. Use an injected client, no live daemon.
- **App (Mac):** a scope-menu snapshot test, plus a live E2E against an isolated daemon: run two turns, view each, undo the newest, redo, and check the drift refusal.

## Rollout

The daemon ships first behind a capability flag (`turn_snapshots`). The app hides the feature when the flag is absent, and it ships in the next Mac release with a What's New entry.
