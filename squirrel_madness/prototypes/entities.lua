-- constants.lua is pure data with no runtime references, so the data stage can share it rather than
-- duplicating tuning numbers. Keep it that way.
local constants = require("scripts.constants")

-- Shows the feeder's protection radius while the item is in the cursor and while a placed feeder is
-- selected, so belt coverage can be planned before committing to a position.
---@return data.RadiusVisualisationSpecification
local function feeder_radius_visualisation()
  return {
    sprite = {
      filename = "__base__/graphics/entity/electric-mining-drill/electric-mining-drill-radius-visualization.png",
      width = 10,
      height = 10
    },
    distance = constants.squirrel_feeder_protection_radius,
    offset = {0, 0},
    draw_in_cursor = true,
    draw_on_selection = true
  }
end

---@param source_name string
---@param name string
---@return data.ContainerPrototype
local function clone_container(source_name, name)
  local source = data.raw.container[source_name]
  if not source then
    error("Expected base container prototype " .. source_name .. " to exist")
  end

  local prototype = table.deepcopy(source)
  prototype.name = name
  prototype.minable = prototype.minable or {} --[[@as data.MinableProperties]]
  prototype.minable.result = name
  return prototype
end

---@param flags data.EntityPrototypeFlags?
---@param flag_name string
---@return data.EntityPrototypeFlags
local function remove_flag(flags, flag_name)
  if not flags then
    return {}
  end

  local filtered = {}

  for _, flag in ipairs(flags) do
    if flag ~= flag_name then
      filtered[#filtered + 1] = flag
    end
  end

  return filtered
end

---@param prototype data.ContainerPrototype
---@param max_health number
---@return data.ContainerPrototype
local function make_feeder_repairable(prototype, max_health)
  prototype.flags = remove_flag(prototype.flags, "not-repairable")
  prototype.max_health = max_health
  return prototype
end

---@param filename string
---@param shadow_filename string
---@param width integer
---@param height integer
---@param shadow_width integer
---@param shadow_height integer
---@param shadow_shift_x number
---@param shadow_shift_y number
---@return data.Sprite
local function feeder_picture(filename, shadow_filename, width, height, shadow_width, shadow_height, shadow_shift_x, shadow_shift_y)
  return {
    layers = {
      {
        filename = filename,
        priority = "extra-high",
        width = width,
        height = height,
        shift = util.by_pixel(0.5, -2),
        scale = 0.5
      },
      {
        filename = shadow_filename,
        priority = "extra-high",
        width = shadow_width,
        height = shadow_height,
        shift = util.by_pixel(shadow_shift_x, shadow_shift_y),
        draw_as_shadow = true,
        scale = 0.5
      }
    }
  }
end

---@param filename string
---@return data.Sprite
local function stash_picture(filename)
  return {
    filename = filename,
    priority = "extra-high",
    width = 1024,
    height = 1024,
    shift = util.by_pixel(0, 6),
    scale = 0.0625
  }
end

local squirrel_scale = 0.581818
local squirrel_shift_x = 0.714844
local squirrel_shift_y =-0.246094
local squirrel_corpse_scale = squirrel_scale * 0.5
local squirrel_shadow_tint = {r = 0, g = 0, b = 0, a = 1}
local squirrel_corpse_name = "squirrel-corpse"

---@param filename string
---@param animation_speed number
---@param draw_as_shadow boolean
---@param frame_count number
---@param stripe_height number
---@param stripe_y number
---@param direction_count number?
---@return data.RotatedAnimation
local function squirrel_animation_layer(filename, animation_speed, draw_as_shadow, frame_count, stripe_height, stripe_y, direction_count)
  direction_count = direction_count or 16
  local layer = {
    width = 132,
    height = 78,
    frame_count = frame_count,
    direction_count = direction_count,
    animation_speed = animation_speed,
    shift = util.by_pixel_hr(squirrel_shift_x, squirrel_shift_y),
    scale = squirrel_scale,
    stripes = {
      {
        filename = filename,
        width_in_frames = math.min(8, direction_count),
        height_in_frames = stripe_height,
        y = stripe_y
      }
    }
  }

  if draw_as_shadow then
    layer.draw_as_shadow = true
    layer.tint = squirrel_shadow_tint
  end

  return layer
end

---@param animation_speed number
---@param frame_count number
---@param stripe_height number
---@param stripe_y number
---@return data.RotatedAnimation
local function squirrel_animation(animation_speed, frame_count, stripe_height, stripe_y)
  return {
    layers = {
      squirrel_animation_layer("__squirrel_madness__/graphics/entities/squirrel/sq.png",
        animation_speed, false, frame_count, stripe_height, stripe_y),
      squirrel_animation_layer("__squirrel_madness__/graphics/entities/squirrel/sq_shadow.png",
        animation_speed, true, frame_count, stripe_height, stripe_y)
    }
  }
end

---@return data.RotatedAnimation
local function squirrel_run_animation()
  return squirrel_animation(0.3, 5, 10, 0)
end

---@return data.RotatedAnimation
local function squirrel_sitting_animation()
  return squirrel_animation(0.01, 1, 2, 10 * 78)
end

---@return data.RotatedAnimation
local function squirrel_corpse_animation()
  return {
    layers = {
      {
        filename = "__squirrel_madness__/graphics/entities/squirrel/sq_dead.png",
        priority = "extra-high",
        width = 137,
        height = 78,
        frame_count = 1,
        direction_count = 1,
        shift = util.by_pixel_hr(squirrel_shift_x, squirrel_shift_y),
        scale = squirrel_corpse_scale
      },
      {
        filename = "__squirrel_madness__/graphics/entities/squirrel/sq_dead_shadow.png",
        priority = "extra-high",
        width = 119,
        height = 74,
        frame_count = 1,
        direction_count = 1,
        shift = util.by_pixel_hr(squirrel_shift_x, squirrel_shift_y),
        draw_as_shadow = true,
        tint = squirrel_shadow_tint,
        scale = squirrel_corpse_scale
      }
    }
  }
end

---@param prototype data.UnitPrototype
---@param animation data.RotatedAnimation
---@return data.UnitPrototype
local function configure_squirrel(prototype, animation)
  prototype.icon = "__squirrel_madness__/graphics/icons/squirrel.png"
  prototype.icon_size = 64
  prototype.flags = {"placeable-player", "placeable-off-grid", "not-repairable", "breaths-air"}
  prototype.subgroup = "capsule"
  prototype.factoriopedia_simulation = nil
  prototype.max_health = 30
  prototype.healing_per_tick = 0
  prototype.vision_distance = 15
  prototype.movement_speed = 0.11
  prototype.distance_per_frame = 0.11
  prototype.collision_box = {{-0.15, -0.15}, {0.15, 0.15}}
  prototype.selection_box = {{-0.75, -0.75}, {0.75, 0.75}}
  prototype.hit_visualization_box = {{-0.15, -0.15}, {0.15, 0.15}}
  prototype.sticker_box = {{-0.15, -0.15}, {0.15, 0.15}}
  prototype.selectable_in_game = true
  prototype.distraction_cooldown = 30
  prototype.damaged_trigger_effect = nil
  prototype.absorptions_to_join_attack = nil
  prototype.working_sound = nil
  prototype.walking_sound = nil
  prototype.running_sound_animation_positions = nil
  prototype.water_reflection = nil
  prototype.ai_settings = prototype.ai_settings or {}
  prototype.ai_settings.destroy_when_commands_fail = false
  prototype.run_animation = animation
  prototype.attack_parameters = prototype.attack_parameters or {}
  prototype.attack_parameters.sound = nil
  prototype.attack_parameters.range = 0.01
  prototype.attack_parameters.animation = table.deepcopy(animation)
  prototype.corpse = nil
  prototype.dying_explosion = nil
  prototype.dying_sound = nil

  local squirrel_attack_effects = prototype.attack_parameters.ammo_type
    and prototype.attack_parameters.ammo_type.action
    and prototype.attack_parameters.ammo_type.action.action_delivery
    and prototype.attack_parameters.ammo_type.action.action_delivery.target_effects

  if squirrel_attack_effects and squirrel_attack_effects.damage then
    squirrel_attack_effects.damage.amount = 0
  end

  return prototype
end

local survey_station_frame_count = 20

-- All layers need the same number of directions, but the shadow is one image.
---@param filename string
---@param count integer
---@return string[]
local function repeated_filename(filename, count)
  local filenames = {}
  for index = 1, count do
    filenames[index] = filename
  end

  return filenames
end

---@return data.RadarPrototype
local function create_survey_station()
  local source = data.raw.radar and data.raw.radar["radar"]
  if not source then
    error("Expected base radar prototype to exist")
  end

  local prototype = table.deepcopy(source)

  prototype.name = "forest-survey-station"
  prototype.icon = "__squirrel_madness__/graphics/icons/forest-survey-station.png"
  prototype.icon_size = 64
  prototype.icons = nil
  prototype.minable = {mining_time = 0.2, result = "forest-survey-station"}
  prototype.fast_replaceable_group = nil
  prototype.localised_name = {"entity-name.forest-survey-station"}
  prototype.localised_description = {"entity-description.forest-survey-station"}
  prototype.energy_usage = "60kW"
  prototype.energy_per_sector = "1J"
  prototype.energy_per_nearby_scan = "1J"
  prototype.max_distance_of_sector_revealed = 0
  prototype.max_distance_of_nearby_sector_revealed = 0
  prototype.radius_minimap_visualisation_color = {0, 0, 0, 0}
  prototype.working_sound = nil
  prototype.open_sound = nil
  prototype.close_sound = nil
  prototype.integration_patch = nil
  -- A radar shows its pictures by rotation, not as an animation. Each
  -- frame is one direction, so a full turn plays the animation once.
  prototype.rotation_speed = 0.01
  prototype.pictures = {
    layers = {
      {
        filename = "__squirrel_madness__/graphics/entities/structures/forest-survey-station/radio-station-hr-animation-1.png",
        priority = "low",
        width = 160,
        height = 290,
        direction_count = survey_station_frame_count,
        line_length = 8,
        apply_projection = false,
        shift = util.by_pixel(0, -36),
        scale = 0.5
      },
      {
        filename = "__squirrel_madness__/graphics/entities/structures/forest-survey-station/radio-station-hr-emission-1.png",
        priority = "low",
        width = 160,
        height = 290,
        direction_count = survey_station_frame_count,
        line_length = 8,
        apply_projection = false,
        shift = util.by_pixel(0, -36),
        scale = 0.5,
        draw_as_glow = true,
        blend_mode = "additive"
      },
      {
        filenames = repeated_filename(
          "__squirrel_madness__/graphics/entities/structures/forest-survey-station/radio-station-hr-shadow.png",
          survey_station_frame_count
        ),
        lines_per_file = 1,
        line_length = 1,
        priority = "low",
        width = 400,
        height = 350,
        direction_count = survey_station_frame_count,
        apply_projection = false,
        shift = util.by_pixel(1, -34),
        draw_as_shadow = true,
        scale = 0.5
      }
    }
  }

  return prototype
end

---@param source_name string
---@param new_name string
---@return data.TreePrototype
local function clone_tree(source_name, new_name)
  local source = data.raw.tree and data.raw.tree[source_name]
  if not source then
    error("Expected base tree prototype " .. source_name .. " to exist")
  end

  local prototype = table.deepcopy(source)
  prototype.name = new_name
  prototype.localised_name = {"entity-name." .. new_name}
  prototype.localised_description = {"entity-description." .. new_name}
  prototype.autoplace = nil
  prototype.order = "a[tree]-z[" .. new_name .. "]"
  return prototype
end

---@param source_name string
---@param new_name string
---@return data.CorpsePrototype
local function clone_corpse(source_name, new_name)
  local source = data.raw["corpse"] and data.raw["corpse"][source_name]
  if not source then
    error("Expected base corpse prototype " .. source_name .. " to exist")
  end

  local prototype = table.deepcopy(source)
  prototype.name = new_name
  prototype.localised_name = {"entity-name." .. new_name}
  prototype.localised_description = {"entity-description." .. new_name}
  return prototype
end

---@param source_name string
---@param new_name string
---@return data.UnitPrototype
local function clone_unit(source_name, new_name)
  local source = data.raw.unit and data.raw.unit[source_name]
  if not source then
    error("Expected base unit prototype " .. source_name .. " to exist")
  end

  local prototype = table.deepcopy(source)
  prototype.name = new_name
  prototype.localised_name = {"entity-name." .. new_name}
  prototype.localised_description = {"entity-description." .. new_name}
  prototype.autoplace = nil
  prototype.order = "b[animal]-a[" .. new_name .. "]"
  return prototype
end

local feeder = clone_container("wooden-chest", "squirrel-feeder")
feeder.radius_visualisation_specification = feeder_radius_visualisation()
make_feeder_repairable(feeder, 150)
feeder.icon = "__squirrel_madness__/graphics/icons/wooden-feeder-icon.png"
feeder.icon_size = 64
feeder.inventory_size = 1
feeder.fast_replaceable_group = nil
feeder.icon_draw_specification = {scale = 0, scale_for_many = 0}
feeder.localised_description = {"entity-description.squirrel-feeder"}
feeder.picture = feeder_picture(
  "__squirrel_madness__/graphics/entities/structures/empty-wooden-feeder.png",
  "__squirrel_madness__/graphics/entities/structures/wooden-feeder-shadow.png",
  62,
  72,
  104,
  40,
  10,
  6.5
)

local steel_feeder = clone_container("steel-chest", "steel-squirrel-feeder")
steel_feeder.radius_visualisation_specification = feeder_radius_visualisation()
make_feeder_repairable(steel_feeder, 400)
steel_feeder.icon = "__squirrel_madness__/graphics/icons/steel-feeder-icon.png"
steel_feeder.icon_size = 64
steel_feeder.inventory_size = 2
steel_feeder.fast_replaceable_group = nil
steel_feeder.icon_draw_specification = {scale = 0, scale_for_many = 0}
steel_feeder.localised_description = {"entity-description.steel-squirrel-feeder"}
steel_feeder.picture = feeder_picture(
  "__squirrel_madness__/graphics/entities/structures/empty-steel-feeder.png",
  "__squirrel_madness__/graphics/entities/structures/steel-feeder-shadow.png",
  64,
  80,
  110,
  46,
  12,
  7
)

-- The nuts that scripts/feeders/nut_overlay.lua draws on a feeder. They have the canvas of the feeder, so shift
-- and scale are those of feeder_picture.
---@param tier string
---@param width integer
---@param height integer
---@return data.SpritePrototype
local function feeder_nuts(tier, width, height)
  return {
    type = "sprite",
    name = tier .. "-feeder-nuts",
    filename = "__squirrel_madness__/graphics/entities/structures/" .. tier .. "-feeder-nuts.png",
    priority = "extra-high",
    width = width,
    height = height,
    shift = util.by_pixel(0.5, -2),
    scale = 0.5
  }
end

local survey = create_survey_station()

local stash = clone_container("wooden-chest", "forest-stash")
stash.icon = "__base__/graphics/icons/wooden-chest.png"
stash.icon_size = 64
stash.inventory_size = 8
stash.icon_draw_specification = {scale = 0, scale_for_many = 0}
stash.minable = nil
stash.max_health = 1000000
stash.resistances = {
  {type = "physical", percent = 100},
  {type = "impact", percent = 100},
  {type = "explosion", percent = 100},
  {type = "fire", percent = 100},
  {type = "laser", percent = 100},
  {type = "acid", percent = 100},
  {type = "poison", percent = 100},
  {type = "electric", percent = 100}
}
stash.corpse = nil
stash.dying_explosion = nil
stash.localised_description = {"entity-description.forest-stash"}
stash.picture = stash_picture("__squirrel_madness__/graphics/entities/structures/stash.png")

local squirrel_corpse = clone_corpse("small-biter-corpse", squirrel_corpse_name)
squirrel_corpse.icon = "__squirrel_madness__/graphics/icons/squirrel.png"
squirrel_corpse.icon_size = 64
squirrel_corpse.localised_name = {"entity-name.squirrel"}
squirrel_corpse.localised_description = {"entity-description.squirrel"}
squirrel_corpse.animation = squirrel_corpse_animation()
squirrel_corpse.decay_animation = nil
squirrel_corpse.direction_shuffle = nil

local squirrel = configure_squirrel(clone_unit("small-biter", "squirrel"), squirrel_run_animation())
squirrel.corpse = squirrel_corpse_name
local panicked_squirrel = configure_squirrel(clone_unit("small-biter", "squirrel-panicked"), squirrel_run_animation())
panicked_squirrel.corpse = squirrel_corpse_name
local sitting_squirrel = configure_squirrel(clone_unit("small-biter", "squirrel-sitting"), squirrel_sitting_animation())
sitting_squirrel.corpse = squirrel_corpse_name
panicked_squirrel.movement_speed = 0.22
panicked_squirrel.distance_per_frame = 0.22
panicked_squirrel.localised_name = {"entity-name.squirrel"}
panicked_squirrel.localised_description = {"entity-description.squirrel"}
panicked_squirrel.hidden = true
sitting_squirrel.movement_speed = 0.01
sitting_squirrel.distance_per_frame = 0.01
sitting_squirrel.localised_name = {"entity-name.squirrel"}
sitting_squirrel.localised_description = {"entity-description.squirrel"}
sitting_squirrel.hidden = true

---@param name string
---@param row integer
---@return data.UnitPrototype
local function belt_thief_variant(name, row)
  local prototype = table.deepcopy(sitting_squirrel)
  prototype.name = name
  prototype.run_animation = {
    layers = {
      squirrel_animation_layer("__squirrel_madness__/graphics/entities/squirrel/sq_belt_theft.png",
        0.01, false, 1, 1, row * 78, 4),
      squirrel_animation_layer("__squirrel_madness__/graphics/entities/squirrel/sq_belt_theft_shadow.png",
        0.01, true, 1, 1, row * 78, 4)
    }
  }
  prototype.attack_parameters.animation = table.deepcopy(prototype.run_animation)
  return prototype
end

local nut_tree_asset_path = "__squirrel_madness__/graphics/entities/tree/nut-tree/"
local nut_tree_visual_scale = 1.5

---@param sprite data.Animation?
---@param multiplier number
local function scale_sprite(sprite, multiplier)
  if sprite then
    sprite.scale = (sprite.scale or 1) * multiplier
  end
end

---@param box data.BoundingBox?
---@param multiplier number
---@return data.BoundingBox?
local function scale_box(box, multiplier)
  if not box then
    return nil
  end

  local left_top = box[1]
  local right_bottom = box[2]
  local center_x = (left_top[1] + right_bottom[1]) / 2
  local center_y = (left_top[2] + right_bottom[2]) / 2
  local half_width = ((right_bottom[1] - left_top[1]) * multiplier) / 2
  local half_height = ((right_bottom[2] - left_top[2]) * multiplier) / 2

  return {
    {center_x - half_width, center_y - half_height},
    {center_x + half_width, center_y + half_height}
  }
end

---@return data.TreeVariation
local function nut_tree_variation()
  local source_tree = data.raw.tree and data.raw.tree["tree-05"]
  if not source_tree or not source_tree.variations or not source_tree.variations[10] then
    error("Expected base tree-05 variation j to exist")
  end

  local variation = table.deepcopy(source_tree.variations[10])
  variation.trunk.filename = nut_tree_asset_path .. "nut-tree-trunk.png"
  variation.leaves.filename = nut_tree_asset_path .. "nut-tree-leaves_2.png"

  if variation.normal then
    variation.normal.filename = nut_tree_asset_path .. "nut-tree-normal.png"
  end

  if variation.shadow then
    variation.shadow.filename = nut_tree_asset_path .. "nut-tree-shadow.png"
  end

  scale_sprite(variation.trunk, nut_tree_visual_scale)
  scale_sprite(variation.leaves, nut_tree_visual_scale)
  scale_sprite(variation.normal, nut_tree_visual_scale)
  scale_sprite(variation.shadow, nut_tree_visual_scale)

  return variation
end

local nut_tree_stump = clone_corpse("tree-01-stump", "nut-tree-stump")
nut_tree_stump.order = "d[remnants]-a[tree]-z[nut-tree-stump]"
nut_tree_stump.animation = {
  {
    filename = nut_tree_asset_path .. "nut-tree-stump.png",
    width = 56,
    height = 62,
    direction_count = 1,
    shift = util.by_pixel(1, -4),
    scale = 0.5
  }
}

local nut_tree = clone_tree("tree-05", "nut-tree")
nut_tree.icon = "__base__/graphics/icons/tree-05.png"
nut_tree.icon_size = 64
nut_tree.corpse = "nut-tree-stump"
nut_tree.remains_when_mined = "nut-tree-stump"
nut_tree.variations = {nut_tree_variation()}
nut_tree.variation_weights = {1}
nut_tree.collision_box = scale_box(nut_tree.collision_box, nut_tree_visual_scale)
nut_tree.selection_box = scale_box(nut_tree.selection_box, nut_tree_visual_scale)
nut_tree.emissions_per_second = {pollution = -0.003}
-- 10 nuts per harvest: two harvests stock a feeder past stocked_feeder_threshold. The old yield of 5
-- made the mod's core mitigation cost four harvests per feeder and forty to fill a steel one.
nut_tree.minable = {
  mining_particle = "wooden-particle",
  mining_time = 0.55,
  result = "nut",
  count = 10
}

local harvested_nut_tree = clone_tree("dry-tree", "nut-tree-harvested")
harvested_nut_tree.icon = "__base__/graphics/icons/dry-tree.png"
harvested_nut_tree.icon_size = 64
harvested_nut_tree.emissions_per_second = {pollution = -0.0015}
-- Felling a picked nut tree yields the same wood as any vanilla tree. Harvesting is renewable and
-- free; taking the wood is the permanent choice and carries the deforestation penalty.
harvested_nut_tree.minable = {
  mining_particle = "wooden-particle",
  mining_time = 0.35,
  result = "wood",
  count = 4
}
harvested_nut_tree.localised_description = {"entity-description.nut-tree-harvested"}

local nut_sapling = clone_tree("dry-tree", "nut-sapling")
nut_sapling.icon = "__base__/graphics/icons/tree-04.png"
nut_sapling.icon_size = 64
nut_sapling.emissions_per_second = {pollution = -0.0005}
nut_sapling.minable = {
  mining_particle = "wooden-particle",
  mining_time = 0.2,
  result = "nut-sapling",
  count = 1
}
nut_sapling.localised_description = {"entity-description.nut-sapling"}

-- The condition that Space Age gives to the chests of the base game: no feeders on space platforms.
-- Without Space Age, the game refuses to load a prototype with surface conditions.
if mods["space-age"] then
  for _, prototype in ipairs({feeder, steel_feeder}) do
    prototype.surface_conditions = {{property = "gravity", min = 0.1}}
  end
end

data:extend({
  squirrel_corpse,
  squirrel,
  panicked_squirrel,
  sitting_squirrel,
  belt_thief_variant(constants.names.squirrel_belt_crouching, 0),
  belt_thief_variant(constants.names.squirrel_belt_reaching, 1),
  belt_thief_variant(constants.names.squirrel_belt_holding, 2),
  nut_tree_stump,
  nut_tree,
  harvested_nut_tree,
  nut_sapling,
  feeder,
  steel_feeder,
  feeder_nuts("wooden", 62, 72),
  feeder_nuts("steel", 64, 80),
  survey,
  stash
})
