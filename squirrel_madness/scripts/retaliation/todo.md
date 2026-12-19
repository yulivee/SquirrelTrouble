# retaliation/ — cleanup TODOs

> Captured during the mechanical extraction from runtime.lua. None of these are required for the move to be correct; each is a follow-up improvement.

## High value

### 1. Avoid runtime `require()` — Factorio forbids it
- **Where:** any future edit to `scripts/retaliation/module.lua` or its planned sub-modules (`waves.lua`, `feedback.lua`)
- **Action:** All cross-module requires MUST be top-level (file head), never inside function bodies. If a cycle would form, restructure ownership (move the called function into the caller's module) rather than using a lazy require.
- **Why:** Factorio crashes on the first invocation of a function that contains an inline `require()` with "Require can't be used outside of control.lua parsing." This applies to the upcoming `debug/` extraction as well.

## Medium value

### 2. Split module into `waves.lua` and `feedback.lua`
- **Where:** `scripts/retaliation/module.lua` (~510 lines total)
- **Action:** Move wave-scheduling logic (`retaliation_wave_unit_name`, `retaliation_wave_member_count`, `resolve_retaliation_spawner`, `create_retaliation_command`, `launch_retaliation_wave`, `module.process_waves`, ~lines 160-319) into `scripts/retaliation/waves.lua`. Move player-notification and feedback-expiry logic (`module.notify`, `module.notify_relocation`, `module.process_feedback_expiry`, ~lines 321-496) into `scripts/retaliation/feedback.lua`. Keep `module.lua` as a thin aggregator like `scripts/selection/module.lua`.
- **Why:** The file is at the same size threshold where `selection/` was split; the two concerns (wave launching vs. player notifications) have no coupling to each other.

### 4. Annotate `connected_force_players` as intentionally private
- **Where:** `scripts/retaliation/module.lua:92-102`
- **Action:** Add a comment: `-- private: only retaliation uses this; promote to a shared util if a second consumer appears`.
- **Why:** Makes the "leave it here for now" decision visible to the next developer, preventing accidental promotion before it is actually needed.

## Low value / nice-to-have

### 5. Remove `module.storage_feedback()` once the debug remote has a reporting function
- **Where:** `scripts/retaliation/module.lua:568-570`, called by `debug_get_retaliation_feedback` in `scripts/debug/module.lua:401-418`
- **Action:** `module.storage()` is already removed. `module.storage_feedback()` stays because the debug remote reads the raw feedback entries. Give the debug remote a reporting function instead, then delete the accessor.
- **Why:** Raw storage exports bypass encapsulation; they exist only to serve the debug interface and should not outlive that need.
