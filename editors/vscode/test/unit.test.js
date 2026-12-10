'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { sourceRange } = require('../positions');
const { LatestChecks } = require('../checks');

test('UTF-8 byte offsets become UTF-16 ranges after Hangul, emoji and CRLF', () => {
  const text = 'module main;\r\n한😀return\r\nfin';
  const bytes = Buffer.from(text);
  const byte = bytes.indexOf('return');
  assert.deepEqual(sourceRange(bytes, { offset: byte, end_offset: byte + 6 }), [
    { line: 1, character: 3 }, { line: 1, character: 9 },
  ]);
  assert.deepEqual(sourceRange(bytes, { offset: bytes.indexOf('😀') }), [
    { line: 1, character: 1 }, { line: 1, character: 3 },
  ]);
  assert.deepEqual(sourceRange(bytes, { offset: bytes.indexOf('😀'), end_offset: bytes.indexOf('😀') + 1 }), [
    { line: 1, character: 1 }, { line: 1, character: 3 },
  ]);
  assert.deepEqual(sourceRange(bytes, { offset: bytes.indexOf('\n') }), [
    { line: 0, character: 12 }, { line: 0, character: 12 },
  ]);
  assert.deepEqual(sourceRange(bytes, { offset: bytes.length }), [
    { line: 2, character: 3 }, { line: 2, character: 3 },
  ]);
  assert.equal(sourceRange(bytes, { offset: 1, end_offset: 0 }), null);
  assert.equal(sourceRange(bytes, { offset: bytes.length + 1 }), null);
});

test('BOM and CR-only source map to editor positions', () => {
  const bytes = Buffer.from('\ufeff한\r😀x');
  assert.deepEqual(sourceRange(bytes, { offset: bytes.indexOf('한') }), [
    { line: 0, character: 0 }, { line: 0, character: 1 },
  ]);
  assert.deepEqual(sourceRange(bytes, { offset: bytes.indexOf('x') }), [
    { line: 1, character: 2 }, { line: 1, character: 3 },
  ]);
});

test('queued saves discard delayed replies and maintain order per project', async () => {
  const checks = new LatestChecks();
  const log = [];
  let release;
  let start;
  const started = new Promise(resolve => { start = resolve; });
  const wait = new Promise(resolve => { release = resolve; });
  const old = checks.submit('project', 1, async current => {
    assert(current());
    start();
    await wait;
    assert.equal(current(), false);
  });
  await started;
  const skipped = checks.submit('project', 2, () => assert.fail('intermediate save was compiled'));
  const latest = checks.submit('project', 4, current => { assert(current()); log.push('project'); });
  assert.equal(checks.submit('project', 3, () => assert.fail('older save won routing race')), undefined);
  await checks.submit('file', 1, current => { assert(current()); log.push('file'); });
  assert.deepEqual(log, ['file']);
  release();
  await Promise.all([old, skipped, latest]);
  assert.deepEqual(log, ['file', 'project']);
});

test('reset invalidates an in-flight response', async () => {
  const checks = new LatestChecks();
  const done = checks.submit('project', 1, async current => {
    assert(current());
    await Promise.resolve();
    assert.equal(current(), false);
  });
  await Promise.resolve();
  await Promise.resolve();
  checks.clear();
  await done;
});
