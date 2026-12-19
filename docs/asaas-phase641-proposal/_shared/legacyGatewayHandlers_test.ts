// Phase 6.4.1 refinement: the two staged legacy handlers are EXECUTED (real source) with a simulated database and
// simulated providers. No network permission is granted to the run and every outbound request is recorded.
// deno-lint-ignore-file no-explicit-any
import { authorized, type World } from '../_harness/stubs.ts';
import { tokenHash } from './checkoutPayment.ts';

const ORDER = '11111111-2222-4333-8444-555555555555', STORE = '22222222-2222-4222-8222-222222222222';
const CUSTOMER = '33333333-3333-4333-8333-333333333333', STRANGER = '44444444-4444-4444-8444-444444444444', ADMIN = '55555555-5555-4555-8555-555555555555';
const TOKEN = 'a'.repeat(64), SECRET = 'fixture-server-secret';
const g = globalThis as any;
const outbound: { url: string; init: RequestInit }[] = []; const logs: string[] = [];
let provider: () => Response = () => Response.json({});
g.fetch = (url: string | URL, init: RequestInit = {}) => { outbound.push({ url: String(url), init }); g.__world.events.push('fetch:' + new URL(String(url)).host); return Promise.resolve(provider()); };
for (const k of ['log', 'error', 'warn', 'info'] as const) (console as any)[k] = (...a: unknown[]) => { logs.push(a.map((x) => typeof x === 'string' ? x : JSON.stringify(x)).join(' ')); };

async function handler(fn: 'generate-boleto' | 'create-infinitepay-checkout'): Promise<(r: Request) => Promise<Response>> {
  const src = await Deno.readTextFile(new URL(`../${fn}/index.ts`, import.meta.url));
  // Only the two remote imports are redirected to the stand-ins; the rest of the handler is the staged source, byte for byte.
  const staged = src
    .replace(/^import \{ serve \} from "https:\/\/deno\.land\/std@0\.168\.0\/http\/server\.ts";\n/m, 'import { serve } from "../_harness/stubs.ts";\n')
    .replace(/^import \{ createClient \} from "(https:\/\/esm\.sh\/@supabase\/supabase-js@2|npm:@supabase\/supabase-js@2)";\n/m, 'import { createClient, serve as __serve } from "../_harness/stubs.ts";\n')
    .replace('\nDeno.serve(async (req) => {', '\n__serve(async (req) => {');
  if (/from\s+["'](https?:|npm:|jsr:)/.test(staged)) throw new Error(`${fn}: a remote import was left in the executed source`);
  const out = new URL(`../${fn}/index.harness.ts`, import.meta.url);
  await Deno.writeTextFile(out, staged);
  delete g.__handler; await import(out.href);
  if (typeof g.__handler !== 'function') throw new Error(`${fn}: handler not registered`);
  return g.__handler;
}
const infinitepay = await handler('create-infinitepay-checkout'); const boleto = await handler('generate-boleto');

function world(over: Partial<World> & { orderOver?: Record<string, unknown> } = {}): World {
  const { orderOver, ...rest } = over; outbound.length = 0; logs.length = 0;
  const w: World = {
    session: CUSTOMER, admins: [ADMIN], asaasCharge: false, attempt: null,
    order: { id: ORDER, store_owner_id: STORE, customer_id: CUSTOMER, is_guest_order: false, status: 'pending', payment_status: 'pending', payment_method: 'pix', total_amount: 10, order_number: 'P-1',
      customer_name: 'Comprador Sintético', customer_email: 'buyer@example.invalid', customer_phone: '11999990000', created_at: new Date().toISOString(), ...orderOver },
    items: [{ product_name: 'Item sintético', quantity: 2, product_price: 5 }],
    settings: { infinitepay_enabled: true, infinitepay_handle: '@fixture', mercadopago_enabled: true, mercadopago_access_token: SECRET, boleto_enabled: true },
    events: [], rpcs: [], writes: [], ...rest,
  };
  g.__world = w; return w;
}
const guest = async (over: Partial<World> = {}) => world({ session: null, attempt: { tokenHash: await tokenHash(TOKEN) }, orderOver: { customer_id: null, is_guest_order: true }, ...over });
const ipOk = () => Response.json({ url: 'https://checkout.infinitepay.io/fixture-link' });
const mpOk = () => Response.json({ id: 987654, status: 'pending', status_detail: 'pending_waiting_payment', barcode: { content: '23790000000000000000000000000000000000000000' },
  transaction_details: { external_resource_url: 'https://fixture.invalid/boleto.pdf', digitable_line: '23790.00000 00000.000000 00000.000000 0 00000000001000' } });
async function ip(body: Record<string, unknown> = {}, headers: Record<string, string> = { Authorization: 'Bearer fixture-session' }) {
  const r = await infinitepay(new Request('https://fixture.invalid/create-infinitepay-checkout', { method: 'POST', headers, body: JSON.stringify({ order_id: ORDER, ...body }) }));
  return { status: r.status, body: await r.json() };
}
async function bo(body: Record<string, unknown> = {}, headers: Record<string, string> = { Authorization: 'Bearer fixture-session' }) {
  const r = await boleto(new Request('https://fixture.invalid/generate-boleto', { method: 'POST', headers,
    body: JSON.stringify({ orderId: ORDER, storeOwnerId: STORE, amount: 10, customerName: 'Comprador Sintético', customerEmail: 'buyer@example.invalid', customerCpf: '00000000191', ...body }) }));
  return { status: r.status, body: await r.json() };
}
function ok(c: unknown, m: string, d?: unknown) { if (!c) throw new Error(m + (d === undefined ? '' : ' :: ' + JSON.stringify(d))); }
const claims = (w: World) => w.rpcs.filter(([n]) => n === 'claim_order_legacy_gateway_issue');
const nothingSent = (w: World) => outbound.length === 0 && w.writes.length === 0;
const before = (w: World, a: string, b: string) => w.events.indexOf(a) >= 0 && w.events.indexOf(a) < w.events.indexOf(b);

// ------------------------------------------------------------------ InfinitePay
Deno.test('InfinitePay: the signed-in customer of the order is served; claim precedes the single send, the order is updated only afterwards', async () => {
  const w = world(); provider = ipOk; const r = await ip();
  ok(r.status === 200 && r.body.checkout_url === 'https://checkout.infinitepay.io/fixture-link' && r.body.order_id === ORDER, 'served', r);
  ok(outbound.length === 1 && outbound[0].url === 'https://api.checkout.infinitepay.io/links' && outbound[0].init.method === 'POST', 'one send', outbound);
  ok(claims(w).length === 1 && JSON.stringify(claims(w)[0][1]) === JSON.stringify({ p_order_id: ORDER, p_user_id: CUSTOMER, p_token_hash: null, p_gateway: 'infinitepay' }), 'claim identity', claims(w));
  ok(before(w, 'rpc:authorize_checkout_payment', 'rpc:claim_order_legacy_gateway_issue') && before(w, 'rpc:claim_order_legacy_gateway_issue', 'fetch:api.checkout.infinitepay.io')
    && before(w, 'fetch:api.checkout.infinitepay.io', 'write:orders:update') && w.writes.length === 1, 'order of operations', w.events);
});
Deno.test('InfinitePay: a visitor holding the capability of the order is served without any account', async () => {
  const w = await guest(); provider = ipOk; const r = await ip({ guest_payment_token: TOKEN }, { Authorization: 'Bearer fixture-anon-key' });
  const c = claims(w)[0]?.[1];
  ok(r.status === 200 && outbound.length === 1 && c?.p_user_id === null && c?.p_token_hash === await tokenHash(TOKEN), 'visitor served', { r, c });
  const seen = JSON.stringify([outbound.map((o) => o.init.body), r.body, w.writes, logs, w.rpcs]);
  ok(!seen.includes(TOKEN), 'the raw capability never reaches the provider, the answer, a write, a database call or a log');
  const noHeader = await (async () => { await guest(); provider = ipOk; return ip({ guest_payment_token: TOKEN }, {}); })();
  ok(noHeader.status === 200 && outbound.length === 1, 'visitor without any Authorization header is served as well', noHeader);
});
Deno.test('InfinitePay: the order id alone, a wrong, malformed or expired capability reserve and send nothing', async () => {
  for (const [name, body, over] of [['id only', {}, {}], ['wrong token', { guest_payment_token: 'b'.repeat(64) }, {}], ['malformed token', { guest_payment_token: 'abc' }, {}],
    ['token as another field', { guestToken: TOKEN }, {}], ['expired capability', { guest_payment_token: TOKEN }, { attempt: { tokenHash: await tokenHash(TOKEN), expired: true } }],
    ['order without capability', { guest_payment_token: TOKEN }, { attempt: null }]] as const) {
    const w = await guest(over as Partial<World>); provider = ipOk; const r = await ip(body, { Authorization: 'Bearer fixture-anon-key' });
    ok(r.status === 403 && r.body.error === 'Pedido não autorizado.' && nothingSent(w) && claims(w).length === 0, name, { r, e: w.events });
  }
});
Deno.test('InfinitePay: third parties are refused: unrelated signed-in user, owner of another store, signed-in user on a visitor order, unknown order', async () => {
  for (const [name, over, body] of [['unrelated user', { session: STRANGER }, {}], ['another store owner', { session: '66666666-6666-4666-8666-666666666666' }, {}],
    ['signed-in user with someone else\'s visitor order and its id', { session: STRANGER, orderOver: { customer_id: null, is_guest_order: true } }, {}],
    ['unknown order', {}, { order_id: '77777777-7777-4777-8777-777777777777' }]] as const) {
    const w = world(over as any); provider = ipOk; const r = await ip(body);
    ok(r.status === 403 && r.body.error === 'Pedido não autorizado.' && nothingSent(w) && claims(w).length === 0, name, { r, e: w.events });
  }
  ok(JSON.stringify((await (async () => { world({ session: STRANGER, asaasCharge: true }); return ip(); })())) === JSON.stringify({ status: 403, body: { error: 'Pedido não autorizado.' } }), 'an unauthorized caller gets the same answer when the order has an Asaas charge');
});
Deno.test('InfinitePay: the store owner and an administrator keep access', async () => {
  for (const session of [STORE, ADMIN]) { const w = world({ session }); provider = ipOk; const r = await ip(); ok(r.status === 200 && outbound.length === 1 && claims(w)[0][1].p_user_id === session, session, r); }
});
Deno.test('InfinitePay: conflict with Asaas answers 409 and no emission request leaves', async () => {
  const w = world({ asaasCharge: true }); provider = ipOk; const r = await ip();
  ok(r.status === 409 && /Nenhuma cobrança foi gerada/.test(r.body.error) && nothingSent(w) && claims(w).length === 1, 'conflict', { r, e: w.events });
  const v = await guest({ asaasCharge: true }); const rv = await ip({ guest_payment_token: TOKEN });
  ok(rv.status === 409 && nothingSent(v), 'visitor conflict', rv);
});
Deno.test('InfinitePay: any failure of the reservation prevents the send', async () => {
  for (const [name, claim] of [['database error', () => ({ data: null, error: { message: 'down' } })], ['empty answer', () => ({ data: null, error: null })],
    ['not authorized at the database', () => ({ data: { state: 'not_authorized' }, error: null })], ['order not found', () => ({ data: { state: 'not_found' }, error: null })],
    ['clear with error', () => ({ data: { state: 'clear' }, error: { message: 'x' } })], ['exception', () => { throw new Error('down'); }]] as const) {
    const w = world({ claim: claim as any }); provider = ipOk; const r = await ip();
    ok(r.status === 409 && nothingSent(w), name, { r, e: w.events });
  }
});
Deno.test('InfinitePay: legitimate behaviour preserved: values only from the order, paid order refused, unconfigured store not reserved, provider failure reported', async () => {
  let w = world(); provider = ipOk; await ip({ store_owner_id: STRANGER, items: [{ name: 'forged', quantity: 1, price: 0.01 }], customer: { name: 'forged' }, redirect_url: 'https://evil.invalid/x' });
  const sent = JSON.parse(String(outbound[0].init.body));
  ok(sent.handle === 'fixture' && sent.order_nsu === ORDER && sent.redirect_url === null && sent.customer.name === 'Comprador Sintético' && JSON.stringify(sent.items) === JSON.stringify([{ name: 'Item sintético', quantity: 2, price: 500 }]), 'payload from the database', sent);
  w = world({ orderOver: { status: 'paid' } }); let r = await ip(); ok(r.status === 409 && r.body.error === 'Pedido já está pago' && nothingSent(w) && claims(w).length === 0, 'paid order', r);
  w = world({ settings: { infinitepay_enabled: false, infinitepay_handle: null } }); r = await ip(); ok(r.status === 400 && nothingSent(w) && claims(w).length === 0, 'unconfigured store is not reserved', r);
  w = world(); provider = () => Response.json({ message: 'unavailable' }, { status: 503 }); r = await ip();
  ok(r.status === 502 && outbound.length === 1 && w.writes.length === 0, 'provider failure: one request, order untouched', r);
  w = world(); provider = ipOk; r = await ip(); ok(r.status === 200 && outbound.length === 1 && claims(w).length === 1, 'retry after the failure is served again (same reservation, one request per call)', r);
});

// ------------------------------------------------------------------ Boleto Mercado Pago
Deno.test('Boleto: the signed-in customer is served; claim precedes the single send, records are written only afterwards, amount from the order', async () => {
  const w = world({ orderOver: { payment_method: 'boleto' } }); provider = mpOk; const r = await bo({ amount: 0.01 });
  const sent = JSON.parse(String(outbound[0]?.init.body ?? '{}'));
  ok(r.status === 200 && r.body.success === true && outbound.length === 1 && outbound[0].url === 'https://api.mercadopago.com/v1/payments' && sent.transaction_amount === 10, 'served', { r, sent });
  ok(JSON.stringify(claims(w).map((c) => c[1])) === JSON.stringify([{ p_order_id: ORDER, p_user_id: CUSTOMER, p_token_hash: null, p_gateway: 'mercadopago_boleto' }]), 'claim', claims(w));
  ok(before(w, 'rpc:claim_order_legacy_gateway_issue', 'fetch:api.mercadopago.com') && before(w, 'fetch:api.mercadopago.com', 'write:boleto_payments:insert') && before(w, 'write:boleto_payments:insert', 'write:orders:update'), 'order of operations', w.events);
  ok(!JSON.stringify([r.body, logs]).includes(SECRET), 'the store credential reaches neither the answer nor the logs');
});
Deno.test('Boleto: the store owner and an administrator keep access; a visitor holding the capability of the order is served without any account', async () => {
  for (const session of [STORE, ADMIN]) { world({ session, orderOver: { payment_method: 'boleto' } }); provider = mpOk; const r = await bo(); ok(r.status === 200 && r.body.success === true && outbound.length === 1, session, r); }
  const w = await guest({ orderOver: { customer_id: null, is_guest_order: true, payment_method: 'boleto' } } as any); provider = mpOk;
  const r = await bo({ guestPaymentToken: TOKEN }, { Authorization: 'Bearer fixture-anon-key' });
  ok(r.status === 200 && r.body.success === true && outbound.length === 1, 'visitor', r);
  ok(JSON.stringify(claims(w).map((c) => c[1])) === JSON.stringify([{ p_order_id: ORDER, p_user_id: null, p_token_hash: await tokenHash(TOKEN), p_gateway: 'mercadopago_boleto' }]), 'claim carries the capability hash, never the token', claims(w));
  ok(before(w, 'rpc:authorize_checkout_payment', 'rpc:claim_order_legacy_gateway_issue') && before(w, 'rpc:claim_order_legacy_gateway_issue', 'fetch:api.mercadopago.com'), 'authorization, claim, send', w.events);
  ok(!JSON.stringify([r.body, logs, outbound]).includes(TOKEN), 'the capability reaches neither the answer, the logs nor the provider');
});
Deno.test('Boleto: knowing the order and store ids is not enough: wrong, malformed or expired capability reserve and send nothing', async () => {
  const anon = { Authorization: 'Bearer fixture-anon-key' }; const G = { orderOver: { customer_id: null, is_guest_order: true, payment_method: 'boleto' } } as any;
  for (const [name, body, headers] of [['wrong capability', { guestPaymentToken: 'b'.repeat(64) }, anon], ['malformed capability', { guestPaymentToken: 'abc' }, anon], ['empty capability', { guestPaymentToken: '' }, anon],
    ['capability without any header', { guestPaymentToken: 'b'.repeat(64) }, {}]] as const) {
    const w = await guest(G); provider = mpOk; const r = await bo(body as any, headers as any);
    ok(r.status === 403 && r.body.error === 'Pedido não autorizado.' && nothingSent(w) && claims(w).length === 0, name, { r, e: w.events });
  }
  let w = await guest({ ...G, attempt: { tokenHash: await tokenHash(TOKEN), expired: true } }); let r = await bo({ guestPaymentToken: TOKEN }, anon);
  ok(r.status === 403 && nothingSent(w) && claims(w).length === 0, 'expired capability', r);
  // The former rule (recent unpaid visitor order, ids only) no longer authorizes: nothing is looked up, reserved or sent.
  for (const headers of [anon, {}]) {
    w = world({ session: null, orderOver: { customer_id: null, is_guest_order: true, payment_method: 'boleto' } }); provider = mpOk; r = await bo({}, headers as any);
    ok(r.status === 200 && r.body.success === false && r.body.code === 'checkout_refresh_required' && /Atualize esta página/.test(r.body.error) && nothingSent(w) && w.rpcs.length === 0 && w.events.length === 0, 'ids only', { r, e: w.events });
  }
  // The same answer whatever the order: unknown order, customer order, order with an Asaas charge.
  const answers: string[] = [];
  for (const over of [{ order: null }, {}, { asaasCharge: true }] as any[]) { w = world({ session: null, ...over }); r = await bo({}, anon); answers.push(JSON.stringify(r)); ok(nothingSent(w) && w.events.length === 0, 'nothing consulted', w.events); }
  ok(new Set(answers).size === 1, 'the reload answer does not depend on the order', answers);
  for (const orderOver of [{ payment_status: 'approved' }, { status: 'cancelled' }]) {
    w = await guest({ orderOver: { customer_id: null, is_guest_order: true, payment_method: 'boleto', ...orderOver } } as any); r = await bo({ guestPaymentToken: TOKEN }, anon);
    ok(r.status === 403 && nothingSent(w) && claims(w).length === 0, 'paid or cancelled visitor order', r);
  }
});
Deno.test('Boleto: third parties are refused before any reservation or send, with the same answer as an unknown order', async () => {
  let w = world({ session: STRANGER }); provider = mpOk; let r = await bo(); ok(r.status === 403 && nothingSent(w) && claims(w).length === 0, 'unrelated user on a customer order', r);
  const refusal = JSON.stringify(r);
  w = world({ session: null }); r = await bo({ guestPaymentToken: TOKEN }, { Authorization: 'Bearer fixture-anon-key' }); ok(JSON.stringify(r) === refusal && nothingSent(w) && claims(w).length === 0, 'visitor capability on a customer order', r);
  w = world(); r = await bo({ storeOwnerId: STRANGER }); ok(JSON.stringify(r) === refusal && nothingSent(w) && claims(w).length === 0, 'order of another store', r);
  w = world({ order: null }); r = await bo(); ok(JSON.stringify(r) === refusal && nothingSent(w) && claims(w).length === 0, 'unknown order', r);
  w = world({ session: STRANGER, asaasCharge: true }); r = await bo(); ok(JSON.stringify(r) === refusal && nothingSent(w) && claims(w).length === 0, 'order with an Asaas charge', r);
  w = await guest({ session: STRANGER }); r = await bo({ guestPaymentToken: TOKEN }); ok(JSON.stringify(r) === refusal && nothingSent(w) && claims(w).length === 0, 'signed-in user on a visitor order', r);
  // Even if the function check were bypassed, the database claim refuses and nothing is sent.
  w = world({ claim: () => ({ data: { state: 'not_authorized' }, error: null }) }); r = await bo(); ok(r.status === 409 && nothingSent(w), 'database refusal', r);
});
Deno.test('Boleto: conflict with Asaas answers 409 and no emission request leaves; any reservation failure prevents the send', async () => {
  let w = world({ asaasCharge: true }); provider = mpOk; let r = await bo();
  ok(r.status === 409 && /Nenhuma cobrança foi gerada/.test(r.body.error) && nothingSent(w) && claims(w).length === 1, 'conflict', { r, e: w.events });
  for (const [name, claim] of [['database error', () => ({ data: null, error: { message: 'down' } })], ['empty answer', () => ({ data: null, error: null })],
    ['unexpected state', () => ({ data: { state: 'not_found' }, error: null })], ['exception', () => { throw new Error('down'); }]] as const) {
    w = world({ claim: claim as any }); r = await bo(); ok(r.status === 409 && nothingSent(w), name, { r, e: w.events });
  }
});
Deno.test('Boleto: legitimate behaviour preserved: disabled boleto is not reserved, provider failure and rejection write nothing', async () => {
  let w = world({ settings: { mercadopago_enabled: true, mercadopago_access_token: SECRET, boleto_enabled: false } }); provider = mpOk; let r = await bo();
  ok(r.status === 400 && nothingSent(w) && claims(w).length === 0, 'disabled boleto', r);
  w = world(); provider = () => Response.json({ message: 'unavailable' }, { status: 500 }); r = await bo(); ok(r.status === 500 && outbound.length === 1 && w.writes.length === 0, 'provider failure', r);
  w = world(); provider = () => Response.json({ id: 1, status: 'rejected', status_detail: 'rejected_by_bank' }); r = await bo(); ok(r.status === 400 && outbound.length === 1 && w.writes.length === 0, 'provider rejection', r);
});
Deno.test('harness: the simulated authorization follows the checkout rule', async () => {
  const w = await guest();
  ok(authorized(w, { p_order_id: ORDER, p_user_id: null, p_token_hash: await tokenHash(TOKEN), p_method: 'pix' }) && !authorized(w, { p_order_id: ORDER, p_user_id: null, p_token_hash: null, p_method: 'pix' })
    && !authorized(w, { p_order_id: ORDER, p_user_id: STRANGER, p_token_hash: null, p_method: 'pix' }) && authorized(w, { p_order_id: ORDER, p_user_id: STORE, p_token_hash: null, p_method: 'pix' }), 'rule');
});
