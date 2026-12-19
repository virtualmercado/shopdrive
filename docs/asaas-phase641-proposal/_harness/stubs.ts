// Test-only stand-ins for the two remote imports of the legacy handlers (HTTP server and database client).
// The handler source itself is executed unchanged; nothing here reaches a network, a database or a provider.
// deno-lint-ignore-file no-explicit-any
export type World = {
  session: string | null;                       // signed-in user id carried by the request, or null (visitor)
  order: Record<string, any> | null;
  items: Record<string, any>[];
  settings: Record<string, any> | null;
  attempt: { tokenHash: string; expired?: boolean } | null;   // visitor capability bound to the order
  admins: string[];
  asaasCharge: boolean;
  claim?: (args: Record<string, any>) => { data: unknown; error: unknown };   // override of the database claim
  events: string[]; rpcs: [string, Record<string, any>][]; writes: [string, string, unknown][];
};
const g = globalThis as any;
export const world = (): World => g.__world;
export function serve(handler: (req: Request) => Promise<Response> | Response) { g.__handler = handler; }

// Same rule as public.authorize_checkout_payment (0070); the SQL itself is exercised by the database suite.
export function authorized(w: World, a: Record<string, any>): boolean {
  const o = w.order;
  if (!o || o.id !== a.p_order_id || (o.payment_method ?? null) !== (a.p_method ?? null)) return false;
  if (a.p_user_id) return a.p_user_id === o.customer_id || a.p_user_id === o.store_owner_id || w.admins.includes(a.p_user_id);
  return !!w.attempt && !w.attempt.expired && !o.customer_id && o.is_guest_order === true && w.attempt.tokenHash === a.p_token_hash;
}

export function createClient(_url: string, _key: string) {
  const rpc = (name: string, args: Record<string, any>) => {
    const w = world(); w.rpcs.push([name, args]); w.events.push('rpc:' + name);
    if (name === 'authorize_checkout_payment') return Promise.resolve(authorized(w, args) ? { data: { id: w.order!.id, store_owner_id: w.order!.store_owner_id }, error: null } : { data: null, error: { code: '42501' } });
    if (name === 'has_role') return Promise.resolve({ data: w.admins.includes(args._user_id), error: null });
    if (name === 'claim_order_legacy_gateway_issue') {
      if (w.claim) return Promise.resolve(w.claim(args));
      if (args.p_gateway === 'infinitepay' && !authorized(w, { ...args, p_method: w.order?.payment_method ?? null })) return Promise.resolve({ data: { state: 'not_authorized' }, error: null });
      return Promise.resolve({ data: { state: w.asaasCharge ? 'gateway_conflict' : 'clear' }, error: null });
    }
    return Promise.resolve({ data: null, error: null });
  };
  const from = (table: string) => {
    let op = 'select', payload: unknown = null; const filters: Record<string, unknown> = {};
    const result = (single: boolean) => {
      const w = world();
      if (op !== 'select') { w.writes.push([table, op, payload]); w.events.push(`write:${table}:${op}`); return { data: table === 'boleto_payments' ? { id: 'fixture-boleto-row' } : null, error: null }; }
      if (table === 'orders') return { data: w.order && filters.id === w.order.id ? w.order : null, error: null };
      if (table === 'order_items') return { data: filters.order_id === w.order?.id ? w.items : [], error: null };
      if (table === 'payment_settings') return { data: filters.user_id === w.order?.store_owner_id ? w.settings : null, error: w.settings ? null : (single ? { code: 'PGRST116' } : null) };
      if (table === 'profiles') return { data: { store_slug: 'fixture-store' }, error: null };
      return { data: null, error: null };
    };
    const b: any = {
      select() { return b; }, eq(k: string, v: unknown) { filters[k] = v; return b; },
      insert(p: unknown) { op = 'insert'; payload = p; return b; }, update(p: unknown) { op = 'update'; payload = p; return b; },
      maybeSingle: () => Promise.resolve(result(false)), single: () => Promise.resolve(result(true)),
      then: (ok: (v: unknown) => unknown, ko?: (e: unknown) => unknown) => Promise.resolve(result(false)).then(ok, ko),
    };
    return b;
  };
  return { rpc, from, auth: { getClaims: (_t: string) => Promise.resolve(world().session ? { data: { claims: { sub: world().session, role: 'authenticated' } }, error: null } : { data: { claims: { role: 'anon' } }, error: null }) } };
}
