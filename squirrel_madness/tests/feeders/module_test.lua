-- Behavioral tests for scripts/feeders/module.lua, targeting the tracking
-- bookkeeping edges that milestone 2 (which covers the visual variant swap and
-- region scoring) does not: register/unregister contracts, rebuild_tracking
-- stale-record pruning, and sync_registered's stale-record removal plus its
-- unit_number re-keying when an entity is replaced underneath a record.

local feeders = require("scripts.feeders.module")
local regions = require("scripts.regions.module")
local constants = require("scripts.constants")

local ORIGIN = {x = 1200, y = 1200}
local spawned ---@type LuaEntity[]

---@return LuaSurface
local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

---@param entries table?
---@return integer
local function count(entries)
  local total = 0
  for _ in pairs(entries or {}) do
    total = total + 1
  end
  return total
end

describe("feeders.module tracking", function()
  before_each(function()
    storage.feeders = {}
    storage.regions = {}
    spawned = {}
    surface().request_to_generate_chunks(ORIGIN, 2)
    surface().force_generate_chunk_requests()
  end)

  after_each(function()
    for _, entity in ipairs(spawned or {}) do
      if entity and entity.valid then
        entity.destroy()
      end
    end
    for _, entity in ipairs(surface().find_entities_filtered({
      area = {{ORIGIN.x - 64, ORIGIN.y - 64}, {ORIGIN.x + 64, ORIGIN.y + 64}},
      name = constants.feeder_entity_names
    })) do
      if entity.valid then
        entity.destroy()
      end
    end
    storage.feeders = {}
    storage.regions = {}
    spawned = {}
  end)

  ---@param name string?
  ---@param position MapPosition?
  ---@return LuaEntity
  local function new_feeder(name, position)
    local entity = surface().create_entity({
      name = name or constants.names.feeder_empty,
      position = position or ORIGIN,
      force = "player"
    })
    assert.is_not_nil(entity)
    ---@cast entity -?
    spawned[#spawned + 1] = entity
    return entity
  end

  it("identifies feeder entities and rejects non-feeders", function()
    local feeder = new_feeder()
    assert.is_true(feeders.is_feeder_entity(feeder))
    assert.is_falsy(feeders.is_feeder_entity(nil))
  end)

  it("registers a feeder record keyed by unit_number", function()
    local feeder = new_feeder()
    local record = feeders.register(feeder)

    assert.is_not_nil(record)
    assert.equal(surface().index, record.surface_index)
    assert.is_false(record.stocked)
    assert.is_not_nil(storage.feeders[feeder.unit_number])
  end)

  it("marks the record stocked when registered above the threshold", function()
    local feeder = new_feeder()
    feeder.get_inventory(defines.inventory.chest).insert({
      name = constants.names.nut,
      count = constants.stocked_feeder_threshold
    })
    local record = feeders.register(feeder)
    assert.is_true(record.stocked)
  end)

  it("unregisters by entity and by raw unit_number", function()
    local first = new_feeder()
    local first_unit = first.unit_number
    feeders.register(first)
    feeders.unregister(first)
    assert.is_nil(storage.feeders[first_unit])

    local second = new_feeder(constants.names.feeder_empty, {x = ORIGIN.x + 4, y = ORIGIN.y})
    local second_unit = second.unit_number
    feeders.register(second)
    feeders.unregister(second_unit)
    assert.is_nil(storage.feeders[second_unit])
  end)

  it("rebuild_tracking drops stale records and re-registers live feeders", function()
    local feeder = new_feeder()
    feeders.register(feeder)
    -- a stale record for an entity that no longer exists
    storage.feeders[999999] = {surface_index = surface().index, position = {x = 0, y = 0}}

    feeders.rebuild_tracking(surface().index)

    assert.is_nil(storage.feeders[999999])
    assert.is_not_nil(storage.feeders[feeder.unit_number])
    assert.equal(1, count(storage.feeders))
  end)

  it("rebuild_tracking only touches the requested surface's records", function()
    local feeder = new_feeder()
    feeders.register(feeder)
    -- a record on a different (non-matching) surface index must survive
    storage.feeders[888888] = {surface_index = surface().index + 50, position = {x = 0, y = 0}}

    feeders.rebuild_tracking(surface().index)

    assert.is_not_nil(storage.feeders[888888])
    assert.is_not_nil(storage.feeders[feeder.unit_number])
  end)

  it("sync_registered removes records whose entity has disappeared", function()
    local feeder = new_feeder()
    local unit = feeder.unit_number
    feeders.register(feeder)
    feeder.destroy()

    local changed = feeders.sync_registered(surface().index)

    assert.equal(0, changed)
    assert.is_nil(storage.feeders[unit])
  end)

  it("sync_registered re-keys a record when the variant swap changes the unit_number", function()
    -- start empty and registered, then stock it so sync replaces the entity with
    -- the full variant (a new unit_number) and re-homes the record.
    local feeder = new_feeder(constants.names.feeder_empty)
    local original_unit = feeder.unit_number
    feeders.register(feeder)
    feeder.get_inventory(defines.inventory.chest).insert({name = constants.names.nut, count = 1})

    local changed = feeders.sync_registered(surface().index)

    assert.equal(1, changed)
    -- the original key is gone; a single record remains under the new entity
    assert.is_nil(storage.feeders[original_unit])
    assert.equal(1, count(storage.feeders))

    local swapped = surface().find_entities_filtered({
      area = {{ORIGIN.x - 0.2, ORIGIN.y - 0.2}, {ORIGIN.x + 0.2, ORIGIN.y + 0.2}},
      name = constants.feeder_entity_names,
      limit = 1
    })[1]
    assert.is_not_nil(swapped)
    assert.equal(constants.names.feeder, swapped.name)
    assert.is_not_nil(storage.feeders[swapped.unit_number])
  end)

  it("keeps the quality of a feeder when it gets its first nuts and when it becomes empty", function()
    -- The base game has this quality besides "normal", so the test needs no other mod.
    local quality = "quality-unknown"
    local feeder = surface().create_entity({
      name = constants.names.feeder_empty,
      position = ORIGIN,
      force = "player",
      quality = quality
    })
    assert.is_not_nil(feeder)
    ---@cast feeder -?
    assert.equal(quality, feeder.quality.name)
    feeder.get_inventory(defines.inventory.chest).insert({name = constants.names.nut, count = 1})

    local filled = feeders.sync_entity(feeder)
    assert.is_not_nil(filled)
    ---@cast filled -?
    assert.equal(constants.names.feeder, filled.name)
    assert.equal(quality, filled.quality.name)

    filled.get_inventory(defines.inventory.chest).clear()
    local emptied = feeders.sync_entity(filled)
    assert.is_not_nil(emptied)
    ---@cast emptied -?
    assert.equal(constants.names.feeder_empty, emptied.name)
    assert.equal(quality, emptied.quality.name)
  end)

  it("sync_entity marks the region dirty when an empty feeder is refilled", function()
    local feeder = new_feeder()
    feeders.register(feeder)
    local region = regions.mark_dirty(surface().index, ORIGIN)
    region.dirty = false
    feeder.get_inventory(defines.inventory.chest).insert({
      name = constants.names.nut,
      count = constants.stocked_feeder_threshold
    })

    local _, _, stocked_changed = feeders.sync_entity(feeder)

    assert.is_true(stocked_changed)
    assert.is_true(region.dirty)
  end)
end)

-- The empty and the filled feeder are two entities. Each test sets one state on the old one and looks for it
-- on the new one. The steel feeder has two slots, so it has room for a slot limit and for another item.
describe("feeders.module change between empty and filled", function()
  local NUT = constants.names.nut
  local RED = defines.wire_connector_id.circuit_red
  local old_position ---@type MapPosition?

  ---@return LuaPlayer
  local function player()
    return game.players[1]
  end

  ---@param entity LuaEntity
  ---@return LuaInventory
  local function slots(entity)
    return entity.get_inventory(defines.inventory.chest) --[[@as LuaInventory]]
  end

  ---@param name string
  ---@param position MapPosition
  ---@return LuaEntity
  local function create(name, position)
    local entity = surface().create_entity({name = name, position = position, force = "player"})
    assert.is_not_nil(entity)
    ---@cast entity -?
    return entity
  end

  local function clean()
    player().opened = nil
    for _, entity in ipairs(surface().find_entities_filtered({position = ORIGIN, radius = 12})) do
      if entity.type ~= "character" then
        entity.destroy()
      end
    end
    storage.feeders = {}
    storage.regions = {}
  end

  before_each(function()
    surface().request_to_generate_chunks(ORIGIN, 2)
    surface().force_generate_chunk_requests()
    old_position = player().physical_position
    -- A player can only open a feeder within reach.
    player().teleport({x = ORIGIN.x + 4, y = ORIGIN.y}, surface())
    clean()
  end)

  after_each(function()
    clean()
    if old_position then
      player().teleport(old_position, surface())
    end
  end)

  local function feeder_force()
    return game.forces["player"]
  end

  -- The game counts the slots of a plan from 0.
  ---@param name string
  ---@param amount integer
  ---@param slot integer
  ---@return BlueprintInsertPlan
  local function plan(name, amount, slot)
    return {
      id = {name = name},
      items = {in_inventory = {{inventory = defines.inventory.chest, stack = slot, count = amount}}}
    }
  end

  ---@param feeder LuaEntity
  ---@param nuts integer
  ---@param removal_plan BlueprintInsertPlan[]?
  ---@return LuaEntity
  local function request_items(feeder, nuts, removal_plan)
    local request = surface().create_entity({
      name = "item-request-proxy",
      position = feeder.position,
      force = feeder_force(),
      target = feeder,
      modules = {plan(NUT, nuts, 0)},
      removal_plan = removal_plan
    })
    assert.is_not_nil(request)
    ---@cast request -?
    return request
  end

  for _, case in ipairs({
    {title = "gets its first nut", from = constants.names.steel_feeder_empty, to = constants.names.steel_feeder},
    {title = "loses its last nut", from = constants.names.steel_feeder, to = constants.names.steel_feeder_empty}
  }) do
    local fills = case.to == constants.names.steel_feeder

    ---@return LuaEntity
    local function start()
      local feeder = create(case.from, ORIGIN)
      if not fills then
        slots(feeder).insert({name = NUT, count = 1})
      end
      feeders.register(feeder)
      return feeder
    end

    ---@param feeder LuaEntity
    ---@return LuaEntity
    local function change(feeder)
      if fills then
        assert.equal(1, slots(feeder).insert({name = NUT, count = 1}))
      else
        assert.equal(1, slots(feeder).remove({name = NUT, count = 1}))
      end
      local changed = feeders.sync_entity(feeder)
      assert.is_not_nil(changed)
      ---@cast changed -?
      assert.is_false(feeder.valid)
      assert.equal(case.to, changed.name)
      return changed
    end

    it("keeps one feeder and one record when it " .. case.title, function()
      local changed = change(start())

      local found = surface().find_entities_filtered({
        position = changed.position,
        radius = 1,
        name = constants.feeder_entity_names
      })
      assert.equal(1, #found)
      assert.equal(changed, found[1])
      assert.equal(1, count(storage.feeders))
      assert.equal(fills and 1 or 0, storage.feeders[changed.unit_number].nut_count)
      assert.equal(fills and 1 or 0, slots(changed).get_item_count(NUT))
      assert.equal(0, feeders.sync_registered(surface().index))
      assert.is_true(changed.valid)
    end)

    it("keeps its wires when it " .. case.title, function()
      local neighbour = create("wooden-chest", {x = ORIGIN.x + 2, y = ORIGIN.y}).get_wire_connector(RED, true)
      assert.is_not_nil(neighbour)
      ---@cast neighbour -?
      local feeder = start()
      assert.is_true(feeder.get_wire_connector(RED, true).connect_to(neighbour))

      local changed = change(feeder)

      assert.equal(1, neighbour.connection_count)
      assert.equal(changed, neighbour.connections[1].target.owner)
    end)

    it("keeps its circuit settings when it " .. case.title, function()
      local feeder = start()
      local settings = feeder.get_or_create_control_behavior() --[[@as LuaContainerControlBehavior]]
      settings.read_contents = false
      settings.read_empty_slots = true
      settings.empty_slots_signal = {type = "virtual", name = "signal-A"}

      local kept = change(feeder).get_or_create_control_behavior() --[[@as LuaContainerControlBehavior]]

      assert.is_false(kept.read_contents)
      assert.is_true(kept.read_empty_slots)
      assert.same({type = "virtual", name = "signal-A"}, kept.empty_slots_signal)
    end)

    it("keeps its slot limit when it " .. case.title, function()
      local feeder = start()
      slots(feeder).set_bar(2)
      assert.equal(2, slots(feeder).get_bar())

      assert.equal(2, slots(change(feeder)).get_bar())
    end)

    it("keeps its last user when it " .. case.title, function()
      local feeder = start()
      feeder.last_user = player()

      assert.equal(player(), change(feeder).last_user)
    end)

    it("keeps its deconstruction order when it " .. case.title, function()
      local feeder = start()
      assert.is_true(feeder.order_deconstruction("player"))
      assert.is_nil(feeder.last_user)

      local changed = change(feeder)

      assert.is_true(changed.to_be_deconstructed())
      assert.is_nil(changed.last_user)
    end)

    it("keeps the deconstruction order of a player when it " .. case.title, function()
      local feeder = start()
      assert.is_true(feeder.order_deconstruction("player", player()))

      local changed = change(feeder)

      assert.is_true(changed.to_be_deconstructed())
      assert.equal(player(), changed.last_user)
    end)

    it("lets a player undo the deconstruction order after it " .. case.title, function()
      async(60)
      local feeder = start()
      assert.is_true(feeder.order_deconstruction("player", player()))

      after_ticks(20, function()
        local changed = change(feeder)
        assert.is_true(changed.to_be_deconstructed())

        assert.is_true(player().undo_redo_stack.undo())

        after_ticks(5, function()
          assert.is_true(changed.valid)
          assert.is_false(changed.to_be_deconstructed())
          assert.equal(0, surface().count_entities_filtered({position = ORIGIN, radius = 3, type = "entity-ghost"}))
          done()
        end)
      end)
    end)

    -- Without the quality mod, normal is the only quality. The game accepts an upgrade to the same quality.
    ---@param feeder LuaEntity
    ---@param by LuaPlayer?
    local function order_upgrade(feeder, by)
      assert.is_true(feeder.order_upgrade({
        target = {name = feeder.name, quality = "normal"},
        force = "player",
        player = by
      }))
    end

    it("keeps its upgrade order when it " .. case.title, function()
      local feeder = start()
      order_upgrade(feeder)

      local changed = change(feeder)

      local target, quality = changed.get_upgrade_target()
      assert.is_not_nil(target)
      ---@cast target -?
      ---@cast quality -?
      assert.equal(case.to, target.name)
      assert.equal("normal", quality.name)
      assert.is_nil(changed.last_user)
    end)

    it("gets no order when it " .. case.title, function()
      local changed = change(start())

      assert.is_false(changed.to_be_upgraded())
      assert.is_false(changed.to_be_deconstructed())
    end)

    -- The undo itself needs the quality mod: the game cannot undo an upgrade to the same quality.
    it("keeps the player of its upgrade order when it " .. case.title, function()
      async(60)
      local feeder = start()
      order_upgrade(feeder, player())
      local undo_count = player().undo_redo_stack.get_undo_item_count()

      -- Two orders in the same tick would share one entry in the undo list.
      after_ticks(20, function()
        local changed = change(feeder)

        assert.is_true(changed.to_be_upgraded())
        assert.equal(player(), changed.last_user)
        assert.equal(undo_count + 1, player().undo_redo_stack.get_undo_item_count())
        done()
      end)
    end)

    it("keeps its item request when it " .. case.title, function()
      local feeder = start()
      slots(feeder)[2].set_stack({name = "coal", count = 5})
      local request = request_items(feeder, 7, {plan("coal", 5, 1)})
      local insert_plan, removal_plan = request.insert_plan, request.removal_plan
      local undo_count = player().undo_redo_stack.get_undo_item_count()

      local kept = change(feeder).item_request_proxy

      assert.is_not_nil(kept)
      ---@cast kept -?
      assert.same(insert_plan, kept.insert_plan)
      assert.same(removal_plan, kept.removal_plan)
      assert.equal(feeder_force(), kept.force)
      assert.equal(1, surface().count_entities_filtered({position = ORIGIN, radius = 3, type = "item-request-proxy"}))
      assert.equal(undo_count, player().undo_redo_stack.get_undo_item_count())
    end)

    it("gets no item request when it " .. case.title, function()
      assert.is_nil(change(start()).item_request_proxy)
    end)

    it("keeps its window open when it " .. case.title, function()
      local feeder = start()
      player().opened = feeder
      assert.equal(feeder, player().opened)

      local changed = change(feeder)

      assert.equal(changed, player().opened)
    end)

    it("keeps the damage of another item when it " .. case.title, function()
      local feeder = start()
      -- 0.5 is stored exactly, so the comparison needs no tolerance.
      assert.equal(1, slots(feeder).insert({name = "stone-furnace", count = 1, health = 0.5}))

      assert.equal(0.5, slots(change(feeder)).find_item_stack("stone-furnace").health)
    end)

    it("keeps a half-used magazine when it " .. case.title, function()
      local feeder = start()
      assert.equal(2, slots(feeder).insert({name = "firearm-magazine", count = 2, ammo = 3}))

      local magazine = slots(change(feeder)).find_item_stack("firearm-magazine")

      assert.is_not_nil(magazine)
      ---@cast magazine -?
      assert.equal(2, magazine.count)
      assert.equal(3, magazine.ammo)
    end)
  end

  ---@param position MapPosition
  ---@return LuaEntity
  local function feeder_at(position)
    local found = surface().find_entities_filtered({position = position, radius = 0.5, name = constants.feeder_entity_names})
    assert.equal(1, #found)
    return found[1] --[[@as LuaEntity]]
  end

  -- A burner inserter between the feeder and a chest next to it.
  ---@param feeder LuaEntity
  ---@param direction defines.direction
  ---@return LuaEntity inserter
  ---@return LuaEntity chest
  local function add_inserter(feeder, direction)
    local position = feeder.position --[[@as MapPosition.struct]]
    local chest = create("wooden-chest", {x = position.x + 2, y = position.y})
    local inserter = create("burner-inserter", {x = position.x + 1, y = position.y})
    inserter.direction = direction
    inserter.get_fuel_inventory().insert({name = "coal", count = 5})
    return inserter, chest
  end

  -- Returns a chest with 20 nuts next to a roboport. A robot carries one nut.
  ---@return LuaEntity
  local function add_robots()
    local power = create("electric-energy-interface", {x = ORIGIN.x - 8, y = ORIGIN.y})
    power.power_production = 1e7
    power.electric_buffer_size = 1e9
    power.energy = 1e9
    create("substation", {x = ORIGIN.x - 6, y = ORIGIN.y + 3})
    local roboport = create("roboport", {x = ORIGIN.x - 4, y = ORIGIN.y - 1})
    roboport.energy = roboport.electric_buffer_size
    roboport.get_inventory(defines.inventory.roboport_robot).insert({name = "construction-robot", count = 3})
    local chest = create("storage-chest", {x = ORIGIN.x - 8, y = ORIGIN.y + 5})
    slots(chest).insert({name = NUT, count = 20})
    return chest
  end

  for _, requested in ipairs({1, 7}) do
    it("gets exactly " .. requested .. " requested nuts when a robot brings the first one", function()
      async(4000)
      local feeder = create(constants.names.steel_feeder_empty, ORIGIN)
      local position = feeder.position
      feeders.register(feeder)
      local chest = add_robots()
      request_items(feeder, requested)

      -- Longer than all deliveries take, so that a nut too many would arrive too.
      after_ticks(2500, function()
        local filled = feeder_at(position)
        assert.equal(constants.names.steel_feeder, filled.name)
        assert.equal(requested, slots(filled).get_item_count(NUT))
        assert.equal(20 - requested, slots(chest).get_item_count(NUT))
        assert.is_nil(filled.item_request_proxy)
        done()
      end)
    end)
  end

  it("still gets the requested nuts when it changes while robots carry them", function()
    async(4000)
    local feeder = create(constants.names.steel_feeder_empty, ORIGIN)
    feeders.register(feeder)
    local chest = add_robots()
    request_items(feeder, 5)

    local changed ---@type LuaEntity?
    on_tick(function()
      if not changed and slots(chest).get_item_count(NUT) < 20 then
        slots(feeder)[2].set_stack({name = NUT, count = 1})
        changed = feeders.sync_entity(feeder)
        assert.is_false(feeder.valid)
      end
    end)
    after_ticks(3000, function()
      assert.is_not_nil(changed)
      ---@cast changed -?
      assert.equal(6, slots(changed).get_item_count(NUT))
      assert.equal(15, slots(chest).get_item_count(NUT))
      assert.is_nil(changed.item_request_proxy)
      done()
    end)
  end)

  it("still gets nuts from an inserter after its first nut", function()
    async(1800)
    local feeder = create(constants.names.steel_feeder_empty, ORIGIN)
    feeders.register(feeder)
    local position = feeder.position
    local inserter, chest = add_inserter(feeder, defines.direction.east)
    slots(chest).insert({name = NUT, count = 4})

    on_tick(function()
      if slots(feeder_at(position)).get_item_count(NUT) < 4 then
        return
      end

      local filled = feeder_at(position)
      assert.is_false(feeder.valid)
      assert.equal(constants.names.steel_feeder, filled.name)
      assert.equal(filled, inserter.drop_target)
      done()
    end)
  end)

  it("still gives nuts to an inserter after it was empty and refilled", function()
    async(1800)
    local feeder = create(constants.names.steel_feeder, ORIGIN)
    slots(feeder).insert({name = NUT, count = 2})
    feeders.register(feeder)
    local position = feeder.position
    local inserter, chest = add_inserter(feeder, defines.direction.west)
    local refilled = false

    on_tick(function()
      local current = feeder_at(position)
      -- An inserter looks for its new source only when its hand is back, so wait until it is idle.
      if current.name ~= constants.names.steel_feeder_empty
        or inserter.status ~= defines.entity_status.waiting_for_source_items then
        return
      end

      assert.equal(current, inserter.pickup_target)
      if not refilled then
        assert.equal(2, slots(chest).get_item_count(NUT))
        slots(current).insert({name = NUT, count = 2})
        refilled = true
      elseif slots(chest).get_item_count(NUT) == 4 then
        done()
      end
    end)
  end)

  it("keeps red and green wires when two connected feeders change one after the other", function()
    local GREEN = defines.wire_connector_id.circuit_green
    local first = create(constants.names.steel_feeder_empty, ORIGIN)
    local second = create(constants.names.steel_feeder_empty, {x = ORIGIN.x + 2, y = ORIGIN.y})
    local chest = create("wooden-chest", {x = ORIGIN.x, y = ORIGIN.y + 2})

    ---@param entity LuaEntity
    ---@param id defines.wire_connector_id
    ---@return LuaWireConnector
    local function connector(entity, id)
      return entity.get_wire_connector(id, true) --[[@as LuaWireConnector]]
    end

    for _, id in ipairs({RED, GREEN}) do
      assert.is_true(connector(first, id).connect_to(connector(second, id)))
      assert.is_true(connector(first, id).connect_to(connector(chest, id)))
    end

    for _, feeder in ipairs({first, second}) do
      slots(feeder).insert({name = NUT, count = 1})
    end
    local new_first = feeders.sync_entity(first) --[[@as LuaEntity]]
    local new_second = feeders.sync_entity(second) --[[@as LuaEntity]]
    assert.is_false(first.valid)
    assert.is_false(second.valid)

    for _, id in ipairs({RED, GREEN}) do
      assert.equal(2, connector(new_first, id).connection_count)
      assert.equal(1, connector(new_second, id).connection_count)
      assert.equal(1, connector(chest, id).connection_count)
      assert.is_true(connector(new_first, id).is_connected_to(connector(new_second, id)))
      assert.is_true(connector(new_first, id).is_connected_to(connector(chest, id)))
    end
  end)
end)
