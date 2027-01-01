// /functions/v1/account/register, /payment and /password: sign-up, payment slips and the first own password. Same code as in ../api, deployed by itself
// so that a change to sign-up never touches the paper checker. Needs verify_jwt off: each route checks its own caller.
import register from "../api/register.ts";
import password from "../api/password.ts";
import payment from "../api/payment.ts";
import { fail } from "../api/util.ts";

const routes: Record<string, (req: Request) => Promise<Response>> = { register, payment, password };
Deno.serve((req) => {
  const run = routes[new URL(req.url).pathname.split("/").filter(Boolean).pop() ?? ""];
  return run ? run(req) : fail(req, "route", 404);
});
