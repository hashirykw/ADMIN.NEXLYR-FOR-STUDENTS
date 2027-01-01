// POST /functions/v1/account/offers  { u, k, on }
// The "stop these emails" link in an offer. u and k come from the link, so nobody has to sign in. on = true starts them again.
import { allow, clean, cors, fail, ipHash, json, offersKey, service } from "./util.ts";

export default async (req: Request): Promise<Response> => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors(req) });
  if (req.method !== "POST") return fail(req, "method", 405);
  const db = service(), b = await req.json().catch(() => ({})), u = clean(b.u, 40), k = clean(b.k, 40);
  if (!/^[0-9a-f-]{36}$/.test(u) || k !== await offersKey(u)) return fail(req, "link", 403);
  if (!(await allow(db, `offers:${await ipHash(req)}`, 20, 60))) return fail(req, "too_many", 429);
  const { error } = await db.auth.admin.updateUserById(u, { app_metadata: { offers: b.on === true ? "yes" : "no" } });
  return error ? fail(req, "server", 500) : json(req, { ok: true, on: b.on === true });
};
