"""Phase 6.1, migration 0098 text without any nominal reference to the platform-managed roles, plus the external
read-only conferences that replace what left the migration. Targeted checks only.
Disposable localhost PostgreSQL only (faithful replica of the hosted roles). No hosted database, credentials or
external calls.
"""
import hashlib
import importlib.util
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parent.parent
SQL = ROOT / 'docs/asaas-phase61-migration-0098.sql'
BASE = ROOT / 'docs/asaas-phase61-charge-reservation-c1.sql'
PRE = ROOT / 'docs/asaas-phase61-pre-migration-conference.sql'
C2 = ROOT / 'docs/asaas-phase61-post-application-validation.sql'
POST = ROOT / 'docs/asaas-phase61-post-application-complement.sql'
os.environ['ASAAS_PHASE61_OWNER'] = 'postgres'
os.environ['ASAAS_PHASE61_SQL'] = str(SQL)
SPEC = importlib.util.spec_from_file_location('charge', ROOT / 'scripts/test-asaas-charge-reservation-db.py')
m = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(m)
base = m.base
base.DATA = Path('/tmp/asaas-charge-0098-db')
base.PORT = '55464'
m.DB = 'asaas_0098_test'
m.APPLY = False
base.DSN = f'postgresql://nobody@127.0.0.1:{base.PORT}/{m.DB}?sslmode=disable'
base.ADMIN = f'postgresql://nobody@127.0.0.1:{base.PORT}/postgres?sslmode=disable'
SX, SX2 = m.MAINT
T, A_T = m.TABLES
R1, R2 = m.FN_RPC
G = 'public._guard_asaas_financial_writer()'
PG = 'postgres'
M10, M11 = '-- 10. Fail closed', '-- 11. Control C1'
RESULTS = []
UNTOUCHED = ("SELECT (to_regclass('public.asaas_order_payer_associations') IS NULL AND NOT EXISTS(SELECT 1 FROM pg_proc WHERE proname IN "
             "('reserve_asaas_charge','get_asaas_charge_reservation','_guard_asaas_financial_writer','_assert_asaas_financial_executor','_guard_store_charge_integrity',"
             "'_guard_asaas_order_payer_association','_block_asaas_financial_truncate')) AND NOT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_name='store_charges' AND column_name='reservation_state')"
             " AND NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgname IN ('a00_asaas_financial_writer_row','a00_asaas_financial_writer_stmt','trg_store_charge_integrity','trg_store_charges_no_truncate'))"
             " AND EXISTS(SELECT 1 FROM pg_indexes WHERE indexname='idx_store_charges_one_active_per_order'))::text;")


def url(role):
    return f'postgresql://{role}@127.0.0.1:{base.PORT}/{m.DB}?sslmode=disable'


def run(role, query):
    return subprocess.run(['psql', url(role), '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-At', '-c', query],
                          env=base.ENV, capture_output=True, text=True, input='')


def runfile(role, text, single=False):
    path = Path('/tmp/asaas-0098-variant.sql')
    path.write_text(text)
    args = ['psql', url(role), '-X', '-q', '-v', 'ON_ERROR_STOP=1', '-At'] + (['-1'] if single else []) + ['-f', str(path)]
    return subprocess.run(args, env=base.ENV, capture_output=True, text=True)


def record(good, name, detail=''):
    RESULTS.append((good, name, detail))
    print(('ok   ' if good else 'FAIL ') + name + ('' if good else ' :: ' + str(detail)), flush=True)


def su(query):
    p = run('nobody', query)
    assert p.returncode == 0, p.stderr
    return p.stdout.strip()


def apply(text=None):
    """The whole migration, one transaction, by the non-superuser owner: how the official mechanism applies it."""
    return runfile(PG, SQL.read_text() if text is None else text, single=True)


def refused(name, text, expect):
    p = apply(text)
    record(p.returncode != 0 and expect in p.stderr, name + f': migration refused ({expect})', p.stderr.strip().replace('\n', ' ')[:300])
    record(su(UNTOUCHED) == 'true', name + ' -> full rollback, nothing of the phase exists')


def false_lines(out):
    rows = [l.split('|') for l in out.strip().splitlines() if '|' in l]
    return [r[0][:3].strip() for r in rows if r[1] != 't'], len(rows)


def conference(path, role='supabase_read_only_user'):
    p = run(role, 'BEGIN TRANSACTION READ ONLY; ' + path.read_text() + ' ROLLBACK;')
    bad, n = false_lines(p.stdout)
    return p.returncode, bad, n, p.stderr


def code(text):
    return re.sub(r'--[^\n]*', '', text)


def stmts(text):
    return [l.rstrip() for l in code(text).splitlines() if l.strip()]


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def single_select(path):
    bare = re.sub(r"'[^']*'", "''", '\n'.join(l for l in path.read_text().splitlines() if not l.startswith('--')))
    return (not re.search(r'\b(INSERT|UPDATE|DELETE|TRUNCATE|CREATE|ALTER|DROP|GRANT|REVOKE|SET|COPY|CALL|DO|LOCK|reserve_asaas_charge|get_asaas_charge_reservation)\b', bare, re.I)
            and bare.count(';') == 1 and bare.strip().endswith(';') and bare.lstrip().startswith('WITH'))


def main():
    shutil.rmtree(base.DATA, ignore_errors=True)
    m.setup()   # faithful replica, earlier phases applied, Phase 6.1 NOT applied
    new, old = SQL.read_text(), BASE.read_text()
    before = lambda extra: new.replace(M10, extra + '\n' + M10)
    before11 = lambda extra: new.replace(M11, extra + '\n' + M11)
    assert new.count(M10) == 1 and new.count(M11) == 1

    # --- A. The text itself (static). ---
    record(sha(BASE) == '25892951e31c2c9a3351a8ba80c91150f759680710b5d495d139cd6230b5e5a0', 'A01 approved base SQL preserved byte for byte (25892951)')
    record(sha(C2) == 'b5e1bdbd2a19101b931eef3e17d7035b2d6d79ca9f68e517a01b882d3f88d4c1', 'A02 Control C2 part 1 file preserved byte for byte (b5e1bdbd)')
    record(not re.search(r'sandbox_exec|nkoogfznnqlnragbauez|maintenance', new, re.I), 'A03 no nominal reference to the platform-managed roles anywhere, comments included')
    record(bool(re.search(r'sandbox_exec', old)), 'A04 the same scan does flag the base SQL (the scan is not blind)')
    tail = re.sub(r"'[^']*'", "''", code(new[new.index(M10):]))
    record(not re.search(r'\bEXECUTE\b|format\s*\(|quote_ident|chr\s*\(|\|\|\s*\'\'|regrole\s*\)\s*::\s*text|\brolname\s+(~|LIKE|SIMILAR)', tail.replace("!~ ''", ''), re.I),
           'A05 sections 10 to 11: no dynamic SQL, no built or pattern-matched role name, no alias for the removed names')
    named = set(re.findall(r"'(anon|authenticated|authenticator|service_role|[a-z_]*exec[a-z_]*|supabase_[a-z_]+|dashboard_user|postgres)'", new[new.index(M10):]))
    record(named == {'anon', 'authenticated', 'authenticator', 'service_role'}, 'A06 the only roles named in sections 10 to 11 are anon, authenticated, authenticator and service_role', str(named))
    record(stmts(new[:new.index(M10)]) == stmts(old[:old.index(M10)]),
           'A07 sections 0 to 9: every statement identical to the approved SQL (constraints, indexes, foreign keys, triggers, RLS, RPCs, Controls A and B, grants)')
    import difflib
    diff = [l for l in difflib.unified_diff(old[:old.index(M10)].splitlines(), new[:new.index(M10)].splitlines(), lineterm='', n=0)
            if l[:1] in '+-' and not l.startswith(('+++', '---'))]
    record(len(diff) > 0 and all(l[1:].startswith('--') or not l[1:].strip() for l in diff), f'A08 before section 10 only comment lines differ ({len(diff)} lines)', str(diff)[:300])
    o11 = [l for l in code(old[old.index(M11):]).splitlines() if l.strip()]
    n11 = [l for l in code(new[new.index(M11):]).splitlines() if l.strip()]
    extra = [l for l in n11 if l not in o11]
    record(extra == ['DECLARE v_owner oid; v_bad text;', '     OR EXISTS (SELECT 1 FROM pg_proc WHERE oid = ANY (v_fns) AND proowner <> v_owner) THEN'],
           'A09 Control C1: every statement line comes from the approved section 11; only the declaration and the end of the ownership check were shortened', str(extra))
    gone = [l for l in o11 if l not in n11]
    blk = old[old.index('  -- 11.5 Maintenance roles'):old.index('  -- 11.6 The only operational origin')]
    allowed = set(stmts(blk)) | {'DECLARE v_owner oid; v_bad text; v_role record;',
                                 "  v_maint constant name[] := ARRAY['sandbox_exec', 'sandbox_exec_nkoogfznnqlnragbauez'];",
                                 '     OR EXISTS (SELECT 1 FROM pg_proc WHERE oid = ANY (v_fns) AND proowner <> v_owner)',
                                 '     OR EXISTS (SELECT 1 FROM pg_roles WHERE oid = v_owner AND rolname = ANY (v_maint)) THEN'}
    record(all(k in new for k in ('11.1', '11.2', '11.3', '11.4', '11.6')) and all(l in allowed for l in gone),
           'A10 what left Control C1 is only the block about the platform-managed roles (11.5) and the owner comparison with them', str([l for l in gone if l not in allowed])[:300])
    record(not re.search(r'^\s*(BEGIN|COMMIT|ROLLBACK|START TRANSACTION|SAVEPOINT)\s*;|ALTER\s+DATABASE|storage\.buckets|ALTER\s+SYSTEM|CONCURRENTLY\s+\w|\bVACUUM\b', code(new), re.I | re.M)
           and not re.search(r"SET\s+(LOCAL\s+)?ROLE\s+\w|set_config\(\s*'role'|SESSION\s+AUTHORIZATION", code(new), re.I),
           'A11 known restrictions of the official mechanism: no transaction control, no role switch, no database or system setting, no storage bucket row')
    targets = set()
    for stmt in re.findall(r'\b(?:GRANT|REVOKE)\b[^;]*?\b(?:TO|FROM)\s+([^;]+);', code(new), re.I | re.S):
        targets |= {x.strip() for x in stmt.split(',')}
    record(targets <= {'PUBLIC', 'anon', 'authenticated', 'service_role'}, 'A12 every GRANT and REVOKE addresses only PUBLIC, anon, authenticated or service_role', str(targets))
    record('\r' not in new and '\t' not in new and new.endswith(';\n') and new.encode('utf-8').decode('utf-8') == new, 'A13 plain UTF-8 text, LF line ends, no tab, ends with one newline')
    for p_, n_ in ((PRE, 'pre-migration conference'), (POST, 'post-application complement')):
        record(single_select(p_), f'A14 {n_}: one single SELECT, no write, DDL, privilege change, setting or function of the phase')

    # --- B. Pre-migration conference on the faithful replica (before the application). ---
    record(su(UNTOUCHED) == 'true', 'B01 Phase 6.1 not applied yet')
    rc, bad, n, err = conference(PRE)
    record(rc == 0 and n == 9 and not bad, 'B02 pre-migration conference, read-only role, read-only transaction: 9 lines, all true', err[:200] or str(bad))
    pre_tampers = [
        (f'{SX2} superuser', f'ALTER ROLE {SX2} SUPERUSER', 'P01'),
        (f'{SX} may create roles', f'ALTER ROLE {SX} CREATEROLE', 'P01'),
        (f'{SX} member of service_role', f'GRANT service_role TO {SX}', 'P02'),
        (f'{SX2} may only assume the API login role', f'GRANT authenticator TO {SX2} WITH INHERIT FALSE, SET TRUE', 'P02'),
        (f'{SX2} may switch triggers off', f'GRANT SET ON PARAMETER session_replication_role TO {SX2}', 'P03'),
        (f'{SX} may create objects in schema public', f'GRANT CREATE ON SCHEMA public TO {SX}', 'P03'),
        (f'{SX} holds UPDATE on charges', f'GRANT UPDATE ON {T} TO {SX}', 'P04'),
        (f'{SX2} holds a grantable INSERT on charges', f'GRANT INSERT ON {T} TO {SX2} WITH GRANT OPTION', 'P04'),
        (f'{SX} would receive DELETE on new tables by default', f'ALTER DEFAULT PRIVILEGES FOR ROLE {PG} IN SCHEMA public GRANT DELETE ON TABLES TO {SX}', 'P05'),
        ('another role would receive privileges on new tables by default', f'ALTER DEFAULT PRIVILEGES FOR ROLE {PG} IN SCHEMA public GRANT INSERT ON TABLES TO dashboard_user', 'P06'),
        ('another role holds INSERT on charges', f'GRANT INSERT ON {T} TO dashboard_user', 'P07'),
        ('another role reads charges', f'GRANT SELECT ON {T} TO dashboard_user', 'P07'),
        ('API login role cannot log in', 'ALTER ROLE authenticator NOLOGIN', 'P08'),
    ]
    for label, tamper, line in pre_tampers:
        o = run('nobody', f'BEGIN; {tamper}; ' + PRE.read_text() + ' ROLLBACK;')
        bad, n = false_lines(o.stdout)
        record(o.returncode == 0 and n == 9 and line in bad, f'B03 pre-migration conference turns false when {label} (line {line}): migration must not be applied', str(bad) + o.stderr[:150])
    record(m.global_snapshot() == m.SNAPSHOT, 'B04 those tamperings ran in rolled-back transactions: global state identical')

    # --- C. What the migration still refuses by itself (inserted right before section 10): refused and rolled back. ---
    DW, TP, FP, SM = ('ASAAS_PHASE61_DIRECT_WRITE_STILL_GRANTED', 'ASAAS_PHASE61_UNEXPECTED_TABLE_PRIVILEGE',
                      'ASAAS_PHASE61_UNEXPECTED_FUNCTION_PRIVILEGE', 'ASAAS_PHASE61_SERVICE_ACCESS_MISSING')
    for label, extra, expect in (
            ('anon given INSERT on charges', f'GRANT INSERT ON {T} TO anon;', DW),
            ('authenticated given INSERT on associations', f'GRANT INSERT ON {A_T} TO authenticated;', DW),
            ('service_role given INSERT on charges', f'GRANT INSERT ON {T} TO service_role;', DW),
            ('service_role given UPDATE on associations', f'GRANT UPDATE ON {A_T} TO service_role;', DW),
            ('another role given UPDATE on charges', f'GRANT UPDATE ON {T} TO dashboard_user;', DW),
            ('another role given DELETE on associations', f'GRANT DELETE ON {A_T} TO dashboard_user;', DW),
            (f'{SX} given UPDATE on charges (no exception for any role)', f'GRANT UPDATE ON {T} TO {SX};', DW),
            (f'{SX2} given TRUNCATE on associations (no exception for any role)', f'GRANT TRUNCATE ON {A_T} TO {SX2};', DW),
            ('anon given SELECT on charges', f'GRANT SELECT ON {T} TO anon;', TP),
            ('authenticated given SELECT on associations', f'GRANT SELECT ON {A_T} TO authenticated;', TP),
            ('PUBLIC given SELECT on associations', f'GRANT SELECT ON {A_T} TO PUBLIC;', TP),
            ('service_role given a grantable SELECT', f'GRANT SELECT ON {T} TO service_role WITH GRANT OPTION;', TP),
            ('another role given a grantable INSERT', f'GRANT INSERT ON {T} TO dashboard_user WITH GRANT OPTION;', TP),
            (f'{SX} given a grantable SELECT', f'GRANT SELECT ON {T} TO {SX} WITH GRANT OPTION;', TP),
            ('another role given REFERENCES', f'GRANT REFERENCES ON {T} TO dashboard_user;', TP),
            (f'{SX2} given TRIGGER', f'GRANT TRIGGER ON {A_T} TO {SX2};', TP),
            ('a column-level grant', f'GRANT SELECT (id) ON {T} TO dashboard_user;', TP),
            ('authenticated given EXECUTE on the reservation RPC', f'GRANT EXECUTE ON FUNCTION {R1} TO authenticated;', FP),
            ('anon given EXECUTE on the read RPC', f'GRANT EXECUTE ON FUNCTION {R2} TO anon;', FP),
            ('PUBLIC given EXECUTE on the reservation RPC', f'GRANT EXECUTE ON FUNCTION {R1} TO PUBLIC;', FP),
            ('service_role given EXECUTE on the write guard', f'GRANT EXECUTE ON FUNCTION {G} TO service_role;', FP),
            ('service_role given a grantable EXECUTE', f'GRANT EXECUTE ON FUNCTION {R1} TO service_role WITH GRANT OPTION;', FP),
            ('another role given a grantable EXECUTE', f'GRANT EXECUTE ON FUNCTION {R2} TO dashboard_user WITH GRANT OPTION;', FP),
            ('service_role without SELECT on charges', f'REVOKE SELECT ON {T} FROM service_role;', SM),
            ('service_role without EXECUTE on the reservation RPC', f'REVOKE EXECUTE ON FUNCTION {R1} FROM service_role;', SM)):
        refused(f'C01 {label}', before(extra), expect)
    su('CREATE ROLE phase61_writer IN ROLE pg_write_all_data')
    try:
        refused('C02 a role that writes through a global membership', None, DW)
    finally:
        su('DROP ROLE phase61_writer')
    su('GRANT service_role TO anon')
    try:
        refused('C03 anon reaching the tables through a membership (effective, not direct)', None, TP)
    finally:
        su('REVOKE service_role FROM anon')
    for label, extra, expect in (
            ('row guard switched off on charges', f'ALTER TABLE {T} DISABLE TRIGGER a00_asaas_financial_writer_row;', 'ASAAS_PHASE61_PROTECTION_TRIGGER_NOT_AS_EXPECTED'),
            ('write guard switched to SECURITY DEFINER', f'ALTER FUNCTION {G} SECURITY DEFINER;', 'ASAAS_PHASE61_FUNCTION_NOT_SAFE'),
            ('reservation RPC switched to SECURITY INVOKER', f'ALTER FUNCTION {R1} SECURITY INVOKER;', 'ASAAS_PHASE61_FUNCTION_NOT_SAFE'),
            ('a policy on the charges table', f'CREATE POLICY p_tamper ON {T} FOR SELECT TO authenticated USING (true);', 'ASAAS_PHASE61_RLS_NOT_AS_EXPECTED')):
        refused(f'C04 Control C1 kept: {label}', before11(extra), expect)
    su('ALTER ROLE authenticator NOLOGIN')
    try:
        refused('C05 Control C1 kept: API login role cannot log in', None, 'ASAAS_PHASE61_API_PATH_NOT_AS_EXPECTED')
    finally:
        su('ALTER ROLE authenticator LOGIN')
    record(m.global_snapshot() == m.SNAPSHOT, 'C06 global state identical to the faithful one after every refused attempt')

    # --- D. What moved outside: the migration no longer refuses it; the external conferences do detect it. ---
    def outside(label, pre, extra, files_lines):
        text = ('BEGIN;\n' + (pre + ';\n' if pre else '') + f'SET LOCAL ROLE {PG};\n' + (before(extra) if extra else new) + '\nRESET ROLE;\n'
                + '\n'.join(f.read_text() for f, _ in files_lines) + '\nROLLBACK;\n')
        o = runfile('nobody', text)
        bad, n = false_lines(o.stdout)
        want = [l for _, ls in files_lines for l in ls]
        record(o.returncode == 0, f'D01 {label}: accepted by the migration alone (this is the part that left the transaction)', o.stderr.strip()[:300])
        record(o.returncode == 0 and all(w in bad for w in want), f'D02 {label}: detected by the external conference (lines {", ".join(want)})', str(bad))
    outside('another role holds INSERT on charges', None, f'GRANT INSERT ON {T} TO dashboard_user;', [(POST, ['15', '17'])])
    outside('another role reads associations', None, f'GRANT SELECT ON {A_T} TO dashboard_user;', [(POST, ['17', '18'])])
    outside('another role executes the reservation RPC', None, f'GRANT EXECUTE ON FUNCTION {R1} TO dashboard_user;', [(POST, ['19', '20'])])
    outside('a role inherits service_role and so reads and executes', 'CREATE ROLE phase61_child IN ROLE service_role', None, [(POST, ['18', '20'])])
    outside(f'{SX} lost its reading', None, f'REVOKE SELECT ON {T} FROM {SX};', [(POST, ['16'])])
    outside(f'{SX} member of service_role', f'GRANT service_role TO {SX}', None, [(C2, ['08'])])
    outside(f'{SX2} superuser', f'ALTER ROLE {SX2} SUPERUSER', None, [(C2, ['07'])])
    outside(f'{SX2} may switch triggers off', f'GRANT SET ON PARAMETER session_replication_role TO {SX2}', None, [(C2, ['09'])])
    outside(f'{SX} may create objects in schema public', f'GRANT CREATE ON SCHEMA public TO {SX}', None, [(C2, ['09'])])
    record(su(UNTOUCHED) == 'true' and m.global_snapshot() == m.SNAPSHOT, 'D03 all of it ran in rolled-back transactions: nothing of the phase exists, global state identical')

    # --- E. Clean application on the faithful replica, then both post-application conferences. ---
    sent = SQL.read_text()
    record(hashlib.sha256(sent.encode('utf-8')).hexdigest() == sha(SQL), 'E01 hash of the text handed to the mechanism equals the hash of the file')
    p = apply(sent)
    record(p.returncode == 0, 'E02 the revised SQL applies in one transaction by the owner that cannot assume the platform roles', p.stderr.strip()[:300])
    record(su(UNTOUCHED) == 'false', 'E03 the phase now exists')
    record(m.global_snapshot() == m.SNAPSHOT, 'E04 default privileges, memberships, role attributes, ownership and schema grants identical to before')
    rc, bad, n, err = conference(C2)
    record(rc == 0 and n == 14 and not bad, 'E05 Control C2 part 1 (unchanged file), read-only role: 14 lines, all true', err[:200] or str(bad))
    rc, bad, n, err = conference(POST)
    record(rc == 0 and n == 6 and not bad, 'E06 post-application complement, read-only role: 6 lines, all true', err[:200] or str(bad))
    for label, tamper, f, line in (
            ('another role given INSERT', f'GRANT INSERT ON {A_T} TO dashboard_user', POST, '15'),
            (f'{SX2} lost its reading', f'REVOKE SELECT ON {A_T} FROM {SX2}', POST, '16'),
            ('another role given SELECT', f'GRANT SELECT ON {T} TO dashboard_user', POST, '18'),
            ('PUBLIC given EXECUTE', f'GRANT EXECUTE ON FUNCTION {R2} TO PUBLIC', POST, '19'),
            ('another role given EXECUTE', f'GRANT EXECUTE ON FUNCTION {R1} TO dashboard_user', POST, '20'),
            (f'{SX} given UPDATE', f'GRANT UPDATE ON {T} TO {SX}', C2, '10')):
        o = run('nobody', f'BEGIN; {tamper}; ' + f.read_text() + ' ROLLBACK;')
        bad, _ = false_lines(o.stdout)
        record(o.returncode == 0 and line in bad, f'E07 after application the conference turns false when {label} (line {line})', str(bad) + o.stderr[:150])
    rc, bad, n, err = conference(PRE)
    record(rc == 0 and bad == ['P09'], 'E08 pre-migration conference after the application: only the starting-point line is false, as expected', str(bad))
    # Controls A and B, real sessions.
    W, X = m.GUARD_W, m.GUARD_X
    def denied(name, role, query, *expect):
        q = run(role, query)
        record(q.returncode != 0 and all(e in q.stderr for e in expect), name, q.stderr.strip().replace('\n', ' ')[:300])
    denied(f'E09 Control A: {SX} INSERT into charges refused by the write guard', SX, f'INSERT INTO {T} DEFAULT VALUES', W, '_guard_asaas_financial_writer()')
    denied(f'E10 Control A: {SX2} INSERT into associations refused by the write guard', SX2, f'INSERT INTO {A_T} DEFAULT VALUES', W)
    denied(f'E11 Control B: {SX2} (holds EXECUTE) refused by the executor check', SX2, 'SELECT public.reserve_asaas_charge(NULL,NULL,NULL,NULL,NULL,NULL,NULL)', X, '_assert_asaas_financial_executor()')
    denied(f'E12 Control B: {SX2} read RPC refused by the executor check', SX2, 'SELECT public.get_asaas_charge_reservation(NULL,NULL,NULL,NULL,NULL)', X)
    q = run('authenticator', "BEGIN; SELECT set_config('role','service_role',true); SELECT public.reserve_asaas_charge(NULL,NULL,NULL,NULL,NULL,NULL,NULL); ROLLBACK;")
    record(q.returncode != 0 and X not in q.stderr and 'permission denied' not in q.stderr and 'ASAAS_' in q.stderr,
           'E13 API path (authenticator + service_role): reserve_asaas_charge passes the executor check and stops only at business validation', q.stderr.strip().splitlines()[0][:200] if q.stderr.strip() else '')
    denied('E14 API path: direct INSERT refused (service_role holds no write privilege)', 'authenticator',
           f"BEGIN; SELECT set_config('role','service_role',true); INSERT INTO {T} DEFAULT VALUES; ROLLBACK;", 'permission denied for table store_charges')
    record(su(f"SELECT (SELECT count(*) FROM {T})||'/'||(SELECT count(*) FROM {A_T})") == '0/0', 'E15 both tables still empty')
    record(m.global_snapshot() == m.SNAPSHOT, 'E16 global state identical at the end')

    good = sum(1 for r in RESULTS if r[0])
    print(f'ASAAS PHASE 6.1 MIGRATION 0098 TARGETED CHECKS: {good}/{len(RESULTS)} passed (localhost only)')
    return good == len(RESULTS)


if __name__ == '__main__':
    try:
        okay = main()
    finally:
        base.as_nobody('pg_ctl', '-D', str(base.DATA), '-m', 'fast', 'stop')
        shutil.rmtree(base.DATA, ignore_errors=True)
    sys.exit(0 if okay else 1)
