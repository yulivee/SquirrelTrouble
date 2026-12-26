local constants = require("scripts.constants")
local feeder = require("scripts.selection.feeder")
local squirrel = require("scripts.selection.squirrel")
local survey = require("scripts.selection.survey")

local selection = {
  feeder = feeder,
  squirrel = squirrel,
  survey = survey
}

local views = {survey, feeder, squirrel}

function selection.reset()
  survey.clear_all()
  feeder.clear_all()
  squirrel.reset()
end

---@param player LuaPlayer?
---@param tick integer
function selection.update_for_player(player, tick)
  if not (player and player.valid) then
    return
  end

  squirrel.refresh(player, tick)

  for _, view in ipairs(views) do
    local entity = view.current(player)
    if entity then
      view.show(player, entity, tick)
    else
      view.clear(player.index)
    end
  end
end

---@param tick integer
function selection.refresh_locked_squirrel_selections(tick)
  squirrel.refresh_locked(tick)
end

---@param tick integer
function selection.refresh_overlays(tick)
  if tick % constants.survey_overlay_refresh_interval ~= 0 then
    return
  end

  for _, view in ipairs(views) do
    view.refresh_all(tick)
  end
end

return selection
