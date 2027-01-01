// Key rotation rules. `store` reads and writes one JSON document: { current, previous, pending }.
import { createHash, randomBytes, timingSafeEqual } from 'node:crypto';

const digest = (value) => createHash('sha256').update(String(value)).digest();

export function accepts(keys, offered) {
  if (!offered) return false;
  return ['current', 'previous', 'pending'].some((slot) => keys[slot] && timingSafeEqual(digest(keys[slot]), digest(offered)));
}

export async function rotate(step, store, { verify, generate = () => randomBytes(32).toString('base64url') }) {
  const keys = await store.read();
  if (step === 'stage') {
    await store.write({ ...keys, pending: generate() });
  } else if (step === 'verify') {
    if (!keys.pending) throw new Error('Nothing staged');
    if (!(await verify(keys.pending))) throw new Error('The service rejected the new key');
  } else if (step === 'promote') {
    if (!keys.pending) throw new Error('Nothing staged');
    await store.write({ current: keys.pending, previous: keys.current });
  } else if (step === 'abandon') {
    await store.write({ current: keys.current, previous: keys.previous });
  } else {
    throw new Error(`Unknown step ${step}`);
  }
  return { step };
}
