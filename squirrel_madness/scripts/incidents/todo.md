# incidents/ — cleanup TODOs

> Captured after mechanical extraction (181 lines). None of these are required for the move to be correct; each is a follow-up improvement.

## Low value / nice-to-have

### 2. Avoid runtime `require()` — Factorio forbids it
- **Where:** any future edit to `scripts/incidents/module.lua` or related sub-modules
- **Action:** All cross-module requires MUST be top-level (file head), never inside function bodies. If a cycle would form, restructure ownership (move the called function into the caller's module) rather than using a lazy require.
- **Why:** Factorio crashes on the first invocation of a function that contains an inline `require()` with "Require can't be used outside of control.lua parsing." This applies to the upcoming `debug/` extraction as well.

### 4. Move `force_has_technology` gate out of `module.relocate_selected_squirrel`
- **Where:** `scripts/incidents/module.lua:185-188`
- **Action:** Move the technology check into the runtime `on_custom_input` dispatcher (`scripts/runtime.lua:289-290`) so `module.relocate_selected_squirrel` is a pure mechanic that callers can invoke without repeating the guard. Low priority.
- **Why:** The procedural gate mixed into a mechanic function makes the function harder to test in isolation and harder to call from future input paths.

### 5. No internal split needed
- **Where:** `scripts/incidents/module.lua` (181 lines total)
- **Decision:** Below the split threshold. Do not introduce sub-files unless the module grows substantially (e.g. dedicated query/reporting functions added later).
