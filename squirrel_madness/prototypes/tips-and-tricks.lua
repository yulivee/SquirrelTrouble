data:extend({
  {
    type = "tips-and-tricks-item-category",
    name = "squirrel-madness",
    order = "z-[squirrel-madness]"
  },
  {
    type = "tips-and-tricks-item",
    name = "squirrels-avoid-tunnels",
    tag = "[entity=squirrel]",
    category = "squirrel-madness",
    order = "a",
    -- This technology unlocks the underground belt.
    trigger = {
      type = "research",
      technology = "logistics"
    }
  },
  {
    type = "tips-and-tricks-item",
    name = "count-squirrels-on-belts",
    tag = "[entity=squirrel]",
    category = "squirrel-madness",
    order = "b",
    -- This technology unlocks the combinators.
    trigger = {
      type = "research",
      technology = "circuit-network"
    }
  }
})
