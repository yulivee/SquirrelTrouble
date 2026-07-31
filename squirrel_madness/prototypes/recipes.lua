data:extend({
  {
    type = "recipe",
    name = "nut-sapling",
    enabled = false,
    energy_required = 1,
    ingredients = {
      {type = "item", name = "nut", amount = 2}
    },
    results = {
      {type = "item", name = "nut-sapling", amount = 1}
    }
  },
  {
    type = "recipe",
    name = "squirrel-feeder",
    enabled = false,
    energy_required = 2,
    ingredients = {
      {type = "item", name = "wood", amount = 1},
      {type = "item", name = "iron-plate", amount = 1}
    },
    results = {
      {type = "item", name = "squirrel-feeder", amount = 1}
    }
  },
  {
    type = "recipe",
    name = "steel-squirrel-feeder",
    enabled = false,
    energy_required = 2,
    ingredients = {
      {type = "item", name = "squirrel-feeder", amount = 1},
      {type = "item", name = "steel-plate", amount = 4}
    },
    results = {
      {type = "item", name = "steel-squirrel-feeder", amount = 1}
    }
  },
  {
    type = "recipe",
    name = "forest-survey-station",
    enabled = false,
    energy_required = 2,
    ingredients = {
      {type = "item", name = "wood", amount = 4},
      {type = "item", name = "iron-plate", amount = 6},
      {type = "item", name = "electronic-circuit", amount = 4}
    },
    results = {
      {type = "item", name = "forest-survey-station", amount = 1}
    }
  }
})
