-- Behavioral tests for scripts/regions/queue.lua, the active-region refresh
-- queue owned by the regions package. Driven through the regions interface:
-- a region note or mark_dirty queues the region itself, and processing the
-- queue updates the cached report. Only regions inside a connected player's
-- active area are queued; far regions wait for the active-region refresh.

local regions = require("scripts.regions.module")
local constants = require("scripts.constants")

local SPAN = constants.region_tile_span
local REGION_X, REGION_Y = 30, 30
local POSITION = {
  x = (REGION_X * SPAN) + 8,
  y = (REGION_Y * SPAN) + 8
}
local FAR_REGION_X = REGION_X + constants.active_region_radius + 1
local FAR_POSITION = {
  x = (FAR_REGION_X * SPAN) + 8,
  y = (REGION_Y * SPAN) + 8
}

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

local function player()
  return game.players[1]
end

local function reset_queue_storage()
  storage.regions = {}
  storage.region_refresh_queue = {}
  storage.region_refresh_enqueued = {}
  storage.player_region_centers = {}
end

describe("regions refresh queue", function()
  before_each(function()
    reset_queue_storage()
    surface().request_to_generate_chunks(POSITION, 2)
    surface().request_to_generate_chunks(FAR_POSITION, 2)
    surface().force_generate_chunk_requests()
    player().teleport(POSITION, surface())
  end)

  after_each(function()
    reset_queue_storage()
    player().teleport({x = 0, y = 0}, surface())
  end)

  it("a tree-loss note queues its region so processing updates the cached report", function()
    local tick = game.tick
    regions.note_tree_loss(surface().index, POSITION, 1, tick)

    local stale = regions.get_region_report_at_position(surface(), POSITION)
    local result = regions.process_queue(10, tick)
    local refreshed = regions.get_region_report_at_position(surface(), POSITION)

    assert.equal(0, stale.recent_tree_loss)
    assert.equal(1, result.processed)
    assert.equal(0, result.queued)
    assert.equal(1, refreshed.recent_tree_loss)
    assert.equal(tick, refreshed.last_updated_tick)
  end)

  local note_functions = {
    {"note_squirrel_death", "recent_squirrel_deaths"},
    {"note_rough_handling", "recent_rough_handling"},
    {"note_successful_relocation", "recent_relocations"}
  }

  for _, entry in ipairs(note_functions) do
    local function_name, report_field = entry[1], entry[2]
    it(function_name .. " queues its region so processing updates the cached report", function()
      local tick = game.tick
      regions[function_name](surface().index, POSITION, 1, tick)

      local result = regions.process_queue(10, tick)
      local refreshed = regions.get_region_report_at_position(surface(), POSITION)

      assert.equal(1, result.processed)
      assert.equal(1, refreshed[report_field])
      assert.equal(tick, refreshed.last_updated_tick)
    end)
  end

  it("a relocation note also queues the destination region", function()
    local tick = game.tick
    local destination = {x = POSITION.x + SPAN, y = POSITION.y}

    regions.note_successful_relocation(surface().index, POSITION, 1, tick, destination)
    local result = regions.process_queue(10, tick)
    local destination_report = regions.get_region_report_at_position(surface(), destination)

    assert.equal(2, result.processed)
    assert.equal(tick, destination_report.last_updated_tick)
    -- the relocation event counts for the origin region only
    assert.equal(0, destination_report.recent_relocations)
  end)

  it("a relocation note does not queue a destination region that is current", function()
    local tick = game.tick
    local destination = {x = POSITION.x + SPAN, y = POSITION.y}
    regions.get_region_report_at_position(surface(), destination, {fresh = true, tick = tick})

    regions.note_successful_relocation(surface().index, POSITION, 1, tick, destination)
    local result = regions.process_queue(10, tick)

    assert.equal(1, result.processed)
  end)

  it("mark_dirty queues its region so processing recomputes it", function()
    local first = regions.process_queue(10, game.tick)
    regions.mark_dirty(surface().index, POSITION)
    local second = regions.process_queue(10, game.tick)

    assert.equal(0, first.processed)
    assert.equal(1, second.processed)
    assert.equal(game.tick, regions.get_region_report_at_position(surface(), POSITION).last_updated_tick)
  end)

  it("does not queue a noted region outside every player's active area", function()
    regions.note_tree_loss(surface().index, FAR_POSITION, 1, game.tick)

    local result = regions.process_queue(10, game.tick)
    local report = regions.get_region_report_at_position(surface(), FAR_POSITION)

    assert.equal(0, result.processed)
    assert.equal(0, report.recent_tree_loss)
  end)

  it("refresh queues a dirty far region once a player comes near", function()
    local tick = game.tick
    regions.note_tree_loss(surface().index, FAR_POSITION, 1, tick)
    player().teleport(FAR_POSITION, surface())

    local enqueued = regions.refresh_active_regions(true)
    local result = regions.process_queue(25, tick)
    local report = regions.get_region_report_at_position(surface(), FAR_POSITION)

    assert.is_true(enqueued >= 1)
    assert.equal(0, result.queued)
    assert.equal(1, report.recent_tree_loss)
  end)

  it("skips a queued region that a fresh read recomputed in the meantime", function()
    local tick = game.tick
    regions.note_tree_loss(surface().index, POSITION, 1, tick)
    regions.get_region_report_at_position(surface(), POSITION, {fresh = true, tick = tick})

    local result = regions.process_queue(10, tick)

    assert.equal(0, result.processed)
    assert.equal(0, result.queued)
  end)

  it("queues noted regions around the engineer and around the map view", function()
    local engineer = player().character
    local tick = game.tick
    player().set_controller({type = defines.controllers.remote, surface = surface(), position = FAR_POSITION})
    local view_position = player().position
    regions.note_tree_loss(surface().index, POSITION, 1, tick)
    regions.note_tree_loss(surface().index, FAR_POSITION, 1, tick)
    local result = regions.process_queue(10, tick)
    player().set_controller({type = defines.controllers.character, character = engineer})

    assert.are.same(FAR_POSITION, view_position)
    assert.equal(2, result.processed)
  end)

  it("refreshes the regions around the map view when only the view moves", function()
    local engineer = player().character
    regions.refresh_active_regions(true)
    regions.process_queue(100, game.tick)
    player().set_controller({type = defines.controllers.remote, surface = surface(), position = FAR_POSITION})
    local enqueued = regions.refresh_active_regions(false)
    local enqueued_again = regions.refresh_active_regions(false)
    player().set_controller({type = defines.controllers.character, character = engineer})

    assert.is_true(enqueued >= 1)
    assert.equal(0, enqueued_again)
  end)
end)
