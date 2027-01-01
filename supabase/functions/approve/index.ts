// /functions/v1/approve  (POST, admins only)
//   { action: "approve", id }          approves a slip. A new student gets their login by email, everyone gets a receipt.
//   { action: "reject", id, reason }   turns a slip down and emails the reason.
//   { action: "states" }               who has no login yet: { [user id]: "waiting" | "temp" }, who said no to offers, the offers sent, and how many emails are left today.
//   { action: "offer", ids, plan, price, until, note }   emails an offer to up to 5 free students. The price is what the first payment costs.
//   { action: "send_login", user_id }  makes a new temporary password for a student who is waiting or never used theirs.
// A paid sign-up is marked app_metadata.login = "waiting", banned from signing in and suspended (register.ts).
// Approving sets "temp": the temporary password works once, then ../api/password.ts asks for their own and sets "open".
// No mark at all = an ordinary account. Needs verify_jwt off: it checks its own caller.
import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2";
import { caller, clean, cleanText, cors, fail, json, type Offer, offersKey, service, tempPassword, today } from "../api/util.ts";
import { sendApproved, sendOffer, sendRejected } from "../api/mail.ts";

const OFFERS_A_DAY = 100;      // the same Gmail sends logins and receipts, and Google stops it for a day at a few hundred
type Student = { id: string; code: string; full_name: string; email: string; phone: string | null; login?: string };
const day = (d: string) => new Date(d).toLocaleDateString("en-GB", { day: "numeric", month: "long", year: "numeric", timeZone: "Asia/Karachi" });

/** Sets a temporary password and lets them sign in. Returns the password, or null. */
async function openLogin(db: SupabaseClient, s: Student): Promise<string | null> {
  const password = tempPassword();
  const { error } = await db.auth.admin.updateUserById(s.id, { password, ban_duration: "none", app_metadata: { login: "temp" } });
  if (error) { console.error("approve login", error.message); return null; }
  const { error: e2 } = await db.from("profiles").update({ status: "active", email_ok: true }).eq("id", s.id);
  if (e2) { console.error("approve state", e2.message); return null; }
  return password;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors(req) });
  if (req.method !== "POST") return fail(req, "method", 405);
  const db = service(), me = await caller(req, db);
  if (!me || me.role !== "admin") return fail(req, "admins_only", 403);
  if (me.aal !== "aal2") return fail(req, "code_needed", 403);
  const b = await req.json().catch(() => ({})), action = clean(b.action, 20);
  const student = async (id: string): Promise<Student | null> => {
    const { data } = await db.from("profiles").select("id, code, full_name, email, phone").eq("id", id).eq("role", "student").maybeSingle();
    return data ? { ...data, login: (await db.auth.admin.getUserById(id)).data?.user?.app_metadata?.login } : null;
  };

  const offersLeft = async () => {
    const { count } = await db.from("audit_log").select("id", { count: "exact", head: true }).eq("action", "offer.sent").gte("created_at", new Date(Date.now() - 864e5).toISOString());
    return Math.max(0, OFFERS_A_DAY - (count ?? OFFERS_A_DAY));
  };

  if (action === "states") {
    const states: Record<string, string> = {}, no: string[] = [], offers: Record<string, Offer> = {};
    for (let page = 1; page <= 20; page++) {
      const { data, error } = await db.auth.admin.listUsers({ page, perPage: 1000 });
      if (error) return fail(req, "server", 500);
      for (const u of data.users) if (["waiting", "temp"].includes(u.app_metadata?.login)) states[u.id] = u.app_metadata.login;
      for (const u of data.users) { if (u.app_metadata?.offers === "no") no.push(u.id); if (u.app_metadata?.offer) offers[u.id] = u.app_metadata.offer; }
      if (data.users.length < 1000) break;
    }
    return json(req, { ok: true, states, no, offers, left: await offersLeft() });
  }

  if (action === "offer") {
    const ids = [...new Set((Array.isArray(b.ids) ? b.ids : []).map((x: unknown) => clean(x, 40)))].slice(0, 5) as string[], price = Math.round(Number(b.price)), until = clean(b.until, 10), note = cleanText(b.note, 600);
    const { data: plan } = await db.from("plans").select("id, name, price_pkr, audience, active, whole_period, features").eq("id", clean(b.plan, 20)).maybeSingle();
    if (!ids.length || !plan?.active || plan.audience !== "student" || !(plan.price_pkr > 0)) return fail(req, "plan");
    if (!(price >= 100 && price <= plan.price_pkr)) return fail(req, "price");
    if (!/^\d{4}-\d{2}-\d{2}$/.test(until) || isNaN(Date.parse(until)) || until < today() || Date.parse(until) > Date.now() + 90 * 864e5) return fail(req, "until");
    const left = await offersLeft();
    if (ids.length > left) return fail(req, "offer_limit", 429);
    const one = async (id: string): Promise<string> => {
      const { data: s } = await db.from("profiles").select("id, full_name, email, status, email_ok").eq("id", id).eq("role", "student").maybeSingle();
      if (!s || s.status !== "active") return "closed";
      if (!s.email_ok) return "unconfirmed";
      const was = (await db.auth.admin.getUserById(id)).data?.user?.app_metadata ?? {}, old = was.offer as Offer | undefined;
      if (was.offers === "no") return "said_no";
      if (was.login === "waiting") return "closed";
      if (old && Date.parse(old.at) > Date.now() - 864e5) return "just_sent";
      const { data: e } = await db.rpc("entitlement", { p_student: id }), ent = Array.isArray(e) ? e[0] : e;
      if (!ent || ent.source !== "free") return "paid";
      const { error } = await db.auth.admin.updateUserById(id, { app_metadata: { offer: { plan: plan.id, price, until, at: new Date().toISOString() } } });      // first, so the price is there when they open the email
      if (error) { console.error("offer", error.message); return "failed"; }
      const sent = await sendOffer(s.email, { name: s.full_name, id: plan.id, plan: plan.name, list: plan.price_pkr, price, once: plan.whole_period, points: (plan.features ?? []).slice(0, 4), until: day(until + "T12:00:00+05:00"), note, stop: `https://yourexaminer.com/offers?u=${id}&k=${await offersKey(id)}` });
      if (!sent) { await db.auth.admin.updateUserById(id, { app_metadata: { offer: old ?? null } }); return "failed"; }
      await db.from("audit_log").insert({ actor_id: me.id, action: "offer.sent", target: id, detail: { plan: plan.id, price, until } });
      return "sent";
    };
    const got = await Promise.all(ids.map(one)), sent = got.filter((x) => x === "sent").length;
    return json(req, { ok: true, results: Object.fromEntries(ids.map((id, i) => [id, got[i]])), left: left - sent });
  }

  if (action === "send_login") {
    const s = await student(clean(b.user_id, 40));
    if (!s) return fail(req, "student");
    if (s.login !== "waiting" && s.login !== "temp") return fail(req, "has_login", 409);
    const password = await openLogin(db, s);
    if (!password) return fail(req, "login_failed", 500);
    await db.from("audit_log").insert({ actor_id: me.id, action: "admin.send_login", target: s.id, detail: {} });
    const { data: e } = await db.rpc("entitlement", { p_student: s.id }), ent = Array.isArray(e) ? e[0] : e;
    const mailed = await sendApproved(s.email, { name: s.full_name, id: s.code, plan: ent?.plan_name ?? "Free", until: ent?.ends_at ? day(ent.ends_at) : undefined, password });
    return json(req, { ok: true, mailed, name: s.full_name, phone: s.phone, login: { id: s.email, password } });
  }

  if (action !== "approve" && action !== "reject") return fail(req, "action");
  const id = Number(b.id), yes = action === "approve", reason = clean(b.reason, 300) || "We couldn't find this payment. Please check the amount and account, then send the slip again.";
  const { data: pay } = await db.from("payments").select("id, student_id, plan_id, amount_pkr, method, plan:plans(name)").eq("id", id).eq("kind", "plan").maybeSingle();
  const s = pay?.student_id ? await student(pay.student_id) : null;
  if (!pay || !s) return fail(req, "payment");

  // the review itself runs as the admin, with the same database rules as before
  const asAdmin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, { auth: { persistSession: false, autoRefreshToken: false }, global: { headers: { Authorization: req.headers.get("authorization") ?? "" } } });
  const { data: done, error } = await asAdmin.rpc("review_payment", { p_id: id, p_approve: yes, p_reason: yes ? null : reason });
  if (error) { console.error("approve review", error.message); return fail(req, "server", 500); }
  if (!done?.ok) return fail(req, "already", 409);

  const plan = (pay.plan as unknown as { name: string } | null)?.name ?? pay.plan_id, fresh = s.login === "waiting";
  if (!yes) return json(req, { ok: true, mailed: await sendRejected(s.email, { name: s.full_name, reason, fresh, plan: pay.plan_id }), name: s.full_name });

  const password = fresh ? await openLogin(db, s) : undefined;
  const { data: sub } = await db.from("subscriptions").select("ends_at").eq("payment_id", id).maybeSingle();
  if (password === null) return json(req, { ok: true, mailed: false, login_failed: true, name: s.full_name });      // approved, but no login yet: Students, Manage, Email their login
  const mailed = await sendApproved(s.email, { name: s.full_name, id: s.code, plan, amount: pay.amount_pkr, method: pay.method, receipt: "YE-" + String(id).padStart(5, "0"), until: sub?.ends_at ? day(new Date(Date.parse(sub.ends_at) - 36e5).toISOString()) : undefined, password });
  return json(req, { ok: true, mailed, name: s.full_name, phone: s.phone, login: password ? { id: s.email, password } : null });
});
