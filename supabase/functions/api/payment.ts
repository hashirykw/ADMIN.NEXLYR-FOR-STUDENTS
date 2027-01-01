// POST /functions/v1/api/payment  (multipart/form-data, signed in)
// A signed-in student upgrades / renews a plan by sending a slip.
import { allow, caller, clean, cors, examDate, fail, json, notifyAdmins, offerOff, saveSlip, service } from "./util.ts";

const METHODS = ["Bank transfer", "JazzCash", "Easypaisa", "Raast", "Card / abroad"];

export default async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors(req) });
  if (req.method !== "POST") return fail(req, "method", 405);
  const db = service();
  const me = await caller(req, db);
  if (!me) return fail(req, "signin", 401);
  if (!(await allow(db, `pay:${me.id}`, 8, 60))) return fail(req, "too_many", 429);

  let form: FormData;
  try { form = await req.formData(); } catch { return fail(req, "form"); }
  const proof = form.get("proof") instanceof File ? form.get("proof") as File : null;
  const reference = clean(form.get("reference"), 80);
  if ((!proof || !proof.size) && !reference) return fail(req, "proof");
  const method = METHODS.includes(clean(form.get("method"), 30)) ? clean(form.get("method"), 30) : "Bank transfer";
  const note = clean(form.get("note"), 500).replace(/^\[offer/i, "(offer");      // only we write "[Offer": the panel shows it beside the amount

  // one open slip at a time per thing being paid, so double taps don't create duplicates
  if (me.role !== "student") return fail(req, "role", 403);
  const plan = clean(form.get("plan"), 20);
  const { data: planRow } = await db.from("plans").select("id, name, price_pkr, audience, active, whole_period").eq("id", plan).maybeSingle();
  if (!planRow || !planRow.active || planRow.audience !== "student" || planRow.price_pkr <= 0) return fail(req, "plan");
  const { count } = await db.from("payments").select("id", { count: "exact", head: true }).eq("student_id", me.id).eq("status", "pending");
  if (count) return fail(req, "already_pending", 409);
  const exam = planRow.whole_period ? examDate(form.get("exam_date")) : null;
  if (planRow.whole_period && !exam) return fail(req, "exam_date");
  const months = planRow.whole_period ? 1 : Math.min(12, Math.max(1, parseInt(clean(form.get("months"), 2)) || 1));
  const slip = await saveSlip(db, me.id, proof);
  if (slip === "bad") return fail(req, "file_type");
  const off = await offerOff(db, me.id, planRow), amount = planRow.price_pkr * months - off;
  const { error } = await db.from("payments").insert({ kind: "plan", student_id: me.id, plan_id: plan, months, exam_date: exam, amount_pkr: amount, method, reference, slip_path: slip, payer_note: (off ? `[Offer: Rs ${off.toLocaleString("en-PK")} off] ` : "") + note });
  if (error) { console.error("payment", error.message); return fail(req, "server", 500); }
  await notifyAdmins(db, "New payment slip", `${me.full_name} (${me.code}) · ${planRow.name}${exam ? " to " + exam : " × " + months} · Rs ${amount}${off ? ` (your offer, Rs ${off} off)` : ""}`, "/#payments");
  return json(req, { ok: true, plan: planRow.name });
};
