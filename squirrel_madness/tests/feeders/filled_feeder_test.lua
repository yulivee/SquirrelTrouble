-- Behavioral tests for filled feeders in the building tools of the game: blueprints, ghosts, undo, pipette,
-- and robots. The item of a feeder places the empty variant, so the game must learn the item of the filled one.

local constants = require("scripts.constants")
local feeders = require("scripts.feeders.module")

local ORIGIN = {x = 3600.5, y = -3600.5}
local NUT = constants.names.nut
local RED = defines.wire_connector_id.circuit_red
-- Longer than robots need to build or upgrade a feeder.
local ROBOT_TICKS = 1500

---@return LuaSurface
local function surface()
  return game.surfaces["nauvis"]
end

---@return LuaPlayer
local function player()
  return game.players[1]
end

---@param name string
---@param dx number
---@param dy number
---@return LuaEntity
local function create(name, dx, dy)
  local entity = surface().create_entity({
    name = name,
    position = {x = ORIGIN.x + dx, y = ORIGIN.y + dy},
    force = "player"
  })
  assert.is_not_nil(entity)
  ---@cast entity -?
  return entity
end

---@param entity LuaEntity
---@return LuaInventory
local function slots(entity)
  return entity.get_inventory(defines.inventory.chest) --[[@as LuaInventory]]
end

---@return LuaInventory
local function player_items()
  return player().get_main_inventory() --[[@as LuaInventory]]
end

local function clean()
  for _, entity in ipairs(surface().find_entities_filtered({position = ORIGIN, radius = 24})) do
    if entity.valid and entity.type ~= "character" then
      entity.destroy()
    end
  end
  storage.feeders = {}
end

---@param item string
---@return LuaEntity
local function add_robots(item)
  local power = create("electric-energy-interface", -8, 0)
  power.power_production = 1e7
  power.electric_buffer_size = 1e9
  power.energy = 1e9
  create("substation", -6, 3)
  local roboport = create("roboport", -5, -1)
  roboport.energy = roboport.electric_buffer_size
  roboport.get_inventory(defines.inventory.roboport_robot).insert({name = "construction-robot", count = 3})
  local chest = create("storage-chest", -8, 5)
  slots(chest).insert({name = item, count = 2})
  return chest
end

---@return LuaEntity
local function ghost_of_feeder()
  local ghosts = surface().find_entities_filtered({position = ORIGIN, radius = 0.5, type = "entity-ghost"})
  assert.equal(1, #ghosts)
  return ghosts[1] --[[@as LuaEntity]]
end

for _, name in ipairs({constants.names.feeder, constants.names.steel_feeder}) do
  describe("filled " .. name, function()
    local variant = constants.feeder_variant_by_name[name]
    local old_position ---@type MapPosition
    local old_ghost_setting ---@type boolean?
    local saved_items ---@type LuaInventory

    before_each(function()
      old_position = player().physical_position
      old_ghost_setting = player().force.create_ghost_on_entity_death
      surface().request_to_generate_chunks(ORIGIN, 2)
      surface().force_generate_chunk_requests()
      local tiles = {}
      for dx = -16, 16 do
        for dy = -16, 16 do
          tiles[#tiles + 1] = {name = "grass-1", position = {x = ORIGIN.x + dx, y = ORIGIN.y + dy}}
        end
      end
      surface().set_tiles(tiles, true)
      clean()
      player().teleport({x = ORIGIN.x + 4, y = ORIGIN.y}, surface())
      saved_items = game.create_inventory(#player_items())
      for index = 1, #player_items() do
        saved_items[index].swap_stack(player_items()[index])
      end
    end)

    after_each(function()
      clean()
      player().clear_cursor()
      for index = 1, #player_items() do
        player_items()[index].set_stack(saved_items[index])
      end
      saved_items.destroy()
      player().force.create_ghost_on_entity_death = old_ghost_setting == true
      player().teleport(old_position, surface())
    end)

    ---@return LuaEntity
    local function filled_feeder()
      local feeder = create(name, 0, 0)
      slots(feeder).insert({name = NUT, count = 4})
      feeders.register(feeder)
      return feeder
    end

    -- Takes a blueprint of everything next to ORIGIN, removes it, and runs prepare before pasting.
    ---@param prepare fun()?
    ---@param build_mode defines.build_mode?
    local function paste_blueprint(prepare, build_mode)
      local items = game.create_inventory(1)
      items[1].set_stack("blueprint")
      items[1].create_blueprint({
        surface = surface(),
        force = "player",
        area = {{ORIGIN.x - 1, ORIGIN.y - 1}, {ORIGIN.x + 1, ORIGIN.y + 1}}
      })
      clean()
      if prepare then
        prepare()
      end
      items[1].build_blueprint({surface = surface(), force = "player", position = ORIGIN, build_mode = build_mode})
      items.destroy()
    end

    -- An empty feeder with its look and one record.
    local function assert_empty_feeder()
      local found = surface().find_entities_filtered({position = ORIGIN, radius = 0.5, name = constants.feeder_entity_names})
      assert.equal(1, #found)
      local feeder = found[1] --[[@as LuaEntity]]
      assert.equal(variant.empty, feeder.name)
      assert.is_true(slots(feeder).is_empty())
      assert.equal(1, table_size(storage.feeders))
      assert.is_not_nil(storage.feeders[feeder.unit_number])
      assert.equal(0, surface().count_entities_filtered({position = ORIGIN, radius = 0.5, type = "entity-ghost"}))
    end

    it("becomes an empty feeder when robots build it from a blueprint", function()
      async(ROBOT_TICKS + 60)
      filled_feeder()
      paste_blueprint()
      ghost_of_feeder()
      add_robots(variant.item)

      after_ticks(ROBOT_TICKS, function()
        assert_empty_feeder()
        done()
      end)
    end)

    it("becomes an empty feeder when a player builds it on its ghost", function()
      async(100)
      filled_feeder()
      paste_blueprint()
      ghost_of_feeder()
      player().cursor_stack.set_stack({name = variant.item, count = 1})
      player().build_from_cursor({position = ORIGIN})

      after_ticks(constants.feeder_visual_update_interval + 1, function()
        assert_empty_feeder()
        done()
      end)
    end)

    it("becomes an empty feeder when its ghost is revived", function()
      async(100)
      filled_feeder()
      paste_blueprint()
      local _, revived = ghost_of_feeder().revive({raise_revive = true})
      assert.is_not_nil(revived)
      ---@cast revived -?
      assert.equal(variant.full, revived.name)

      after_ticks(constants.feeder_visual_update_interval + 1, function()
        assert_empty_feeder()
        done()
      end)
    end)

    it("keeps its wire to a neighbour that is built after it changed its look", function()
      async(100)
      local feeder = filled_feeder()
      local neighbour = create("wooden-chest", 0, 1)
      feeder.get_wire_connector(RED, true).connect_to(neighbour.get_wire_connector(RED, true) --[[@as LuaWireConnector]])
      paste_blueprint()
      local ghosts = surface().find_entities_filtered({position = ORIGIN, radius = 2, type = "entity-ghost"})
      assert.equal(2, #ghosts)
      local neighbour_ghost ---@type LuaEntity?
      for _, ghost in ipairs(ghosts) do
        if ghost.ghost_name == name then
          ghost.revive({raise_revive = true})
        else
          neighbour_ghost = ghost
        end
      end

      after_ticks(constants.feeder_visual_update_interval + 1, function()
        assert_empty_feeder()
        assert.is_not_nil(neighbour_ghost)
        ---@cast neighbour_ghost -?
        local _, built = neighbour_ghost.revive()
        assert.is_not_nil(built)
        ---@cast built -?
        local connections = built.get_wire_connector(RED, true).connections
        assert.equal(1, #connections)
        assert.equal(variant.empty, connections[1].target.owner.name)
        done()
      end)
    end)

    it("is replaced by robots when an empty one is pasted over it with superforced building", function()
      async(ROBOT_TICKS + 60)
      create(variant.empty, 0, 0)
      paste_blueprint(function()
        add_robots(variant.item)
        filled_feeder()
      end, defines.build_mode.superforced)
      ghost_of_feeder()

      after_ticks(ROBOT_TICKS, function()
        assert_empty_feeder()
        done()
      end)
    end)

    it("is built again by robots after it was destroyed", function()
      async(ROBOT_TICKS + 60)
      player().force.create_ghost_on_entity_death = true
      add_robots(variant.item)
      filled_feeder().die("enemy")
      ghost_of_feeder()

      after_ticks(ROBOT_TICKS, function()
        assert_empty_feeder()
        done()
      end)
    end)

    it("comes back when a player undoes mining it", function()
      async(ROBOT_TICKS + 100)
      add_robots(variant.item)
      assert.is_true(player().mine_entity(filled_feeder(), true))
      assert.equal(1, player_items().get_item_count(variant.item))
      assert.equal(4, player_items().get_item_count(NUT))

      after_ticks(5, function()
        assert.is_true(player().undo_redo_stack.undo())
        after_ticks(ROBOT_TICKS, function()
          assert_empty_feeder()
          done()
        end)
      end)
    end)

    it("gives its item to the pipette", function()
      player_items().insert({name = variant.item, count = 1})

      assert.is_true(player().pipette(prototypes.entity[name]))

      assert.equal(variant.item, player().cursor_stack.name)
    end)

    it("keeps nuts, slot limit and wires when robots upgrade it", function()
      async(ROBOT_TICKS + 60)
      local chest = add_robots(variant.item)
      local feeder = filled_feeder()
      local old_unit_number = feeder.unit_number
      slots(feeder).set_bar(#slots(feeder))
      local neighbour = create("wooden-chest", 2, 0).get_wire_connector(RED, true) --[[@as LuaWireConnector]]
      feeder.get_wire_connector(RED, true).connect_to(neighbour)
      assert.is_true(feeder.order_upgrade({target = {name = name, quality = "normal"}, force = "player"}))

      after_ticks(ROBOT_TICKS, function()
        assert.is_false(feeder.valid)
        local upgraded = neighbour.connections[1].target.owner
        assert.equal(name, upgraded.name)
        assert.are_not.equal(old_unit_number, upgraded.unit_number)
        assert.is_false(upgraded.to_be_upgraded())
        assert.equal(4, slots(upgraded).get_item_count(NUT))
        assert.equal(#slots(upgraded), slots(upgraded).get_bar())
        assert.equal(1, table_size(storage.feeders))
        assert.is_not_nil(storage.feeders[upgraded.unit_number])
        assert.equal(2, slots(chest).get_item_count(variant.item))
        done()
      end)
    end)
  end)
end
