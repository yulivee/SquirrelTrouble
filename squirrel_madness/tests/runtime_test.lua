-- Behavioral tests for scripts/runtime.lua: each event reaches the subsystems
-- that react to it. The game raises the events where a script can cause them.
-- Tests call a handler directly only for the events that it cannot cause, such
-- as a key press or on_init, and where a test must choose the tick.

local constants = require("scripts.constants")
local feeders = require("scripts.feeders.module")
local habitat = require("scripts.habitat.module")
local player_messages = require("tests.player_messages")
local regions = require("scripts.regions.module")
local runtime = require("scripts.runtime")
local scene = require("tests.scene")
local selection = require("scripts.selection.module")
local squirrels = require("scripts.squirrels.module")
local squirrel_storage = require("scripts.squirrels.storage")
local stash_ops = require("scripts.squirrels.stash")
local variant = require("scripts.squirrels.variant")
local storage_lib = require("scripts.storage")

local ORIGIN = {x = 5200, y = -5200}
-- The starting grove and the relocation reach further than one place. With the corners, the scene clears
-- 128 tiles around ORIGIN.
local PLACES = {
  ORIGIN,
  {x = ORIGIN.x - 64, y = ORIGIN.y - 64},
  {x = ORIGIN.x + 64, y = ORIGIN.y - 64},
  {x = ORIGIN.x - 64, y = ORIGIN.y + 64},
  {x = ORIGIN.x + 64, y = ORIGIN.y + 64}
}
local surface = scene.surface

local saved_position ---@type MapPosition
local saved_spawn_position ---@type MapPosition

---@return LuaPlayer
local function player()
  return game.players[1]
end

---@param dx number
---@param dy number
---@return MapPosition.struct
local function at(dx, dy)
  return {x = ORIGIN.x + dx, y = ORIGIN.y + dy}
end

---@param position MapPosition
---@param radius number
---@return Area
local function area_around(position, radius)
  return {
    left_top = {x = position.x - radius, y = position.y - radius},
    right_bottom = {x = position.x + radius, y = position.y + radius}
  }
end

---@param name string
---@param position MapPosition
---@param options {force: ForceID?, raise_built: boolean?}?
---@return LuaEntity
local function spawn(name, position, options)
  local entity = surface().create_entity({
    name = name,
    position = position,
    force = options and options.force or player().force,
    raise_built = options and options.raise_built or false
  })
  assert.is_not_nil(entity)
  ---@cast entity LuaEntity
  return entity
end

-- The tests pass only the event fields that the handler reads.
---@param event defines.events|string
---@return fun(event: table)
local function handler_of(event)
  local handler = script.get_event_handler(event) ---@type any
  return handler
end

---@param position MapPosition
---@return LuaEntity
---@return integer
local function spawn_squirrel(position)
  local squirrel_id = squirrels.debug_spawn_squirrel(surface().index, position)
  local entity = squirrels.entity_for_squirrel_id(squirrel_id)
  assert.same(position, entity.position)
  ---@cast squirrel_id -?
  ---@cast entity -?
  return entity, squirrel_id
end

---@param position MapPosition
---@return RegionReport
local function report_at(position)
  return regions.get_region_report_at_position(surface(), position, {fresh = true})
end

---@param position MapPosition
---@return Region
local function raw_region(position)
  local coord = regions.position_to_region_coord(position)
  return storage.regions[surface().index][coord.x .. "," .. coord.y]
end

-- Runs action, and returns true when it left the region of ORIGIN dirty.
---@param action fun()
---@return boolean?
local function dirties_region(action)
  report_at(ORIGIN)
  assert.is_false(raw_region(ORIGIN).dirty)
  action()
  return raw_region(ORIGIN).dirty
end

---@generic T
---@param entries table<any, T>
---@return T
local function only_entry(entries)
  assert.equal(1, table_size(entries))
  local _, entry = next(entries)
  ---@cast entry -?
  return entry
end

local function incidents_by_kind()
  local counts = {}
  for _, incident in pairs(storage.squirrel_incidents) do
    counts[incident.kind] = (counts[incident.kind] or 0) + 1
  end
  return counts
end

-- Registers all handlers with a recorder instead of the game. Only this way a
-- test can reach on_init and on_configuration_changed.
---@return {on_init: fun(), on_configuration_changed: fun(), nth_tick: table<integer, fun(event: table)>, events: table<defines.events|string, fun(event: table)>}
local function recorded_handlers()
  local handlers = {events = {}, nth_tick = {}}
  local recorder = {
    on_init = function(handler)
      handlers.on_init = handler
    end,
    on_configuration_changed = function(handler)
      handlers.on_configuration_changed = handler
    end,
    on_nth_tick = function(interval, handler)
      handlers.nth_tick[interval] = handler
    end,
    ---@param event defines.events|string
    ---@param handler function
    on_event = function(event, handler)
      handlers.events[event] = handler
    end
  }
  player_messages.with_global("script", recorder, runtime.register)
  return handlers
end

---@param tick integer
local function run_tick(tick)
  recorded_handlers().events[defines.events.on_tick]({tick = tick})
end

-- Returns the next tick that is a multiple of 60. The feeders (15), the
-- squirrels (20) and the overlays (60) all have work in such a tick.
---@return integer
local function next_busy_tick()
  return math.ceil(game.tick / 60) * 60
end

---@param item_name string
---@param position MapPosition
local function build_as_player(item_name, position)
  local cursor = player().cursor_stack
  assert.is_true(cursor.set_stack({name = item_name, count = 1}))
  player().build_from_cursor({position = position})
  assert.is_false(cursor.valid_for_read)
end

local function add_robots()
  local roboport = spawn("roboport", at(20, 0))
  roboport.energy = roboport.electric_buffer_size
  roboport.get_inventory(defines.inventory.roboport_robot).insert({name = "construction-robot", count = 5})
end

-- Waits until condition() is true, then ends the test with check().
---@param condition fun(): boolean?
---@param check fun()
local function finish_when(condition, check)
  async(3600)
  on_tick(function()
    if condition() then
      check()
      done()
      return false
    end
  end)
end

local function prepare()
  saved_position = player().physical_position
  saved_spawn_position = player().force.get_spawn_position(surface())
  scene.set_up(table.unpack(PLACES))
  player().teleport(ORIGIN, surface())
  player().get_main_inventory().clear()
end

local function restore()
  player().selected = nil
  player().cursor_stack.clear()
  player().get_main_inventory().clear()
  player().force.set_spawn_position(saved_spawn_position, surface())
  player().teleport(saved_position, surface())
  storage_lib.ensure()
  selection.reset()
  squirrels.debug_clear_surface(surface().index)
  for _, tag in ipairs(player().force.find_chart_tags(surface())) do
    tag.destroy()
  end
  scene.tear_down()
end

describe("runtime entity creation", function()
  before_each(prepare)
  after_each(restore)

  it("starts the growth of a sapling that a player plants, and shows the hint once", function()
    local first = at(3, 0)
    local messages = player_messages.during(function()
      build_as_player(constants.names.nut_sapling_item, first)
      build_as_player(constants.names.nut_sapling_item, at(-3, 0))
    end)

    assert.same({"message.squirrel-madness-sapling-planted"}, messages)
    assert.equal(2, table_size(storage.saplings))
    assert.equal(game.tick + constants.nut_sapling_growth_time, storage.saplings[1].mature_tick)
    assert.equal(surface().index, storage.saplings[1].surface_index)
    assert.is_not_nil(surface().find_entity(constants.names.nut_sapling, storage.saplings[1].position))
    assert.equal(2, report_at(ORIGIN).sapling_count)
  end)

  it("tracks a feeder that a player places and says how to use it", function()
    local messages
    assert.is_true(dirties_region(function()
      messages = player_messages.during(function()
        build_as_player(constants.names.feeder, at(3, 0))
      end)
    end))

    assert.same({"message.squirrel-madness-feeder-placed"}, messages)
    local record = only_entry(storage.feeders --[[@as table<integer, FeederRecord>]])
    assert.equal(surface().index, record.surface_index)
    assert.equal(0, record.nut_count)
    assert.is_true(feeders.is_feeder_entity(surface().find_entities_filtered({
      position = record.position, name = constants.feeder_entity_names
    })[1]))
  end)

  it("updates the region and tells the player when a survey station is placed", function()
    local messages
    assert.is_true(dirties_region(function()
      messages = player_messages.during(function()
        build_as_player(constants.names.survey_station, at(4, 0))
      end)
    end))

    assert.same({"message.squirrel-madness-survey-station-placed"}, messages)
    assert.equal(0, table_size(storage.feeders))
  end)

  it("ignores other buildings", function()
    local messages
    assert.is_false(dirties_region(function()
      messages = player_messages.during(function()
        build_as_player("burner-inserter", at(-3, 0))
        build_as_player("wooden-chest", at(3, 0))
      end)
    end))

    assert.same({}, messages)
    assert.equal(0, table_size(storage.feeders))
    assert.equal(0, table_size(storage.saplings))
  end)

  it("tracks what a script builds without a message", function()
    local messages = player_messages.during(function()
      spawn(constants.names.nut_sapling, at(3, 0), {raise_built = true, force = "neutral"})
      spawn(constants.names.feeder, at(-3, 0), {raise_built = true})
      assert.is_true(dirties_region(function()
        spawn(constants.names.survey_station, at(0, 5), {raise_built = true})
      end))
    end)

    assert.same({}, messages)
    assert.equal(1, table_size(storage.saplings))
    assert.equal(1, table_size(storage.feeders))
    assert.is_nil(storage.force_tutorials[player().force.index])
  end)

  it("tracks a feeder that a script revives from its ghost", function()
    local ghost = surface().create_entity({
      name = "entity-ghost",
      inner_name = constants.names.feeder,
      position = at(3, 0),
      force = player().force
    })
    assert.equal(0, table_size(storage.feeders))

    local _, feeder = ghost.revive({raise_revive = true})

    assert.is_not_nil(storage.feeders[feeder.unit_number])
  end)

  it("tracks a feeder that a robot builds", function()
    add_robots()
    spawn("passive-provider-chest", at(16, 0)).insert({name = constants.names.feeder, count = 1})
    surface().create_entity({
      name = "entity-ghost",
      inner_name = constants.names.feeder,
      position = at(10, 0),
      force = player().force
    })

    finish_when(function()
      return surface().count_entities_filtered({
        name = constants.feeder_entity_names, area = area_around(at(10, 0), 1)
      }) == 1
    end, function()
      assert.equal(1, table_size(storage.feeders))
    end)
  end)

  it("ignores an entity that another mod destroyed during the same event", function()
    local feeder = spawn(constants.names.feeder, at(3, 0))
    feeder.destroy()

    handler_of(defines.events.script_raised_built)({entity = feeder})

    assert.equal(0, table_size(storage.feeders))
  end)
end)

describe("runtime entity removal", function()
  before_each(prepare)
  after_each(restore)

  it("stops the growth of a sapling that a player mines, and counts no lost tree", function()
    local sapling = spawn(constants.names.nut_sapling, at(3, 0), {raise_built = true, force = "neutral"})
    assert.equal(1, table_size(storage.saplings))

    assert.is_true(dirties_region(function()
      assert.is_true(player().mine_entity(sapling, true))
    end))

    assert.equal(0, table_size(storage.saplings))
    assert.equal(0, report_at(ORIGIN).recent_tree_loss)
  end)

  it("leaves a picked nut tree when a player mines a nut tree, and shows the hint", function()
    local nut_tree = spawn(constants.names.nut_tree, at(3, 0), {force = "neutral"})
    local position = nut_tree.position
    local mined_tick = game.tick

    local messages = player_messages.during(function()
      assert.is_true(player().mine_entity(nut_tree, true))
    end)

    assert.same({"message.squirrel-madness-nut-tree-harvested"}, messages)
    assert.equal(0, report_at(ORIGIN).recent_tree_loss)
    assert.same({
      {
        surface_index = surface().index,
        position = position,
        name = constants.names.nut_tree_harvested,
        due_tick = mined_tick + 1
      }
    }, storage.pending_entity_replacements)

    finish_when(function()
      return #storage.pending_entity_replacements == 0
    end, function()
      assert.is_not_nil(surface().find_entity(constants.names.nut_tree_harvested, position))
      assert.same(position, only_entry(storage.harvested_nut_trees --[[@as table<integer, TrackedTree>]]).position)
    end)
  end)

  it("leaves a picked nut tree when a robot mines a nut tree, and shows no hint", function()
    add_robots()
    spawn("storage-chest", at(16, 0))
    local nut_tree = spawn(constants.names.nut_tree, at(10, 0), {force = "neutral"})
    nut_tree.order_deconstruction(player().force)

    finish_when(function()
      return not nut_tree.valid and #storage.pending_entity_replacements == 0
    end, function()
      assert.equal(1, table_size(storage.harvested_nut_trees))
      assert.equal(0, report_at(ORIGIN).recent_tree_loss)
      assert.is_nil(storage.force_tutorials[player().force.index])
    end)
  end)

  it("counts a nut tree that dies as a lost tree and does not bring it back", function()
    spawn(constants.names.nut_tree, at(3, 0), {force = "neutral"}).die()

    assert.equal(1, report_at(ORIGIN).recent_tree_loss)
    assert.equal(0, #storage.pending_entity_replacements)
  end)

  it("counts a nut tree that a script destroys as a lost tree and does not bring it back", function()
    spawn(constants.names.nut_tree, at(3, 0), {force = "neutral"}).destroy({raise_destroy = true})

    assert.equal(1, report_at(ORIGIN).recent_tree_loss)
    assert.equal(0, #storage.pending_entity_replacements)
  end)

  it("counts a picked nut tree that a player mines as a lost tree and forgets its regrowth", function()
    spawn(constants.names.nut_tree, at(3, 0), {force = "neutral"})
    assert.is_true(player().mine_entity(assert(surface().find_entity(constants.names.nut_tree, at(3, 0))), true))
    run_tick(game.tick + 1)
    assert.equal(1, table_size(storage.harvested_nut_trees))

    assert.is_true(player().mine_entity(assert(surface().find_entity(constants.names.nut_tree_harvested, at(3, 0))), true))

    assert.equal(0, table_size(storage.harvested_nut_trees))
    assert.equal(1, report_at(ORIGIN).recent_tree_loss)
  end)

  it("keeps the regrowth of a picked nut tree when a player removes ghosts on the same spot", function()
    local tree = spawn(constants.names.nut_tree_harvested, at(3.5, 0.5), {force = "neutral"})
    storage.harvested_nut_trees = {
      {surface_index = surface().index, position = tree.position, mature_tick = game.tick + 1000}
    }

    for ghost_name, inner_name in pairs({["entity-ghost"] = "wooden-chest", ["tile-ghost"] = "concrete"}) do
      local ghost = surface().create_entity({
        name = ghost_name, inner_name = inner_name, position = tree.position, force = player().force
      })
      assert.same(tree.position, ghost.position)
      assert.is_true(player().mine_entity(assert(ghost), true))
      assert.equal(1, table_size(storage.harvested_nut_trees), ghost_name)
    end
  end)

  it("shows the deforestation hint after a player mines three trees", function()
    ---@param dx number
    local function mine_tree(dx)
      assert.is_true(player().mine_entity(spawn("tree-01", at(dx, 0), {force = "neutral"}), true))
    end

    mine_tree(3)
    mine_tree(3)
    assert.is_nil(storage.force_tutorials[player().force.index].deforestation_hint)
    mine_tree(3)

    assert.is_true(storage.force_tutorials[player().force.index].deforestation_hint)
    assert.equal(3, report_at(ORIGIN).recent_tree_loss)
  end)

  it("counts no lost tree and shows no hint for a dead trunk", function()
    local messages = player_messages.during(function()
      assert.is_true(player().mine_entity(spawn("dry-tree", at(3, 0), {force = "neutral"}), true))
    end)

    assert.same({}, messages)
    assert.equal(0, report_at(ORIGIN).recent_tree_loss)
  end)

  it("forgets a feeder that a script destroys", function()
    local feeder = spawn(constants.names.feeder, at(3, 0), {raise_built = true})
    assert.equal(1, table_size(storage.feeders))

    assert.is_true(dirties_region(function()
      feeder.destroy({raise_destroy = true})
    end))

    assert.equal(0, table_size(storage.feeders))
  end)

  it("removes the survey panel when the shown station goes away", function()
    local station = spawn(constants.names.survey_station, at(5, 0))
    local chest = spawn("wooden-chest", at(-5, 0))
    local inserter = spawn("burner-inserter", at(-8, 0))
    selection.survey.show(player(), station, game.tick)

    assert.is_false(dirties_region(function()
      chest.die()
      inserter.die()
    end))
    assert.is_not_nil(selection.survey.state(player().index))

    assert.is_true(dirties_region(function()
      station.die()
    end))
    assert.is_nil(selection.survey.state(player().index))
  end)

  it("reports a kill by the engineer, removes the squirrel panel and lets the region grieve", function()
    local squirrel = spawn_squirrel(at(5, 0))
    selection.squirrel.show(player(), squirrel, game.tick)
    assert.is_not_nil(selection.squirrel.state(player().index))

    squirrel.die(player().force, player().character)

    assert.same({death = 1}, incidents_by_kind())
    assert.equal(player().index, only_entry(storage.squirrel_incidents --[[@as table<integer, Incident>]]).player_index)
    assert.equal(1, report_at(ORIGIN).recent_squirrel_deaths)
    assert.is_nil(selection.squirrel.state(player().index))
    assert.equal(0, table_size(storage.squirrels))
    local coord = regions.position_to_region_coord(at(5, 0))
    assert.equal(
      game.tick + constants.squirrel_grief_duration,
      storage.squirrel_region_activity[surface().index][coord.x .. "," .. coord.y].grief_until_tick
    )
  end)

  it("reports no incident when something other than the engineer kills a squirrel", function()
    local biter = spawn("small-biter", at(-10, 0), {force = "enemy"})
    spawn_squirrel(at(5, 0)).die("enemy", biter)
    local stranger = spawn("character", at(-12, 0))
    spawn_squirrel(at(5, 0)).die(player().force, stranger)
    stranger.destroy()
    spawn_squirrel(at(5, 0)).die()

    assert.same({}, incidents_by_kind())
    assert.equal(0, table_size(storage.squirrels))
  end)

  it("reports no incident when a script removes a squirrel", function()
    spawn_squirrel(at(5, 0)).destroy({raise_destroy = true})

    assert.same({}, incidents_by_kind())
    assert.equal(0, table_size(storage.squirrels))
  end)

  it("keeps the squirrel and lets no region grieve when the squirrel changes its variant", function()
    local _, squirrel_id = spawn_squirrel(at(5, 0))
    local record = storage.squirrels[squirrel_id]
    local coord = regions.position_to_region_coord(at(5, 0))
    local activity = storage.squirrel_region_activity[surface().index][coord.x .. "," .. coord.y]
    local grief_before = activity.grief_until_tick

    local sitting = variant.ensure_entity_variant(record, constants.names.squirrel_sitting)

    assert.equal(record, storage.squirrels[squirrel_id])
    assert.equal(sitting, squirrels.entity_for_squirrel_id(squirrel_id))
    assert.equal(grief_before, activity.grief_until_tick)
    assert.same({}, incidents_by_kind())
  end)

  it("ignores an entity that another mod destroyed during the same event", function()
    local feeder = spawn(constants.names.feeder, at(3, 0), {raise_built = true})
    feeder.destroy()

    handler_of(defines.events.script_raised_destroy)({entity = feeder})

    assert.equal(1, table_size(storage.feeders))
  end)
end)

local TRACKED_NAMES = {
  constants.names.feeder,
  constants.names.steel_feeder,
  constants.names.nut_sapling,
  constants.names.nut_tree_harvested
}

describe("runtime cloned entities", function()
  before_each(prepare)
  after_each(restore)

  -- The ways in which another mod can clone what stands at ORIGIN. Each one clones it to ORIGIN + (12, 0).
  ---@type table<string, fun()>
  local CLONE_METHODS = {
    clone = function()
      for _, entity in ipairs(surface().find_entities_filtered({area = area_around(ORIGIN, 2)})) do
        if entity.type ~= "character" then
          local position = entity.position --[[@as MapPosition.struct]]
          entity.clone({position = {x = position.x + 12, y = position.y}})
        end
      end
    end,
    clone_area = function()
      surface().clone_area({
        source_area = area_around(ORIGIN, 2),
        destination_area = area_around(at(12, 0), 2),
        clone_tiles = false,
        clone_decoratives = false
      })
    end,
    clone_brush = function()
      local tiles = {}
      for dx = -2, 1 do
        for dy = -2, 1 do
          tiles[#tiles + 1] = at(dx, dy)
        end
      end
      surface().clone_brush({
        source_offset = {x = 0, y = 0},
        destination_offset = {x = 12, y = 0},
        source_positions = tiles,
        clone_tiles = false,
        clone_decoratives = false
      })
    end
  }

  before_each(function()
    -- The clone methods would also clone the engineer.
    player().teleport(at(0, 20), surface())
  end)

  ---@param name string
  ---@return LuaEntity
  local function clone_of(name)
    local clone = surface().find_entities_filtered({name = name, area = area_around(at(12, 0), 2)})[1]
    assert.is_not_nil(clone)
    ---@cast clone -?
    return clone
  end

  for method, clone in pairs(CLONE_METHODS) do
    it("tracks a cloned feeder and draws its nuts: " .. method, function()
      local feeder = spawn(constants.names.feeder, at(0.5, 0.5), {raise_built = true})
      feeder.insert({name = constants.names.nut, count = 30})
      feeders.sync_registered()

      local messages = player_messages.during(clone)

      assert.same({}, messages)
      local copy = clone_of(constants.names.feeder)
      local record = storage.feeders[copy.unit_number]
      assert.is_not_nil(record)
      assert.same(copy.position, record.position)
      assert.equal(30, record.nut_count)
      assert.is_true(record.stocked)
      feeders.sync_registered()
      assert.equal(copy, storage.feeders[copy.unit_number].nuts_drawing.target.entity)
      assert.equal(feeder, storage.feeders[feeder.unit_number].nuts_drawing.target.entity)
    end)

    for name, table_name in pairs({
      [constants.names.nut_sapling] = "saplings",
      [constants.names.nut_tree_harvested] = "harvested_nut_trees"
    }) do
      it("lets a clone grow at the same time as its source: " .. name .. ", " .. method, function()
        local source = spawn(name, at(0.5, 0.5), {force = "neutral"})
        storage[table_name] = {
          {surface_index = surface().index, position = source.position, mature_tick = game.tick + 1000}
        }
        storage.next_sapling_id = 2
        storage.next_harvested_nut_tree_id = 2

        clone()

        assert.same({
          {surface_index = surface().index, position = source.position, mature_tick = game.tick + 1000},
          {surface_index = surface().index, position = clone_of(name).position, mature_tick = game.tick + 1000}
        }, storage[table_name])
      end)
    end

    it("tracks a cloned stash with its items: " .. method, function()
      local source = spawn(constants.names.stash, at(0.5, 0.5), {force = "neutral"})
      source.insert({name = "iron-plate", count = 7})

      clone()

      local coord = regions.position_to_region_coord(at(12, 0))
      local stashes = stash_ops.available_region_stashes(surface().index, coord.x, coord.y)
      assert.equal(1, #stashes)
      assert.equal(clone_of(constants.names.stash), stashes[1].entity)
      assert.equal(7, stashes[1].entity.get_item_count("iron-plate"))
    end)

    for _, name in ipairs(constants.squirrel_entity_name_list) do
      it("removes a cloned squirrel and leaves the source as it was: " .. name .. ", " .. method, function()
        local _, squirrel_id = spawn_squirrel(at(0.5, 0.5))
        local record = storage.squirrels[squirrel_id]
        local entity = variant.ensure_entity_variant(record, name)
        record.carrying = {name = "iron-plate", count = 3}
        local coord = regions.position_to_region_coord(ORIGIN)
        local activity = storage.squirrel_region_activity[surface().index][coord.x .. "," .. coord.y]
        local grief_before = activity.grief_until_tick

        clone()

        assert.equal(1, surface().count_entities_filtered({name = constants.squirrel_entity_name_list}))
        assert.is_true(entity.valid)
        assert.equal(entity, squirrels.entity_for_squirrel_id(squirrel_id))
        assert.equal(1, table_size(storage.squirrels))
        assert.same({name = "iron-plate", count = 3}, record.carrying)
        assert.same({}, incidents_by_kind())
        assert.equal(grief_before, activity.grief_until_tick)
        assert.equal(0, surface().count_entities_filtered({
          type = {"item-entity", "corpse"}, area = area_around(ORIGIN, 30)
        }))
      end)
    end
  end

  it("updates the region of a cloned feeder and of a cloned tree", function()
    for _, name in ipairs(TRACKED_NAMES) do
      local source = spawn(name, at(-20.5, 0.5))
      assert.is_true(dirties_region(function()
        source.clone({position = at(5.5, 0.5)})
      end), name)
      source.destroy()
    end
  end)

  it("starts the full growth of a clone when the mod does not know its source", function()
    spawn(constants.names.nut_sapling, at(0.5, 0.5), {force = "neutral"}).clone({position = at(12.5, 0.5)})
    spawn(constants.names.nut_tree_harvested, at(0.5, 4.5), {force = "neutral"}).clone({position = at(12.5, 4.5)})

    assert.equal(
      game.tick + constants.nut_sapling_growth_time,
      only_entry(storage.saplings --[[@as table<integer, TrackedTree>]]).mature_tick
    )
    assert.equal(
      game.tick + constants.nut_tree_harvest_regrowth_time,
      only_entry(storage.harvested_nut_trees --[[@as table<integer, TrackedTree>]]).mature_tick
    )
  end)

  it("lets a cloned sapling and a cloned picked nut tree become nut trees", function()
    spawn(constants.names.nut_sapling, at(0.5, 0.5), {force = "neutral", raise_built = true})
      .clone({position = at(12.5, 0.5)})
    spawn(constants.names.nut_tree_harvested, at(0.5, 4.5), {force = "neutral"}).clone({position = at(12.5, 4.5)})

    habitat.force_mature_all_saplings(game.tick)
    habitat.force_recover_all_harvested_nut_trees(game.tick)

    assert.is_not_nil(surface().find_entity(constants.names.nut_tree, at(12.5, 0.5)))
    assert.is_not_nil(surface().find_entity(constants.names.nut_tree, at(12.5, 4.5)))
  end)

  it("tracks feeders and stashes that are cloned to another surface, but no trees", function()
    local other = scene.create_second_surface(ORIGIN)
    for _, entity in ipairs(other.find_entities_filtered({area = area_around(ORIGIN, 40)})) do
      entity.destroy()
    end
    spawn(constants.names.feeder, at(0.5, 0.5), {raise_built = true})
    spawn(constants.names.nut_sapling, at(4.5, 0.5), {force = "neutral", raise_built = true})
    spawn(constants.names.stash, at(8.5, 0.5), {force = "neutral"})
    spawn_squirrel(at(4.5, 4.5))

    surface().clone_area({
      source_area = area_around(at(5, 5), 8),
      destination_area = area_around(at(5, 5), 8),
      destination_surface = other,
      clone_tiles = false
    })

    local feeder = other.find_entities_filtered({name = constants.names.feeder})[1]
    assert.is_not_nil(feeder)
    ---@cast feeder -?
    assert.equal(other.index, storage.feeders[feeder.unit_number].surface_index)
    assert.equal(2, table_size(storage.feeders))
    -- Like a sapling that is planted there: nut trees grow only on Nauvis.
    assert.equal(1, other.count_entities_filtered({name = constants.names.nut_sapling}))
    assert.equal(surface().index, only_entry(storage.saplings --[[@as table<integer, TrackedTree>]]).surface_index)
    assert.equal(1, table_size(storage.squirrel_stashes[other.index]))
    assert.equal(0, other.count_entities_filtered({name = constants.squirrel_entity_name_list}))
    assert.equal(1, table_size(storage.squirrels))
  end)

  it("gives a clone the growth of its source when it replaces another sapling", function()
    local source = spawn(constants.names.nut_sapling, at(0.5, 0.5), {force = "neutral", raise_built = true})
    local replaced = spawn(constants.names.nut_sapling, at(12.5, 0.5), {force = "neutral", raise_built = true})
    storage.saplings[1].mature_tick = game.tick + 1000

    surface().clone_area({
      source_area = area_around(ORIGIN, 2),
      destination_area = area_around(at(12, 0), 2),
      clear_destination_entities = true,
      clone_tiles = false
    })

    assert.is_false(replaced.valid)
    assert.equal(2, table_size(storage.saplings))
    for _, entry in pairs(storage.saplings --[[@as table<integer, TrackedTree>]]) do
      assert.equal(game.tick + 1000, entry.mature_tick)
    end
    assert.is_true(source.valid)
  end)

  it("ignores a clone that another mod destroyed during the same event", function()
    local source = spawn(constants.names.feeder, at(3, 0))
    local clone = spawn(constants.names.feeder, at(6, 0))
    clone.destroy()

    handler_of(defines.events.on_entity_cloned)({source = source, destination = clone})

    assert.equal(0, table_size(storage.feeders))
  end)

  it("tracks a clone whose source another mod destroyed during the same event", function()
    local source = spawn(constants.names.nut_sapling, at(3, 0), {force = "neutral"})
    local clone = spawn(constants.names.nut_sapling, at(6, 0), {force = "neutral"})
    source.destroy()

    handler_of(defines.events.on_entity_cloned)({source = source, destination = clone})

    assert.same(clone.position, only_entry(storage.saplings --[[@as table<integer, TrackedTree>]]).position)
  end)
end)

describe("runtime teleported entities", function()
  before_each(prepare)
  after_each(restore)

  local FAR = at(70, 0)

  ---@param entity LuaEntity
  ---@param position MapPosition
  local function move(entity, position)
    assert.is_true(entity.teleport(position, nil, true))
  end

  -- Runs action, and returns true when it left both regions dirty.
  ---@param action fun()
  ---@return boolean?
  local function dirties_both_regions(action)
    report_at(FAR)
    assert.is_false(raw_region(FAR).dirty)
    return dirties_region(action) and raw_region(FAR).dirty
  end

  for distance, destination in pairs({["one tile"] = at(4.5, 0.5), ["one region"] = FAR}) do
    it("keeps track of a feeder that moves by " .. distance, function()
      local feeder = spawn(constants.names.feeder, at(3.5, 0.5), {raise_built = true})
      feeder.insert({name = constants.names.nut, count = 30})
      feeders.sync_registered()
      local drawing = storage.feeders[feeder.unit_number].nuts_drawing

      move(feeder, destination)
      feeders.sync_registered()

      local record = only_entry(storage.feeders --[[@as table<integer, FeederRecord>]])
      assert.equal(record, storage.feeders[feeder.unit_number])
      assert.same(feeder.position, record.position)
      assert.equal(drawing, record.nuts_drawing)
      assert.equal(feeder, drawing.target.entity)
      assert.equal(1, #rendering.get_all_objects("squirrel_madness"))

      feeder.get_inventory(defines.inventory.chest).clear()
      feeders.sync_registered()
      assert.is_false(drawing.valid)
    end)
  end

  it("updates the old and the new region of a feeder and of a tree", function()
    for _, name in ipairs(TRACKED_NAMES) do
      local entity = spawn(name, at(3.5, 0.5))
      assert.is_true(dirties_both_regions(function()
        move(entity, FAR)
      end), name)
      entity.destroy()
    end
  end)

  for name, table_name in pairs({
    [constants.names.nut_sapling] = "saplings",
    [constants.names.nut_tree_harvested] = "harvested_nut_trees"
  }) do
    it("keeps the growth of a tree that moves: " .. name, function()
      local tree = spawn(name, at(3.5, 0.5), {force = "neutral"})
      storage[table_name] = {
        {surface_index = surface().index, position = tree.position, mature_tick = game.tick + 1000}
      }

      move(tree, at(9.5, 0.5))

      local entry = only_entry(storage[table_name] --[[@as table<integer, TrackedTree>]])
      assert.same({
        surface_index = surface().index, position = at(9.5, 0.5), mature_tick = game.tick + 1000
      }, entry)
    end)

    it("starts the full growth of a tree that moves when the mod did not know it: " .. name, function()
      move(spawn(name, at(3.5, 0.5), {force = "neutral"}), at(9.5, 0.5))

      local entry = only_entry(storage[table_name] --[[@as table<integer, TrackedTree>]])
      assert.same(at(9.5, 0.5), entry.position)
      assert.is_true(entry.mature_tick >= game.tick + constants.nut_tree_harvest_regrowth_time)
    end)
  end

  it("still knows a stash and a squirrel that move", function()
    local stash = spawn(constants.names.stash, at(3.5, 0.5), {force = "neutral"})
    local stash_id = stash_ops.register_stash(stash, 0, 0)
    local squirrel, squirrel_id = spawn_squirrel(at(5, 5))

    move(stash, at(9.5, 0.5))
    move(squirrel, at(9, 5))

    assert.equal(stash, storage.squirrel_stashes[surface().index][stash_id].entity)
    assert.equal(squirrel, squirrels.entity_for_squirrel_id(squirrel_id))
  end)

  it("ignores an entity that another mod destroyed during the same event", function()
    local feeder = spawn(constants.names.feeder, at(3, 0))
    feeder.destroy()

    handler_of(defines.events.script_raised_teleported)({
      entity = feeder, old_surface_index = surface().index, old_position = at(6, 0)
    })

    assert.equal(0, table_size(storage.feeders))
  end)
end)

describe("runtime event filters", function()
  ---@param event defines.events
  ---@return table<string, true>
  local function names_in_filter(event)
    local names = {}
    for _, filter in ipairs(script.get_event_filter(event) or {}) do
      names[filter.name] = true
    end
    return names
  end

  -- Without a filter, the game calls the handler for every entity in the world.
  it("lets only the damage of squirrels through", function()
    assert.same(constants.squirrel_entity_names, names_in_filter(defines.events.on_entity_damaged))
  end)

  it("lets only the clones of entities with data in storage through", function()
    local expected = {
      [constants.names.nut_sapling] = true,
      [constants.names.nut_tree_harvested] = true,
      [constants.names.feeder] = true,
      [constants.names.steel_feeder] = true,
      [constants.names.stash] = true
    }
    for name in pairs(constants.squirrel_entity_names) do
      expected[name] = true
    end

    assert.same(expected, names_in_filter(defines.events.on_entity_cloned))
  end)
end)

describe("runtime squirrel damage", function()
  before_each(prepare)
  after_each(restore)

  -- The source does the damage, for example a bullet or a car. The cause is
  -- the one behind it.
  ---@param cause LuaEntity?
  ---@param source LuaEntity?
  ---@param amount number?
  local function hurt_by(cause, source, amount)
    local squirrel = spawn_squirrel(at(5, 0))
    squirrel.damage(amount or 1, player().force, "physical", source, cause)
  end

  it("reports rough handling when the engineer is the cause", function()
    hurt_by(player().character, spawn("car", at(-10, 0)))

    local incident = only_entry(storage.squirrel_incidents --[[@as table<integer, Incident>]])
    assert.equal("rough-handling", incident.kind)
    assert.equal(player().index, incident.player_index)
    assert.equal(game.tick, incident.tick)
    assert.same(at(5, 0), incident.position)
  end)

  it("reports rough handling when the engineer is only the source", function()
    hurt_by(spawn("car", at(-10, 0)), player().character)

    assert.same({["rough-handling"] = 1}, incidents_by_kind())
  end)

  for _, name in ipairs(constants.squirrel_entity_name_list) do
    it("reports rough handling of " .. name, function()
      local squirrel = spawn(name, at(5, 0))
      squirrel.damage(1, player().force, "physical", nil, player().character)
      assert.same({["rough-handling"] = 1}, incidents_by_kind())
    end)
  end

  it("reports a deadly hit as a kill only", function()
    hurt_by(player().character, player().character, 10000)

    assert.same({death = 1}, incidents_by_kind())
  end)

  it("reports nothing when the engineer did not do the damage", function()
    local biter = spawn("small-biter", at(-10, 0), {force = "enemy"})
    local car = spawn("car", at(-15, 0))
    hurt_by(nil, nil)
    hurt_by(biter, biter)
    hurt_by(car, car)

    assert.same({}, incidents_by_kind())
  end)
end)

describe("runtime player events", function()
  before_each(prepare)
  after_each(restore)

  ---@param position MapPosition
  local function step_to(position)
    player().teleport(position, surface())
    handler_of(defines.events.on_player_changed_position)({
      player_index = player().index,
      tick = game.tick
    })
  end

  it("lets a squirrel flee when the engineer steps on it", function()
    local _, squirrel_id = spawn_squirrel(at(10, 0))

    step_to(at(10, 0))

    local snapshot = squirrels.snapshot(squirrel_id)
    assert.is_not_nil(snapshot)
    ---@cast snapshot -?
    assert.equal("flee", snapshot.mode)
    assert.equal(player().index, snapshot.feared_player_index)
  end)

  it("reports rough handling when the engineer hurts a squirrel right after a step on it", function()
    local squirrel = spawn_squirrel(at(10, 0))
    step_to(at(10, 0))
    assert.same({}, incidents_by_kind())

    squirrel.damage(1, player().force, "physical", nil, player().character)

    assert.same({["rough-handling"] = 1}, incidents_by_kind())
  end)

  it("shows a feeder's radius while the player selects it", function()
    local feeder = spawn(constants.names.feeder, at(5, 0))
    player().selected = feeder
    assert.equal(feeder.unit_number, selection.feeder.state(player().index).unit_number)

    player().selected = nil
    assert.is_nil(selection.feeder.state(player().index))
  end)

  it("runs the region survey for the survey key", function()
    local handler = handler_of(constants.names.survey_input)
    local messages = player_messages.during(function()
      handler({player_index = player().index, input_name = constants.names.survey_input, tick = game.tick})
    end)

    assert.same({"message.squirrel-madness-forest-surveying-required"}, messages)
  end)

  it("handles the selected squirrel for the relocation key", function()
    local handler = handler_of(constants.names.relocation_input)
    local messages = player_messages.during(function()
      handler({player_index = player().index, input_name = constants.names.relocation_input, tick = game.tick})
    end)

    assert.same({"message.squirrel-madness-relocation-required"}, messages)
  end)
end)

describe("runtime map and research events", function()
  before_each(prepare)
  after_each(restore)

  it("seeds a nut tree and a squirrel in a new forest chunk, once", function()
    local chunk = {x = math.floor(ORIGIN.x / 32), y = math.floor(ORIGIN.y / 32)}
    local area = {
      left_top = {x = chunk.x * 32, y = chunk.y * 32},
      right_bottom = {x = (chunk.x + 1) * 32, y = (chunk.y + 1) * 32}
    }
    player().teleport(at(100, 0), surface())
    for index = 0, 11 do
      spawn("tree-01", {
        x = area.left_top.x + 4 + (index % 4) * 6,
        y = area.left_top.y + 4 + math.floor(index / 4) * 6
      }, {force = "neutral"})
    end
    local event = {surface = surface(), position = chunk, area = area, tick = game.tick}
    local handler = handler_of(defines.events.on_chunk_generated)

    handler(event)

    assert.equal(1, surface().count_entities_filtered({name = constants.names.nut_tree, area = area}))
    assert.equal(1, table_size(storage.squirrels))
    handler(event)
    assert.equal(1, surface().count_entities_filtered({name = constants.names.nut_tree, area = area}))
  end)

  it("seeds the chunks that the game generates, also without prepared storage", function()
    local chunk = {x = 180, y = -165}
    surface().delete_chunk(chunk)
    storage.seeded_chunks = nil

    finish_when(function()
      return not surface().is_chunk_generated(chunk)
    end, function()
      surface().request_to_generate_chunks({x = chunk.x * 32 + 16, y = chunk.y * 32 + 16}, 0)
      surface().force_generate_chunk_requests()

      local seeded_chunks = storage.seeded_chunks ---@type table<integer, table<string, boolean>>?
      assert.is_true(seeded_chunks[surface().index]["180,-165"])
    end)
  end)

  it("remembers that a finished technology showed its hint, also without prepared storage", function()
    local technology = player().force.technologies[constants.technologies.arboriculture]
    local researched = technology.researched
    technology.researched = false
    storage.force_tutorials = nil

    technology.researched = true
    technology.researched = researched

    local tutorials = storage.force_tutorials ---@type table<integer, table<string, boolean>>?
    assert.is_true(tutorials[player().force.index].arboriculture_hint)
  end)
end)

describe("runtime tick", function()
  before_each(prepare)
  after_each(restore)

  it("brings back a mined nut tree when its replacement is due", function()
    storage.pending_entity_replacements = {
      {surface_index = surface().index, position = at(3, 0), name = constants.names.nut_tree_harvested, due_tick = 1000}
    }

    run_tick(999)
    assert.is_nil(surface().find_entity(constants.names.nut_tree_harvested, at(3, 0)))
    run_tick(1000)
    assert.is_not_nil(surface().find_entity(constants.names.nut_tree_harvested, at(3, 0)))
  end)

  it("runs on a save that has no list of replacements yet", function()
    storage.pending_entity_replacements = nil

    run_tick(game.tick)

    assert.equal(22, #storage.region_refresh_queue)
  end)

  it("queues the 25 regions around a player who moved and recomputes three of them per tick", function()
    run_tick(game.tick)
    assert.equal(22, #storage.region_refresh_queue)
    run_tick(game.tick)
    assert.equal(19, #storage.region_refresh_queue)

    player().teleport(at(320, 0), surface())
    run_tick(game.tick)
    assert.equal(41, #storage.region_refresh_queue)
  end)

  it("queues no regions while the player stays in one region", function()
    run_tick(game.tick)
    storage.region_refresh_queue = {}
    storage.region_refresh_enqueued = {}

    run_tick(game.tick)

    assert.equal(0, #storage.region_refresh_queue)
  end)

  it("draws the nuts of a filled feeder only every 15th tick", function()
    local feeder = spawn(constants.names.feeder, at(3.5, 0.5), {raise_built = true})
    feeder.insert({name = constants.names.nut, count = 1})
    local tick = next_busy_tick()

    run_tick(tick + 14)
    assert.is_nil(storage.feeders[feeder.unit_number].nuts_drawing)
    run_tick(tick + 15)

    assert.is_true(storage.feeders[feeder.unit_number].nuts_drawing.valid)
  end)

  it("removes the panel of a station that the player no longer selects", function()
    selection.survey.show(player(), spawn(constants.names.survey_station, at(5, 0)), game.tick)
    player().selected = nil

    run_tick(next_busy_tick())

    assert.is_nil(selection.survey.state(player().index))
  end)

  it("releases the squirrel selection after the player looks away", function()
    local squirrel, squirrel_id = spawn_squirrel(at(5, 0))
    storage.squirrel_selection_locks[player().index] = {
      squirrel_id = squirrel_id,
      squirrel_unit_number = squirrel.unit_number,
      surface_index = surface().index,
      expires_tick = game.tick + 1000,
      next_refresh_tick = game.tick
    }

    run_tick(game.tick)
    assert.is_not_nil(selection.squirrel.lock_state(player().index))
    run_tick(game.tick + 20)
    assert.is_nil(selection.squirrel.lock_state(player().index))
  end)

  it("removes the pin of a squirrel death after its time", function()
    local tag = player().force.add_chart_tag(surface(), {position = ORIGIN, text = "Squirrel death site"})
    storage.squirrel_retaliation_feedback = {
      {
        kind = "death-site-pin",
        player_index = player().index,
        surface_index = surface().index,
        tag = tag,
        expires_tick = 1000
      }
    }

    run_tick(999)
    assert.is_true(tag.valid)
    run_tick(1000)
    assert.is_false(tag.valid)
  end)

  it("starts the retaliation wave three seconds after a kill", function()
    local squirrel = spawn_squirrel(at(5, 0))
    squirrel.die(player().force, player().character)
    local state = only_entry(storage.squirrel_retaliation --[[@as table<string, RetaliationState>]])

    run_tick(game.tick + 179)
    assert.is_nil(state.last_wave)
    run_tick(game.tick + 180)
    assert.equal(game.tick + 180, state.last_wave.launched_tick)
  end)

  it("removes a squirrel that is far away from every player", function()
    local squirrel = spawn_squirrel(at(5, 0))
    player().teleport(at(320, 0), surface())

    run_tick(next_busy_tick())

    assert.is_false(squirrel.valid)
    assert.equal(0, table_size(storage.squirrels))
  end)
end)

describe("runtime periodic refresh", function()
  before_each(prepare)
  after_each(restore)

  local function run_refresh()
    recorded_handlers().nth_tick[600]({tick = game.tick, nth_tick = 600})
  end

  it("grows ready saplings, picked nut trees and mined nut trees", function()
    local ready = game.tick
    local index = surface().index
    spawn(constants.names.nut_sapling, at(3, 0), {force = "neutral"})
    spawn(constants.names.nut_tree_harvested, at(8, 0), {force = "neutral"})
    storage.saplings = {{surface_index = index, position = at(3, 0), mature_tick = ready}}
    storage.harvested_nut_trees = {{surface_index = index, position = at(8, 0), mature_tick = ready}}
    storage.next_harvested_nut_tree_id = 2
    storage.pending_entity_replacements = {
      {surface_index = index, position = at(13, 0), name = constants.names.nut_tree_harvested, due_tick = ready}
    }

    run_refresh()

    assert.is_not_nil(surface().find_entity(constants.names.nut_tree, at(3, 0)))
    assert.is_not_nil(surface().find_entity(constants.names.nut_tree, at(8, 0)))
    assert.is_not_nil(surface().find_entity(constants.names.nut_tree_harvested, at(13, 0)))
  end)

  it("forgets target cooldowns and rough handling that are over", function()
    local handled_tick = game.tick - constants.squirrel_damage_attribution_cooldown
    storage.squirrel_target_cooldowns = {over = game.tick, running = game.tick + 1}
    storage.squirrel_damage_attribution = {over = handled_tick, running = handled_tick + 1}

    run_refresh()

    assert.same({running = game.tick + 1}, storage.squirrel_target_cooldowns)
    assert.same({running = handled_tick + 1}, storage.squirrel_damage_attribution)
  end)

  it("forgets incidents that are older than the retaliation window", function()
    local oldest_tick = game.tick - constants.retaliation_window
    local kept = {incident_id = 2, tick = oldest_tick, surface_index = surface().index}
    storage.squirrel_incidents = {
      [1] = {incident_id = 1, tick = oldest_tick - 1, surface_index = surface().index},
      [2] = kept
    }

    run_refresh()

    assert.same({kept}, remote.call(constants.mod_name, "debug_get_squirrel_incidents", surface().index))
  end)

  it("forgets old region events far from every player and keeps the recent ones", function()
    local windows = {
      tree_loss_events = constants.recent_tree_loss_window,
      squirrel_death_events = constants.squirrel_conflict_window,
      rough_handling_events = constants.squirrel_conflict_window,
      relocation_events = constants.squirrel_conflict_window
    }
    local note = {
      tree_loss_events = regions.note_tree_loss,
      squirrel_death_events = regions.note_squirrel_death,
      rough_handling_events = regions.note_rough_handling,
      relocation_events = regions.note_successful_relocation
    }
    local far = at(3000, 0)
    local region ---@type Region
    for field_name, window in pairs(windows) do
      note[field_name](surface().index, far, 1, game.tick - window - 1)
      region = note[field_name](surface().index, far, 1, game.tick - window)
    end

    run_refresh()

    for field_name, window in pairs(windows) do
      assert.same({{tick = game.tick - window, amount = 1}}, region[field_name], field_name)
    end
    assert.is_true(region.dirty)
  end)

  it("forgets the count of a belt without a squirrel", function()
    storage.squirrel_belt_block_counts = {["1"] = 1}

    run_refresh()

    assert.same({}, storage.squirrel_belt_block_counts)
  end)

  it("queues the regions again although the player did not move", function()
    run_refresh()
    storage.region_refresh_queue = {}
    storage.region_refresh_enqueued = {}

    run_refresh()

    assert.equal(25, #storage.region_refresh_queue)
  end)

  it("sets up storage that is missing", function()
    storage.saplings = nil

    run_refresh()

    assert.same({}, storage.saplings)
  end)
end)

describe("runtime start of a game or a new mod version", function()
  before_each(prepare)
  after_each(restore)

  -- A selected feeder with nuts that the mod does not track yet, and storage
  -- without a key that the setup adds.
  local function prepare_untracked_world()
    local feeder = spawn(constants.names.feeder, at(-5.5, 0.5))
    feeder.insert({name = constants.names.nut, count = 20})
    selection.feeder.show(player(), feeder, game.tick)
    storage.squirrel_incidents = nil
  end

  local function check_tracked_world()
    assert.is_nil(selection.feeder.state(player().index))
    assert.same({}, storage.squirrel_incidents)
    local feeder = surface().find_entity(constants.names.feeder, at(-5.5, 0.5))
    assert.equal(20, storage.feeders[feeder.unit_number].nut_count)
  end

  it("plants the starting grove, tracks the feeders and recomputes three regions at the start of a game", function()
    prepare_untracked_world()
    player().force.set_spawn_position(ORIGIN, surface())

    recorded_handlers().on_init()

    check_tracked_world()
    assert.equal(constants.starting_grove_target, surface().count_entities_filtered({
      name = constants.names.nut_tree,
      area = area_around(ORIGIN, constants.starting_grove_radius)
    }))
    assert.equal(22, #storage.region_refresh_queue)
  end)

  it("tracks the feeders, calms panicked squirrels and queues all regions for a new mod version", function()
    prepare_untracked_world()
    local squirrel, squirrel_id = spawn_squirrel(at(0, 10))
    squirrel.destroy()
    storage.squirrels[squirrel_id].entity = spawn(constants.names.squirrel_panicked, at(0, 10))
    storage.player_region_centers = {}

    recorded_handlers().on_configuration_changed()

    check_tracked_world()
    assert.equal(constants.names.squirrel, squirrels.entity_for_squirrel_id(squirrel_id).name)
    assert.equal(25, #storage.region_refresh_queue)
  end)
end)

-- Commit 1e03673 from 2026-04-10 added the indexes of the squirrels and stashes.
describe("runtime load of a save without squirrel indexes", function()
  before_each(prepare)
  after_each(restore)

  local OLD_KEYS = {
    "squirrel_region_index", "squirrel_entity_index", "squirrel_stashes_by_region", "squirrel_stash_target_counts"
  }

  -- The same calls as in migrations/2026-12-26-rebuild-squirrel-indexes.lua, which a test cannot run.
  local function load_save()
    storage_lib.ensure()
    squirrels.rebuild_indexes()
  end

  -- Adds a squirrel with the fields that a record had in such a save.
  ---@param position MapPosition.struct
  ---@return SquirrelRecord
  local function add_old_squirrel(position)
    local squirrel_id = storage.next_squirrel_id
    storage.next_squirrel_id = squirrel_id + 1
    local coord = regions.position_to_region_coord(ORIGIN)
    storage.squirrels[squirrel_id] = {
      squirrel_id = squirrel_id,
      entity = spawn(constants.names.squirrel, position, {force = game.forces[constants.squirrel_force_name]}),
      surface_index = surface().index,
      home_position = position,
      region_x = coord.x,
      region_y = coord.y,
      state = "calm",
      mode = "idle",
      next_decision_tick = game.tick + 1000,
      action_due_tick = game.tick + 1000,
      last_action_tick = 0,
      roam_step = 0
    }
    for _, key in ipairs(OLD_KEYS) do
      storage[key] = nil
    end
    return storage.squirrels[squirrel_id]
  end

  ---@return LuaEntity
  local function add_old_stash()
    local coord = regions.position_to_region_coord(ORIGIN)
    local stash = spawn(constants.names.stash, at(12, 0), {force = "neutral"})
    storage.squirrel_stashes[surface().index] = {
      [1] = {
        stash_id = 1,
        entity = stash,
        surface_index = surface().index,
        region_x = coord.x,
        region_y = coord.y,
        position = stash.position
      }
    }
    storage.next_squirrel_stash_id = 2
    return stash
  end

  ---@return integer
  local function counted_squirrels()
    local coord = regions.position_to_region_coord(ORIGIN)
    return squirrel_storage.get_region_squirrel_entry(surface().index, coord.x, coord.y).count
  end

  before_each(function()
    if not game.forces[constants.squirrel_force_name] then
      game.create_force(constants.squirrel_force_name)
    end
  end)

  it("counts an old squirrel and shows its panel", function()
    local record = add_old_squirrel(at(5, 0))

    load_save()

    assert.equal(1, counted_squirrels())
    assert.equal(record.squirrel_id, squirrels.squirrel_id_for_entity(record.entity))
    local shown = selection.squirrel.show(player(), record.entity, game.tick)
    assert.is_not_nil(shown)
    assert.equal("calm", shown.state)
  end)

  it("lets an old squirrel flee when the engineer hurts it", function()
    local record = add_old_squirrel(at(5, 0))
    load_save()

    record.entity.damage(1, player().force, "physical", nil, player().character)

    assert.equal("flee", record.mode)
  end)

  it("relocates an old squirrel that the player selected", function()
    local record = add_old_squirrel(at(5, 0))
    local coord = regions.position_to_region_coord(ORIGIN)
    scene.fill_region_with_forest(coord.x + 1, coord.y, 6)
    local technology = player().force.technologies[constants.technologies.wildlife_relocation]
    technology.researched = true
    load_save()
    player().selected = record.entity
    assert.equal(record.entity, player().selected)

    handler_of(constants.names.relocation_input)({
      player_index = player().index, input_name = constants.names.relocation_input, tick = game.tick
    })

    technology.researched = false
    assert.is_true(record.relocated)
    assert.equal(coord.x + 1, record.region_x)
    assert.equal(0, counted_squirrels())
  end)

  it("removes an old squirrel when every player is far away", function()
    local record = add_old_squirrel(at(5, 0))
    load_save()
    player().teleport(at(320, 0), surface())

    run_tick(next_busy_tick())

    assert.is_false(record.entity.valid)
    assert.same({}, storage.squirrels)
  end)

  it("lets an old squirrel use an old stash", function()
    local record = add_old_squirrel(at(5, 0))
    local stash = add_old_stash()

    load_save()

    assert.equal(stash, stash_ops.ensure_stash(record, {name = "iron-plate", count = 1, quality = "normal"}, at(5, 0)))
  end)

  it("keeps an empty old stash while a squirrel is on its way to it", function()
    local record = add_old_squirrel(at(5, 0))
    local stash = add_old_stash()
    record.stash_id = 1

    load_save()

    stash_ops.cleanup_empty_stashes()
    assert.is_true(stash.valid)
    stash_ops.set_record_stash(record, nil)
    stash_ops.cleanup_empty_stashes()
    assert.is_false(stash.valid)
  end)

  it("does not count squirrels on their way to a stash that is gone", function()
    local without_record = add_old_squirrel(at(5, 0))
    local without_entity = add_old_squirrel(at(8, 0))
    add_old_stash().destroy()
    without_record.stash_id = 99
    without_entity.stash_id = 1
    storage.squirrel_stash_target_counts = {[1] = 1, [99] = 1}

    load_save()

    assert.same({}, storage.squirrel_stash_target_counts)
  end)

  it("changes nothing when it runs again", function()
    add_old_squirrel(at(5, 0)).stash_id = 1
    add_old_squirrel(at(8, 0)).stash_id = 1
    add_old_stash()
    load_save()
    assert.same({[1] = 2}, storage.squirrel_stash_target_counts)
    local before = {}
    for _, key in ipairs({"squirrels", "squirrel_stashes", table.unpack(OLD_KEYS)}) do
      before[key] = table.deepcopy(storage[key])
    end

    load_save()

    assert.equal(2, counted_squirrels())
    for key, value in pairs(before) do
      assert.same(value, storage[key], key)
    end
  end)

  it("drops the loot of a killed old squirrel where it died", function()
    local record = add_old_squirrel(at(12, 0))
    record.carrying = {name = "iron-plate", count = 3} --[[@as SquirrelLoot]]
    record.entity.teleport(at(-12, 0))
    load_save()

    record.entity.die(player().force, player().character)

    assert.same({}, storage.squirrels)
    assert.equal(3, surface().count_entities_filtered({name = "item-on-ground", area = area_around(at(-12, 0), 4)}))
    assert.equal(0, surface().count_entities_filtered({name = "item-on-ground", area = area_around(at(12, 0), 4)}))
  end)

  it("drops the loot of an old squirrel whose entity is gone", function()
    local record = add_old_squirrel(at(5, 0))
    record.carrying = {name = "iron-plate", count = 3} --[[@as SquirrelLoot]]
    record.entity.destroy()

    load_save()
    assert.equal(1, counted_squirrels())
    run_tick(game.tick + constants.squirrel_cleanup_interval)

    assert.same({}, storage.squirrels)
    assert.equal(0, counted_squirrels())
    assert.equal(3, surface().count_entities_filtered({name = "item-on-ground", area = area_around(at(5, 0), 4)}))
  end)

  it("keeps squirrels above the limit of a region until every player is far away", function()
    local coord = regions.position_to_region_coord(ORIGIN)
    scene.fill_region_with_forest(coord.x, coord.y, 6)
    for index = 1, 2 * constants.max_visible_squirrels_per_region do
      add_old_squirrel(at(index - 8, 10))
    end
    load_save()
    ---@return integer
    local function living_squirrels()
      local living = 0
      for _, record in pairs(storage.squirrels) do
        if record.entity.valid and record.region_x == coord.x and record.region_y == coord.y then
          living = living + 1
        end
      end
      return living
    end

    run_tick(next_busy_tick())
    run_tick(next_busy_tick() + 60)
    assert.equal(16, counted_squirrels())
    assert.equal(16, living_squirrels())

    player().teleport(at(320, 0), surface())
    run_tick(next_busy_tick())
    assert.equal(0, living_squirrels())
    assert.equal(0, counted_squirrels())
  end)
end)
