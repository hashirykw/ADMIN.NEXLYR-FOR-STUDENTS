// One function, four routes: /functions/v1/api/register, /payment, /admin, /ai-check. Each checks its own caller.
import register from "./register.ts";
import payment from "./payment.ts";
import admin from "./admin.ts";
import aiCheck from "./ai-check.ts";
import { fail } from "./util.ts";

const routes: Record<string, (req: Request) => Promise<Response>> = { register, payment, admin, "ai-check": aiCheck };
Deno.serve((req) => {
  const run = routes[new URL(req.url).pathname.split("/").filter(Boolean).pop() ?? ""];
  return run ? run(req) : fail(req, "route", 404);
});
