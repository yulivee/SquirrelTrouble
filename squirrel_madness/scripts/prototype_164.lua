-- PROTOTYPE for issue #164, not for main. Logs what a benchmark run really simulates.
local M = {}

function M.register()
  script.on_nth_tick(601, function(event)
    local feeder_count = #game.surfaces[1].find_entities_filtered({name = {"squirrel-feeder", "squirrel-feeder-empty"}})
    local player = game.players[1]
    log(("P164 check tick=%d feeders=%d drawings=%d registered=%d player=%s,%s zoom=%s"):format(
      event.tick, feeder_count, #rendering.get_all_objects("squirrel_madness"), table_size(storage.feeders),
      player and player.position.x or "-", player and player.position.y or "-", player and player.zoom or "-"))
  end)
end

return M
