---@meta

-- What `storage` holds depends on the save, so its content has no type here.
-- Without this, EmmyLua guesses the type of each key from the code that writes it.
---@type table<string, any>
storage = {}
