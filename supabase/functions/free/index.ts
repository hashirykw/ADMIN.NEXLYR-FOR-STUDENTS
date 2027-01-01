// POST /functions/v1/free: the free checker, for people without an account. No login, so this file checks everything itself.
//   { do: "status", token?, device }                  how many free papers are left, and this browser's papers
//   { do: "details", token, name?, phone?, email?, lat?, lng?, area?, page }   the box after about 20 minutes
//   { do: "report", id }                              one marked paper. The id is a random uuid that only its owner is given
//   multipart form, do=send                           one paper: details, subject, question, answer or photos
// Marking itself is done by the "api" function, which picks up every paper with status "received".
import { createClient } from "npm:@supabase/supabase-js@2";

const ALLOWED = (Deno.env.get("ALLOWED_ORIGINS") ?? "https://yourexaminer.com,https://admin.yourexaminer.com,http://localhost:3000,http://localhost:5173,http://127.0.0.1:8080").split(",").map((s) => s.trim());
const cors = (req: Request) => { const o = req.headers.get("origin") ?? ""; return { "Access-Control-Allow-Origin": ALLOWED.includes(o) ? o : ALLOWED[0], "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info", "Access-Control-Allow-Methods": "POST, OPTIONS", "Vary": "Origin" }; };
const json = (req: Request, b: unknown, status = 200) => new Response(JSON.stringify(b), { status, headers: { ...cors(req), "Content-Type": "application/json", "Cache-Control": "no-store" } });
const no = (req: Request, reason: string, status = 400) => json(req, { ok: false, reason }, status);
const line = (v: unknown, n: number) => String(v ?? "").replace(/[\u0000-\u001f]/g, " ").trim().slice(0, n);
const text = (v: unknown, n: number) => String(v ?? "").replace(/\r\n?/g, "\n").replace(/[\u0000-\u0008\u000b-\u001f]/g, "").trim().slice(0, n);
const digits = (p: string) => p.replace(/\D/g, "").length;
const sha = async (s: string) => Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s))), (b) => b.toString(16).padStart(2, "0")).join("");
const UUID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const EXT: Record<string, string> = { "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp", "application/pdf": "pdf" };
const MAX_FILES = 4, MAX_BYTES = 20 * 1024 * 1024;

// the first bytes say what a file really is, whatever its name claims
const kind = (b: Uint8Array) => b[0] === 0xff && b[1] === 0xd8 ? "image/jpeg" : b[0] === 0x89 && b[1] === 0x50 ? "image/png" : b[0] === 0x25 && b[1] === 0x50 && b[2] === 0x44 && b[3] === 0x46 ? "application/pdf" : b[0] === 0x52 && b[1] === 0x49 && b[8] === 0x57 && b[9] === 0x45 ? "image/webp" : "";
const pages = (b: Uint8Array) => (new TextDecoder("latin1").decode(b).match(/\/Type\s*\/Page(?![a-zA-Z])/g) ?? []).length || 1;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors(req) });
  if (req.method !== "POST") return no(req, "method", 405);
  if (+(req.headers.get("content-length") ?? 0) > MAX_BYTES + 1e6) return no(req, "big", 413);
  const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false, autoRefreshToken: false } });
  let b: Record<string, unknown> = {}, form: FormData | null = null;
  try { if (/multipart/.test(req.headers.get("content-type") ?? "")) { form = await req.formData(); b = Object.fromEntries([...form].filter(([, v]) => typeof v === "string")); } else b = await req.json(); } catch { return no(req, "form"); }
  const act = b.do, token = line(b.token, 80), device = /^[a-z0-9-]{16,60}$/i.test(line(b.device, 60)) ? line(b.device, 60) : null;
  const tokenHash = token.length >= 32 ? await sha(token) : null;

  // sliding window, so nobody can flood us. Many students share one address on mobile data, so the limit for an address is generous.
  const ip = (req.headers.get("x-forwarded-for") ?? "").split(",")[0].trim() || "unknown";
  const allow = async (what: string, max: number, minutes: number) => {
    const bucket = `free-${what}:${(await sha((Deno.env.get("IP_SALT") ?? Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!) + ip)).slice(0, 24)}`;
    const { count } = await db.from("rate_limits").select("id", { count: "exact", head: true }).eq("bucket", bucket).gte("created_at", new Date(Date.now() - minutes * 60000).toISOString());
    if ((count ?? 0) >= max) return false;
    await db.from("rate_limits").insert({ bucket }); return true;
  };

  if (act === "report") {
    const id = line(b.id, 40); if (!UUID.test(id)) return no(req, "not_found", 404);
    const { data: c } = await db.from("checks").select("id, created_at, paper, question, answer_text, max_marks, marks_awarded, status, report, subjects(level, code, name)").eq("id", id).not("guest_id", "is", null).eq("status", "done").maybeSingle();
    return c ? json(req, { ok: true, check: c }) : no(req, "not_found", 404);
  }

  if (act === "status") {
    const { data: g } = tokenHash ? await db.from("guests").select("id, name, phone, email, email_key, phone_key, located_at").eq("token_hash", tokenHash).maybeSingle() : { data: null };
    const [{ data: s }, { data: used }, { data: L }] = await Promise.all([
      db.from("settings").select("marking_on, ai_paused, guest_checks").eq("id", 1).single(),
      db.rpc("guest_used", { p_email_key: g?.email_key ?? null, p_phone_key: g?.phone_key ?? null, p_device: device }),
      g ? db.from("checks").select("id, created_at, max_marks, marks_awarded, status, depth, error, subjects(level, code, name)").eq("guest_id", g.id).order("created_at", { ascending: false }).limit(6) : Promise.resolve({ data: [] }),
    ]);
    // a waiting paper moves forward while its page is open, also when the every-minute job is off
    if (s?.marking_on && (L ?? []).some((c) => ["received", "marking", "checking"].includes(c.status))) {
      const go = fetch(`${Deno.env.get("SUPABASE_URL")}/functions/v1/api/ai-check`, { method: "POST", headers: { "content-type": "application/json" }, body: '{"sweep":true}' }).then((r) => r.body?.cancel()).catch(() => {});
      (globalThis as any).EdgeRuntime?.waitUntil?.(go);
    }
    const limit = s?.guest_checks ?? 3;
    return json(req, { ok: true, on: !!s?.marking_on, limit, left: Math.max(0, limit - (used ?? 0)), name: g?.name ?? null, known: !!g, located: !!g?.located_at, papers: L ?? [] });
  }

  const name = line(b.name, 80), phone = line(b.phone, 24), email = line(b.email, 200).toLowerCase(), page = line(b.page, 120);
  const bad = name.length < 2 ? "name" : digits(phone) < 10 || digits(phone) > 15 ? "phone" : !/^[^\s@]{1,64}@[^\s@]{1,190}\.[a-z]{2,24}$/i.test(email) ? "email" : null;

  if (act === "details") {
    if (!tokenHash) return no(req, "token");
    const given = !!(name || phone || email); if (given && bad) return no(req, bad);
    const lat = Number(b.lat), lng = Number(b.lng), placed = b.lat != null && b.lng != null && Math.abs(lat) <= 90 && Math.abs(lng) <= 180;
    if (!(await allow("details", 30, 60))) return no(req, "slow_down", 429);
    const { data, error } = await db.rpc("guest_details", { p: { token_hash: tokenHash, guest_id: crypto.randomUUID(), device, page, ...(given ? { name, phone, email } : {}), ...(placed ? { lat, lng, area: line(b.area, 80) } : {}) } });
    return error ? no(req, "server", 500) : json(req, data);
  }

  if (act !== "send" || !form) return no(req, "route", 404);
  if (line(b.website, 50)) return json(req, { ok: true });                 // bots fill every field
  if (!tokenHash) return no(req, "token");
  if (bad) return no(req, bad);
  const { data: taken } = await db.rpc("signup_taken", { p_email: email, p_phone: phone, p_device: null });
  if (taken) return no(req, "member", 409);                                // they have an account: their plan's checker is waiting for them

  const [{ data: g }, { data: s }] = await Promise.all([db.from("guests").select("id").eq("token_hash", tokenHash).maybeSingle(), db.from("settings").select("guest_checks").eq("id", 1).single()]);
  const { data: ek } = await db.rpc("signup_keys_for", { p_email: email, p_phone: phone });
  const { data: used } = await db.rpc("guest_used", { p_email_key: ek?.email, p_phone_key: ek?.phone, p_device: device });
  if ((used ?? 0) >= (s?.guest_checks ?? 3)) return json(req, { ok: false, reason: "quota", used, limit: s?.guest_checks ?? 3 });
  if (!(await allow("send", 40, 1440))) return no(req, "busy", 429);

  // files first, in a private folder named after the guest. If the paper is refused they are removed again.
  const gid = g?.id ?? crypto.randomUUID(), paths: Record<"answer" | "question", string[]> = { answer: [], question: [] };
  const drop = () => { const all = [...paths.answer, ...paths.question]; return all.length ? db.storage.from("answers").remove(all) : null; };
  let size = 0;
  for (const k of ["answer", "question"] as const) {
    const L = form.getAll(k + "_file").filter((f): f is File => f instanceof File && f.size > 0);
    if (L.length > MAX_FILES) { await drop(); return no(req, "many"); }
    let n = 0;
    for (const f of L) {
      size += f.size; if (size > MAX_BYTES) { await drop(); return no(req, "big", 413); }
      const bytes = new Uint8Array(await f.arrayBuffer()), type = kind(bytes);
      if (!type) { await drop(); return no(req, "file"); }
      n += type === "application/pdf" ? pages(bytes) : 1; if (n > 4) { await drop(); return no(req, "many"); }
      const path = `${gid}/${Date.now()}-${crypto.randomUUID().slice(0, 8)}.${EXT[type]}`;
      const { error } = await db.storage.from("answers").upload(path, bytes, { contentType: type });
      if (error) { await drop(); return no(req, "upload", 502); }
      paths[k].push(path);
    }
  }
  const inPhotos = b.question_in_photos === "1" && paths.answer.length > 0, question = text(b.question, 20000) || (inPhotos ? "(The question is on the same pages as the answer. Read it there first.)" : "");
  if (!question && !paths.question.length) { await drop(); return no(req, "question"); }
  const { data, error } = await db.rpc("guest_send", { p: { token_hash: tokenHash, guest_id: gid, device, name, phone, email, page, level: line(b.level, 1), code: line(b.code, 6), max_marks: Math.round(+String(b.max_marks)) || 0, depth: Math.round(+String(b.depth)) || 55, question, answer: text(b.answer, 20000), answer_paths: paths.answer, question_paths: paths.question } });
  if (error || !data?.ok) { await drop(); if (error) console.error("guest_send", error.message); return error ? no(req, "server", 500) : json(req, data); }
  return json(req, data);
});
