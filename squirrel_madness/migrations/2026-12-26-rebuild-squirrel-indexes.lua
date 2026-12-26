-- Adds the squirrels and stashes of saves from before 2026-04-10 to the indexes, and counts the squirrels
-- on their way to each stash. The game runs this file once per save.
-- It cannot leave this to on_configuration_changed: the game does not call that handler because of a Lua migration.

local squirrels = require("scripts.squirrels.module")
local storage_lib = require("scripts.storage")

storage_lib.ensure()
squirrels.rebuild_indexes()
