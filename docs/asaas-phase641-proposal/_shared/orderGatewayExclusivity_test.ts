import { legacyGatewayIssueAllowed } from './orderGatewayExclusivity.ts';

function eq(a: unknown, b: unknown, m: string) { if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${m}: ${JSON.stringify(a)} != ${JSON.stringify(b)}`); }
const db = (answer: () => unknown, calls: unknown[] = []) => ({ rpc: (fn: string, args: Record<string, unknown>) => { calls.push([fn, args]); return Promise.resolve(answer()) as Promise<{ data: unknown; error: unknown }>; } });
const ORDER = '00000000-0000-4000-8000-000000000001', USER = '00000000-0000-4000-8000-000000000002';
const WHO = { p_user_id: USER, p_token_hash: null };

Deno.test('only an explicit clear from the database allows the external send', async () => {
  const calls: unknown[] = [];
  eq(await legacyGatewayIssueAllowed(db(() => ({ data: { state: 'clear' }, error: null }), calls), ORDER, 'mercadopago_boleto', WHO), true, 'clear');
  eq(calls, [['claim_order_legacy_gateway_issue', { p_order_id: ORDER, p_user_id: USER, p_token_hash: null, p_gateway: 'mercadopago_boleto' }]], 'one call, with the caller identity');
  const none: unknown[] = [];
  for (const gw of ['mercadopago_boleto', 'infinitepay'] as const) {
    eq(await legacyGatewayIssueAllowed(db(() => ({ data: { state: 'clear' }, error: null }), none), ORDER, gw, { p_user_id: null, p_token_hash: null }), false, 'no identity: ' + gw);
    eq(await legacyGatewayIssueAllowed(db(() => ({ data: { state: 'clear' }, error: null }), none), ORDER, gw, undefined as never), false, 'missing identity: ' + gw);
  }
  eq(none, [], 'without an identity the database is not even asked');
  const more: unknown[] = []; const id = { p_user_id: null, p_token_hash: 'f'.repeat(64) };
  eq(await legacyGatewayIssueAllowed(db(() => ({ data: { state: 'clear' }, error: null }), more), ORDER, 'infinitepay', id), true, 'clear with identity');
  eq(more, [['claim_order_legacy_gateway_issue', { p_order_id: ORDER, p_user_id: null, p_token_hash: 'f'.repeat(64), p_gateway: 'infinitepay' }]], 'the caller identity is passed to the database');
});

Deno.test('an order with an Asaas charge is refused', async () => {
  eq(await legacyGatewayIssueAllowed(db(() => ({ data: { state: 'gateway_conflict' }, error: null })), ORDER, 'infinitepay', WHO), false, 'conflict');
});

Deno.test('every other answer fails closed: nothing may be sent', async () => {
  for (const answer of [{ data: null, error: null }, { data: { state: 'not_found' }, error: null }, { data: { state: 'invalid_input' }, error: null }, { data: { state: 'not_authorized' }, error: null },
    { data: 'clear', error: null }, { data: { state: 'clear' }, error: { message: 'x' } }, { data: {}, error: null }, { data: [{ state: 'clear' }], error: null }]) {
    eq(await legacyGatewayIssueAllowed(db(() => answer), ORDER, 'mercadopago_boleto', WHO), false, JSON.stringify(answer));
  }
  eq(await legacyGatewayIssueAllowed({ rpc: () => { throw new Error('down'); } }, ORDER, 'infinitepay', WHO), false, 'thrown');
  eq(await legacyGatewayIssueAllowed({ rpc: () => Promise.reject(new Error('down')) }, ORDER, 'infinitepay', WHO), false, 'rejected');
});

Deno.test('in both staged handlers the claim comes before the only external send and refuses with 409', async () => {
  for (const [file, gateway, send] of [['../generate-boleto/index.ts', 'mercadopago_boleto', 'fetch("https://api.mercadopago.com/v1/payments"'],
    ['../create-infinitepay-checkout/index.ts', 'infinitepay', 'fetch("https://api.checkout.infinitepay.io/links"']] as const) {
    const src = await Deno.readTextFile(new URL(file, import.meta.url));
    const claim = src.indexOf(`legacyGatewayIssueAllowed(supabase, `), post = src.indexOf(send);
    if (claim < 0 || post < 0 || claim > post) throw new Error(`${file}: claim must precede the send`);
    if (src.split('legacyGatewayIssueAllowed(').length !== 2 || src.split('fetch(').length !== 2) throw new Error(`${file}: exactly one claim and one external send expected`);
    const block = src.slice(claim, post);
    if (!block.includes(`"${gateway}"`) || !block.includes('status: 409') || !block.includes('GATEWAY_CONFLICT_MESSAGE')) throw new Error(`${file}: refusal not as expected`);
    if (/\.(insert|update|delete|upsert)\(/.test(src.slice(0, claim))) throw new Error(`${file}: no write may precede the claim`);
  }
});
