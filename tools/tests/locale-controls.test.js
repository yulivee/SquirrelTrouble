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

test('messages name shortcuts through __CONTROL__, so that they follow the key bindings of the player', () => {
  const prototypes = fs.readFileSync(path.join(modDir, 'prototypes', 'custom-inputs.lua'), 'utf8');
  const locale = fs.readFileSync(path.join(modDir, 'locale', 'en', 'squirrel_madness.cfg'), 'utf8');
  const inputNames = [...prototypes.matchAll(/^\s*name = "([^"]+)"/gm)].map((match) => match[1]);
  const texts = new Map([...locale.matchAll(/^([^=\[\r\n]+)=(.*?)\r?$/gm)].map((match) => [match[1], match[2]]));
  const inputsIn = (text) => [...text.matchAll(/__CONTROL__(.+?)__/g)].map((match) => match[1]);

  const fixedNames = [...texts].filter(([, text]) => /\b(ALT|CTRL|CONTROL|SHIFT)\s*\+/i.test(text));
  assert.deepEqual(fixedNames.map(([key]) => key), []);

  const unknownInputs = [...texts.values()].flatMap(inputsIn).filter((name) => !inputNames.includes(name));
  assert.deepEqual(unknownInputs, []);

  const survey = 'squirrel-madness-open-region-survey';
  const relocate = 'squirrel-madness-relocate-selected-squirrel';
  const expected = {
    'squirrel-madness-survey-station-placed': [survey],
    'squirrel-madness-relocation-no-selection': [relocate],
    'squirrel-madness-squirrel-panel-relocation-locked': [relocate],
    'squirrel-madness-squirrel-panel-relocation-ready': [relocate],
  };
  for (const [key, inputs] of Object.entries(expected)) {
    assert.deepEqual(inputsIn(texts.get(key) || ''), inputs, key);
  }
});
