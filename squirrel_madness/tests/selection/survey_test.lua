-- Behavioral tests for scripts/selection/survey.lua: the exact report that an
-- engineer gets near a powered survey station.

local constants = require("scripts.constants")
local regions = require("scripts.regions.module")
local selection = require("scripts.selection.module")

local POSITION = {x = 3600, y = 3000}

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

describe("selection survey report", function()
  before_each(function()
    storage.regions = {}
    surface().request_to_generate_chunks(POSITION, 3)
    surface().force_generate_chunk_requests()
  end)

  after_each(function()
    storage.regions = {}
  end)

  it("lists squirrel deaths, rough handling and relocations in the exact report", function()
    regions.note_squirrel_death(surface().index, POSITION, 1, game.tick)
    regions.note_rough_handling(surface().index, POSITION, 1, game.tick)
    regions.note_successful_relocation(surface().index, POSITION, 1, game.tick)

    local printed = {}
    local reader = {
      surface = surface(),
      print = function(message)
        printed[message[1]] = message
      end
    }
    selection.survey.print_result(reader, {mode = "exact", anchor_position = POSITION})

    local forces = printed["message.squirrel-madness-region-forces"]
    assert.is_table(forces)
    assert.equal(constants.squirrel_death_penalty_per_event, forces[9])
    assert.equal(constants.squirrel_rough_handling_penalty_per_event, forces[10])
    assert.equal(constants.relocation_bonus_per_event, forces[11])
  end)
end)
