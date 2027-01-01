import { rotate } from './keys.mjs';
import { store } from './store.mjs';

const verify = async (key) => (await fetch(process.env.SERVICE_URL, { headers: { 'x-api-key': key } })).status === 200;

// The key itself is never returned, so it does not appear in the execution history
export const handler = ({ step }) => rotate(step, store, { verify });
