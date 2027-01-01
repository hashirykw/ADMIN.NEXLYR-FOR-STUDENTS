// POST /functions/v1/api/register  (multipart/form-data, no login needed)
//
// kind=student → Free plan: the login opens straight away, with the password from the form.
//                Paid plan: the slip is filed and nobody can sign in yet. When the admin approves it,
//                ../approve makes a temporary password and emails the login.
// kind=parent  → creates a parent login tied to one student, using the code the student shares.
//
// The slip is tied to the student's record, and the admin gets a bell notification.
import { onItsWay, sendReceived, sendWelcome } from "./mail.ts";
import { issueCode } from "./verify.ts";
import { allow, clean, cors, emailOk, examDate, fail, ipHash, json, notifyAdmins, phoneOk, saveSlip, service, slipOk, tempPassword } from "./util.ts";

const PAID = ["student", "pro", "season"];
const METHODS = ["Bank transfer", "JazzCash", "Easypaisa", "Raast", "Card / abroad"];

export default async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors(req) });
  if (req.method !== "POST") return fail(req, "method", 405);

  let form: FormData;
  try { form = await req.formData(); } catch { return fail(req, "form"); }
  if (clean(form.get("website"))) return json(req, { ok: true });           // honeypot: bots fill every field

  const db = service();
  const ip = await ipHash(req);
  const kind = clean(form.get("kind"), 10) === "parent" ? "parent" : "student";
  if (!(await allow(db, `${kind}:${ip}`, 6, 60))) return fail(req, "too_many", 429);

  const name = clean(form.get("name"), 80);
  const email = clean(form.get("email"), 200).toLowerCase();
  const phone = clean(form.get("phone"), 24);
  const country = clean(form.get("country"), 60) || "Pakistan";
  if (name.length < 2) return fail(req, "name");
  if (!emailOk(email)) return fail(req, "email");
  if (!phoneOk(phone)) return fail(req, "phone");

  // owner addresses can only be created in the Supabase dashboard (see 005: admin_invites)
  const { count: reserved } = await db.from("admin_invites").select("email", { count: "exact", head: true }).eq("email", email);
  if (reserved) return fail(req, "email_taken", 409);

  // ───────── parent account ─────────
  if (kind === "parent") {
    const pass = String(form.get("password") ?? ""), code = clean(form.get("child_code"), 20).toUpperCase().replace(/\s/g, "");
    if (pass.length < 8 || pass.length > 72) return fail(req, "password");
    const { count: found } = await db.from("parent_codes").select("code", { count: "exact", head: true }).eq("code", code);
    if (!found) return fail(req, "code");
    const { data: made, error: pErr } = await db.auth.admin.createUser({ email, password: pass, email_confirm: true, user_metadata: { full_name: name, phone, country } });
    if (pErr || !made?.user) return fail(req, /already|registered|exists/i.test(pErr?.message ?? "") ? "email_taken" : "server", 409);
    const { error: roleErr } = await db.rpc("set_role", { p_user: made.user.id, p_role: "parent" });
    const { data: link } = await db.rpc("link_child", { p_code: code, p_parent: made.user.id });
    if (roleErr || !link?.ok) { await db.auth.admin.deleteUser(made.user.id); return fail(req, "server", 500); }
    const mailed = await onItsWay(sendWelcome(email, { name }));
    await notifyAdmins(db, "New parent: contact them", `${name} · ${phone}. The email promises 1 to 2 working hours.`, "/#parents");
    return json(req, { ok: true, kind, child: link.name, mailed });
  }

  // ───────── student account ─────────
  const level = ["O", "A", "Both"].includes(clean(form.get("level"), 4)) ? clean(form.get("level"), 4) : "O";
  const plan = clean(form.get("plan"), 20) || "free";
  const { data: planRow } = await db.from("plans").select("id, name, price_pkr, audience, active, whole_period").eq("id", plan).maybeSingle();
  if (!planRow || !planRow.active || planRow.audience !== "student") return fail(req, "plan");

  const proof = form.get("proof") instanceof File ? form.get("proof") as File : null;
  const paid = PAID.includes(plan) && planRow.price_pkr > 0;
  const password = paid ? tempPassword() + tempPassword() : String(form.get("password") ?? "");   // paid: a password nobody knows, until the slip is approved
  if (password.length < 8 || password.length > 72) return fail(req, "password");
  const exam = paid && planRow.whole_period ? examDate(form.get("exam_date")) : null;
  if (paid && planRow.whole_period && !exam) return fail(req, "exam_date");
  if (paid && (!proof || !proof.size) && !clean(form.get("reference"), 80)) return fail(req, "proof");
  if (paid && proof && proof.size && !slipOk(proof)) return fail(req, "file_type");

  const months = planRow.whole_period ? 1 : Math.min(12, Math.max(1, parseInt(clean(form.get("months"), 2)) || 1));
  const method = METHODS.includes(clean(form.get("method"), 30)) ? clean(form.get("method"), 30) : "Bank transfer", amount = planRow.price_pkr * months;
  /** Files the slip, tells the admin and the student. false = the slip could not be saved. */
  const fileSlip = async (uid: string, code: string, to: string): Promise<boolean | null> => {
    const slip = await saveSlip(db, uid, proof);
    if (slip === "bad") return null;
    const { error } = await db.from("payments").insert({
      kind: "plan", student_id: uid, plan_id: plan, months, exam_date: exam, amount_pkr: amount,
      method, reference: clean(form.get("reference"), 80), slip_path: slip, payer_note: clean(form.get("note"), 500).replace(/^\[offer/i, "(offer"),      // "[Offer" is ours: see payment.ts
    });
    if (error) { console.error("register slip", error.message); return null; }
    await notifyAdmins(db, "New payment slip", `${name} (${code}) · ${phone} · ${planRow.name}${exam ? " to " + exam : " × " + months} · Rs ${amount}. Approve it to email their login. They were promised 1 to 2 working hours.`, "/#payments");
    return await onItsWay(sendReceived(to, { name, id: code, plan: planRow.name, amount, method }));
  };

  // Registered before and still waiting: a slip that was turned down can be sent again, with the same email and number.
  const { data: keys } = await db.rpc("signup_keys_for", { p_email: email, p_phone: phone });
  const { data: old } = await db.from("signup_keys").select("phone_key, who:profiles(id, code, email)").eq("email_key", keys?.email ?? "").maybeSingle();
  const was = old?.who as unknown as { id: string; code: string; email: string } | null;
  if (was && (await db.auth.admin.getUserById(was.id)).data?.user?.app_metadata?.login === "waiting") {
    const { count: open } = await db.from("payments").select("id", { count: "exact", head: true }).eq("student_id", was.id).in("status", ["pending", "approved"]);
    if (open || !paid) return fail(req, "waiting", 409);
    if (old!.phone_key !== keys?.phone) return fail(req, "waiting_phone", 409);
    const mailed = await fileSlip(was.id, was.code, was.email);
    return mailed === null ? fail(req, "server", 500) : json(req, { ok: true, kind, code: was.code, plan: planRow.name, mailed, pending: true, waiting: true });
  }

  // One student, one free account: the same email, number or browser can't open a second one.
  const dev = clean(form.get("device"), 60), device = /^[a-z0-9-]{16,60}$/i.test(dev) ? dev : null;
  const { data: used } = await db.rpc("signup_taken", { p_email: email, p_phone: phone, p_device: device });
  if (used) return fail(req, used, 409);

  const { data: created, error: authErr } = await db.auth.admin.createUser({
    email, password, email_confirm: true, ...(paid ? { ban_duration: "876000h" } : {}),      // paid: signing in stays shut until approval
    app_metadata: { ...(paid ? { login: "waiting" } : {}), ...(clean(form.get("no_offers"), 5) ? { offers: "no" } : {}) },
    user_metadata: { full_name: name, phone, country, level, school: clean(form.get("school"), 120) },
  });
  if (authErr || !created?.user) {
    const taken = /already|registered|exists/i.test(authErr?.message ?? "");
    return fail(req, taken ? "email_taken" : "server", taken ? 409 : 500);
  }
  const uid = created.user.id;
  const { error: keyErr } = await db.from("signup_keys").insert({ user_id: uid, email_key: keys?.email, phone_key: keys?.phone, device_key: device });
  if (keyErr) { await db.auth.admin.deleteUser(uid); return fail(req, (await db.rpc("signup_taken", { p_email: email, p_phone: phone, p_device: device })).data || "server", 409); }
  const { data: profile } = await db.from("profiles").select("code").eq("id", uid).single();
  const invite = async () => { const from = clean(form.get("from"), 20); return from ? !!(await db.rpc("set_inviter", { p_student: uid, p_code: from })).data : false; };   // a friend's link

  if (paid) {
    const { error: shut } = await db.from("profiles").update({ status: "suspended" }).eq("id", uid);      // and the database refuses them too
    const mailed = shut ? null : await fileSlip(uid, profile?.code ?? "", email);
    if (mailed === null) { await db.auth.admin.deleteUser(uid); return fail(req, "server", 500); }
    return json(req, { ok: true, kind, code: profile?.code, plan: planRow.name, mailed, pending: true, waiting: true, friend: await invite() });
  }

  const mailed = await onItsWay(issueCode(db, uid, email, { name, id: profile?.code }));
  await notifyAdmins(db, "New student: contact them", `${name} (${profile?.code}) · ${phone} · ${planRow.name}. The email promises 1 to 2 working hours.`, "/#students");
  return json(req, { ok: true, kind, code: profile?.code, plan: planRow.name, mailed, pending: false, friend: await invite() });
};
