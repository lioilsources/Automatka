#!/usr/bin/env node
// End-to-end test backendu proti REST API (POC body 1 a část 2 a 5).
// Spouští se proti LOKÁLNÍ instanci; zakládá vlastní rodiny s náhodnými e-maily.
//
//   SUPABASE_URL=http://127.0.0.1:54321 SUPABASE_PUBLISHABLE_KEY=... \
//     DB_CONTAINER=supabase_db_Automatka node scripts/test-backend.mjs

import { execFileSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';

const { SUPABASE_URL: url, SUPABASE_PUBLISHABLE_KEY: pub } = process.env;
const container = process.env.DB_CONTAINER ?? 'supabase_db_Automatka';
if (!url || !pub) {
  console.error('Chybí SUPABASE_URL nebo SUPABASE_PUBLISHABLE_KEY');
  process.exit(1);
}
if (!/127\.0\.0\.1|localhost/.test(url)) {
  console.error('Test patří jen na lokální instanci.');
  process.exit(1);
}

let passed = 0;
let failed = 0;
const ok = (name, cond, detail) => {
  if (cond) { passed++; console.log(`  ok   ${name}`); }
  else { failed++; console.log(`  FAIL ${name}${detail !== undefined ? ` — ${JSON.stringify(detail)}` : ''}`); }
};
const sql = (q) => execFileSync('docker',
  ['exec', container, 'psql', '-U', 'postgres', '-d', 'postgres', '-tA', '-c', q], { encoding: 'utf8' }).trim();

async function req(path, { token, method = 'GET', body, prefer } = {}) {
  const res = await fetch(`${url}${path}`, {
    method,
    headers: {
      apikey: pub,
      'Content-Type': 'application/json',
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...(prefer ? { Prefer: prefer } : {}),
    },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await res.text();
  let data = null;
  try { data = text ? JSON.parse(text) : null; } catch { data = text; }
  return { status: res.status, data };
}
const rpc = (token, fn, body = {}) => req(`/rest/v1/rpc/${fn}`, { token, method: 'POST', body });
const rows = async (token, path) => (await req(`/rest/v1/${path}`, { token })).data;
const insert = async (token, table, body) => {
  const r = await req(`/rest/v1/${table}`, { token, method: 'POST', body, prefer: 'return=representation' });
  if (r.status >= 300) throw new Error(`insert ${table}: ${JSON.stringify(r.data)}`);
  return r.data[0];
};

async function signUp() {
  const email = `t${randomUUID().slice(0, 8)}@automatka.test`;
  const r = await req('/auth/v1/signup', { method: 'POST', body: { email, password: 'Test12345!' } });
  if (!r.data?.access_token) throw new Error(`signup: ${JSON.stringify(r.data)}`);
  return { token: r.data.access_token, id: r.data.user.id };
}
async function signInAnon() {
  const r = await req('/auth/v1/signup', { method: 'POST', body: {} });
  if (!r.data?.access_token) throw new Error(`anon: ${JSON.stringify(r.data)}`);
  return { token: r.data.access_token, id: r.data.user.id, refresh: r.data.refresh_token };
}

// Rodina s kroužkem, který začal před `minsAgo` minutami.
async function makeFamily(name, minsAgo, durationMin = 60) {
  const parent = await signUp();
  const family = (await rpc(parent.token, 'create_family', { p_family_name: name, p_display_name: 'Rodič' })).data;
  const child = await insert(parent.token, 'profiles', { family_id: family, role: 'child', display_name: 'Anička' });
  const home = await insert(parent.token, 'places', {
    family_id: family, name: 'Domov', kind: 'home', location: 'SRID=4326;POINT(14.4587 50.0745)', radius_m: 100,
  });
  const place = await insert(parent.token, 'places', {
    family_id: family, name: 'DDM', location: 'SRID=4326;POINT(14.4502 50.0925)', radius_m: 150,
  });
  const secretPlace = await insert(parent.token, 'places', {
    family_id: family, name: 'Tajné', location: 'SRID=4326;POINT(14.0 50.0)',
  });
  const activity = await insert(parent.token, 'activities', { family_id: family, place_id: place.id, name: 'Keramika' });
  await insert(parent.token, 'activity_children', { family_id: family, activity_id: activity.id, child_id: child.id });
  // Čas v zóně rodiny, ať test nezávisí na zóně stroje.
  const t = sql(`SELECT to_char(NOW() AT TIME ZONE 'Europe/Prague' - interval '${minsAgo} minutes', 'HH24:MI|ID|YYYY-MM-DD')`);
  const e = sql(`SELECT to_char(NOW() AT TIME ZONE 'Europe/Prague' + interval '${durationMin - minsAgo} minutes', 'HH24:MI')`);
  const [starts, weekday, date] = t.split('|');
  await insert(parent.token, 'activity_schedule', {
    family_id: family, activity_id: activity.id, weekday: Number(weekday), starts, ends: e, valid_from: date,
  });
  return { parent, family, child, home, place, secretPlace, activity };
}
async function pair(parentToken, childId, platform = 'android') {
  const code = (await rpc(parentToken, 'create_pairing_code', { p_child_id: childId })).data;
  const dev = await signInAnon();
  const r = await rpc(dev.token, 'pair_device', { p_code: code, p_platform: platform });
  return { ...dev, code, pairing: r.data };
}

const DDM = { p_lat: 50.0925, p_lng: 14.4502 };
const FAR = { p_lat: 50.2, p_lng: 14.9 };

// ------------------------------------------------------------
console.log('\nPárování');
const a = await makeFamily('A', 5);
const b = await makeFamily('B', 5);
ok('create_family vrací id', typeof a.family === 'string', a.family);
const again = await rpc(a.parent.token, 'create_family', { p_family_name: 'X', p_display_name: 'X' });
ok('druhá rodina stejnému rodiči neprojde', again.status >= 400, again);

const unpaired = await signInAnon();
ok('anon bez spárování nevidí nic', (await rows(unpaired.token, 'places?select=id')).length === 0);
ok('anon nezaloží rodinu', (await rpc(unpaired.token, 'create_family', { p_family_name: 'X', p_display_name: 'X' })).status >= 400);

const code0 = await rpc(a.parent.token, 'create_pairing_code', { p_child_id: b.child.id });
ok('kód pro cizí dítě neprojde', code0.status >= 400, code0);

const phone = await pair(a.parent.token, a.child.id);
ok('pair_device ok', phone.pairing?.ok === true, phone.pairing);
const reuse = await signInAnon();
const reuseR = await rpc(reuse.token, 'pair_device', { p_code: phone.code, p_platform: 'ios' });
ok('kód je jednorázový', reuseR.data?.error === 'invalid_code', reuseR.data);
const watch = await pair(a.parent.token, a.child.id, 'watchos');
ok('druhé zařízení téhož dítěte', watch.pairing?.child_id === a.child.id, watch.pairing);

const brute = await signInAnon();
let last;
for (let i = 0; i < 6; i++) last = await rpc(brute.token, 'pair_device', { p_code: '000000', p_platform: 'ios' });
ok('hádání kódu se zastaví po 5 pokusech', last.data?.error === 'too_many_attempts', last.data);

const noSession = await req('/rest/v1/rpc/pair_device', { method: 'POST', body: { p_code: '000000', p_platform: 'ios' } });
ok('bez session nejde RPC volat', noSession.status >= 400, noSession.status);

// ------------------------------------------------------------
console.log('\nRLS');
const bChildDevice = await pair(b.parent.token, b.child.id);
ok('dítě vidí své místo a domov, ne tajné', (await rows(phone.token, 'places?select=id')).length === 2);
ok('dítě nevidí sourozence ani rodiče', (await rows(phone.token, 'profiles?select=id')).length === 1);
ok('dítě nevidí alerty', (await rows(phone.token, 'alerts?select=id')).length === 0);
ok('rodič A nevidí rodinu B', (await rows(a.parent.token, `profiles?family_id=eq.${b.family}&select=id`)).length === 0);
ok('dítě B nevidí místa A', (await rows(bChildDevice.token, `places?id=eq.${a.place.id}&select=id`)).length === 0);

const fakeCheckin = {
  family_id: a.family, child_id: a.child.id, place_id: a.place.id, kind: 'arrive',
  event_date: '2026-01-01', client_ts: new Date().toISOString(), verified: true,
};
const direct = await req('/rest/v1/checkins', { token: phone.token, method: 'POST', body: fakeCheckin });
ok('přímý zápis do checkins zakázán', direct.status >= 400, direct.status);
const directP = await req('/rest/v1/checkins', { token: a.parent.token, method: 'POST', body: fakeCheckin });
ok('ani rodič nezapíše checkin přímo', directP.status >= 400, directP.status);
const esc = await req(`/rest/v1/profiles?id=eq.${a.parent.id}`, { token: a.parent.token, method: 'PATCH', body: { family_id: b.family } });
ok('profil nejde přesunout do cizí rodiny', esc.status >= 400, esc.status);
const esc2 = await req(`/rest/v1/profiles?id=eq.${a.child.id}`, { token: phone.token, method: 'PATCH', body: { display_name: 'hack' }, prefer: 'return=representation' });
ok('dítě nezmění svůj profil', esc2.status >= 400 || esc2.data.length === 0, esc2);
const cross = await req('/rest/v1/activity_children', { token: a.parent.token, method: 'POST', body: { family_id: a.family, activity_id: a.activity.id, child_id: b.child.id } });
ok('cizí dítě nejde přiřadit na kroužek', cross.status >= 400, cross.status);
for (const [fn, body] of [
  ['raise_missed_alerts', {}],
  ['expected_events_on', { p_family: a.family, p_date: '2026-11-02' }],
  ['notify_push', { p_type: 'alert', p_id: randomUUID() }],
  ['push_payload', { p_type: 'alert', p_id: randomUUID() }],
  ['clear_push_tokens', { p_tokens: [] }],
]) {
  const r = await rpc(a.parent.token, fn, body);
  ok(`${fn} není z klienta dostupné`, r.status === 401 || r.status === 403, r.status);
}
const viewR = await req('/rest/v1/expected_events?select=*', { token: a.parent.token });
ok('view expected_events není z klienta dostupné', viewR.status >= 400, viewR.status);

// ------------------------------------------------------------
console.log('\nCheck-in');
const ci = (token, extra) => rpc(token, 'check_in', { p_place_id: a.place.id, p_kind: 'arrive', ...extra });

const far = await ci(phone.token, FAR);
ok('mimo geofence odmítnuto', far.data?.message === 'outside_geofence', far.data);
ok('odmítnutý se neuložil', (await rows(a.parent.token, 'checkins?select=id')).length === 0);
const noLoc = await ci(phone.token, {});
ok('bez polohy a flagu odmítnuto', noLoc.data?.message === 'location_required', noLoc.data);
const hidden = await rpc(phone.token, 'check_in', { p_place_id: a.secretPlace.id, p_kind: 'arrive', p_lat: 50, p_lng: 14 });
ok('místo mimo kroužky dítěte odmítnuto', hidden.data?.message === 'place_not_found', hidden.data);
const foreign = await rpc(phone.token, 'check_in', { p_place_id: b.place.id, p_kind: 'arrive', ...DDM });
ok('místo cizí rodiny odmítnuto', foreign.data?.message === 'place_not_found', foreign.data);
const homeBad = await rpc(phone.token, 'check_in', { p_place_id: a.place.id, p_kind: 'home', ...DDM });
ok('„Jsem doma" jen na domově', homeBad.data?.message === 'not_home_place', homeBad.data);
const parentCi = await ci(a.parent.token, DDM);
ok('rodič se nepřihlásí za dítě', parentCi.data?.message === 'child_required', parentCi.data);

const good = await ci(phone.token, DDM);
ok('na místě ověřeno', good.data?.verified === true, good.data);
ok('spárováno s rozvrhem', good.data?.activity_id === a.activity.id, good.data);
const keys = Object.keys(good.data ?? {});
ok('odpověď neobsahuje souřadnice', !keys.some((k) => ['lat', 'lng', 'lon', 'location'].includes(k)), keys);
const dbl = await ci(watch.token, DDM);
ok('dvojí stisk nezaloží druhý záznam', dbl.data?.id === good.data?.id, dbl.data);

const today = (await rpc(phone.token, 'my_today')).data;
ok('my_today: stav arrived', today?.events?.[0]?.status === 'arrived', today);
const ft = (await rpc(a.parent.token, 'family_today')).data;
ok('family_today vidí dítě na místě', ft?.children?.[0]?.events?.[0]?.status === 'arrived', ft);

const homeOk = await rpc(phone.token, 'check_in', { p_place_id: a.home.id, p_kind: 'home', p_lat: 50.0745, p_lng: 14.4587 });
ok('„Jsem doma" funguje', homeOk.data?.kind === 'home', homeOk.data);

const cols = sql(`SELECT string_agg(column_name, ',') FROM information_schema.columns WHERE table_schema='public' AND table_name IN ('checkins','alerts')`);
ok('v checkins/alerts není sloupec se souřadnicemi', !/(^|,)(lat|lng|lon|location|geom)/.test(cols), cols);

// ------------------------------------------------------------
console.log('\nNepotvrzený check-in, offline, alerty');
const c = await makeFamily('C', 30);
const cDev = await pair(c.parent.token, c.child.id);
sql('SELECT public.raise_missed_alerts()');
ok('raise_missed_alerts založí missed_arrival', (await rows(c.parent.token, 'alerts?kind=eq.missed_arrival&select=id')).length === 1);
sql('SELECT public.raise_missed_alerts()');
ok('cron alert nezdvojí', (await rows(c.parent.token, 'alerts?kind=eq.missed_arrival&select=id')).length === 1);
ok('dítě s check-inem v toleranci alert nedostalo', (await rows(a.parent.token, 'alerts?kind=eq.missed_arrival&select=id')).length === 0);

const eventId = randomUUID();
const pressed = new Date(Date.now() - 10 * 60000).toISOString();
const offline = {
  p_place_id: c.place.id, p_kind: 'arrive', p_client_ts: pressed, p_unverifiable: true, p_client_event_id: eventId,
};
const late = await rpc(cDev.token, 'check_in', offline);
ok('nepotvrzený check-in projde s verified=false', late.data?.verified === false, late.data);
ok('delivered_late', late.data?.delivered_late === true, late.data);
ok('client_ts zachován', new Date(late.data?.client_ts).getTime() === new Date(pressed).getTime(), late.data);
const retry = await rpc(cDev.token, 'check_in', offline);
ok('opakované odeslání fronty je idempotentní', retry.data?.id === late.data?.id, retry.data);
const alert = (await rows(c.parent.token, 'alerts?kind=eq.missed_arrival&select=*'))[0];
ok('pozdní check-in vyřešil alert', alert?.resolved_by_checkin_id === late.data?.id, alert);
ok('vznikl unverified alert', (await rows(c.parent.token, 'alerts?kind=eq.unverified&select=id')).length === 1);
const lateText = JSON.parse(sql(`SELECT public.push_payload('checkin', '${late.data?.id}')`));
ok('push text: zpoždění + nepotvrzeno', /zpožděním/.test(lateText.title) && /nepotvrzeno/.test(lateText.body), lateText);

const old = await rpc(cDev.token, 'check_in', {
  p_place_id: c.place.id, p_kind: 'leave', p_client_ts: new Date(Date.now() - 25 * 3600000).toISOString(), p_unverifiable: true,
});
ok('starší než 24 h odmítnuto', old.data?.message === 'stale_checkin', old.data);

const d = await makeFamily('D', 150, 60);  // skončil před 90 min
const dDev = await pair(d.parent.token, d.child.id);
await rpc(dDev.token, 'check_in', {
  p_place_id: d.place.id, p_kind: 'arrive', p_lat: 50.0925, p_lng: 14.4502,
  p_client_ts: new Date(Date.now() - 140 * 60000).toISOString(),
});
sql('SELECT public.raise_missed_alerts()');
ok('missed_departure po skončení', (await rows(d.parent.token, 'alerts?kind=eq.missed_departure&select=id')).length === 1);

const e = await makeFamily('E', 30);
await insert(e.parent.token, 'activity_exceptions', {
  family_id: e.family, activity_id: e.activity.id,
  date: sql(`SELECT (NOW() AT TIME ZONE 'Europe/Prague')::date`), kind: 'cancelled',
});
sql('SELECT public.raise_missed_alerts()');
ok('zrušený kroužek alert nevyvolá', (await rows(e.parent.token, 'alerts?select=id')).length === 0);

// ------------------------------------------------------------
console.log('\nSOS, push cíle');
const sos = await rpc(cDev.token, 'send_sos');
const sos2 = await rpc(cDev.token, 'send_sos');
ok('SOS funguje a v minutě se neopakuje', sos.data && sos.data === sos2.data, [sos.data, sos2.data]);
ok('dítě nemůže potvrdit alert', (await rpc(cDev.token, 'acknowledge_alert', { p_alert_id: sos.data })).status >= 400);
await rpc(c.parent.token, 'acknowledge_alert', { p_alert_id: sos.data });
ok('potvrzený alert zmizí z family_today',
  !(await rpc(c.parent.token, 'family_today')).data.alerts.some((x) => x.id === sos.data));

await rpc(c.parent.token, 'register_device', { p_platform: 'android', p_push_token: 'tok-parent' });
await rpc(cDev.token, 'register_device', { p_platform: 'android', p_push_token: 'tok-child' });
const payload = JSON.parse(sql(`SELECT public.push_payload('alert', '${sos.data}')`));
ok('push jde rodiči, ne dítěti', payload.targets.length === 1 && payload.targets[0].token === 'tok-parent', payload);
ok('SOS text', payload.title === 'SOS: Anička', payload);
const other = await signUp();
await rpc(other.token, 'create_family', { p_family_name: 'F', p_display_name: 'F' });
await rpc(other.token, 'register_device', { p_platform: 'android', p_push_token: 'tok-parent' });
const moved = JSON.parse(sql(`SELECT public.push_payload('alert', '${sos.data}')`));
ok('token přešel na nový účet, staré rodině nejde', moved.targets.length === 0, moved);

// ------------------------------------------------------------
console.log('\nOdpárování, GDPR');
const dev = (await rows(a.parent.token, `devices?auth_uid=eq.${phone.id}&select=id`))[0];
await rpc(a.parent.token, 'revoke_device', { p_device_id: dev.id });
ok('po odpárování má JWT nulový přístup', (await rows(phone.token, 'places?select=id')).length === 0);
const postRevoke = await ci(phone.token, DDM);
ok('po odpárování check-in neprojde', postRevoke.status >= 400, postRevoke);
ok('session zrušena', sql(`SELECT COUNT(*) FROM auth.sessions WHERE user_id='${phone.id}'`) === '0');
ok('hodinky stále fungují', (await rows(watch.token, 'places?select=id')).length === 2);

const exp = (await rpc(a.parent.token, 'export_family')).data;
ok('export obsahuje check-iny', exp?.checkins?.length >= 1, Object.keys(exp ?? {}));
ok('export neobsahuje souřadnice ani tokeny', !/"location"|push_token|auth_uid/.test(JSON.stringify(exp)));
const del = await rpc(watch.token, 'delete_family');
ok('dítě rodinu nesmaže', del.status >= 400, del.status);
const del2 = await rpc(a.parent.token, 'delete_family');
ok('vlastník rodinu smaže', del2.status < 300, del2);
ok('rodina i data pryč', sql(`SELECT COUNT(*) FROM checkins WHERE family_id='${a.family}'`) === '0');
ok('auth účty zařízení smazány', sql(`SELECT COUNT(*) FROM auth.users WHERE id='${watch.id}'`) === '0');

console.log(`\n${passed} ok, ${failed} selhalo`);
process.exit(failed ? 1 : 0);
