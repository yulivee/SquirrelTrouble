-- PROTOTYPE for issue #164, not for main. Measures the cost of nuts that are drawn on a feeder.
local constants = require("scripts.constants")
local feeders = require("scripts.feeders.module")

local FULL, EMPTY = constants.names.feeder, constants.names.feeder_empty

local function clear()
  rendering.clear("squirrel_madness")
  for _, entity in ipairs(game.surfaces[1].find_entities_filtered({type = {"container", "unit", "lamp"}})) do
    entity.destroy()
  end
  storage.feeders = {}
  storage.prototype_164_raw = nil
end

-- A block of 5:3, so that 2000 feeders fit in a window of 16:9 at zoom 0.5.
local function build(count, with_nuts, gap)
  local surface = game.surfaces[1]
  local columns = math.max(1, math.ceil(math.sqrt(count * 5 / 3)))
  local list = {}
  for index = 0, count - 1 do
    local entity = surface.create_entity({
      name = with_nuts and FULL or EMPTY,
      position = {
        (index % columns - math.floor(columns / 2)) * gap + 0.5,
        (math.floor(index / columns) - math.floor(count / columns / 2)) * gap + 0.5
      },
      force = "player"
    })
    if with_nuts then entity.insert({name = constants.names.nut, count = 50}) end
    list[#list + 1] = entity
  end
  return list
end

local function draw(entity)
  return rendering.draw_sprite({
    sprite = "item/nut",
    target = {entity = entity, offset = {0, -0.2}},
    surface = entity.surface,
    x_scale = 0.5,
    y_scale = 0.5,
    render_layer = "higher-object-under"
  })
end

describe("prototype 164", function()
  before_all(function()
    local surface = game.surfaces[1]
    surface.request_to_generate_chunks({0, 0}, 6)
    surface.request_to_generate_chunks({1000, 0}, 4)
    surface.force_generate_chunk_requests()
  end)
  before_each(clear)
  after_each(clear)

  local cases = {}
  for _, count in ipairs({0, 100, 500, 2000, 10000}) do
    cases[#cases + 1] = {name = "plain-" .. count, count = count}
    if count > 0 then cases[#cases + 1] = {name = "drawn-" .. count, count = count, drawn = true} end
  end
  for _, count in ipairs({2000, 10000}) do
    cases[#cases + 1] = {name = "away-plain-" .. count, count = count, away = true}
    cases[#cases + 1] = {name = "away-drawn-" .. count, count = count, drawn = true, away = true}
  end
  -- With the tracking of today, which checks every feeder each 15 ticks.
  cases[#cases + 1] = {name = "tracked-plain-2000", count = 2000, tracked = true}
  cases[#cases + 1] = {name = "tracked-drawn-2000", count = 2000, tracked = true, drawn = true}

  for _, case in ipairs(cases) do
    test("save " .. case.name, function()
      async(600)
      game.speed = 1
      for _, entity in ipairs(build(case.count, true, 1)) do
        if case.drawn then draw(entity) end
      end
      storage.prototype_164_raw = not case.tracked
      local player = game.players[1]
      player.set_controller({type = defines.controllers.spectator})
      player.teleport({case.away and 1000 or 0, 0}, game.surfaces[1])
      player.zoom = 0.5
      after_ticks(2, function()
        game.take_screenshot({
          player = player, surface = player.surface, position = player.position, zoom = player.zoom,
          resolution = {1600, 900}, path = "p164-" .. case.name .. ".png"
        })
        game.autosave_enabled = true
        game.auto_save("p164-" .. case.name)
        after_ticks(30, done)
      end)
    end)
  end

  -- The new and the old way, in turns, so that a slow phase of the machine hits both.
  for _, wired in ipairs({false, true}) do
    test("transition " .. (wired and "wired" or "bare"), function()
      local count = 500
      local list = build(count, true, 2)
      if wired then
        for index = 2, count do
          list[index].get_wire_connector(defines.wire_connector_id.circuit_red, true).connect_to(
            list[index - 1].get_wire_connector(defines.wire_connector_id.circuit_red, true), false)
        end
      end
      local objects = {}
      for round = 1, 20 do
        for index, entity in ipairs(list) do feeders.register(entity); objects[index] = false end

        local profiler = helpers.create_profiler()
        for index = 1, count do objects[index] = draw(list[index]) end
        for index = 1, count do objects[index].destroy() end
        profiler.stop()
        profiler.divide(count)
        log({"", "P164 transition ", wired and "wired" or "bare", " draw+destroy round=", round, " ", profiler})

        profiler = helpers.create_profiler()
        for index = 1, count do list[index] = feeders.prototype_replace_variant(list[index], EMPTY) end
        for index = 1, count do list[index] = feeders.prototype_replace_variant(list[index], FULL) end
        profiler.stop()
        profiler.divide(count)
        log({"", "P164 transition ", wired and "wired" or "bare", " replace_variant*2 round=", round, " ", profiler})

        -- What sync_entity costs without any change. Both ways pay it.
        profiler = helpers.create_profiler()
        for index = 1, count do feeders.sync_entity(list[index]) end
        profiler.stop()
        profiler.divide(count)
        log({"", "P164 transition ", wired and "wired" or "bare", " sync_entity-unchanged round=", round, " ", profiler})
      end
      assert.are_equal(FULL, list[1].name)
      assert.are_equal(50, list[1].get_item_count(constants.names.nut))
    end)
  end
end)
