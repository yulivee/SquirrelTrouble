-- Stolen cargo must survive every way a squirrel leaves its place in the real
-- world: it is killed, relocated, removed because no player is near, or it
-- vanishes without an event.

local constants = require("scripts.constants")
local regions = require("scripts.regions.module")
local squirrels = require("scripts.squirrels.module")

local ORIGIN = {x = 3400, y = 3400}
local ITEM = "automation-science-pack"
local AREA = {
  left_top = {x = ORIGIN.x - 40, y = ORIGIN.y - 40},
  right_bottom = {x = ORIGIN.x + 40, y = ORIGIN.y + 40}
}

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

local function player()
  return game.players[1]
end

local function clear_area()
  for _, entity in ipairs(surface().find_entities_filtered({area = AREA})) do
    if entity.valid and entity.type ~= "character" then
      entity.destroy()
    end
  end
end

local function count_on_ground(position)
  local total = 0
  for _, item in ipairs(surface().find_entities_filtered({name = "item-on-ground", position = position, radius = 8})) do
    if item.stack.name == ITEM then
      total = total + item.stack.count
    end
  end
  return total
end

describe("stolen cargo", function()
  local player_position ---@type MapPosition
  local squirrel_id
  local squirrel_entity ---@type LuaEntity
  local last_cleanup_tick

  before_each(function()
    player_position = player().position
    last_cleanup_tick = storage.squirrel_last_cleanup_tick
    surface().request_to_generate_chunks(ORIGIN, 3)
    surface().force_generate_chunk_requests()
    local tiles = {}
    for x = AREA.left_top.x, AREA.right_bottom.x do
      for y = AREA.left_top.y, AREA.right_bottom.y do
        tiles[#tiles + 1] = {name = "grass-1", position = {x = x, y = y}}
      end
    end
    surface().set_tiles(tiles, true)
    clear_area()

    squirrel_id = squirrels.debug_spawn_squirrel(surface().index, ORIGIN, game.tick)
    squirrel_entity = squirrels.entity_for_squirrel_id(squirrel_id)
    assert.is_not_nil(squirrel_entity)
    storage.squirrels[squirrel_id].carrying = {name = ITEM, count = 4}
  end)

  after_each(function()
    squirrels.debug_clear_surface(surface().index)
    clear_area()
    player().teleport(player_position, surface())
    storage.squirrel_last_cleanup_tick = last_cleanup_tick
    storage.squirrel_incidents = {}
    storage.squirrel_retaliation = {}
    storage.squirrel_retaliation_feedback = {}
  end)

  it("drops at the squirrel when the squirrel is killed", function()
    local position = squirrel_entity.position
    assert.is_true(squirrel_entity.die(game.forces.enemy))

    assert.equal(4, count_on_ground(position))
  end)

  it("drops where the squirrel was when it is relocated", function()
    local position = squirrel_entity.position
    local coord = regions.position_to_region_coord(ORIGIN)

    assert.is_table(squirrels.relocate_squirrel(squirrel_id, coord.x + 1, coord.y, game.tick))
    assert.equal(4, count_on_ground(position))
    assert.is_nil(squirrels.snapshot(squirrel_id).carrying)
  end)

  it("goes into a stash when the squirrel is removed because no player is near", function()
    player().teleport({x = 0, y = 0}, surface())
    squirrels.debug_advance_runtime(constants.squirrel_update_interval)
    assert.is_nil(squirrels.snapshot(squirrel_id))

    local stashed = 0
    for _, stash in ipairs(surface().find_entities_filtered({area = AREA, name = constants.names.stash})) do
      stashed = stashed + stash.get_inventory(defines.inventory.chest).get_item_count(ITEM)
    end
    assert.equal(4, stashed)
  end)

  it("spills when the squirrel vanishes without a removal event", function()
    -- The game loop removes squirrels that are not near a player.
    player().teleport(ORIGIN, surface())
    local home = storage.squirrels[squirrel_id].home_position

    -- destroy() raises no event, so nothing has spilled the cargo yet.
    storage.squirrel_last_cleanup_tick = game.tick
    squirrel_entity.destroy()
    assert.equal(0, count_on_ground(home))

    squirrels.debug_advance_runtime(constants.squirrel_cleanup_interval)

    assert.is_nil(storage.squirrels[squirrel_id])
    assert.equal(4, count_on_ground(home))
  end)
end)
