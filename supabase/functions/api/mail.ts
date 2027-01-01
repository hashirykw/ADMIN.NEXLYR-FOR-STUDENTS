// The two emails we send. Set EITHER of these in Supabase → Edge Functions → Secrets:
//   GMAIL_USER + GMAIL_APP_PASSWORD   (a Google "app password", not the normal password), or
//   RESEND_API_KEY (+ MAIL_FROM, an address on a domain verified at resend.com)
import nodemailer from "npm:nodemailer@6";

const esc = (s: string) => s.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]!);
const line = (s: string) => `<p style="font-size:15px;line-height:1.6;margin:0 0 14px;color:#3b424a">${s}</p>`;
const big = (code: string) => `<p style="font-size:38px;font-weight:800;letter-spacing:.22em;margin:20px 0;color:#07090D">${code}</p>`;
const html = (title: string, inner: string) => `<!doctype html><body style="margin:0;background:#F3F4F1;font-family:Arial,sans-serif;color:#07090D"><table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td align="center" style="padding:32px 16px">
<table role="presentation" width="100%" style="max-width:480px;background:#fff;border:1px solid #07090D;border-radius:14px" cellpadding="0" cellspacing="0"><tr><td style="background:#07090D;color:#fff;border-radius:13px 13px 0 0;padding:20px 28px;font-weight:800;letter-spacing:.02em">YourExaminer</td></tr>
<tr><td style="padding:28px"><h1 style="font-size:22px;margin:0 0 14px">${title}</h1>${inner}</td></tr></table></td></tr></table></body>`;

export const mailReady = () => !!(Deno.env.get("RESEND_API_KEY") || (Deno.env.get("GMAIL_USER") && Deno.env.get("GMAIL_APP_PASSWORD")));

async function send(to: string, subject: string, body: string, text: string, stop?: string): Promise<boolean> {
  try {
    const resend = Deno.env.get("RESEND_API_KEY");
    if (resend) {
      const r = await fetch("https://api.resend.com/emails", { method: "POST", headers: { Authorization: `Bearer ${resend}`, "Content-Type": "application/json" },
        body: JSON.stringify({ from: Deno.env.get("MAIL_FROM") ?? "YourExaminer <hello@nexlyr.solutions>", to, subject, html: body, text, ...(stop ? { headers: { "List-Unsubscribe": `<${stop}>` } } : {}) }) });
      return r.ok;
    }
    const user = Deno.env.get("GMAIL_USER"), pass = (Deno.env.get("GMAIL_APP_PASSWORD") ?? "").replace(/\s/g, "");
    if (!user || !pass) return false;
    const t = nodemailer.createTransport({ host: "smtp.gmail.com", port: 465, secure: true, auth: { user, pass }, connectionTimeout: 10_000 });
    await t.sendMail({ from: `"YourExaminer" <${user}>`, to, subject, html: body, text, ...(stop ? { list: { unsubscribe: stop } } : {}) });
    return true;
  } catch (e) { console.error("mail", String((e as Error)?.message ?? e).slice(0, 200)); return false; }
}

/** Gmail takes about 7 seconds. This lets the email finish after we have answered, so nobody waits for it.
 *  true = sent, or still on its way; false = we already know it failed. */
export function onItsWay(mail: Promise<boolean>): Promise<boolean> {
  (globalThis as unknown as { EdgeRuntime?: { waitUntil(p: Promise<unknown>): void } }).EdgeRuntime?.waitUntil(mail);
  return Promise.race([mail, new Promise<boolean>((ok) => setTimeout(() => ok(true), 400))]);
}

const HOW = "Type this code on YourExaminer to confirm your email. It works for 30 minutes.";
export const sendCode = (to: string, code: string) =>
  send(to, `${code} is your YourExaminer code`, html("Confirm your email", big(code) + line(`${HOW} If you didn't ask for it, ignore this email.`)), `Your YourExaminer code is ${code}. ${HOW}`);

/** Right after someone registers: we have it, and when we'll be in touch. Students also get their ID and the code to confirm their email. */
export function sendWelcome(to: string, w: { name: string; id?: string; code?: string }) {
  const first = w.name.split(" ")[0].slice(0, 30), soon = "Our team will contact you within 1 to 2 working hours.", now = w.code ? "You don't have to wait. Your account is already open." : "You don't have to wait. Your parent portal is already open.";
  const body = line(`Hi ${esc(first)}, we've received your registration. <b>${soon}</b>`) + (w.id ? line(`Your student ID is <b>${esc(w.id)}</b>.`) : "") + (w.code ? big(w.code) + line(HOW) : "") + line(now) + line(`<a href="https://yourexaminer.com/${w.code ? "portal" : "parent"}" style="color:#C9281D;font-weight:700">Open my portal</a>`);
  return send(to, "We've received your registration", html("We've received your registration.", body), `Hi ${first}, we've received your registration. ${soon}${w.id ? ` Your student ID is ${w.id}.` : ""}${w.code ? ` Your code is ${w.code}. ${HOW}` : ""} ${now} https://yourexaminer.com/${w.code ? "portal" : "parent"}`);
}

const first = (n: string) => n.split(" ")[0].slice(0, 30), rs = (n: number) => "Rs " + Number(n).toLocaleString("en-PK");
const rows = (r: [string, string][]) => `<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="border-top:1px solid #07090D;margin:0 0 18px;font-size:14px">${r.map(([k, v]) => `<tr><td style="padding:10px 0;border-bottom:1px solid #d9dcd6;color:#5b646d">${esc(k)}</td><td align="right" style="padding:10px 0;border-bottom:1px solid #d9dcd6;font-weight:700">${esc(v)}</td></tr>`).join("")}</table>`;
const flat = (r: [string, string][]) => r.map(([k, v]) => `${k}: ${v}`).join("\n");
const go = (href: string, label: string) => `<p style="margin:0 0 16px"><a href="${href}" style="display:inline-block;background:#F0382B;color:#fff;text-decoration:none;font-weight:700;font-size:15px;padding:13px 20px;border-radius:10px">${label}</a></p>`;
const SITE = "https://yourexaminer.com";

/** A paid registration: we have the slip. The login comes after an admin approves it. */
export function sendReceived(to: string, w: { name: string; id: string; plan: string; amount: number; method: string }) {
  const r: [string, string][] = [["Student ID", w.id], ["Plan", w.plan], ["Amount", rs(w.amount)], ["Sent by", w.method], ["Status", "Being confirmed"]];
  const a = `Hi ${first(w.name)}, we've received your registration and your payment slip.`, b = "Your payment is being confirmed. Our team will contact you within 1 to 2 working hours with your login ID and password.", c = "You don't need to send the slip again.";
  return send(to, "Your payment is being confirmed", html("Your payment is being confirmed.", line(esc(a)) + line(`<b>${b}</b>`) + rows(r) + line(c)), `${a} ${b}\n\n${flat(r)}\n\n${c}`);
}

/** The slip is approved: a receipt, and for a new student the login. */
export function sendApproved(to: string, w: { name: string; id: string; plan: string; amount?: number; method?: string; receipt?: string; until?: string; password?: string }) {
  const r: [string, string][] = ([["Receipt", w.receipt], ["Plan", w.plan], ["Paid", w.amount ? rs(w.amount) : ""], ["Sent by", w.method], ["Active until", w.until], ["Student ID", w.id]] as [string, string | undefined][]).filter((x) => x[1]) as [string, string][];
  const a = `Hi ${first(w.name)}, ${w.amount ? "your payment is confirmed" : "your account is ready"}.`, url = SITE + "/portal";
  const login: [string, string][] = [["Login ID", to], ["Temporary password", w.password ?? ""]], how = "When you sign in, you'll choose your own password. Don't share this email with anyone.";
  return send(to, w.password ? "Your YourExaminer login" : "Your payment is confirmed",
    html(w.password ? "Your account is open." : "Your payment is confirmed.", line(esc(a)) + (w.password ? rows(login) + line(how) : "") + go(url, w.password ? "Sign in" : "Open my portal") + (w.amount ? `<h2 style="font-size:16px;margin:22px 0 10px">Your receipt</h2>` : "") + rows(r)),
    `${a}\n\n${w.password ? flat(login) + "\n" + how + "\n\n" : ""}${url}\n\n${flat(r)}`);
}

/** The slip could not be confirmed: why, and where to send it again. */
export function sendRejected(to: string, w: { name: string; reason: string; fresh: boolean; plan: string }) {
  const a = `Hi ${first(w.name)}, we couldn't confirm your payment.`, url = w.fresh ? `${SITE}/join?plan=${encodeURIComponent(w.plan)}` : `${SITE}/portal#billing`, b = w.fresh ? "Fill in the form again with the same email and number, and add the right slip." : "You can send a new slip from your portal.";
  return send(to, "We couldn't confirm your payment", html("We couldn't confirm your payment.", line(esc(a)) + line(`<b>${esc(w.reason)}</b>`) + line(b) + go(url, "Send the slip again")), `${a}\n\n${w.reason}\n\n${b} ${url}`);
}

/** An offer to a student on the free account. The admin picks the plan, the price and the words; the panel shows the same email first (admin-offers.js). */
export function sendOffer(to: string, w: { name: string; id: string; plan: string; list: number; price: number; once: boolean; points: string[]; until: string; note: string; stop: string }) {
  const less = w.price < w.list, cost = less ? `${rs(w.price)}${w.once ? "" : " for your first month"}, instead of ${rs(w.list)}` : `${rs(w.list)}${w.once ? " once" : " a month"}`;
  const title = less ? `${w.plan} for ${rs(w.price)}.` : `More papers with ${w.plan}.`, a = `Hi ${first(w.name)},`, b = w.note || `You have a free account with us. Here is what ${w.plan} gives you.`;
  const r: [string, string][] = [["Plan", w.plan], ["Price", cost], ...(less ? [["Open until", w.until] as [string, string]] : [])], url = SITE + "/portal?pay=" + encodeURIComponent(w.id) + "#billing";
  const how = "Sign in with your own email and password, choose the plan and add your payment slip.", why = "You get this because you have a free YourExaminer account.";
  return send(to, less ? `${w.plan} for ${rs(w.price)}, until ${w.until}` : `More papers with ${w.plan}`,
    html(esc(title), line(esc(a)) + line(esc(b).replace(/\n/g, "<br>")) + rows(r) + `<ul style="font-size:15px;line-height:1.7;margin:0 0 18px;padding-left:20px;color:#3b424a">${w.points.map((p) => `<li>${esc(p)}</li>`).join("")}</ul>` + go(url, "See it in my portal") + line(how) + `<p style="font-size:12px;line-height:1.6;margin:22px 0 0;color:#5b646d">${why} <a href="${w.stop.replace(/&/g, "&amp;")}" style="color:#5b646d">Stop these emails</a></p>`),
    `${a}\n\n${b}\n\n${flat(r)}\n\n${w.points.map((p) => "- " + p).join("\n")}\n\n${how}\n${url}\n\n${why} Stop these emails: ${w.stop}`, w.stop);
}
