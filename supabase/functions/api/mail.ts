// Sends one email. Set EITHER of these in Supabase → Edge Functions → Secrets:
//   GMAIL_USER + GMAIL_APP_PASSWORD   (a Google "app password", not the normal password), or
//   RESEND_API_KEY (+ MAIL_FROM, an address on a domain verified at resend.com)
import nodemailer from "npm:nodemailer@6";

const html = (title: string, code: string, foot: string) => `<!doctype html><body style="margin:0;background:#F3F4F1;font-family:Arial,sans-serif;color:#07090D"><table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td align="center" style="padding:32px 16px">
<table role="presentation" width="100%" style="max-width:480px;background:#fff;border:1px solid #07090D;border-radius:14px" cellpadding="0" cellspacing="0"><tr><td style="background:#07090D;color:#fff;border-radius:13px 13px 0 0;padding:20px 28px;font-weight:800;letter-spacing:.04em">YourExaminer <span style="color:#F0382B;font-weight:600;letter-spacing:0">for Students</span></td></tr>
<tr><td style="padding:28px"><h1 style="font-size:22px;margin:0 0 12px">${title}</h1><p style="font-size:38px;font-weight:800;letter-spacing:.22em;margin:20px 0;color:#07090D">${code}</p><p style="font-size:15px;line-height:1.6;margin:0;color:#3b424a">${foot}</p></td></tr></table></td></tr></table></body>`;

export const mailReady = () => !!(Deno.env.get("RESEND_API_KEY") || (Deno.env.get("GMAIL_USER") && Deno.env.get("GMAIL_APP_PASSWORD")));

export async function sendCode(to: string, code: string): Promise<boolean> {
  const subject = `${code} is your YourExaminer code`, foot = "Type this code on YourExaminer to confirm your email. It works for 30 minutes. If you didn't ask for it, ignore this email.";
  const body = html("Confirm your email", code, foot), text = `Your YourExaminer code is ${code}. ${foot}`;
  try {
    const resend = Deno.env.get("RESEND_API_KEY");
    if (resend) {
      const r = await fetch("https://api.resend.com/emails", { method: "POST", headers: { Authorization: `Bearer ${resend}`, "Content-Type": "application/json" },
        body: JSON.stringify({ from: Deno.env.get("MAIL_FROM") ?? "YourExaminer <hello@nexlyr.solutions>", to, subject, html: body, text }) });
      return r.ok;
    }
    const user = Deno.env.get("GMAIL_USER"), pass = (Deno.env.get("GMAIL_APP_PASSWORD") ?? "").replace(/\s/g, "");
    if (!user || !pass) return false;
    const t = nodemailer.createTransport({ host: "smtp.gmail.com", port: 465, secure: true, auth: { user, pass }, connectionTimeout: 10_000 });
    await t.sendMail({ from: `"YourExaminer" <${user}>`, to, subject, html: body, text });
    return true;
  } catch (e) { console.error("mail", String((e as Error)?.message ?? e).slice(0, 200)); return false; }
}
