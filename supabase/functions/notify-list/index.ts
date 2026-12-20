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

async function push(token: string, title: string, body: string): Promise<{ ok: boolean; gone: boolean; reason?: string }> {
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

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  for (const k of ["APNS_KEY_P8", "APNS_KEY_ID", "APNS_TEAM_ID"]) {
    if (!Deno.env.get(k)) return json({ error: `secret ${k} is missing` }, 500);
  }
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
  // only the admin tells the pharmacies
  const jwtIn = (req.headers.get("authorization") ?? "").replace(/^bearer /i, "");
  const { data: who } = await db.auth.getUser(jwtIn);
  if (!who?.user) return json({ error: "not signed in" }, 401);
  const { data: me } = await db.from("profiles").select("role,approved").eq("id", who.user.id).single();
  if (!(me?.role === "admin" && me?.approved)) return json({ error: "not allowed" }, 403);

  const { supplier_id } = await req.json();
  const { data: sup } = await db.from("suppliers").select("name").eq("id", supplier_id).single();
  if (!sup) return json({ error: "no such supplier" }, 404);
  const { count: fresh } = await db.from("offers").select("*", { count: "exact", head: true }).eq("supplier_id", supplier_id).eq("is_new", true);
  // CAMEC's medicines this list brought (owner 2026-12-20: «ياتي به اشعار ويظهر»)
  const { count: camec } = await db.from("offers").select("product_id, products!inner(camec)", { count: "exact", head: true })
    .eq("supplier_id", supplier_id).eq("arrived", true).eq("products.camec", true);
  const { data: targets, error } = await db.rpc("push_targets", { p_supplier: supplier_id });
  if (error) return json({ error: error.message }, 500);

  const title = `قائمة جديدة من ${sup.name}`;
  let sent = 0;
  const reasons: Record<string, number> = {};
  for (const t of targets as { token: string; drops: number }[]) {
    const parts = [fresh ? `${fresh} دواء جديد` : "الأسعار محدّثة"];
    if (camec) parts.push(`وصل ${camec} من أدوية كامك`);
    if (t.drops > 0) parts.push(`انخفض سعر ${t.drops} دواء طلبته سابقًا`);
    const r = await push(t.token, title, parts.join(" · "));
    if (r.ok) sent++;
    else {
      reasons[r.reason ?? "?"] = (reasons[r.reason ?? "?"] ?? 0) + 1;
      if (r.gone) await db.from("push_tokens").delete().eq("token", t.token);
    }
  }
  // a favourite arrived (owner 2026-12-20: «يرسل لي إشعار أن أماريل أتى»)
  const { data: hits } = await db.rpc("watch_hits", { p_supplier: supplier_id });
  let favourites = 0;
  for (const h of (hits ?? []) as { token: string; names: string[] }[]) {
    const names = h.names.slice(0, 3).join("، ") + (h.names.length > 3 ? ` و${h.names.length - 3} أخرى` : "");
    const r = await push(h.token, `وصل من مفضلتك عند ${sup.name}`, names);
    if (r.ok) favourites++;
    else if (r.gone) await db.from("push_tokens").delete().eq("token", h.token);
  }
  return json({ sent, of: (targets as unknown[]).length, reasons, favourites });
});
