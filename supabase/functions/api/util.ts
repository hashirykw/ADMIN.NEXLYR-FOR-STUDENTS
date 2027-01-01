// Shared helpers for every YourExaminer edge function.
import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2";

const ALLOWED = (Deno.env.get("ALLOWED_ORIGINS") ??
  "https://yourexaminer.com,https://admin.yourexaminer.com,http://localhost:3000,http://localhost:5173,http://127.0.0.1:8080")
  .split(",").map((s) => s.trim()).filter(Boolean);

export function cors(req: Request): Record<string, string> {
  const origin = req.headers.get("origin") ?? "";
  const ok = ALLOWED.includes(origin) || /^https:\/\/[a-z0-9-]+\.vercel\.app$/.test(origin);
  return {
    "Access-Control-Allow-Origin": ok ? origin : ALLOWED[0],
    "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
}

export function json(req: Request, body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: { ...cors(req), "Content-Type": "application/json" } });
}
export const fail = (req: Request, reason: string, status = 400, extra: Record<string, unknown> = {}) =>
  json(req, { ok: false, reason, ...extra }, status);

/** Service-role client: bypasses row security. Only ever used inside these functions. */
export function service(): SupabaseClient {
  return createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
}

/** The signed-in caller, or null. */
export async function caller(req: Request, db: SupabaseClient) {
  const token = (req.headers.get("authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!token) return null;
  const { data } = await db.auth.getUser(token);
  if (!data?.user) return null;
  const { data: p } = await db.from("profiles").select("id, role, code, full_name, status").eq("id", data.user.id).single();
  if (!p || p.status !== "active") return null;
  // getUser() has already checked the token, so its contents can be trusted. aal2 = the authenticator code was typed too.
  let aal = ""; try { aal = JSON.parse(atob(token.split(".")[1].replace(/-/g, "+").replace(/_/g, "/"))).aal ?? ""; } catch { /* stays empty */ }
  return { ...p, aal } as { id: string; role: "student" | "admin" | "parent"; code: string; full_name: string; status: string; aal: string };
}

export async function ipHash(req: Request): Promise<string> {
  const ip = (req.headers.get("x-forwarded-for") ?? "").split(",")[0].trim() || req.headers.get("cf-connecting-ip") || "unknown";
  const salt = Deno.env.get("IP_SALT") ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "nexlyr-students";
  const buf = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(salt + ip));
  return Array.from(new Uint8Array(buf)).slice(0, 12).map((b) => b.toString(16).padStart(2, "0")).join("");
}

/** true = allowed (and counted). Sliding window on the rate_limits table. */
export async function allow(db: SupabaseClient, bucket: string, max: number, minutes: number): Promise<boolean> {
  const since = new Date(Date.now() - minutes * 60_000).toISOString();
  const { count } = await db.from("rate_limits").select("id", { count: "exact", head: true }).eq("bucket", bucket).gte("created_at", since);
  if ((count ?? 0) >= max) return false;
  await db.from("rate_limits").insert({ bucket });
  return true;
}

export async function notifyAdmins(db: SupabaseClient, title: string, body: string, link: string) {
  const { data } = await db.from("profiles").select("id").eq("role", "admin").eq("status", "active");
  if (data?.length) await db.from("notifications").insert(data.map((a) => ({ recipient_id: a.id, kind: "payment", title, body, link })));
}

export const clean = (v: unknown, max = 200) => String(v ?? "").replace(/[\u0000-\u001f]/g, " ").trim().slice(0, max);
/** Like clean(), but keeps line breaks and tabs: for questions, answers and mark schemes. */
export const cleanText = (v: unknown, max = 8000) =>
  String(v ?? "").replace(/\r\n?/g, "\n").replace(/[\u0000-\u0008\u000b-\u001f]/g, "").trim().slice(0, max);
export const emailOk = (e: string) => /^[^\s@]{1,64}@[^\s@]{1,190}\.[a-z]{2,24}$/i.test(e);
export const phoneOk = (p: string) => p.replace(/\D/g, "").length >= 7 && p.replace(/\D/g, "").length <= 15;

const FILE_OK: Record<string, string> = { "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp", "application/pdf": "pdf" };

/** Stores a payment slip in the private slips bucket and returns its path. */
export async function saveSlip(db: SupabaseClient, owner: string, file: File | null): Promise<string | null | "bad"> {
  if (!file || !file.size) return null;
  const ext = FILE_OK[file.type];
  if (!ext || file.size > 8 * 1024 * 1024) return "bad";
  const path = `${owner}/${Date.now()}.${ext}`;
  const { error } = await db.storage.from("slips").upload(path, file, { contentType: file.type, upsert: false });
  return error ? "bad" : path;
}

export const slipOk = (f: File) => !!FILE_OK[f.type] && f.size <= 8 * 1024 * 1024;
/** For the emailed login: 12 characters, none that look alike. */
export function tempPassword(): string {
  const A = "abcdefghjkmnpqrstuvwxyzABCDEFGHJKMNPQRSTUVWXYZ23456789", c = Array.from(crypto.getRandomValues(new Uint32Array(12)), (n) => A[n % A.length]).join("");
  return `${c.slice(0, 4)}-${c.slice(4, 8)}-${c.slice(8)}`;
}
export function randomPassword(): string {
  const words = ["Orbit", "Prism", "Quartz", "Delta", "Cobalt", "Vector", "Signal", "Harbor", "Summit", "Atlas"];
  const n = crypto.getRandomValues(new Uint32Array(3));
  return `${words[n[0] % words.length]}-${words[n[1] % words.length]}-${1000 + (n[2] % 9000)}`;
}
/** The last exam on a season pass: a real date, after today and within eight months. Anything else is null. */
export function examDate(v: unknown): string | null {
  const s = String(v ?? "").trim(), t = Date.parse(s + "T00:00:00Z");
  return /^\d{4}-\d{2}-\d{2}$/.test(s) && !isNaN(t) && new Date(t).toISOString().slice(0, 10) === s && t > Date.now() && t < Date.now() + 245 * 864e5 ? s : null;
}

// ───────── offers ─────────
// Kept on the sign-in record, where only these functions can write: app_metadata.offer = { plan, price, until, at } and app_metadata.offers = "no".
export type Offer = { plan: string; price: number; until: string; at: string };
export const today = () => new Date(Date.now() + 5 * 36e5).toISOString().slice(0, 10);      // the date in Karachi
/** Rupees off the first payment for this plan. 0 = no offer, out of date, or already used. */
export async function offerOff(db: SupabaseClient, student: string, plan: { id: string; price_pkr: number }): Promise<number> {
  const o = (await db.auth.admin.getUserById(student)).data?.user?.app_metadata?.offer as Offer | undefined;
  if (!o || o.plan !== plan.id || !(o.price > 0) || o.price >= plan.price_pkr || !(o.until >= today())) return 0;
  const { count, error } = await db.from("payments").select("id", { count: "exact", head: true }).eq("student_id", student).eq("plan_id", plan.id).eq("status", "approved").gte("created_at", o.at);
  return error || count ? 0 : plan.price_pkr - o.price;
}
/** The key in the "stop these emails" link: only we can make it, and it opens nothing else. */
export async function offersKey(id: string): Promise<string> {
  const k = await crypto.subtle.importKey("raw", new TextEncoder().encode("offers:" + Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return Array.from(new Uint8Array(await crypto.subtle.sign("HMAC", k, new TextEncoder().encode(id)))).slice(0, 16).map((b) => b.toString(16).padStart(2, "0")).join("");
}
