const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const modDir = path.resolve(__dirname, '..', '..', 'squirrel_madness');

test('every custom input has a name in the [controls] locale section', () => {
  const prototypes = fs.readFileSync(path.join(modDir, 'prototypes', 'custom-inputs.lua'), 'utf8');
  const locale = fs.readFileSync(path.join(modDir, 'locale', 'en', 'squirrel_madness.cfg'), 'utf8');
  const inputNames = [...prototypes.matchAll(/^\s*name = "([^"]+)"/gm)].map((match) => match[1]);
  const controls = locale.split(/^\[/m).find((section) => section.startsWith('controls]')) || '';
  const namedInputs = new Set([...controls.matchAll(/^([^=\r\n]+)=/gm)].map((match) => match[1]));

  assert.ok(inputNames.length > 0, 'No custom inputs found');
  assert.deepEqual(inputNames.filter((name) => !namedInputs.has(name)), []);
});
