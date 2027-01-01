// /functions/v1/account/register and /payment: sign-up and payment slips. Same code as in ../api, deployed by itself
// so that a change to sign-up never touches the paper checker. Needs verify_jwt off: each route checks its own caller.
import register from "../api/register.ts";
import payment from "../api/payment.ts";
import { fail } from "../api/util.ts";

const routes: Record<string, (req: Request) => Promise<Response>> = { register, payment };
Deno.serve((req) => {
  const run = routes[new URL(req.url).pathname.split("/").filter(Boolean).pop() ?? ""];
  return run ? run(req) : fail(req, "route", 404);
});
