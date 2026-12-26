-- Behavioral tests for scripts/squirrels/decisions.lua: what a squirrel does when it is idle, when it
-- arrives, and when its time is over. The tests of the other files cover the actions in detail.

local constants = require("scripts.constants")
local excursion = require("scripts.squirrels.excursion")
local scene = require("tests.squirrels.scene")
local squirrels = require("scripts.squirrels.module")
local target_ops = require("scripts.squirrels.target")
local theft_scene = require("tests.squirrels.theft_scene")

describe("squirrels.decisions in the game loop", function()
  local TICK = theft_scene.TICK

  before_each(theft_scene.set_up)
  after_each(theft_scene.tear_down)

  -- The belt is outside the local search radius of a calm or curious squirrel, but close enough for an excursion.
  it("makes an idle squirrel roam towards a belt that it sees from far away", function()
    local _, record = theft_scene.spawn_squirrel()
    local home = record.home_position
    local belt = theft_scene.place("transport-belt", {x = home.x + 16, y = home.y})
    assert.is_true(belt.get_transport_line(1).insert_at(0.5, {name = "iron-plate", count = 1}))
    record.mode = "idle"
    record.next_decision_tick = TICK

    squirrels.on_tick(TICK)

    assert.equal("roam", record.mode)
    assert.is_not_nil(record.excursion_target)
    assert.equal(belt, record.excursion_target.entity)
    assert.equal("iron-plate", record.excursion_target.item_name)
    assert.equal("inspect", record.excursion_intent)
    assert.is_true(record.destination.x > home.x)
  end)

  it("makes a roaming squirrel approach the belt that it set out for", function()
    local _, record = theft_scene.spawn_squirrel()
    local belt = theft_scene.place("transport-belt", {x = scene.BELT_ORIGIN.x + 8, y = scene.BELT_ORIGIN.y})
    assert.is_true(record.entity.teleport({x = belt.position.x + 1, y = belt.position.y}))
    assert.is_true(belt.get_transport_line(1).insert_at(0.5, {name = "iron-plate", count = 1}))
    record.mode = "roam"
    record.action_due_tick = TICK + 1
    excursion.set_excursion_focus(record, target_ops.serialize_target(belt, "belt", "iron-plate", 1), "inspect")

    squirrels.on_tick(TICK)

    assert.equal("approach", record.mode)
    assert.equal("inspect", record.intent)
    assert.equal(belt, record.target.entity)
    assert.equal(TICK + constants.squirrel_move_timeout, record.action_due_tick)
    assert.is_nil(record.excursion_target)
  end)
end)
