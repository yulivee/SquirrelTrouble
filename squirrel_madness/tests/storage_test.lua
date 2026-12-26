-- Behavioral tests for scripts/storage.lua: the central storage setup that
-- on_init and on_configuration_changed run. Each test sets the key under
-- test, runs the setup and reads storage afterwards. The selection locks are
-- restored after each test so that other tests keep their state. The squirrel
-- region targets, squirrel step feedback and ignored squirrel removals keys are
-- not restored, because the setup always clears them.

local storage_lib = require("scripts.storage")

describe("storage setup", function()
  local saved_locks

  before_each(function()
    saved_locks = storage.squirrel_selection_locks
  end)

  after_each(function()
    storage.squirrel_selection_locks = saved_locks
  end)

  it("sets up the squirrel selection locks table", function()
    storage.squirrel_selection_locks = nil

    storage_lib.ensure()

    assert.are.same({}, storage.squirrel_selection_locks)
  end)

  it("keeps existing squirrel selection locks", function()
    storage.squirrel_selection_locks = {[1] = 42}

    storage_lib.ensure()

    assert.are.same({[1] = 42}, storage.squirrel_selection_locks)
  end)

  it("does not set up the squirrel region targets key", function()
    storage.squirrel_region_targets = nil

    storage_lib.ensure()

    assert.is_nil(storage.squirrel_region_targets)
  end)

  it("clears the squirrel region targets table that old saves keep", function()
    storage.squirrel_region_targets = {[1] = {target = 42}}

    storage_lib.ensure()

    assert.is_nil(storage.squirrel_region_targets)
  end)

  it("clears the squirrel step feedback that old saves keep", function()
    storage.squirrel_step_feedback = {player_index = 1, tick = 42}

    storage_lib.ensure()

    assert.is_nil(storage.squirrel_step_feedback)
  end)

  it("clears the ignored squirrel removals that old saves keep", function()
    storage.squirrel_ignored_removals = {[42] = true}

    storage_lib.ensure()

    assert.is_nil(storage.squirrel_ignored_removals)
  end)
end)
