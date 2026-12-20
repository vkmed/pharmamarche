// «notify-list» (owner 2026-12-19: «اشعار طبيعي»): after a supplier's list is
// published, every approved pharmacy's iPhone is told, with its new medicines
// and how many medicines the pharmacy ordered before are cheaper in it.
// Called by the admin's app; secrets (set by the owner in Supabase, never in a
// chat): APNS_KEY_P8, APNS_KEY_ID, APNS_TEAM_ID.
import { createClient } from "npm:@supabase/supabase-js@2";
import { importPKCS8, SignJWT } from "npm:jose@5";

const TOPIC = "app.pharmamarche.pharmamarche";
const cors = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, content-type, apikey, x-client-info" };
const json = (b: unknown, status = 200) => new Response(JSON.stringify(b), { status, headers: { ...cors, "Content-Type": "application/json" } });

let jwt: { token: string; at: number } | null = null;
async function apnsJwt(): Promise<string> {
  // Apple wants a new one at most every hour, at least every 20 minutes
  if (jwt && Date.now() - jwt.at < 30 * 60 * 1000) return jwt.token;
  const key = await importPKCS8(Deno.env.get("APNS_KEY_P8")!.trim(), "ES256");
  const token = await new SignJWT({})
    .setProtectedHeader({ alg: "ES256", kid: Deno.env.get("APNS_KEY_ID")! })
    .setIssuer(Deno.env.get("APNS_TEAM_ID")!)
    .setIssuedAt()
    .sign(key);
  jwt = { token, at: Date.now() };
  return token;
}

async function apnsPush(token: string, title: string, body: string): Promise<{ ok: boolean; gone: boolean; reason?: string }> {
  const r = await fetch(`https://api.push.apple.com/3/device/${token}`, {
    method: "POST",
    headers: {
      authorization: `bearer ${await apnsJwt()}`,
      "apns-topic": TOPIC,
      "apns-push-type": "alert",
      "apns-priority": "10",
      "content-type": "application/json",
    },
    body: JSON.stringify({ aps: { alert: { title, body }, sound: "default" } }),
  });
  if (r.ok) return { ok: true, gone: false };
  const reason = (await r.json().catch(() => ({}))).reason as string | undefined;
  return { ok: false, gone: r.status === 410 || reason === "BadDeviceToken" || reason === "Unregistered", reason };
}

// Android (owner 2026-12-20: «أضف Firebase لإشعارات الأندرويد»): Firebase, with
// the project's service account (secret FCM_SERVICE_ACCOUNT, set by the owner)
let fcm: { token: string; at: number; project: string } | null = null;
async function fcmAuth(): Promise<{ token: string; project: string } | null> {
  if (fcm && Date.now() - fcm.at < 50 * 60 * 1000) return fcm;
  const raw = Deno.env.get("FCM_SERVICE_ACCOUNT");
  if (!raw) return null;
  const sa = JSON.parse(raw) as { client_email: string; private_key: string; project_id: string };
  const key = await importPKCS8(sa.private_key, "RS256");
  const assertion = await new SignJWT({ scope: "https://www.googleapis.com/auth/firebase.messaging" })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(sa.client_email)
    .setAudience("https://oauth2.googleapis.com/token")
    .setIssuedAt()
    .setExpirationTime("1h")
    .sign(key);
  const r = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "content-type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion }),
  });
  if (!r.ok) return null;
  fcm = { token: (await r.json()).access_token, at: Date.now(), project: sa.project_id };
  return fcm;
}

async function fcmPush(token: string, title: string, body: string): Promise<{ ok: boolean; gone: boolean; reason?: string }> {
  const a = await fcmAuth();
  if (!a) return { ok: false, gone: false, reason: "no FCM_SERVICE_ACCOUNT" };
  const r = await fetch(`https://fcm.googleapis.com/v1/projects/${a.project}/messages:send`, {
    method: "POST",
    headers: { authorization: `Bearer ${a.token}`, "content-type": "application/json" },
    body: JSON.stringify({ message: { token, notification: { title, body }, android: { priority: "high", notification: { channel_id: "pm", sound: "default" } } } }),
  });
  if (r.ok) return { ok: true, gone: false };
  const e = await r.json().catch(() => ({}));
  const reason = (e?.error?.status as string | undefined) ?? String(r.status);
  return { ok: false, gone: r.status === 404 || reason === "NOT_FOUND" || reason === "UNREGISTERED", reason };
}

// an iPhone's token is 64 hex letters; Firebase's are longer, with a colon
const push = (token: string, title: string, body: string) =>
  /^[0-9a-f]{64}$/i.test(token) ? apnsPush(token, title, body) : fcmPush(token, title, body);

// the app's public key: the database checks the admin by its own sign-in
// (the server key could not read the profile: every call was refused, 403)
const PUBLISHABLE = "sb_publishable_aAMRwMPTbps1cVfT69fEkw_Os5uaM_E";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  for (const k of ["APNS_KEY_P8", "APNS_KEY_ID", "APNS_TEAM_ID"]) {
    if (!Deno.env.get(k)) return json({ error: `secret ${k} is missing` }, 500);
  }
  const auth = req.headers.get("authorization") ?? "";
  if (!auth) return json({ error: "not signed in" }, 401);
  const db = createClient(Deno.env.get("SUPABASE_URL")!, PUBLISHABLE, { global: { headers: { Authorization: auth } } });

  const body = await req.json();
  // a supplier said where an order is (owner 2026-12-20: suggestion 8): its pharmacy is told
  if (body.kind === "order") {
    const { data: o, error: oe } = await db.rpc("order_push_plan", { p_order: body.order_id });
    if (oe) return json({ error: oe.message }, oe.message.includes("not allowed") ? 403 : 500);
    const { supplier, status, tokens } = o as { supplier: string; status: string; tokens: string[] };
    const what = ({ received: "استلم طلبيتك", ready: "طلبيتك جاهزة", delivered: "سلّم طلبيتك" } as Record<string, string>)[status] ?? "حدّث طلبيتك";
    let told = 0;
    for (const t of tokens) {
      const r = await push(t, `طلبيتك عند ${supplier}`, what);
      if (r.ok) told++;
    }
    return json({ sent: told, of: tokens.length });
  }
  // a pharmacy sent its order to a supplier (owner 2026-12-20): the supplier is told
  if (body.kind === "new_order") {
    const { data: o, error: oe } = await db.rpc("new_order_plan", { p_order: body.order_id, p_supplier: body.supplier_id });
    if (oe) return json({ error: oe.message }, oe.message.includes("not allowed") ? 403 : 500);
    const { pharmacy, lines, tokens } = o as { pharmacy: string; lines: number; tokens: string[] };
    let told = 0;
    for (const t of tokens) {
      const r = await push(t, "طلبية جديدة", `${pharmacy}: ${lines} صنف`);
      if (r.ok) told++;
    }
    return json({ sent: told, of: tokens.length });
  }
  const { supplier_id } = body;
  const { data: plan, error } = await db.rpc("notify_plan", { p_supplier: supplier_id });
  if (error) return json({ error: error.message }, error.message.includes("not allowed") ? 403 : 500);
  const { supplier, fresh, camec, targets, hits } = plan as {
    supplier: string;
    fresh: number;
    camec: number;
    targets: { token: string; drops: number }[];
    hits: { token: string; names: string[] }[];
  };
  if (!supplier) return json({ error: "no such supplier" }, 404);

  const title = `قائمة جديدة من ${supplier}`;
  let sent = 0;
  const reasons: Record<string, number> = {};
  for (const t of targets) {
    const parts = [fresh ? `${fresh} دواء جديد` : "الأسعار محدّثة"];
    // CAMEC's medicines this list brought (owner 2026-12-20: «ياتي به اشعار ويظهر»)
    if (camec) parts.push(`وصل ${camec} من أدوية كامك`);
    if (t.drops > 0) parts.push(`انخفض سعر ${t.drops} دواء طلبته سابقًا`);
    const r = await push(t.token, title, parts.join(" · "));
    if (r.ok) sent++;
    else {
      reasons[r.reason ?? "?"] = (reasons[r.reason ?? "?"] ?? 0) + 1;
      if (r.gone) await db.rpc("drop_push_token", { p_token: t.token });
    }
  }
  // a favourite arrived (owner 2026-12-20: «يرسل لي إشعار أن أماريل أتى»)
  let favourites = 0;
  for (const h of hits) {
    const names = h.names.slice(0, 3).join("، ") + (h.names.length > 3 ? ` و${h.names.length - 3} أخرى` : "");
    const r = await push(h.token, `وصل من مفضلتك عند ${supplier}`, names);
    if (r.ok) favourites++;
    else if (r.gone) await db.rpc("drop_push_token", { p_token: h.token });
  }
  return json({ sent, of: targets.length, reasons, favourites });
});
