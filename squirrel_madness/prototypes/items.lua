data:extend({
  {
    type = "item",
    name = "nut",
    icon = "__squirrel_madness__/graphics/icons/nut.png",
    icon_size = 64,
    subgroup = "intermediate-product",
    order = "n[squirrel]-a[nut]",
    stack_size = 100,
    weight = 100 * grams
  },
  {
    type = "item",
    name = "nut-sapling",
    icon = "__base__/graphics/icons/tree-04.png",
    icon_size = 64,
    subgroup = "intermediate-product",
    order = "n[squirrel]-a[sapling]",
    place_result = "nut-sapling",
    stack_size = 100
  },
  {
    type = "item",
    name = "squirrel-feeder",
    icon = "__squirrel_madness__/graphics/icons/wooden-feeder-icon.png",
    icon_size = 64,
    subgroup = "storage",
    order = "n[squirrel]-b[feeder]",
    place_result = "squirrel-feeder",
    stack_size = 50
  },
  {
    type = "item",
    name = "steel-squirrel-feeder",
    icon = "__squirrel_madness__/graphics/icons/steel-feeder-icon.png",
    icon_size = 64,
    subgroup = "storage",
    order = "n[squirrel]-c[feeder-upgrade]",
    place_result = "steel-squirrel-feeder",
    stack_size = 50
  },
  {
    type = "item",
    name = "forest-survey-station",
    icon = "__squirrel_madness__/graphics/icons/forest-survey-station.png",
    icon_size = 64,
    subgroup = "production-machine",
    order = "n[squirrel]-d[survey]",
    place_result = "forest-survey-station",
    stack_size = 20
  },
  -- Lies under a squirrel on a belt and blocks its place. The picture on the belt is empty, because the player
  -- sees the squirrel there. The icon appears where the game lists the items on a belt.
  {
    type = "item",
    name = "squirrel-belt-placeholder",
    icon = "__squirrel_madness__/graphics/icons/squirrel.png",
    icon_size = 64,
    pictures = {filename = "__core__/graphics/empty.png", size = 1},
    -- It is not hidden, so that the player can choose it as a signal and as a filter.
    hidden_in_factoriopedia = true,
    auto_recycle = false,
    stack_size = 1
  }
})
