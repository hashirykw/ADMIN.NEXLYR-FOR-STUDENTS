// /functions/v1/mail-test  (POST, admins only): sends the registration email to the signed-in admin's own address.
// The ID and code in it are only examples. It uses the same mail code as sign-up, so if this arrives, new students get theirs. Needs verify_jwt off: it checks its own caller.
import nodemailer from "npm:nodemailer@6";
import { allow, caller, cors, fail, json, service } from "../api/util.ts";
import { mailReady, sendWelcome } from "../api/mail.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors(req) });
  if (req.method !== "POST") return fail(req, "method", 405);
  const db = service(), me = await caller(req, db);
  if (!me || me.role !== "admin") return fail(req, "admins_only", 403);
  if (me.aal !== "aal2") return fail(req, "code_needed", 403);
  if (!mailReady()) return fail(req, "mail_off");
  if (!(await allow(db, `mail-test:${me.id}`, 10, 60))) return fail(req, "slow_down", 429);
  const { data: p } = await db.from("profiles").select("email").eq("id", me.id).single();
  if (!p?.email) return fail(req, "server", 500);
  if (await sendWelcome(p.email, { name: me.full_name || "there", id: me.code, code: "000000" })) return json(req, { ok: true, to: p.email });
  // Not sent: ask Google why, so the panel can say what to fix.
  const user = Deno.env.get("GMAIL_USER"), pass = (Deno.env.get("GMAIL_APP_PASSWORD") ?? "").replace(/\s/g, "");
  let why = "mail_failed";
  if (user && pass) try { await nodemailer.createTransport({ host: "smtp.gmail.com", port: 465, secure: true, auth: { user, pass }, connectionTimeout: 10_000 }).verify(); }
  catch (e) { if ((e as { code?: string }).code === "EAUTH") why = "mail_login"; }
  return fail(req, why);
});
