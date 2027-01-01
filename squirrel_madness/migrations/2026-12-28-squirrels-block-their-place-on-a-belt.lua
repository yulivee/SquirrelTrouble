-- Squirrels that sit on a belt in this save finish their visit without blocking a place. The game runs this file
-- once per save.

local belt_ops = require("scripts.squirrels.belt")
local storage_lib = require("scripts.storage")

storage_lib.ensure()
belt_ops.end_old_rides()
