// Measures branch coverage: wraps each condition in a call that records whether it was true or false.
//
// A branch is one outcome of a condition of `if`, `elseif`, `while` or `repeat`, or of the left side of `and` or `or`.
const luaparse = require("luaparse");

// Goes in front of control.lua, on its first line, so that all line numbers stay the same.
const RECORDER =
  "__branches = {} function __branch(id, value) __branches[value and id or -id] = true return value end ";

// Goes at the end of scripts/tests.lua. Writes one ID per line, negative when the condition was false.
const WRITER = `
after_all(function()
  local ids = {}
  for id in pairs(__branches) do ids[#ids + 1] = id end
  helpers.write_file("branches.txt", table.concat(ids, "\\n"))
end)
`;

// Returns the code with wrapped conditions, and the line of each condition. The first condition gets `firstId`.
function instrument(code, firstId) {
  const lines = [];
  const inserts = [];

  function wrap(condition) {
    // A constant such as in `while true do` has only one outcome.
    if (condition.type.endsWith("Literal")) return;
    const id = firstId + lines.length;
    lines.push(condition.loc.start.line);
    const [start, end] = condition.range;
    inserts.push({ at: start, text: `__branch(${id}, ` }, { at: end, text: ")" });
  }

  function visit(node) {
    if (["IfClause", "ElseifClause", "WhileStatement", "RepeatStatement"].includes(node.type)) wrap(node.condition);
    if (node.type === "LogicalExpression") wrap(node.left);
    for (const child of Object.values(node)) if (child && typeof child === "object") visit(child);
  }
  visit(luaparse.parse(code, { luaVersion: "5.2", locations: true, ranges: true, comments: false }));

  // The sort is stable, so at the same place the outer condition opens before the inner one.
  let result = "";
  let position = 0;
  for (const { at, text } of inserts.sort((a, b) => a.at - b.at)) {
    result += code.slice(position, at) + text;
    position = at;
  }
  return { code: result + code.slice(position), lines };
}

// Returns lcov text with a BRDA row for both outcomes of each condition.
// `conditions` holds {file, line} of ID 1, 2, and so on.
function toLcov(conditions, ids) {
  const taken = new Set(ids);
  const rows = {};
  conditions.forEach(({ file, line }, index) => {
    const id = index + 1;
    (rows[file] ??= []).push(
      `BRDA:${line},${id},0,${taken.has(id) ? 1 : 0}`,
      `BRDA:${line},${id},1,${taken.has(-id) ? 1 : 0}`
    );
  });
  return Object.entries(rows)
    .map(([file, branches]) => `SF:${file}\n${branches.join("\n")}\nend_of_record\n`)
    .join("");
}

module.exports = { RECORDER, WRITER, instrument, toLcov };
