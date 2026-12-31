// Edge Function `push`: doručuje notifikace přes APNs a FCM.
// Volá ji pg_net z triggeru s hlavičkou x-push-secret. Co a komu poslat určuje
// SQL funkce push_payload; tady je jen doručení. Souřadnice sem nikdy nechodí.
//
// Secrets (supabase secrets set):
//   PUSH_FUNCTION_SECRET   stejná hodnota jako vault `push_function_secret`
//   APNS_KEY_ID, APNS_TEAM_ID, APNS_PRIVATE_KEY (.p8), APNS_TOPIC
//   APNS_HOST              volitelné; default produkce, sandbox pro debug buildy
//   FCM_SERVICE_ACCOUNT    JSON service accountu Firebase

import { createClient } from 'npm:@supabase/supabase-js@2';

type Target = { token: string; platform: 'ios' | 'android' | 'watchos' | 'wearos' };
type Payload = {
  title: string;
  body: string;
  data: Record<string, unknown>;
  targets: Target[];
};
type SendResult = 'ok' | 'invalid_token' | 'failed';

const b64url = (input: ArrayBuffer | Uint8Array | string): string => {
  const bytes = typeof input === 'string'
    ? new TextEncoder().encode(input)
    : new Uint8Array(input instanceof ArrayBuffer ? input : input.buffer);
  return btoa(String.fromCharCode(...bytes))
    .replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
};

const pemToDer = (pem: string): ArrayBuffer => {
  const body = pem.replace(/\\n/g, '\n').replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
  return Uint8Array.from(atob(body), (c) => c.charCodeAt(0)).buffer;
};

// Tokeny se cachují: APNs odmítá přegenerování častější než 20 min.
let apnsJwt: { value: string; iat: number } | null = null;
let fcmToken: { value: string; exp: number } | null = null;

async function getApnsJwt(): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (apnsJwt && now - apnsJwt.iat < 40 * 60) return apnsJwt.value;

  const header = b64url(JSON.stringify({ alg: 'ES256', kid: Deno.env.get('APNS_KEY_ID') }));
  const claims = b64url(JSON.stringify({ iss: Deno.env.get('APNS_TEAM_ID'), iat: now }));
  const key = await crypto.subtle.importKey(
    'pkcs8',
    pemToDer(Deno.env.get('APNS_PRIVATE_KEY')!),
    { name: 'ECDSA', namedCurve: 'P-256' },
    false,
    ['sign'],
  );
  const signature = await crypto.subtle.sign(
    { name: 'ECDSA', hash: 'SHA-256' },
    key,
    new TextEncoder().encode(`${header}.${claims}`),
  );
  const value = `${header}.${claims}.${b64url(signature)}`;
  apnsJwt = { value, iat: now };
  return value;
}

async function sendApns(token: string, p: Payload): Promise<SendResult> {
  const host = Deno.env.get('APNS_HOST') ?? 'https://api.push.apple.com';
  const res = await fetch(`${host}/3/device/${token}`, {
    method: 'POST',
    headers: {
      authorization: `bearer ${await getApnsJwt()}`,
      'apns-topic': Deno.env.get('APNS_TOPIC')!,
      'apns-push-type': 'alert',
      'apns-priority': '10',
    },
    body: JSON.stringify({
      aps: { alert: { title: p.title, body: p.body }, sound: 'default' },
      ...p.data,
    }),
  });
  if (res.ok) {
    await res.body?.cancel();
    return 'ok';
  }
  const reason = (await res.json().catch(() => ({}))).reason ?? '';
  console.error(`apns ${res.status} ${reason}`);
  return res.status === 410 || reason === 'BadDeviceToken' ? 'invalid_token' : 'failed';
}

async function getFcmAccessToken(sa: { client_email: string; private_key: string }): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  if (fcmToken && fcmToken.exp - 60 > now) return fcmToken.value;

  const header = b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claims = b64url(JSON.stringify({
    iss: sa.client_email,
    scope: 'https://www.googleapis.com/auth/firebase.messaging',
    aud: 'https://oauth2.googleapis.com/token',
    iat: now,
    exp: now + 3600,
  }));
  const key = await crypto.subtle.importKey(
    'pkcs8',
    pemToDer(sa.private_key),
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const signature = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5',
    key,
    new TextEncoder().encode(`${header}.${claims}`),
  );
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion: `${header}.${claims}.${b64url(signature)}`,
    }),
  });
  if (!res.ok) throw new Error(`fcm oauth ${res.status}`);
  const { access_token, expires_in } = await res.json();
  fcmToken = { value: access_token, exp: now + expires_in };
  return access_token;
}

async function sendFcm(token: string, p: Payload): Promise<SendResult> {
  const sa = JSON.parse(Deno.env.get('FCM_SERVICE_ACCOUNT')!);
  const res = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
    method: 'POST',
    headers: {
      authorization: `Bearer ${await getFcmAccessToken(sa)}`,
      'content-type': 'application/json',
    },
    body: JSON.stringify({
      message: {
        token,
        notification: { title: p.title, body: p.body },
        android: { priority: 'HIGH' },
        // FCM data smí obsahovat jen stringy.
        data: Object.fromEntries(Object.entries(p.data).map(([k, v]) => [k, String(v)])),
      },
    }),
  });
  if (res.ok) {
    await res.body?.cancel();
    return 'ok';
  }
  const text = await res.text();
  console.error(`fcm ${res.status}`);
  return res.status === 404 || text.includes('UNREGISTERED') ? 'invalid_token' : 'failed';
}

const timingSafeEqual = (a: string, b: string): boolean => {
  const x = new TextEncoder().encode(a);
  const y = new TextEncoder().encode(b);
  if (x.length !== y.length) return false;
  return x.reduce((acc, byte, i) => acc | (byte ^ y[i]), 0) === 0;
};

Deno.serve(async (req) => {
  const secret = Deno.env.get('PUSH_FUNCTION_SECRET');
  if (!secret || !timingSafeEqual(req.headers.get('x-push-secret') ?? '', secret)) {
    return new Response('unauthorized', { status: 401 });
  }

  const { type, id } = await req.json();
  const db = createClient(
    Deno.env.get('SUPABASE_URL')!,
    Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!,
    { auth: { persistSession: false } },
  );

  const { data: payload, error } = await db.rpc('push_payload', { p_type: type, p_id: id });
  if (error) {
    console.error(`push_payload: ${error.message}`);
    return new Response('payload error', { status: 500 });
  }
  if (!payload) return Response.json({ sent: 0 });

  const p = payload as Payload;
  const results = await Promise.all(p.targets.map(async (t) => {
    try {
      if (t.platform === 'android') return { t, r: await sendFcm(t.token, p) };
      if (t.platform === 'ios' || t.platform === 'watchos') return { t, r: await sendApns(t.token, p) };
      return { t, r: 'failed' as SendResult };
    } catch (e) {
      console.error(`send ${t.platform}: ${(e as Error).message}`);
      return { t, r: 'failed' as SendResult };
    }
  }));

  const invalid = results.filter((x) => x.r === 'invalid_token').map((x) => x.t.token);
  if (invalid.length > 0) await db.rpc('clear_push_tokens', { p_tokens: invalid });

  return Response.json({
    sent: results.filter((x) => x.r === 'ok').length,
    invalid: invalid.length,
    failed: results.filter((x) => x.r === 'failed').length,
  });
});
