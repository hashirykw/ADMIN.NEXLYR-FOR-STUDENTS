// /functions/v1/approve  (POST, admins only)
//   { action: "approve", id }          approves a slip. A new student gets their login by email, everyone gets a receipt.
//   { action: "reject", id, reason }   turns a slip down and emails the reason.
//   { action: "states" }               who has no login yet: { [user id]: "waiting" | "temp" }.
//   { action: "send_login", user_id }  makes a new temporary password for a student who is waiting or never used theirs.
// A paid sign-up is marked app_metadata.login = "waiting", banned from signing in and suspended (register.ts).
// Approving sets "temp": the temporary password works once, then ../api/password.ts asks for their own and sets "open".
// No mark at all = an ordinary account. Needs verify_jwt off: it checks its own caller.
import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2";
import { caller, clean, cors, fail, json, service, tempPassword } from "../api/util.ts";
import { sendApproved, sendRejected } from "../api/mail.ts";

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

  if (action === "states") {
    const states: Record<string, string> = {};
    for (let page = 1; page <= 20; page++) {
      const { data, error } = await db.auth.admin.listUsers({ page, perPage: 1000 });
      if (error) return fail(req, "server", 500);
      for (const u of data.users) if (["waiting", "temp"].includes(u.app_metadata?.login)) states[u.id] = u.app_metadata.login;
      if (data.users.length < 1000) break;
    }
    return json(req, { ok: true, states });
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
