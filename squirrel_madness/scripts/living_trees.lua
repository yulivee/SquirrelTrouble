-- The rule for living trees (see GLOSSARY.md). Prototype type "tree" alone does
-- not answer it: nut saplings and the vanilla dead trunks have that type too.
-- Leaf module: regions, habitat and squirrels can all require it.

local constants = require("scripts.constants")

local living_trees = {}

local not_living_names = {constants.names.nut_sapling}
for _, name in ipairs(constants.dead_tree_entity_names) do
  not_living_names[#not_living_names + 1] = name
end

local is_not_living_name = {}
for _, name in ipairs(not_living_names) do
  is_not_living_name[name] = true
end

---@param entity LuaEntity
---@return boolean
function living_trees.is_living(entity)
  return entity.type == "tree" and not is_not_living_name[entity.name]
end

---@param surface LuaSurface
---@param area BoundingBox
---@return integer
function living_trees.count(surface, area)
  return surface.count_entities_filtered({area = area, type = "tree"})
    - surface.count_entities_filtered({area = area, name = not_living_names})
end

---@param surface LuaSurface
---@param area BoundingBox
---@return LuaEntity[]
function living_trees.find(surface, area)
  local trees = {}
  for _, entity in ipairs(surface.find_entities_filtered({area = area, type = "tree"})) do
    if living_trees.is_living(entity) then
      trees[#trees + 1] = entity
    end
  end
  return trees
end

-- The forest mass of a region or a region report: its living trees, which
-- include the nut trees, and its saplings.
---@param report {tree_count: number?, sapling_count: number?}
---@return number
function living_trees.forest_mass(report)
  return (report.tree_count or 0) + (report.sapling_count or 0)
end

return living_trees
