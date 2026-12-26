-- Records which lines of scripts/ the tests run, and writes them to script-output/lcov.info.
-- It does nothing unless Factorio starts with --enable-unsafe-lua-debug-api: `npm run test:coverage`.
-- A function that no test calls does not appear in the file.

-- A debugger uses the same option and sets its own hook.
if not debug.sethook or debug.gethook() then
  return
end

local SCRIPTS = "^@__squirrel_madness__/(scripts/.+)$"

local getinfo = debug.getinfo
local files = {}
-- function -> hits by line, or false for code outside of scripts/
local lines_by_function = setmetatable({}, {__mode = "k"})

---@param func function
---@return table<integer, integer>|false
local function register(func)
  local info = getinfo(func, "SL")
  local path = info.source:match(SCRIPTS)
  if not path or path == "scripts/tests.lua" then
    return false
  end

  local lines = files[path] or {}
  files[path] = lines
  for line in pairs(info.activelines) do
    lines[line] = lines[line] or 0
  end
  return lines
end

-- EmmyLua does not know that the thread can be left out.
---@diagnostic disable-next-line: param-type-mismatch
debug.sethook(function(_, line)
  local func = getinfo(2, "f").func
  local lines = lines_by_function[func]
  if lines == nil then
    lines = register(func)
    lines_by_function[func] = lines
  end
  if lines then
    lines[line] = (lines[line] or 0) + 1
  end
end, "l")

after_all(function()
  debug.sethook()
  local output = {}
  for path, lines in pairs(files) do
    output[#output + 1] = "SF:squirrel_madness/" .. path
    for line, hits in pairs(lines) do
      output[#output + 1] = "DA:" .. line .. "," .. hits
    end
    output[#output + 1] = "end_of_record\n"
  end
  helpers.write_file("lcov.info", table.concat(output, "\n"))
end)
