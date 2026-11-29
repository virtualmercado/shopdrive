// Real HTTP handler -> approved RPCs -> committed localhost rows -> real transport with mocked fetch.
// No network permission; synthetic credentials only. Invoked by the disposable PostgreSQL runner.
import { assert, assertEquals } from "jsr:@std/assert@1";
import { CUSTOMER_STORE, handleAsaasManageCustomer, type CustomerDeps } from "../supabase/functions/asaas-manage-customer/customer.ts";
import { createCustomerOperations, serializeCustomerPayload, type OperationRow } from "../supabase/functions/asaas-manage-customer/operations.ts";
import { asaasRequest } from "../supabase/functions/_shared/asaasClient.ts";
import { encryptSubaccountApiKey, decryptSubaccountApiKey } from "../supabase/functions/_shared/asaasCrypto.ts";
const [dsn] = Deno.args;
if (dsn !== "postgresql://nobody@127.0.0.1:55454/asaas_send_auth_test?sslmode=disable") throw new Error("Disposable localhost only");
const MASTER = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
const ACCOUNT = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb";
const q = (v: unknown) => v == null ? "NULL" : `'${String(v).replaceAll("'", "''")}'`;
async function sql(query: string) {
  const out = await new Deno.Command("psql", { args: [dsn, "-X", "-q", "-v", "ON_ERROR_STOP=1", "-At", "-c", query],
    stdout: "piped", stderr: "piped", clearEnv: true, env: { PATH: Deno.env.get("PATH") ?? "" } }).output();
  if (!out.success) throw new Error("synthetic database error");
  return new TextDecoder().decode(out.stdout).trim().split("\n").at(-1) ?? "";
}
const rpcParams: Record<string, string[]> = {
  reserve_asaas_customer: ["p_actor", "p_store_id", "p_environment", "p_account_id", "p_document", "p_name", "p_customer_profile_id", "p_email", "p_phone"],
  admin_authorize_asaas_customer_send: ["p_store_id", "p_environment", "p_account_id", "p_customer_id", "p_actor_id", "p_document", "p_external_reference", "p_attempt_token", "p_payload_hash", "p_expires_at"],
  admin_recover_asaas_customer_reservation: ["p_store_id", "p_environment", "p_account_id", "p_customer_id", "p_actor_id", "p_document", "p_external_reference", "p_attempt_token"],
  claim_asaas_customer_send: ["p_actor", "p_store_id", "p_environment", "p_account_id", "p_customer_id", "p_authorization_id", "p_attempt_token", "p_document", "p_external_reference", "p_payload_hash"],
  complete_asaas_customer_reservation: ["p_actor", "p_store_id", "p_environment", "p_account_id", "p_customer_id", "p_attempt_token", "p_external_reference", "p_document", "p_provider_id", "p_match_count"],
  record_asaas_customer_unknown: ["p_actor", "p_store_id", "p_environment", "p_account_id", "p_customer_id", "p_attempt_token"],
};
// Only test tables in this freshly-created localhost database are cleared.
await sql("TRUNCATE asaas_customer_send_authorizations,store_asaas_customers CASCADE;");
let posts = 0, lostPost = false, lostClaim = false, failPreflight = false, duplicate = false, failComplete = false;
let lastBody = "", lastHash = "";
const remote = new Map<string, Record<string, unknown>>();
const syntheticMaster = "synthetic-crypto-master-key-at-least-32-characters";
const encrypted = await encryptSubaccountApiKey("synthetic-subaccount-key", syntheticMaster);
const scope = async (actor: string) => { await sql(`SELECT _lock_asaas_customer_scope(${q(actor)},'${CUSTOMER_STORE}','sandbox','${ACCOUNT}');`); return ACCOUNT; };
const row = async (id: string): Promise<OperationRow | null> => JSON.parse(await sql(`SELECT coalesce((SELECT row_to_json(t) FROM (
  SELECT id,store_asaas_account_id AS "accountId",cpf_cnpj_normalized AS document,external_reference AS reference,
  attempt_token AS token,reservation_state AS state,send_started_at IS NOT NULL AS sent,customer_profile_id AS "profileId",lease_expires_at AS "leaseExpiresAt"
  FROM store_asaas_customers WHERE id=${q(id)} AND store_id='${CUSTOMER_STORE}' AND environment='sandbox') t),'null'::json);`));
const run = createCustomerOperations({ enabled: () => true, scope, row,
  preflightAuthorized: async (actor, c, auth, hash) => await sql(`SELECT EXISTS(SELECT 1 FROM asaas_customer_send_authorizations
    WHERE id=${q(auth)} AND actor_id=${q(actor)} AND store_id='${CUSTOMER_STORE}' AND environment='sandbox'
    AND store_asaas_account_id=${q(c.accountId)} AND store_asaas_customer_id=${q(c.id)} AND cpf_cnpj_normalized=${q(c.document)}
    AND external_reference=${q(c.reference)} AND attempt_token=${q(c.token)} AND payload_hash=${q(hash)}
    AND enabled AND consumed_at IS NULL AND expires_at>clock_timestamp() AND has_role(authorized_by,'admin'));`) === "t",
  rpc: async (name, args, actor) => {
    const params = rpcParams[name]; if (!params) throw new Error("Unknown fixture RPC");
    if (name === "complete_asaas_customer_reservation" && failComplete) {
      await sql(`BEGIN; SET LOCAL ROLE service_role; SELECT to_json(public.${name}(${params.map(p => q(args[p])).join(",")})); ROLLBACK;`);
      throw new Error("simulated conclusion transaction rollback");
    }
    // psql returns only after commit: no transport runs inside this transaction.
    const output = await sql(`BEGIN; SET LOCAL ROLE ${actor ? "authenticated" : "service_role"};
      ${actor ? `SET LOCAL request.jwt.claim.sub=${q(actor)};` : ""}
      SELECT to_json(public.${name}(${params.map(p => q(args[p])).join(",")})); COMMIT;`);
    if (name === "claim_asaas_customer_send") {
      lastHash = String(args.p_payload_hash);
      if (lostClaim) throw new Error("simulated lost committed RPC acknowledgement");
    }
    return JSON.parse(output);
  },
  transport: async (method, path, serializedBody) => asaasRequest({ environment: "sandbox", method, path, serializedBody,
    apiKey: await decryptSubaccountApiKey(encrypted, syntheticMaster),
    fetchImpl: async (url, init) => {
      if (method === "GET") {
        if (failPreflight) throw new Error("synthetic read outage");
        const doc = new URL(String(url)).searchParams.get("cpfCnpj");
        const hit = doc ? remote.get(doc) : undefined;
        const data = hit ? duplicate ? [hit, hit] : [hit] : [];
        return new Response(JSON.stringify({ data, hasMore: false, totalCount: data.length, offset: 0 }));
      }
      // Read back committed sending state and consumed authorization BEFORE any simulated provider write.
      const payload = JSON.parse(String(init?.body));
      assertEquals(await sql(`SELECT reservation_state='sending' AND send_started_at IS NOT NULL FROM store_asaas_customers WHERE external_reference=${q(payload.externalReference)};`), "t");
      assertEquals(await sql(`SELECT consumed_at IS NOT NULL AND NOT enabled FROM asaas_customer_send_authorizations WHERE external_reference=${q(payload.externalReference)};`), "t");
      lastBody = String(init?.body); posts++;
      const response = { ...payload, id: `cus_synthetic${posts}` };
      remote.set(payload.cpfCnpj, response);
      if (lostPost) throw new Error("simulated response loss after provider creation");
      return new Response(JSON.stringify(response), { status: 201 });
    } }),
});
const deps: CustomerDeps = { getUserId: async jwt => jwt === "synthetic-master" ? MASTER : null,
  isAdmin: async actor => await sql(`SELECT has_role(${q(actor)},'admin');`) === "t", accountId: async () => ACCOUNT,
  assertScope: async actor => { await scope(actor); }, hasCommercialLink: async () => false, findLocal: async () => [],
  operations: { enabled: true, run } };
async function handle(action: string, data: Record<string, unknown>, extra: Record<string, unknown> = {}) {
  return await handleAsaasManageCustomer(new Request("https://example.test", { method: "POST", headers: { Authorization: "Bearer synthetic-master" },
    body: JSON.stringify({ action, environment: "sandbox", storeId: CUSTOMER_STORE, data, ...extra }) }), deps);
}
const expiresAt = () => new Date(Date.now() + 600_000).toISOString();
async function prepared(cpfCnpj: string) {
  const data = { name: "Cliente Homologação Asaas SD 01", cpfCnpj };
  const reserved = await handle("reserve", data); assertEquals(reserved.body.state, "reserved");
  const customerId = reserved.body.customerId;
  const auth = await handle("authorize", data, { customerId, expiresAt: expiresAt() });
  assertEquals(auth.body.state, "authorized");
  return { data, customerId, authorizationId: auth.body.authorizationId };
}
const first = await prepared("52998224725");
assertEquals((await handle("create", { ...first.data, name: "Cliente Homologação Asaas SD 02" }, { customerId: first.customerId, authorizationId: first.authorizationId })).body.state, "send_not_authorized");
assertEquals(posts, 0);
assertEquals(await sql(`SELECT consumed_at IS NULL AND enabled FROM asaas_customer_send_authorizations WHERE id=${q(first.authorizationId)};`), "t");
for (const change of [{ email: "synthetic@example.test" }, { phone: "1133334444" }, { address: "Rua Fictícia" }, { notificationDisabled: false, name: "Outro Nome" }]) {
  assertEquals((await handle("create", { ...first.data, ...change }, { customerId: first.customerId, authorizationId: first.authorizationId })).body.state, "send_not_authorized");
  assertEquals(posts, 0);
}
assertEquals((await handle("create", first.data, { customerId: first.customerId, authorizationId: first.authorizationId })).body.state, "linked");
assertEquals(posts, 1);
const persisted = await row(String(first.customerId)); assert(persisted);
const exact = await serializeCustomerPayload(first.data, persisted.reference);
assertEquals(lastHash, exact.hash); assertEquals(lastBody, exact.serialized);
assertEquals(await sql(`SELECT payload_hash FROM asaas_customer_send_authorizations WHERE id=${q(first.authorizationId)};`), exact.hash);
assertEquals((await handle("create", first.data, { customerId: first.customerId, authorizationId: first.authorizationId })).body.state, "existing");
assertEquals(posts, 1);
assertEquals((await handle("lookup_external", first.data, { customerId: first.customerId })).body.remoteConfirmed, true);
assertEquals(posts, 1);
console.log("PASS integrated: local reserve + server authorization hash + changed payload blocked + committed claim + exact transport bytes + linked readback + existing reuse.");

const second = await prepared("11144477735");
lostPost = true;
assertEquals((await handle("create", second.data, { customerId: second.customerId, authorizationId: second.authorizationId })).body.state, "reconciliation_required");
assertEquals(posts, 2); lostPost = false;
assertEquals((await row(String(second.customerId)))?.state, "unknown");
const remoteSecond = remote.get(second.data.cpfCnpj); assert(remoteSecond); remote.delete(second.data.cpfCnpj);
assertEquals((await handle("reconcile", second.data, { customerId: second.customerId })).body.state, "reconciliation_required");
assertEquals((await row(String(second.customerId)))?.state, "unknown"); assertEquals(posts, 2);
remote.set(second.data.cpfCnpj, remoteSecond);
assertEquals((await handle("reconcile", second.data, { customerId: second.customerId })).body.state, "linked");
assertEquals(posts, 2);
console.log("PASS integrated: lost POST response -> unknown -> empty GET stays unknown -> exact GET links; no second POST.");

const third = await prepared("39053344705"); lostClaim = true;
assertEquals((await handle("create", third.data, { customerId: third.customerId, authorizationId: third.authorizationId })).status, 503);
assertEquals(posts, 2); lostClaim = false;
assertEquals((await row(String(third.customerId)))?.state, "sending");
assertEquals((await handle("create", third.data, { customerId: third.customerId, authorizationId: third.authorizationId })).body.state, "reconciliation_required");
assertEquals(posts, 2);
assertEquals((await row(String(third.customerId)))?.state, "unknown");
console.log("PASS integrated: lost commit acknowledgement prevents POST despite consumed authorization; retry only reconciles.");

const fourth = await prepared("93541134780"); failPreflight = true;
assertEquals((await handle("create", fourth.data, { customerId: fourth.customerId, authorizationId: fourth.authorizationId })).body.state, "preflight_unavailable");
assertEquals(posts, 2); failPreflight = false;
lostPost = true;
assertEquals((await handle("create", fourth.data, { customerId: fourth.customerId, authorizationId: fourth.authorizationId })).body.state, "reconciliation_required");
lostPost = false; duplicate = true;
assertEquals((await handle("reconcile", fourth.data, { customerId: fourth.customerId })).body.state, "reconciliation_required");
assertEquals((await row(String(fourth.customerId)))?.state, "blocked");
assertEquals((await handle("create", fourth.data, { customerId: fourth.customerId, authorizationId: fourth.authorizationId })).body.state, "administrative_review_required");
assertEquals(posts, 3);
assertEquals(await sql("SELECT count(*) FROM store_charges;"), "0");
console.log("PASS integrated: preflight outage blocks claim; duplicate reconciliation blocks administratively; zero charges; no real network permission.");

const fifth = await prepared("12345678000195");
const old = await row(String(fifth.customerId)); assert(old);
await sql(`UPDATE store_asaas_customers SET lease_expires_at=clock_timestamp()-interval '1 second' WHERE id=${q(fifth.customerId)};`);
assertEquals((await handle("create", fifth.data, { customerId: fifth.customerId, authorizationId: fifth.authorizationId })).body.state, "recovery_required");
assertEquals(posts, 3);
assertEquals((await handle("recover", fifth.data, { customerId: fifth.customerId })).body.state, "recovered");
const recovered = await row(String(fifth.customerId)); assert(recovered);
assertEquals(recovered.reference, old.reference); assert(recovered.token !== old.token);
assertEquals(await sql(`SELECT NOT enabled AND consumed_at IS NULL FROM asaas_customer_send_authorizations WHERE id=${q(fifth.authorizationId)};`), "t");
assertEquals((await handle("authorize", fifth.data, { customerId: fifth.customerId, expiresAt: expiresAt() })).body.state, "authorized");
assertEquals(posts, 3);
console.log("PASS integrated: explicit recovery rotates fencing, preserves reference and revokes old unused grant; no transport write.");

duplicate = false;
const sixth = await prepared("11222333000181"); failComplete = true;
assertEquals((await handle("create", sixth.data, { customerId: sixth.customerId, authorizationId: sixth.authorizationId })).body.state, "reconciliation_required");
assertEquals(posts, 4);
assertEquals((await row(String(sixth.customerId)))?.state, "unknown");
failComplete = false;
assertEquals((await handle("create", sixth.data, { customerId: sixth.customerId, authorizationId: sixth.authorizationId })).body.state, "linked");
assertEquals(posts, 4);
assertEquals(await sql("SELECT count(*) FROM store_charges;"), "0");
console.log("PASS integrated: conclusion transaction rollback preserves sending evidence; unknown reconciles to linked without another POST.");