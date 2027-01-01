// POST /functions/v1/account/password  (JSON, signed in)  { password }
// First sign-in with the temporary password from our email: the student chooses their own, and the account opens.
// The mark app_metadata.login = "temp" is set by ../approve and can only be changed from here or there, never by the browser.
import { allow, caller, cors, fail, json, service } from "./util.ts";

export default async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors(req) });
  if (req.method !== "POST") return fail(req, "method", 405);
  const db = service(), me = await caller(req, db);
  if (!me) return fail(req, "signin", 401);
  const { data } = await db.auth.admin.getUserById(me.id);
  if (data?.user?.app_metadata?.login !== "temp") return fail(req, "not_needed", 409);
  if (!(await allow(db, `first:${me.id}`, 10, 60))) return fail(req, "too_many", 429);
  const b = await req.json().catch(() => ({})), password = typeof b.password === "string" ? b.password : "";
  if (password.length < 8 || password.length > 72) return fail(req, "password");
  const { error } = await db.auth.admin.updateUserById(me.id, { password, app_metadata: { login: "open" } });   // ends every session: the page signs in again with the new password
  if (error) return fail(req, /weak|pwned|guess/i.test(`${error.code} ${error.message}`) ? "weak_password" : "server", 400);
  return json(req, { ok: true });
};
