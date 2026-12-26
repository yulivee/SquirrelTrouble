-- The place of tests/squirrels/scene.lua for the tests of theft and feeder visits. Some tests put a
-- squirrel at its target and run one step. Others run real game ticks and count what was stolen.

local constants = require("scripts.constants")
local cooldowns = require("scripts.squirrels.cooldowns")
local regions = require("scripts.regions.module")
local scene = require("tests.squirrels.scene")
local squirrels = require("scripts.squirrels.module")

local M = {}

M.TICK = constants.squirrel_update_interval * 10000
M.BELT_POSITION = {x = scene.BELT_ORIGIN.x + 8.5, y = scene.BELT_ORIGIN.y + 0.5}

local TICK = M.TICK
local BELT_ORIGIN = scene.BELT_ORIGIN
local spawn_forest = scene.spawn_forest
local surface = scene.surface
local track_entity = scene.track_entity

local player_position ---@type MapPosition
local last_cleanup_tick

local function player()
  return game.players[1]
end

---@param origin MapPosition.struct
---@param radius number
---@return Area
function M.square_area(origin, radius)
  return {
    left_top = {x = origin.x - radius, y = origin.y - radius},
    right_bottom = {x = origin.x + radius, y = origin.y + radius}
  }
end

-- The game loop spawns more squirrels, and they walk out of the area that scene.tear_down clears.
---@param origin MapPosition.struct
local function remove_squirrels_and_stashes(origin)
  local names = {constants.names.stash}
  for name in pairs(constants.squirrel_entity_names) do
    names[#names + 1] = name
  end
  for _, entity in ipairs(surface().find_entities_filtered({area = M.square_area(origin, 64), name = names})) do
    entity.destroy()
  end
end

function M.set_up()
  scene.set_up()
  -- Otherwise a player who comes back to the same region does not make it active again.
  storage.player_region_centers = {}
  player_position = player().position
  last_cleanup_tick = storage.squirrel_last_cleanup_tick
end

function M.tear_down()
  remove_squirrels_and_stashes(BELT_ORIGIN)
  remove_squirrels_and_stashes(scene.CHEST_ORIGIN)
  scene.tear_down()
  player().teleport(player_position, surface())
  storage.squirrel_last_cleanup_tick = last_cleanup_tick
end

-- The player comes near, so that the game loop does not remove the squirrel.
---@return integer squirrel_id
---@return SquirrelRecord record
function M.spawn_squirrel()
  player().teleport({x = BELT_ORIGIN.x - 12, y = BELT_ORIGIN.y}, surface())
  local squirrel_id = squirrels.debug_spawn_squirrel(surface().index, BELT_ORIGIN, TICK)
  local record = storage.squirrels[squirrel_id]
  assert.is_not_nil(record)
  ---@cast squirrel_id -?
  return squirrel_id, record
end

---@param name string
---@param position MapPosition
---@return LuaEntity
function M.place(name, position)
  local entity = track_entity(surface().create_entity({name = name, position = position, force = "player"}))
  assert.is_not_nil(entity)
  ---@cast entity -?
  return entity
end

-- Puts the squirrel at its target. With the next on_tick it does the next step of the theft.
---@param record SquirrelRecord
---@param mode SquirrelMode
---@param target SquirrelTarget?
function M.start_theft(record, mode, target)
  record.mode = mode
  record.intent = "steal"
  record.target = target
  record.action_due_tick = TICK
  record.blocking_until_tick = TICK + constants.squirrel_belt_block_duration
end

---@param record SquirrelRecord
function M.assert_went_home_without_theft(record)
  assert.equal("roam", record.mode)
  assert.is_nil(record.target)
  assert.is_nil(record.carrying)
  assert.is_true(cooldowns.theft_is_available(record, TICK))
end

---@param origin MapPosition.struct
---@param length integer
---@param item_name string
---@param item_count integer
---@return LuaEntity[]
function M.create_belt_line(origin, length, item_name, item_count)
  local belts = {} ---@type LuaEntity[]

  for index = 0, length - 1 do
    local belt = track_entity(surface().create_entity({
      name = "transport-belt",
      position = {x = origin.x + index, y = origin.y},
      direction = defines.direction.east,
      force = game.forces.player
    }))

    belts[#belts + 1] = belt
  end

  for index = 1, item_count do
    local belt = belts[((index - 1) % #belts) + 1]
    local is_left = math.floor((index - 1) / #belts) % 2 == 0
    local line = is_left and defines.transport_line.left_line or defines.transport_line.right_line
    belt.get_transport_line(line).insert_at_back({name = item_name, count = 1})
  end

  return belts
end

---@param belts LuaEntity[]
---@param item_name string
---@return integer
function M.total_belt_item_count(belts, item_name)
  local total = 0

  for _, belt in ipairs(belts) do
    for line_index = 1, 2 do
      local line = belt.get_transport_line(line_index --[[@as defines.transport_line]])
      if line and line.valid then
        for _, entry in ipairs(line.get_contents()) do
          if entry.name == item_name then
            total = total + entry.count
          end
        end
      end
    end
  end

  return total
end

-- Theft tests run in real game ticks, so squirrels decide, walk, arrive and
-- steal through the same loop as in the game.
local THEFT_SCENARIO_TICKS = 60 * 60

---@param on_finished fun()
---@param each_tick fun()?
function M.run_real_ticks(on_finished, each_tick)
  async(THEFT_SCENARIO_TICKS + 60)
  if each_tick then
    on_tick(function()
      each_tick()
    end)
  end
  after_ticks(THEFT_SCENARIO_TICKS, function()
    on_finished()
    done()
  end)
end

---@param trees LuaEntity[]
---@param count integer
function M.fell_trees(trees, count)
  for index = 1, count do
    regions.note_tree_loss(surface().index, trees[index].position, 1, game.tick)
    trees[index].destroy()
  end
end

-- What squirrels hold of an item, in their arms and in their stashes.
---@param origin MapPosition.struct
---@param item_name string
---@return integer
function M.stolen_total(origin, item_name)
  local total = 0
  for squirrel_id in pairs(storage.squirrels) do
    local squirrel = squirrels.snapshot(squirrel_id)
    if squirrel and squirrel.carrying and squirrel.carrying.name == item_name then
      total = total + squirrel.carrying.count
    end
  end
  for _, stash in ipairs(surface().find_entities_filtered({area = M.square_area(origin, 64), name = constants.names.stash})) do
    total = total + stash.get_inventory(defines.inventory.chest).get_item_count(item_name)
  end
  return total
end

-- Watches every theft in real game ticks and checks both cooldowns.
function M.expect_rate_limited_thefts()
  local was_carrying = {}
  local last_theft = {}
  local thefts = 0
  local too_early = {}
  local left_on_belt = 0

  ---@param key string
  ---@param cooldown integer
  local function note_theft(key, cooldown)
    if last_theft[key] and game.tick - last_theft[key] < cooldown then
      too_early[#too_early + 1] = key .. " after " .. (game.tick - last_theft[key]) .. " ticks"
    end
    last_theft[key] = game.tick
  end

  M.run_real_ticks(function()
    assert.is_true(thefts >= 2)
    assert.same({}, too_early)
    assert.equal(0, left_on_belt)
  end, function()
    for squirrel_id in pairs(storage.squirrels) do
      local squirrel = squirrels.snapshot(squirrel_id)
      local carrying = squirrel ~= nil and squirrel.carrying ~= nil
      if carrying and not was_carrying[squirrel_id] then
        thefts = thefts + 1
        note_theft("squirrel " .. squirrel_id, constants.squirrel_action_cooldown)
        note_theft("region " .. squirrel.region_x .. "," .. squirrel.region_y, constants.squirrel_region_action_cooldown)
      end
      was_carrying[squirrel_id] = carrying
      -- A squirrel that gives up a theft must let go of the belt.
      if squirrel and squirrel.mode == "roam" and squirrel.belt_riding then
        left_on_belt = left_on_belt + 1
      end
    end
  end)
end

---@param origin MapPosition.struct
function M.spawn_pressured_pair(origin)
  local trees = spawn_forest(18, origin)
  remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, origin.x, origin.y)
  remote.call(constants.mod_name, "debug_spawn_squirrel", surface().index, origin.x + 2, origin.y + 2)
  player().teleport({x = origin.x - 12, y = origin.y}, surface())
  M.fell_trees(trees, 8)
end

return M
