// Checks rules for our Lua code that luacheck and EmmyLua do not know: `check-lua-rules.js`.
// It needs only Node, so it runs on every system. It fails on any finding.
const fs = require("node:fs");
const path = require("node:path");
const luaparse = require("luaparse");

const MOD = "squirrel_madness";
const STORAGE_FILE = "scripts/storage.lua";
const EVENTS_FILE = "scripts/runtime.lua";

// The stages that have a global, for the globals that some stage of Factorio lacks.
const STAGE_GLOBALS = {
  ...Object.fromEntries(["commands", "game", "prototypes", "rcon", "remote", "rendering", "script", "storage"].map((name) => [name, ["runtime"]])),
  data: ["settings", "data"],
  mods: ["settings", "data"],
  settings: ["data", "runtime"],
};

// What to do instead of using a global, or the given field of it, in a stage that lacks it.
function stageAdvice(name, field, stage) {
  if (name === "script" && field === "active_mods") return 'Read mods["<name>"] instead.';
  if (name === "prototypes") return stage === "data" ? "Read data.raw instead." : "Only the prototypes of settings exist in this stage. Move this code to the data stage and read data.raw there.";
  if (name === "data") return "Read a prototype through prototypes, and change one in prototypes/.";
  if (name === "mods") return 'Read script.active_mods["<name>"] instead.';
  if (name === "settings") return "The game reads the settings only after this stage.";
  return "Move this code to scripts/ and call it from an event.";
}

function stageOf(file) {
  if (/^settings[^/]*\.lua$/.test(file)) return "settings";
  return /^(data[^/]*\.lua$|prototypes\/)/.test(file) ? "data" : "runtime";
}

const BLOCK = Symbol("block");

const MESSAGES = {
  require: "Move this require to the top of the file. It works only while a file loads, so it crashes in an event or another function that runs later. Break a cycle with install(deps) instead.",
  copy: "Use the field through its module at each place, without a local copy. The use then shows which file the value comes from, and a search for its name finds every use. If the value changes at runtime and you need the earlier one, get it from a function of the module.",
  event: `Register the event in ${EVENTS_FILE} and call your function from there. A second registration for the same event or interval silently replaces the first one.`,
  stage: (name, field, stage) => `${name} is nil here: this file runs in the ${stage} stage, and ${name} exists only in the ${STAGE_GLOBALS[name].join(" and ")} stage. ${stageAdvice(name, field, stage)}`,
  startup: (field) => `settings.${field} is nil here: the data stage has only settings.startup. Read the other settings in scripts/.`,
  storage: (key) => `Add ${key} to TABLES or NUMBERS in ${STORAGE_FILE}. Otherwise storage.${key} is nil in a new game and in old saves.`,
  removedStorage: (key) => `Do not use storage.${key}: ensure() in ${STORAGE_FILE} removes this old key, so it is always nil here.`,
  contents: "Use ipairs and read name and count of each element. get_contents() returns an array of objects, not counts by item name.",
  active: "For a LuaEntity, write disabled_by_script instead: true freezes it, false releases it. Its active is read-only since Factorio 2.1. For a table of our own, use another field name, because this check cannot tell the two apart.",
  spill: "Pass one table with position, stack and allow_belts, which is usually false. Without allow_belts, items can land on belts.",
  load: (name) => `Move this into a function that runs in an event. This code runs while the file loads, when ${name} is not ready.`,
  testLoad: (name) => `Move this into it(), before_each() or another hook. A describe body and the top of a test file run while the file loads, when ${name} is not ready.`,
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
// f{...} and f"..." have one node here instead of a list.
const argumentsOf = (call) => [call.arguments ?? call.argument].flat();
const isGetContents = (node) => isCall(node) && node.base.identifier?.name === "get_contents";

// The key of `storage.key` or `storage["key"]`.
function storageKey(node) {
  if (node.base?.name !== "storage") return undefined;
  if (node.type === "MemberExpression") return node.identifier.name;
  return node.type === "IndexExpression" ? /^["'](\w+)["']$/.exec(node.index.raw)?.[1] : undefined;
}

// The names in the lists TABLES, NUMBERS, and REMOVED of the storage file.
function readStorageKeys(ast) {
  const fieldsOf = (list) => ast.body.find((node) => node.type === "LocalStatement" && node.variables[0].name === list)?.init[0].fields ?? [];
  return {
    ensured: new Set(["TABLES", "NUMBERS"].flatMap(fieldsOf).map((field) => field.key.name)),
    removed: new Set(fieldsOf("REMOVED").map((field) => field.value.raw.slice(1, -1))),
  };
}

function checkFile(file, ast, storageKeys) {
  const findings = [];
  const bindings = [];
  const stage = stageOf(file);
  const inScripts = file.startsWith("scripts/");
  const inTests = file.startsWith("tests/");
  // A migration runs when the game is ready.
  const loadsBeforeGame = stage === "runtime" && !file.startsWith("migrations/");
  const report = (node, message) =>
    findings.push({ file, line: node.loc.start.line, column: node.loc.start.column + 1, message });

  // A scope maps each local name to its binding. The kind is "module", "contents" or undefined.
  // `values` counts the values that the local gets, and `copy` is the place where it gets a module field.
  // BLOCK is the innermost branch or loop: a value from there is not the only one, because the block may not run.
  const child = (scope, block = scope[BLOCK]) => Object.assign(Object.create(scope), { [BLOCK]: block });
  function declare(scope, name, kind) {
    scope[name] = { kind, block: scope[BLOCK], values: 0, copy: undefined };
    bindings.push(scope[name]);
    return scope[name];
  }
  function assign(binding, scope, node, value) {
    binding.values += 1;
    const isCertain = !scope[BLOCK] || scope[BLOCK] === binding.block;
    if (inScripts && isCertain && isModuleField(value, scope)) binding.copy = node;
  }

  function kindOf(init) {
    if (isGetContents(init)) return "contents";
    if (isCall(init) && (dottedName(init.base) === "require" || init.base.identifier?.name === "install")) return "module";
    return undefined;
  }

  // Only a path of names is a copy. A call or an index in it computes a value.
  function isModuleField(node, scope) {
    if (node?.type !== "MemberExpression") return false;
    const [root] = dottedName(node).split(".");
    return root === "deps" || scope[root]?.kind === "module";
  }

  function checkStorageKey(node, scope) {
    const key = storageKey(node);
    // Without keys, storage.lua itself has a syntax error.
    if (!key || scope.storage || stage !== "runtime" || !storageKeys || storageKeys.ensured.has(key)) return;
    if (!storageKeys.removed.has(key)) report(node, MESSAGES.storage(key));
    // Tests and migrations may use removed keys, because old saves have them.
    else if (inScripts && file !== STORAGE_FILE) report(node, MESSAGES.removedStorage(key));
  }

  // The field is undefined unless the code reads `name.field`.
  function checkGlobal(node, field, scope, atLoad) {
    const { name } = node;
    if (scope[name] || !Object.hasOwn(STAGE_GLOBALS, name)) return;
    if (!STAGE_GLOBALS[name].includes(stage)) report(node, MESSAGES.stage(name, field, stage));
    else if (stage === "data" && name === "settings" && field && field !== "startup") report(node, MESSAGES.startup(field));
    else if (atLoad && /^(game|rendering|storage)$/.test(name)) report(node, MESSAGES[inTests ? "testLoad" : "load"](name));
  }

  // These calls are wrong only because of where they stand, and only at runtime.
  function checkPlaceOfCall(node, inFunction) {
    if (stage !== "runtime") return;
    const name = dottedName(node.base);
    if (name === "require" && inFunction) report(node, MESSAGES.require);
    if (/^script\.on_(event|nth_tick)$/.test(name) && file !== EVENTS_FILE) report(node, MESSAGES.event);
    if (name === "game.get_entity_by_unit_number") report(node, MESSAGES.lookup);
  }

  // These calls are wrong because of what they get, in every stage.
  function checkArguments(node, scope) {
    const [first] = argumentsOf(node);
    if (dottedName(node.base) === "pairs" && (isGetContents(first) || scope[first?.name]?.kind === "contents")) report(node, MESSAGES.contents);
    if (node.base.identifier?.name === "spill_item_stack" && first?.type === "TableConstructorExpression"
      && !first.fields.some((field) => field.key?.name === "allow_belts")) report(node, MESSAGES.spill);
  }

  function declareLocals(node, scope) {
    node.variables.forEach((variable, i) => {
      const binding = declare(scope, variable.name, kindOf(node.init[i]));
      if (node.init[i]) assign(binding, scope, node, node.init[i]);
    });
  }

  function checkAssignment(node, scope) {
    node.variables.forEach((variable, i) => {
      if (variable.type === "Identifier" && scope[variable.name]) assign(scope[variable.name], scope, node, node.init[i]);
      if (variable.type === "MemberExpression" && variable.identifier.name === "active") report(variable, MESSAGES.active);
    });
  }

  // The body of describe() runs while the file loads, unlike the functions of the hooks in it.
  function walkDescribe(node, scope, visit, atLoad) {
    visit([node.base]);
    for (const argument of argumentsOf(node)) {
      if (argument.type === "FunctionDeclaration") walkFunction(argument, scope, atLoad);
      else visit([argument]);
    }
  }

  // Walks a loop, a branch or `do`, whose body has a scope of its own. Returns false for any other node.
  function walkBlockStatement(node, scope, visit) {
    switch (node.type) {
      case "ForNumericStatement":
      case "ForGenericStatement": {
        const { variable, variables = [variable], iterators = [node.start, node.end, node.step].filter(Boolean), body } = node;
        visit(iterators);
        const inner = child(scope, node);
        variables.forEach(({ name }) => declare(inner, name));
        visit(body, inner);
        return true;
      }
      case "IfStatement":
        for (const clause of node.clauses) {
          if (clause.condition) visit([clause.condition]);
          visit(clause.body, child(scope, clause));
        }
        return true;
      case "RepeatStatement": {
        const inner = child(scope);
        visit(node.body, inner);
        visit([node.condition], inner);
        return true;
      }
      case "WhileStatement":
        visit([node.condition]);
        visit(node.body, child(scope, node));
        return true;
      case "DoStatement":
        visit(node.body, child(scope));
        return true;
    }
    return false;
  }

  // atLoad is true for runtime code that runs while the file loads.
  function walk(node, scope, inFunction, atLoad) {
    const visit = (nodes, inner = scope) => nodes.forEach((next) => walk(next, inner, inFunction, atLoad));

    if (isCall(node)) {
      checkPlaceOfCall(node, inFunction);
      checkArguments(node, scope);
      if (rootOf(node).name === "describe") return walkDescribe(node, scope, visit, atLoad);
    }
    if (walkBlockStatement(node, scope, visit)) return;

    switch (node.type) {
      case "LocalStatement":
        visit(node.init);
        declareLocals(node, scope);
        return;
      case "AssignmentStatement":
        checkAssignment(node, scope);
        break;
      case "FunctionDeclaration":
        if (node.isLocal) declare(scope, node.identifier.name);
        walkFunction(node, scope, false);
        return;
      case "TableKeyString":
        visit([node.value]);
        return;
      case "MemberExpression":
        checkStorageKey(node, scope);
        if (node.base.type === "Identifier") checkGlobal(node.base, node.identifier.name, scope, atLoad);
        else visit([node.base]);
        return;
      case "IndexExpression":
        checkStorageKey(node, scope);
        break;
      case "Identifier":
        checkGlobal(node, undefined, scope, atLoad);
        return;
    }
    visit(children(node));
  }

  function walkFunction(node, scope, atLoad) {
    const inner = child(scope, null);
    node.parameters.forEach(({ name }) => name && declare(inner, name));
    node.body.forEach((next) => walk(next, inner, true, atLoad));
  }

  const top = Object.create(null);
  ast.body.forEach((node) => walk(node, top, false, loadsBeforeGame));

  // A local that gets a second value is not a copy but a running value.
  for (const { values, copy } of bindings) if (values === 1 && copy) report(copy, MESSAGES.copy);
  return findings.sort((a, b) => a.line - b.line || a.column - b.column);
}

// Takes {path inside the mod: source}, returns [{file, line, column, message}].
function checkRules(sources) {
  if (!(STORAGE_FILE in sources)) throw new Error(`Cannot find ${STORAGE_FILE}, which lists the storage keys`);
  const asts = {};
  const syntaxErrors = [];
  for (const [file, source] of Object.entries(sources)) {
    try {
      asts[file] = parse(source);
    } catch (error) {
      if (!(error instanceof SyntaxError)) throw new Error(`Cannot check ${file}: ${error.message}`, { cause: error });
      const message = `${error.message.replace(/^\[.*?\] /, "")}. Factorio runs Lua 5.2, without later syntax such as // and bitwise operators.`;
      syntaxErrors.push({ file, line: error.line, column: error.column + 1, message });
    }
  }

  const keys = asts[STORAGE_FILE] ? readStorageKeys(asts[STORAGE_FILE]) : undefined;
  const findings = Object.entries(asts).flatMap(([file, ast]) => {
    try {
      return checkFile(file, ast, keys);
    } catch (error) {
      throw new Error(`Cannot check ${file}: ${error.message}`, { cause: error });
    }
  });
  return [...syntaxErrors, ...findings];
}

// The findings that stop a test run before the game starts: a require that would crash the game later.
const findLateRequires = (sources) => checkRules(sources).filter(({ message }) => message === MESSAGES.require);

function readMod(root = path.join(__dirname, "..", MOD)) {
  const files = fs.readdirSync(root, { recursive: true }).map((file) => file.replaceAll("\\", "/")).filter((file) => file.endsWith(".lua")).sort();
  return Object.fromEntries(files.map((file) => [file, fs.readFileSync(path.join(root, file), "utf8")]));
}

function printFindings(findings, { out = console, env = process.env } = {}) {
  for (const { file, line, column, message } of findings) {
    out.log(env.GITHUB_ACTIONS
      ? `::error file=${MOD}/${file},line=${line},col=${column}::${message}`
      : `${MOD}/${file}:${line}:${column}: ${message}`);
  }
}

// Returns the exit code.
function main({ sources = readMod(), out = console } = {}) {
  const findings = checkRules(sources);
  const count = Object.keys(sources).length;
  printFindings(findings, { out });
  out.log(`lua rules: ${findings.length} finding(s) in ${count} files`);
  return findings.length === 0 ? 0 : 1;
}

module.exports = { checkRules, findLateRequires, main, printFindings, readMod };

if (require.main === module) process.exitCode = main();
