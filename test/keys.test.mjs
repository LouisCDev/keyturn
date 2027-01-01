import test from 'node:test';
import assert from 'node:assert/strict';
import { accepts, rotate } from '../src/keys.mjs';

const memory = (initial = {}) => { let value = initial; return { read: async () => value, write: async (v) => { value = v; }, get: () => value }; };
let n = 0;
const options = { generate: () => `key-${++n}`, verify: async () => true };
const run = async (store, ...steps) => { for (const s of steps) await rotate(s, store, options); };

test('the old key keeps working through one rotation', async () => {
  const store = memory({ current: 'old' });
  await run(store, 'stage');
  assert.ok(accepts(store.get(), 'old'));
  await run(store, 'verify', 'promote');
  assert.ok(accepts(store.get(), 'old'));
  assert.ok(accepts(store.get(), store.get().current));
  await run(store, 'stage', 'promote');
  assert.equal(accepts(store.get(), 'old'), false);
});

test('a rejected key is never promoted', async () => {
  const store = memory({ current: 'old' });
  await run(store, 'stage');
  await assert.rejects(rotate('verify', store, { ...options, verify: async () => false }));
  await run(store, 'abandon');
  assert.equal(store.get().current, 'old');
  assert.equal(store.get().pending, undefined);
});

test('empty and unknown values are refused', async () => {
  assert.equal(accepts({}, ''), false);
  assert.equal(accepts({ current: 'a' }, undefined), false);
  await assert.rejects(rotate('promote', memory(), options));
});
