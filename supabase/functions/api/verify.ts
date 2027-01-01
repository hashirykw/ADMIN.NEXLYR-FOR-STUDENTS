// POST /functions/v1/api/verify  (JSON, signed in)  { send: true } emails a 6-digit code · { code: "123456" } checks it.
import { allow, caller, clean, cors, fail, json, service } from "./util.ts";
import { mailReady, sendCode, sendWelcome } from "./mail.ts";
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";

const sha = async (s: string) => Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s))), (b) => b.toString(16).padStart(2, "0")).join("");
const salt = () => Deno.env.get("IP_SALT") ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "nexlyr-students";

/** Makes a code, stores only its hash, and emails it, inside the welcome email for a new student. false = it could not be sent. */
export async function issueCode(db: SupabaseClient, uid: string, email: string, fresh?: { name: string; id?: string }): Promise<boolean> {
  if (!mailReady()) return false;
  const code = String(100000 + (crypto.getRandomValues(new Uint32Array(1))[0] % 900000));
  await db.from("email_codes").upsert({ user_id: uid, hash: await sha(salt() + uid + code), tries: 0, expires_at: new Date(Date.now() + 30 * 60_000).toISOString(), sent_at: new Date().toISOString() });
  return fresh ? await sendWelcome(email, { ...fresh, code }) : await sendCode(email, code);
}

export default async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors(req) });
  if (req.method !== "POST") return fail(req, "method", 405);
  const db = service(), me = await caller(req, db);
  if (!me) return fail(req, "signin", 401);
  const { data: p } = await db.from("profiles").select("email, email_ok").eq("id", me.id).single();
  if (!p) return fail(req, "server", 500);
  if (p.email_ok) return json(req, { ok: true, done: true });
  const b = await req.json().catch(() => ({}));
  if (b.send) {
    if (!(await allow(db, `code:${me.id}`, 5, 60))) return fail(req, "slow_down", 429);
    return (await issueCode(db, me.id, p.email)) ? json(req, { ok: true, sent: true }) : fail(req, "mail_off", 200);
  }
  const code = clean(b.code, 8).replace(/\D/g, "");
  if (code.length !== 6) return fail(req, "code");
  if (!(await allow(db, `code-try:${me.id}`, 15, 60))) return fail(req, "slow_down", 429);
  const { data: c } = await db.from("email_codes").select("hash, tries, expires_at").eq("user_id", me.id).maybeSingle();
  if (!c || c.tries >= 6 || new Date(c.expires_at) < new Date()) return fail(req, "expired");
  if (c.hash !== await sha(salt() + me.id + code)) { await db.from("email_codes").update({ tries: c.tries + 1 }).eq("user_id", me.id); return fail(req, "code"); }
  await db.from("profiles").update({ email_ok: true }).eq("id", me.id);
  await db.from("email_codes").delete().eq("user_id", me.id);
  return json(req, { ok: true, done: true });
};
