-- Older versions kept the data of deleted surfaces. The game runs this file once per save.
-- When a new surface already has the index of a deleted one, the old data cannot be told apart and stays.

local storage_lib = require("scripts.storage")
local surface_data = require("scripts.surface_data")

storage_lib.ensure()
surface_data.remove_of_missing_surfaces()
