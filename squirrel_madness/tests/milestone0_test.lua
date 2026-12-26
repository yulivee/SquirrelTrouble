local constants = require("scripts.constants")
local feeders = require("scripts.feeders.module")

local function surface()
  return game.surfaces["nauvis"] or game.surfaces[1]
end

local function player_force()
  return game.forces.player
end

---@param box BoundingBox
---@return number
local function box_width(box)
  ---@cast box BoundingBox.struct
  return box.right_bottom.x - box.left_top.x
end

---@param box BoundingBox
---@return number
local function box_height(box)
  ---@cast box BoundingBox.struct
  return box.right_bottom.y - box.left_top.y
end

local function reset_progression()
  local force = player_force()

  force.reset_technologies()

  for _, technology_name in ipairs({
    constants.technologies.arboriculture,
    constants.technologies.wildlife_diversion,
    constants.technologies.forest_surveying
  }) do
    local technology = force.technologies[technology_name]
    if technology then
      technology.researched = false
    end
  end

  force.reset_technology_effects()
end

before_each(reset_progression)
after_each(reset_progression)

describe("milestone 0 scaffold", function()
  it("registers the core item, entity, recipe, technology, and input prototypes", function()
    assert.is_not_nil(prototypes.item[constants.names.nut])
    assert.is_not_nil(prototypes.item[constants.names.nut_sapling_item])
    assert.is_not_nil(prototypes.item[constants.names.feeder])
    assert.is_not_nil(prototypes.item[constants.names.steel_feeder])
    assert.is_not_nil(prototypes.item[constants.names.survey_station])

    assert.is_not_nil(prototypes.entity[constants.names.nut_tree])
    assert.is_not_nil(prototypes.entity[constants.names.nut_tree_harvested])
    assert.is_not_nil(prototypes.entity[constants.names.nut_sapling])
    assert.is_not_nil(prototypes.entity[constants.names.feeder])
    assert.is_not_nil(prototypes.entity[constants.names.feeder_empty])
    assert.is_not_nil(prototypes.entity[constants.names.steel_feeder])
    assert.is_not_nil(prototypes.entity[constants.names.steel_feeder_empty])
    assert.is_not_nil(prototypes.entity[constants.names.stash])
    assert.is_not_nil(prototypes.entity[constants.names.survey_station])
    assert.is_not_nil(prototypes.entity[constants.names.squirrel])
    assert.is_not_nil(prototypes.entity[constants.names.squirrel_sitting])

    assert.is_not_nil(prototypes.recipe[constants.names.nut_sapling_item])
    assert.is_not_nil(prototypes.recipe[constants.names.feeder])
    assert.is_not_nil(prototypes.recipe[constants.names.steel_feeder])
    assert.is_not_nil(prototypes.recipe[constants.names.survey_station])

    assert.is_not_nil(prototypes.technology[constants.technologies.arboriculture])
    assert.is_not_nil(prototypes.technology[constants.technologies.wildlife_diversion])
    assert.is_not_nil(prototypes.technology[constants.technologies.forest_surveying])
    assert.is_not_nil(prototypes.technology["wildlife-relocation"])
    assert.is_not_nil(prototypes.technology["ecological-stabilization"])

    assert.is_not_nil(prototypes.custom_input[constants.names.survey_input])
    assert.is_not_nil(prototypes.custom_input[constants.names.relocation_input])
  end)

  it("keeps nuts lightweight enough to read sensibly in rocket logistics", function()
    local nut = prototypes.item[constants.names.nut]
    local wood = prototypes.item["wood"]

    assert.is_not_nil(nut)
    assert.is_not_nil(wood)
    assert.is_true(nut.weight > 0)
    assert.is_true(nut.weight < wood.weight)
  end)

  it("gives squirrels a readable clickable footprint", function()
    local moving = prototypes.entity[constants.names.squirrel]
    local sitting = prototypes.entity[constants.names.squirrel_sitting]

    assert.is_not_nil(moving)
    assert.is_not_nil(sitting)
    assert.is_true(moving.selectable_in_game)
    assert.equal(moving.selection_box.left_top.x, sitting.selection_box.left_top.x)
    assert.equal(moving.selection_box.right_bottom.x, sitting.selection_box.right_bottom.x)
    assert.is_true((moving.selection_box.right_bottom.x - moving.selection_box.left_top.x) >= 1.4)
    assert.is_true((moving.collision_box.right_bottom.x - moving.collision_box.left_top.x) > 0)
    assert.is_true((moving.collision_box.right_bottom.x - moving.collision_box.left_top.x) < (moving.selection_box.right_bottom.x - moving.selection_box.left_top.x))
    assert.equal(moving.selection_box.left_top.x, -moving.selection_box.right_bottom.x)
  end)

  it("makes mature nut trees visibly larger than their vanilla source footprint", function()
    local nut_tree = prototypes.entity[constants.names.nut_tree]
    local source_tree = prototypes.entity["tree-05"]

    assert.is_not_nil(nut_tree)
    assert.is_not_nil(source_tree)
    assert.is_true(box_width(nut_tree.selection_box) > box_width(source_tree.selection_box))
    assert.is_true(box_height(nut_tree.selection_box) > box_height(source_tree.selection_box))
    assert.is_true(box_width(nut_tree.collision_box) > box_width(source_tree.collision_box))
    assert.is_true(box_height(nut_tree.collision_box) > box_height(source_tree.collision_box))
  end)

  it("sorts the nut tree stump with tree remnants without reordering the squirrel corpse", function()
    local stump = prototypes.entity["nut-tree-stump"]
    local corpse = prototypes.entity[constants.names.squirrel_corpse]

    assert.is_not_nil(stump)
    assert.is_not_nil(corpse)
    assert.equal("d[remnants]-a[tree]-z[nut-tree-stump]", stump.order)
    assert.not_equal(stump.order, corpse.order)
  end)

  it("keeps both squirrel variants registered for movement and belt sitting", function()
    local moving = prototypes.entity[constants.names.squirrel]
    local sitting = prototypes.entity[constants.names.squirrel_sitting]

    assert.is_not_nil(moving)
    assert.is_not_nil(sitting)
    assert.equal(moving.type, sitting.type)
    assert.equal(moving.collision_box.left_top.x, sitting.collision_box.left_top.x)
    assert.equal(moving.collision_box.right_bottom.x, sitting.collision_box.right_bottom.x)
    assert.equal(moving.selection_box.left_top.y, sitting.selection_box.left_top.y)
    assert.equal(moving.selection_box.right_bottom.y, sitting.selection_box.right_bottom.y)
  end)

  it("leaves a dedicated squirrel corpse behind when a squirrel dies", function()
    local position = {x = 28, y = 28}

    assert.is_not_nil(prototypes.entity[constants.names.squirrel_corpse])

    for _, entity in ipairs(surface().find_entities_filtered({
      name = constants.names.squirrel_corpse,
      position = position,
      radius = 2
    })) do
      entity.destroy()
    end

    local squirrel = surface().create_entity({
      name = constants.names.squirrel,
      position = position,
      force = player_force()
    })

    assert.is_not_nil(squirrel)
    assert.is_true(squirrel.die(player_force()))

    local corpses = surface().find_entities_filtered({
      name = constants.names.squirrel_corpse,
      position = position,
      radius = 2
    })

    assert.equal(1, #corpses)

    corpses[1].destroy()
  end)

  it("unlocks restoration recipes in the intended order", function()
    local force = player_force()

    assert.is_false(force.recipes[constants.names.nut_sapling_item].enabled)
    assert.is_false(force.recipes[constants.names.feeder].enabled)
    assert.is_false(force.recipes[constants.names.steel_feeder].enabled)
    assert.is_false(force.recipes[constants.names.survey_station].enabled)

    force.technologies[constants.technologies.arboriculture].researched = true
    force.reset_technology_effects()

    assert.is_true(force.recipes[constants.names.nut_sapling_item].enabled)
    assert.is_true(force.recipes[constants.names.feeder].enabled)
    assert.is_false(force.recipes[constants.names.steel_feeder].enabled)
    assert.is_false(force.recipes[constants.names.survey_station].enabled)

    force.technologies[constants.technologies.wildlife_diversion].researched = true
    force.reset_technology_effects()

    assert.is_true(force.recipes[constants.names.steel_feeder].enabled)
    assert.is_false(force.recipes[constants.names.survey_station].enabled)

    force.technologies[constants.technologies.forest_surveying].researched = true
    force.reset_technology_effects()

    assert.is_true(force.recipes[constants.names.survey_station].enabled)
  end)

  it("makes the wooden feeder reachable with automation science alone", function()
    local technology = prototypes.technology[constants.technologies.arboriculture]
    local force = player_force()

    assert.is_not_nil(technology)

    for _, ingredient in ipairs(technology.research_unit_ingredients) do
      assert.equal("automation-science-pack", ingredient.name)
    end

    force.technologies[constants.technologies.arboriculture].researched = true
    force.reset_technology_effects()

    assert.is_true(force.recipes[constants.names.feeder].enabled)
    assert.is_false(force.technologies[constants.technologies.wildlife_diversion].researched)
  end)

  it("prices the steel feeder as an upgrade of the wooden feeder", function()
    local recipe = prototypes.recipe[constants.names.steel_feeder]
    local amounts = {}

    assert.is_not_nil(recipe)

    for _, ingredient in ipairs(recipe.ingredients) do
      amounts[ingredient.name] = ingredient.amount
    end

    assert.equal(1, amounts[constants.names.feeder])
    assert.equal(4, amounts["steel-plate"])
    assert.is_nil(amounts["steel-chest"])
    assert.is_nil(amounts["iron-stick"])
  end)

  it("advertises the feeder protection radius on every feeder variant", function()
    for _, feeder_name in ipairs(constants.feeder_entity_names) do
      local prototype = prototypes.entity[feeder_name]

      assert.is_not_nil(prototype)

      local spec = prototype.radius_visualisation_specification

      -- proves the engine stored the specification rather than silently dropping it
      assert.is_not_nil(spec)
      assert.equal(feeders.protection_radius(feeder_name), spec.distance)
      assert.is_true(spec.draw_in_cursor)
      assert.is_true(spec.draw_on_selection)
    end
  end)

  it("keeps feeders useless as general purpose storage", function()
    local wooden = prototypes.entity[constants.names.feeder]
    local steel = prototypes.entity[constants.names.steel_feeder]
    local steel_chest = prototypes.entity["steel-chest"]

    assert.is_not_nil(wooden)
    assert.is_not_nil(steel)
    assert.is_not_nil(steel_chest)

    local wooden_slots = wooden.get_inventory_size(defines.inventory.chest)
    local steel_slots = steel.get_inventory_size(defines.inventory.chest)
    local chest_slots = steel_chest.get_inventory_size(defines.inventory.chest)

    assert.is_true(steel_slots > wooden_slots)
    assert.is_true(steel_slots <= 4)
    assert.is_true(chest_slots >= steel_slots * 8)
  end)

  it("keeps the wooden feeder cheap enough for early wood scarcity", function()
    local recipe = prototypes.recipe[constants.names.feeder]
    local amounts = {}

    assert.is_not_nil(recipe)

    for _, ingredient in ipairs(recipe.ingredients) do
      amounts[ingredient.name] = ingredient.amount
    end

    assert.equal(1, amounts["wood"])
    assert.equal(1, amounts["iron-plate"])
    assert.is_nil(amounts["iron-stick"])
  end)

  it("gives steel feeders double the nut capacity of the wooden feeder", function()
    local wooden = surface().create_entity({
      name = constants.names.feeder_empty,
      position = {x = 8, y = 8},
      force = player_force()
    })
    local steel = surface().create_entity({
      name = constants.names.steel_feeder_empty,
      position = {x = 12, y = 8},
      force = player_force()
    })
    local wooden_inventory = wooden.get_inventory(defines.inventory.chest)
    local steel_inventory = steel.get_inventory(defines.inventory.chest)

    assert.equal(100, wooden_inventory.insert({name = constants.names.nut, count = 200}))
    assert.equal(200, steel_inventory.insert({name = constants.names.nut, count = 200}))

    if wooden and wooden.valid then
      wooden.destroy()
    end

    if steel and steel.valid then
      steel.destroy()
    end
  end)

  it("keeps feeder variants sturdier than their chest bases", function()
    local wooden_chest = surface().create_entity({
      name = "wooden-chest",
      position = {x = 16, y = 8},
      force = player_force()
    })
    local wooden_feeder = surface().create_entity({
      name = constants.names.feeder_empty,
      position = {x = 18, y = 8},
      force = player_force()
    })
    local steel_chest = surface().create_entity({
      name = "steel-chest",
      position = {x = 20, y = 8},
      force = player_force()
    })
    local steel_feeder = surface().create_entity({
      name = constants.names.steel_feeder_empty,
      position = {x = 22, y = 8},
      force = player_force()
    })

    assert.is_true(wooden_feeder.health > wooden_chest.health)
    assert.is_true(steel_feeder.health > steel_chest.health)

    if wooden_chest and wooden_chest.valid then
      wooden_chest.destroy()
    end

    if wooden_feeder and wooden_feeder.valid then
      wooden_feeder.destroy()
    end

    if steel_chest and steel_chest.valid then
      steel_chest.destroy()
    end

    if steel_feeder and steel_feeder.valid then
      steel_feeder.destroy()
    end
  end)

  it("lets the player repair every feeder variant", function()
    for _, feeder_name in ipairs(constants.feeder_entity_names) do
      assert.is_false(prototypes.entity[feeder_name].has_flag("not-repairable"))
    end
  end)

  it("disables vanilla chest item overlays on feeder variants", function()
    for _, name in ipairs({
      constants.names.feeder,
      constants.names.feeder_empty,
      constants.names.steel_feeder,
      constants.names.steel_feeder_empty
    }) do
      local spec = prototypes.entity[name].icon_draw_specification
      assert.is_not_nil(spec)
      assert.equal(0, spec.scale)
      assert.equal(0, spec.scale_for_many)
    end
  end)

  it("disables vanilla chest item overlays on forest stashes", function()
    local stash = prototypes.entity[constants.names.stash]
    local spec = stash.icon_draw_specification

    assert.is_not_nil(stash)
    assert.is_not_nil(spec)
    assert.equal(0, spec.scale)
    assert.equal(0, spec.scale_for_many)
  end)

  it("keeps forest stashes intact after heavy direct damage", function()
    local stash = surface().create_entity({
      name = constants.names.stash,
      position = {x = 10, y = 10},
      force = "neutral"
    })

    assert.is_not_nil(stash)
    stash.damage(10000, game.forces.player)
    assert.is_true(stash.valid)

    if stash and stash.valid then
      stash.destroy()
    end
  end)

  it("places the survey station as a powered radar scaffold instead of a container", function()
    local entity = surface().create_entity({
      name = constants.names.survey_station,
      position = {x = 8, y = 8},
      force = player_force()
    })

    assert.is_not_nil(entity)
    assert.equal("radar", entity.type)
    assert.is_nil(entity.get_inventory(defines.inventory.chest))
    assert.is_nil(entity.get_module_inventory())

    if entity and entity.valid then
      entity.destroy()
    end
  end)

  it("defangs the inherited biter attack on squirrels", function()
    local squirrel = prototypes.entity[constants.names.squirrel]

    assert.is_not_nil(squirrel)
    assert.is_not_nil(squirrel.attack_parameters)
    assert.is_true(squirrel.attack_parameters.range > 0)
    assert.is_true(squirrel.attack_parameters.range < 0.02)
    assert.is_nil(squirrel.attack_parameters.sound)
    assert.is_not_nil(squirrel.collision_mask)
    assert.is_not_nil(squirrel.collision_mask.layers)
    assert.is_not_nil(next(squirrel.collision_mask.layers))
  end)

end)
