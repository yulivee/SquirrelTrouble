// Checks rules for our Lua code that luacheck and EmmyLua do not know: `check-lua-rules.js`.
// It needs only Node, so it runs on every system. It fails on any finding.
const fs = require("node:fs");
const path = require("node:path");
const luaparse = require("luaparse");

const MOD = "squirrel_madness";
const STORAGE_FILE = "scripts/storage.lua";
const EVENTS_FILE = "scripts/runtime.lua";

const MESSAGES = {
  require: "Move this require to the top of the file. Factorio allows it only while control.lua loads, so here it crashes on the first call. Break a cycle with install(deps) instead.",
  copy: "Use the field through its module at each place, without a local copy. The use then shows which file the value comes from, and a search for its name finds every use.",
  event: `Register the event in ${EVENTS_FILE} and call your function from there. A second registration for the same event or interval silently replaces the first one.`,
  storage: (key) => `Give storage.${key} a default value in ensure() in ${STORAGE_FILE}. Otherwise it is nil in a new game and in old saves.`,
  contents: "Use ipairs and read name and count of each element. get_contents() returns an array of objects, not counts by item name.",
  active: "Write disabled_by_script instead: true freezes the entity, false releases it. LuaEntity.active is read-only since Factorio 2.1.",
  spill: "Set allow_belts, usually to false. Without it, items can land on belts.",
  load: (name) => `Move this into it(), before_each() or another hook. A describe body and the top of a test file run at load time, when ${name} is not ready.`,
  lookup: "Store the LuaEntity itself instead of its unit number. This lookup returns nil unless the prototype has the flag get-by-unit-number, and spawners, belts, containers and our own entities do not have it.",
};

const parse = (source) => luaparse.parse(source, { luaVersion: "5.2", locations: true });

const children = (node) => Object.values(node).flat().filter((value) => value?.type);

// The name of `a.b.c`, or "" when a part of it is not a plain name.
function dottedName(node) {
  if (node?.type === "Identifier") return node.name;
  if (node?.type !== "MemberExpression") return "";
  const base = dottedName(node.base);
  return base && `${base}.${node.identifier.name}`;
}

// The first part of `a.b.c` or `a.b(1)(2)`.
function rootOf(node) {
  while (node.base) node = node.base;
  return node;
}

const isCall = (node) => /^(String|Table)?CallExpression$/.test(node?.type);
const argumentsOf = (call) => call.arguments ?? [call.argument];
const isGetContents = (node) => isCall(node) && node.base.identifier?.name === "get_contents";

// ensure() gives each key a default value, and sets a removed key to nil.
function storageKeys(ast) {
  const ensured = new Set(), removed = new Set();
  (function walk(node) {
    if (node.type === "AssignmentStatement") {
      node.variables.forEach((variable, i) => {
        const key = /^storage\.(\w+)$/.exec(dottedName(variable))?.[1];
        if (key) (node.init[i]?.type === "NilLiteral" ? removed : ensured).add(key);
      });
    }
    children(node).forEach(walk);
  })(ast);
  return { ensured, removed };
}

function checkFile(file, ast, { ensured, removed }) {
  const findings = [];
  const copies = [];
  const inScripts = file.startsWith("scripts/");
  const inTests = file.startsWith("tests/");
  // Tests and migrations may use removed keys, because old saves have them.
  const isKnownKey = (key) => ensured.has(key) || (removed.has(key) && (!inScripts || file === STORAGE_FILE));
  const report = (node, message) =>
    findings.push({ file, line: node.loc.start.line, column: node.loc.start.column + 1, message });

  // A scope maps each local name to {kind, assigned}. The kind is "module", "contents" or undefined.
  const child = (scope) => Object.create(scope);
  const declare = (scope, name, kind) => (scope[name] = { kind, assigned: false });

  function kindOf(init, scope) {
    if (isGetContents(init)) return "contents";
    if (isCall(init) && (dottedName(init.base) === "require" || init.base.identifier?.name === "install")) return "module";
    return undefined;
  }

  function isModuleField(node, scope) {
    if (node?.type !== "MemberExpression") return false;
    const root = rootOf(node);
    return root.type === "Identifier" && (scope[root.name]?.kind === "module" || root.name === "deps");
  }

  function checkCall(node, scope, inFunction) {
    const name = dottedName(node.base);
    const [first] = argumentsOf(node);
    if (name === "require" && inFunction) report(node, MESSAGES.require);
    if (/^script\.on_(event|nth_tick)$/.test(name) && file !== EVENTS_FILE) report(node, MESSAGES.event);
    if (name === "game.get_entity_by_unit_number") report(node, MESSAGES.lookup);
    if (name === "pairs" && (isGetContents(first) || scope[first?.name]?.kind === "contents")) report(node, MESSAGES.contents);
    if (node.base.identifier?.name === "spill_item_stack" && first?.type === "TableConstructorExpression"
      && !first.fields.some((field) => field.key?.name === "allow_belts")) report(node, MESSAGES.spill);
  }

  // atLoad is true for test code that runs while the file loads.
  function walk(node, scope, inFunction, atLoad) {
    const visit = (nodes, inner = scope) => nodes.forEach((next) => walk(next, inner, inFunction, atLoad));

    if (isCall(node)) {
      checkCall(node, scope, inFunction);
      if (rootOf(node).name === "describe") {
        visit([node.base]);
        for (const argument of argumentsOf(node)) {
          if (argument.type === "FunctionDeclaration") walkFunction(argument, scope, atLoad);
          else visit([argument]);
        }
        return;
      }
    }

    switch (node.type) {
      case "LocalStatement":
        visit(node.init);
        node.variables.forEach((variable, i) => {
          const init = node.init[i];
          const isCopy = inScripts && isModuleField(init, scope);
          const binding = declare(scope, variable.name, kindOf(init, scope));
          if (isCopy) copies.push({ node, binding });
        });
        return;
      case "AssignmentStatement":
        for (const variable of node.variables) {
          if (variable.type === "Identifier" && scope[variable.name]) scope[variable.name].assigned = true;
          if (variable.type === "MemberExpression" && variable.identifier.name === "active") report(variable, MESSAGES.active);
        }
        break;
      case "FunctionDeclaration":
        if (node.isLocal) declare(scope, node.identifier.name);
        walkFunction(node, scope, false);
        return;
      case "ForNumericStatement":
      case "ForGenericStatement": {
        const { variable, variables = [variable], iterators = [node.start, node.end, node.step].filter(Boolean), body } = node;
        visit(iterators);
        const inner = child(scope);
        variables.forEach(({ name }) => declare(inner, name));
        visit(body, inner);
        return;
      }
      case "IfStatement":
        for (const clause of node.clauses) {
          if (clause.condition) visit([clause.condition]);
          visit(clause.body, child(scope));
        }
        return;
      case "RepeatStatement": {
        const inner = child(scope);
        visit(node.body, inner);
        visit([node.condition], inner);
        return;
      }
      case "WhileStatement":
      case "DoStatement":
        if (node.condition) visit([node.condition]);
        visit(node.body, child(scope));
        return;
      case "TableKeyString":
        visit([node.value]);
        return;
      case "MemberExpression":
        if (dottedName(node.base) === "storage" && !scope.storage && !isKnownKey(node.identifier.name)) {
          report(node, MESSAGES.storage(node.identifier.name));
        }
        visit([node.base]);
        return;
      case "Identifier":
        if (atLoad && /^(game|storage)$/.test(node.name) && !scope[node.name]) report(node, MESSAGES.load(node.name));
        return;
    }
    visit(children(node));
  }

  function walkFunction(node, scope, atLoad) {
    const inner = child(scope);
    node.parameters.forEach(({ name }) => name && declare(inner, name));
    node.body.forEach((next) => walk(next, inner, true, atLoad));
  }

  const top = Object.create(null);
  ast.body.forEach((node) => walk(node, top, false, inTests));

  // A local that gets another value later is not a copy but a running value.
  for (const { node, binding } of copies) if (!binding.assigned) report(node, MESSAGES.copy);
  return findings.sort((a, b) => a.line - b.line || a.column - b.column);
}

// Takes {path inside the mod: source}, returns [{file, line, column, message}].
function checkRules(sources) {
  const keys = storageKeys(parse(sources[STORAGE_FILE] ?? ""));
  return Object.entries(sources).flatMap(([file, source]) => {
    let ast;
    try {
      ast = parse(source);
    } catch (error) {
      if (!(error instanceof SyntaxError)) throw error;
      const message = `${error.message.replace(/^\[.*?\] /, "")}. Factorio runs Lua 5.2, without later syntax such as // and bitwise operators.`;
      return [{ file, line: error.line, column: error.column + 1, message }];
    }
    return checkFile(file, ast, keys);
  });
}

module.exports = { checkRules };

if (require.main === module) {
  const root = path.join(__dirname, "..", MOD);
  const files = fs.readdirSync(root, { recursive: true }).map((file) => file.replaceAll("\\", "/")).filter((file) => file.endsWith(".lua")).sort();
  const findings = checkRules(Object.fromEntries(files.map((file) => [file, fs.readFileSync(path.join(root, file), "utf8")])));
  for (const { file, line, column, message } of findings) {
    console.log(process.env.GITHUB_ACTIONS
      ? `::error file=${MOD}/${file},line=${line},col=${column}::${message}`
      : `${MOD}/${file}:${line}:${column}: ${message}`);
  }
  console.log(`lua rules: ${findings.length} finding(s) in ${files.length} files`);
  process.exitCode = findings.length === 0 && files.length > 0 ? 0 : 1;
}
