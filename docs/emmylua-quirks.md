# EmmyLua Quirks — squirrel_madness

Findings of the type check that make no sense at first, and mistakes that it misses. Both `npm run check:types` and the editor use EmmyLua with the settings in `.emmyrc.json`.

- **Missing fields in a test that passes only some fields of a class:** cast the table, with parentheses: `local record = ({squirrel_id = 1}) --[[@as SquirrelRecord]]`. An argument of a call needs them too. `return {squirrel_id = 1} --[[@as SquirrelRecord]]` needs none.
- **Findings after a function checked an entity:** give that function `---@return_cast entity LuaEntity` next to `---@return boolean?`. Then its caller has an entity after the check. With `TypeGuard` instead, EmmyLua takes every entity for impossible when the check fails, and reports the code after it.
- **Findings about a `local` that only a `before_each` fills:** give it a type, for example `local squirrel ---@type LuaEntity?`.
- **A misspelled field behind an optional field is not found** without a check for `nil` first: `record.target.item_namee` passes, but after `if record.target then` it is a finding.
