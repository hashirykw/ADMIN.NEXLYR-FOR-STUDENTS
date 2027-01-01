// POST /functions/v1/api/admin  (JSON, admins only)
// Everything that needs the service role: creating admin logins, resetting passwords,
// suspending accounts and granting plans by hand. Every action is written to audit_log.
import { caller, clean, cors, emailOk, fail, json, randomPassword, service } from "./util.ts";

type Body = Record<string, unknown>;
export default async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors(req) });
  if (req.method !== "POST") return fail(req, "method", 405);
  const db = service();
  const me = await caller(req, db);
  if (!me || me.role !== "admin") return fail(req, "admins_only", 403);
  if (me.aal !== "aal2") return fail(req, "code_needed", 403);

  let b: Body;
  try { b = await req.json(); } catch { return fail(req, "json"); }
  const action = clean(b.action, 40);
  const log = (target: string, detail: Body = {}) => db.from("audit_log").insert({ actor_id: me.id, action: `admin.${action}`, target, detail });

  try {
    switch (action) {
      case "create_admin": {
        const name = clean(b.name, 80), email = clean(b.email, 200).toLowerCase();
        if (!emailOk(email)) return fail(req, "fields");
        const password = randomPassword();
        const { data, error } = await db.auth.admin.createUser({ email, password, email_confirm: true, user_metadata: { full_name: name } });
        if (error || !data?.user) return fail(req, /already/i.test(error?.message ?? "") ? "email_taken" : "auth");
        const { data: code } = await db.rpc("set_role", { p_user: data.user.id, p_role: "admin" });
        await log(data.user.id);
        return json(req, { ok: true, email, password, code });
      }
      case "reset_password": {
        const uid = clean(b.user_id, 40);
        if (uid === me.id) return fail(req, "self");
        const password = randomPassword();
        const { error } = await db.auth.admin.updateUserById(uid, { password });
        if (error) return fail(req, "auth");
        await log(uid);
        return json(req, { ok: true, password });
      }
      case "set_status": {
        const uid = clean(b.user_id, 40), status = b.status === "suspended" ? "suspended" : "active";
        if (uid === me.id) return fail(req, "self");
        await db.from("profiles").update({ status }).eq("id", uid);
        await db.auth.admin.updateUserById(uid, { ban_duration: status === "suspended" ? "876000h" : "none" });
        await log(uid, { status });
        return json(req, { ok: true });
      }
      case "grant_plan": {
        const uid = clean(b.user_id, 40), plan = clean(b.plan_id, 20), days = Math.min(400, Math.max(1, Number(b.days) || 30));
        const { data: p } = await db.from("plans").select("id, name").eq("id", plan).eq("audience", "student").maybeSingle();
        if (!p) return fail(req, "plan");
        const ends = new Date(Date.now() + days * 86400_000).toISOString();
        await db.from("subscriptions").insert({ student_id: uid, plan_id: plan, ends_at: ends });
        await db.from("notifications").insert({ recipient_id: uid, kind: "payment", title: `${p.name} plan added`, body: `Active for ${days} days.`, link: "/portal" });
        await log(uid, { plan, days });
        return json(req, { ok: true, ends_at: ends });
      }
      default:
        return fail(req, "action");
    }
  } catch (e) {
    const m = (e as Error).message;
    return fail(req, m === "email_taken" ? m : "server", m === "email_taken" ? 409 : 500);
  }
};
