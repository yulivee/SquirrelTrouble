const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const rootDir = path.resolve(__dirname, '..', '..');
const spriteDir = path.join(rootDir, 'squirrel_madness', 'graphics', 'entities', 'squirrel');

function pngSize(filename) {
  const png = fs.readFileSync(path.join(spriteDir, filename));
  assert.equal(png.toString('ascii', 12, 16), 'IHDR', `${filename} must be a PNG`);
  return { width: png.readUInt32BE(16), height: png.readUInt32BE(20) };
}

test('paired squirrel sprite sheets fit the running and sitting frames', () => {
  const body = pngSize('sq.png');
  const shadow = pngSize('sq_shadow.png');

  assert.deepEqual(body, shadow);
  assert.equal(body.width, 8 * 132, 'eight columns of 132-pixel frames');
  assert.equal(body.height, (10 + 2) * 78, 'ten running rows and two sitting rows');
});

test('paired belt theft sprite sheets fit three poses in four directions', () => {
  const body = pngSize('sq_belt_theft.png');
  const shadow = pngSize('sq_belt_theft_shadow.png');

  assert.deepEqual(body, shadow);
  assert.equal(body.width, 4 * 132, 'four columns of 132-pixel frames');
  assert.equal(body.height, 3 * 78, 'three rows of 78-pixel frames');
});
