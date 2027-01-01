// /functions/v1/api/admin, /ai-check and /verify. Each route checks its own caller. Sign-up and payment slips live in ../account.
import admin from "./admin.ts";
import aiCheck from "./ai-check.ts";
import verify from "./verify.ts";
import { fail } from "./util.ts";

const routes: Record<string, (req: Request) => Promise<Response>> = { admin, "ai-check": aiCheck, verify };
Deno.serve((req) => {
  const run = routes[new URL(req.url).pathname.split("/").filter(Boolean).pop() ?? ""];
  return run ? run(req) : fail(req, "route", 404);
});
