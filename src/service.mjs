// The protected service. It reads the keys on each request, so a rotation needs no redeploy.
import { accepts } from './keys.mjs';
import { store } from './store.mjs';

export const handler = async (event) => {
  const ok = accepts(await store.read(), event.headers?.['x-api-key']);
  return { statusCode: ok ? 200 : 401, headers: { 'content-type': 'application/json' }, body: JSON.stringify({ authorized: ok }) };
};
