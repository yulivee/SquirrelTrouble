-- Stolen cargo must survive every way a squirrel leaves its place in the real
-- world: it is killed, relocated, removed because no player is near, or it
-- vanishes without an event.

local constants = require("scripts.constants")
local regions = require("scripts.regions.module")
local squirrels = require("scripts.squirrels.module")

local ORIGIN = {x = 3400, y = 3400}
local ITEM = "automation-science-pack"
-- The game loop looks for vanished squirrels once in each cleanup interval.
local GAME_LOOP_TICKS = constants.squirrel_cleanup_interval + constants.squirrel_update_interval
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

---@param position MapPosition
---@return integer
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
  local squirrel_id ---@type integer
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

    squirrel_id = squirrels.debug_spawn_squirrel(surface().index, ORIGIN, game.tick) --[[@as integer]]
    squirrel_entity = squirrels.entity_for_squirrel_id(squirrel_id) --[[@as LuaEntity]]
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

  it("spills when the squirrel vanishes and the player then leaves", function()
    local home = storage.squirrels[squirrel_id].home_position
    -- The next search for vanished squirrels comes after the player has left.
    storage.squirrel_last_cleanup_tick = game.tick
    squirrel_entity.destroy()
    player().teleport({x = 0, y = 0}, surface())

    async(GAME_LOOP_TICKS + 60)
    after_ticks(GAME_LOOP_TICKS, function()
      assert.is_nil(storage.squirrels[squirrel_id])
      assert.equal(4, count_on_ground(home))
      done()
    end)
  end)

  describe("when chunks are deleted under the squirrel", function()
    local island ---@type LuaSurface
    local FAR_CHUNK = {x = 28, y = 28}

    ---@param chunk ChunkPosition
    local function generate(chunk)
      island.request_to_generate_chunks({x = chunk.x * 32 + 16, y = chunk.y * 32 + 16}, 0)
      island.force_generate_chunk_requests()
      local tiles = {}
      for x = chunk.x * 32, chunk.x * 32 + 31 do
        for y = chunk.y * 32, chunk.y * 32 + 31 do
          tiles[#tiles + 1] = {name = "grass-1", position = {x = x, y = y}}
        end
      end
      island.set_tiles(tiles, true)
    end

    before_each(function()
      island = game.create_surface("squirrel-chunk-test-" .. game.tick, {width = 2000, height = 2000} --[[@as MapGenSettings]])
    end)

    after_each(function()
      game.delete_surface(island)
    end)

    -- Deletes all chunks except the kept one, and calls check after the search for vanished squirrels.
    ---@param kept_chunk ChunkPosition?
    ---@param check fun(items: LuaEntity[])
    local function delete_chunks(kept_chunk, check)
      async(GAME_LOOP_TICKS + 60)
      generate({x = 0, y = 0})
      local id = squirrels.debug_spawn_squirrel(island.index, {x = 5, y = 5}, game.tick)
      ---@cast id -?
      storage.squirrels[id].carrying = {name = ITEM, count = 4}
      storage.squirrel_last_cleanup_tick = game.tick
      if kept_chunk then
        generate(kept_chunk)
      end
      for chunk in island.get_chunks() do
        if not (kept_chunk and chunk.x == kept_chunk.x and chunk.y == kept_chunk.y) then
          island.delete_chunk({x = chunk.x, y = chunk.y} --[[@as ChunkPosition]])
        end
      end

      after_ticks(GAME_LOOP_TICKS, function()
        assert.is_false(island.is_chunk_generated({x = 0, y = 0}))
        assert.is_nil(storage.squirrels[id])
        check(island.find_entities_filtered({name = "item-on-ground"}))
        done()
      end)
    end

    it("drops on the nearest ground close by", function()
      delete_chunks({x = 1, y = 1}, function(items)
        assert.equal(4, #items)
        for _, item in ipairs(items) do
          assert.is_true(item.position.x >= 32 and item.position.x < 40)
        end
      end)
    end)

    it("is given up when the nearest ground is far away", function()
      delete_chunks(FAR_CHUNK, function(items)
        assert.equal(0, #items)
      end)
    end)

    -- Without the limited search, the game freezes here.
    it("is given up when no chunk is left", function()
      delete_chunks(nil, function(items)
        assert.equal(0, #items)
      end)
    end)
  end)

  it("is given up with its squirrel when the surface is deleted", function()
    local doomed_surface = game.create_surface("squirrel-cargo-test-" .. game.tick)
    doomed_surface.request_to_generate_chunks({x = 0, y = 0}, 1)
    doomed_surface.force_generate_chunk_requests()
    local doomed_id = squirrels.debug_spawn_squirrel(doomed_surface.index, {x = 0, y = 0}, game.tick)
    assert.is_not_nil(doomed_id)
    storage.squirrels[doomed_id].carrying = {name = ITEM, count = 4}
    storage.squirrel_last_cleanup_tick = game.tick
    -- The surface lives until the end of this tick. Without its entity, the squirrel cannot stash the cargo before that.
    squirrels.entity_for_squirrel_id(doomed_id).destroy()
    game.delete_surface(doomed_surface)

    async(GAME_LOOP_TICKS + 60)
    after_ticks(GAME_LOOP_TICKS, function()
      assert.is_false(doomed_surface.valid)
      assert.is_nil(storage.squirrels[doomed_id])
      done()
    end)
  end)
end)
