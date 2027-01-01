/* Admin panel core: helpers, modal, and the data layer (live Supabase, or preview data). */
(function () {
  const C = window.NX_CONFIG || {};
  const live = !!(C.SUPABASE_URL && C.SUPABASE_KEY && window.supabase);
  const db = live ? window.supabase.createClient(C.SUPABASE_URL, C.SUPABASE_KEY, { auth: { persistSession: true, autoRefreshToken: true, storageKey: "nx-admin-auth" } }) : null;
  const D = window.NX_DEMO || { subjects: [], plans: [] };

  const $ = (s, r = document) => r.querySelector(s);
  const $$ = (s, r = document) => Array.from(r.querySelectorAll(s));
  const esc = (t) => String(t == null ? "" : t).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]);
  const date = (d, o) => d ? new Date(d).toLocaleDateString("en-GB", o || { day: "numeric", month: "short", year: "numeric" }) : "—";
  const short = (d) => date(d, { day: "numeric", month: "short" });
  const ago = (d) => { const s = (Date.now() - new Date(d)) / 1000; return s < 60 ? "just now" : s < 3600 ? Math.floor(s / 60) + " min ago" : s < 86400 ? Math.floor(s / 3600) + " h ago" : short(d); };
  const rs = (n) => n == null ? "—" : "Rs " + Number(n).toLocaleString("en-PK");
  const wait = (ms) => new Promise((r) => setTimeout(r, ms));
  const btn = (el, state, ms) => { if (!el) return; if (!state) { el.removeAttribute("data-state"); el.disabled = false; return; } el.setAttribute("data-state", state); el.disabled = state === "loading"; if (ms) setTimeout(() => btn(el, null), ms); };
  const tag = (s) => ({ pending: "tag-warn", unpaid: "tag-warn", overdue: "tag-bad", rejected: "tag-bad", suspended: "tag-bad", failed: "tag-bad", approved: "tag-good", paid: "tag-good", active: "tag-good", done: "tag-good", waived: "", paused: "tag-warn" })[s] || "";
  const pill = (s, label) => `<span class="tag ${tag(s)}">${esc(label || String(s)[0].toUpperCase() + String(s).slice(1))}</span>`;
  const subName = (id) => { const s = D.subjects.find((x) => x.id === +id) || (window.NX && NX.subjects || []).find((x) => x.id === +id); return s ? `${s.level === "A" ? "A" : "O"} · ${s.name} ${s.code}` : "—"; };

  // toast
  let tb;
  function toast(msg, action) {
    if (!tb) { tb = document.createElement("div"); tb.className = "toasts"; tb.setAttribute("aria-live", "polite"); document.body.appendChild(tb); }
    tb.innerHTML = ""; const t = document.createElement("div"); t.className = "toast";
    t.innerHTML = `<span>${esc(msg)}</span>` + (action ? `<button type="button">${esc(action.label)}</button>` : "");
    if (action) t.querySelector("button").onclick = () => { action.run(); t.remove(); };
    tb.appendChild(t); requestAnimationFrame(() => t.classList.add("on"));
    setTimeout(() => { t.classList.remove("on"); setTimeout(() => t.remove(), 300); }, action ? 6000 : 3400);
  }

  // modal
  let last;
  function modal(title, sub, html, opts = {}) {
    const m = $("#m"); last = document.activeElement;
    $("#mTitle").textContent = title; $("#mSub").textContent = sub || ""; $("#mSub").hidden = !sub;
    const old = $("#mBody"), fresh = old.cloneNode(false); old.replaceWith(fresh);   // a new box each time, so one window never answers for another
    fresh.innerHTML = html; $("#mCard").classList.toggle("wide", !!opts.wide);
    m.classList.add("open"); m.setAttribute("aria-hidden", "false"); document.documentElement.style.overflow = "hidden";
    const f = $("#mBody input:not([type=hidden]), #mBody select, #mBody textarea"); (f || $("#mBody button") || $(".modal-x")).focus({ preventScroll: true }); $("#mCard").scrollTop = 0;
    return $("#mBody");
  }
  function close() { const m = $("#m"); if (!m.classList.contains("open")) return; m.classList.remove("open"); m.setAttribute("aria-hidden", "true"); document.documentElement.style.overflow = ""; last && last.focus && last.focus({ preventScroll: true }); }
  document.addEventListener("click", (e) => { if (e.target.closest("[data-close]") || e.target.id === "m") close(); });
  document.addEventListener("keydown", (e) => { if (e.key === "Escape") close(); });

  // a form inside the modal: fields = [{ name, label, type, value, options, required, hint, full }]
  function formHtml(fields, submit) {
    const f = (x) => {
      const v = x.value == null ? "" : x.value, id = "f_" + x.name;
      let input;
      if (x.type === "select") input = `<select class="select" id="${id}" name="${x.name}">${x.options.map((o) => { const [val, lab] = Array.isArray(o) ? o : [o, o]; return `<option value="${esc(val)}" ${String(val) === String(v) ? "selected" : ""}>${esc(lab)}</option>`; }).join("")}</select>`;
      else if (x.type === "textarea") input = `<textarea class="textarea" id="${id}" name="${x.name}" rows="${x.rows || 4}" ${x.required ? "required" : ""}>${esc(v)}</textarea>`;
      else if (x.type === "switch") return `<label class="switch ok"><input type="checkbox" name="${x.name}" ${v ? "checked" : ""}> ${esc(x.label)}</label>`;
      else if (x.type === "file") input = `<input class="input" id="${id}" name="${x.name}" type="file" accept="${esc(x.accept || "")}" ${x.required ? "required" : ""} style="padding-top:12px">`;
      else input = `<input class="input${x.mono ? " mono" : ""}" id="${id}" name="${x.name}" type="${x.type || "text"}" value="${esc(v)}" ${x.required ? "required" : ""} ${x.min != null ? `min="${x.min}"` : ""} ${x.max != null ? `max="${x.max}"` : ""} ${x.placeholder ? `placeholder="${esc(x.placeholder)}"` : ""} autocomplete="off">`;
      return `<div class="field" ${x.full ? 'style="grid-column:1/-1"' : ""}><label for="${id}">${esc(x.label)}${x.hint ? ` <small>${esc(x.hint)}</small>` : ""}</label>${input}<span class="err">${esc(x.err || "Required.")}</span></div>`;
    };
    return `<form class="form" id="mForm" novalidate><div class="grid-2">${fields.map(f).join("")}</div><p class="note note-bad" id="mErr" hidden></p><button class="btn btn-primary" type="submit">${esc(submit || "Save")}</button></form>`;
  }
  function onForm(handler) {
    const form = $("#mForm");
    form.addEventListener("submit", async (e) => {
      e.preventDefault(); let ok = true;
      $$("[required]", form).forEach((i) => { const bad = i.type === "file" ? !i.files.length : !i.value.trim(); i.closest(".field").classList.toggle("invalid", bad); if (bad) ok = false; });
      if (!ok) return;
      const b = form.querySelector("[type=submit]"); btn(b, "loading"); $("#mErr").hidden = true;
      const data = {}; new FormData(form).forEach((v, k) => (data[k] = v)); $$("input[type=checkbox]", form).forEach((c) => (data[c.name] = c.checked));
      try { const r = await handler(data, form); btn(b, null); if (r !== false) close(); }
      catch (er) { btn(b, "error", 1500); $("#mErr").textContent = er.message || "That didn't save. Try again."; $("#mErr").hidden = false; }
    });
  }

  function table(cols, rows, empty) {
    if (!rows.length) return `<div class="empty">${esc(empty || "Nothing here yet.")}</div>`;
    return `<div class="table-wrap"><table class="table"><thead><tr>${cols.map((c) => `<th${c.right ? ' style="text-align:right"' : ""}>${esc(c.h)}</th>`).join("")}</tr></thead><tbody>${rows.map((r) => `<tr>${cols.map((c) => `<td data-l="${esc(c.h)}"${c.cls ? ` class="${c.cls}"` : ""}>${c.v(r)}</td>`).join("")}</tr>`).join("")}</tbody></table></div>`;
  }
  const copy = async (t) => { try { await navigator.clipboard.writeText(t); toast("Copied."); } catch (e) { toast("Copy didn't work; select it instead."); } };
  document.addEventListener("click", (e) => { const c = e.target.closest("[data-copy]"); if (c) copy(c.dataset.copy); });
  const wa = (phone, text) => `https://wa.me/${String(phone || "").replace(/\D/g, "").replace(/^0/, "92")}?text=${encodeURIComponent(text)}`;

  // ───────── preview data ─────────
  const now = Date.now(), dAgo = (n) => new Date(now - n * 864e5).toISOString();
  const S = (i) => "s-" + String(i).padStart(4, "0");
  const P = {
    me: null, offers: {},
    students: Array.from({ length: 9 }, (_, i) => ({ id: S(i + 1), code: "NX-" + (10001 + i), name: ["Ali Raza", "Sara Khan", "Hamza Iqbal", "Zainab Ahmed", "Omar Farooq", "Ayesha Malik", "Bilal Shah", "Fatima Noor", "Usman Tariq"][i], email: `student${i + 1}@example.com`, phone: "+92 300 00000" + i, country: i === 4 ? "United Arab Emirates" : "Pakistan", level: i % 3 ? "O" : "A", status: i === 8 ? "suspended" : "active", created_at: dAgo(i * 3 + 1), plan: ["Free", "Student", "Free", "Pro", "Free", "Season pass", "Student", "Free", "Free"][i], plan_source: [1, 3, 5, 6].includes(i) ? "plan" : "free", ends_at: [1, 3, 6].includes(i) ? dAgo(-20) : null, checks_month: [2, 11, 7, 30, 0, 4, 9, 3, 0][i], friends: i === 1 ? 2 : 0, parents: i === 0 ? 1 : 0 })),
    payments: [
      { id: 3, kind: "plan", student_id: S(1), who: "Ali Raza", code: "NX-10001", phone: "+92 300 000000", plan_id: "student", months: 1, amount_pkr: 2000, method: "JazzCash", reference: "TX81920", fresh: true, payer_note: "[Offer: Rs 500 off] Sent from my father's account.", slip_path: null, status: "pending", created_at: dAgo(0.1) },
      { id: 2, kind: "plan", student_id: S(4), who: "Zainab Ahmed", code: "NX-10004", phone: "+92 300 000003", plan_id: "pro", months: 3, amount_pkr: 15000, method: "Bank transfer", reference: "", slip_path: null, status: "approved", created_at: dAgo(5) }],
    notes: (D.notes || []).map((n) => ({ ...n, published: true, views: 12 + n.id * 7 })),
    checks: Array.from({ length: 8 }, (_, i) => { const mm = [5, 9, 12, 6, 20, 4, 8, 15][i], got = Math.round(mm * [0.8, 0.55, 0.7, 0.5, 0.75, 1, 0.62, 0.4][i]);
      return { id: "c-" + i, student_id: S((i % 6) + 1), student: ["Ali Raza", "Sara Khan", "Hamza Iqbal", "Zainab Ahmed", "Omar Farooq", "Ayesha Malik"][i % 6], code: "NX-" + (10001 + (i % 6)), subject_id: D.subjects[[5, 0, 11, 6, 1, 3, 26, 30][i] || 0].id, question_label: ["Q3(b)", "Q1", "Q4", "Q2(a)", "Q7", "Q1(c)", "Q5", "Q2"][i], max_marks: mm, marks_awarded: got, status: "done", model: i % 2 ? "claude-sonnet-5-5" : "claude-haiku-5-5", cost_pkr: [3.1, 9.8, 11.2, 4.4, 14.9, 2.6, 8.7, 12.4][i], source: "plan", created_at: dAgo(i * 0.7), is_demo: false, report: { ...D.sample.report, marks_awarded: got, max_marks: mm }, question: D.sample.question, answer_text: D.sample.answer_text }; }),
    settings: { id: 1, ai_paused: false, pause_message: "Paper checking is paused for an upgrade. Your checks are safe — try again soon.", model_main: "claude-sonnet-5-5", model_light: "claude-haiku-5-5", light_max_marks: 6, usd_pkr: 280, main_in_usd_mtok: 2, main_out_usd_mtok: 10, light_in_usd_mtok: 0.1, light_out_usd_mtok: 0.5, marking_on: false, batch_wait_min: 12, monthly_budget_pkr: 50000, free_checks_ip_day: 10, payment_accounts: [], whatsapp: "+92 305 3687680", support_email: "nexlyr.solutions@gmail.com" },
    notifications: [{ id: 1, title: "New payment slip", body: "Ali Raza · Student × 1 · Rs 2,500", link: "#payments", created_at: dAgo(0.1), read_at: null }, { id: 2, title: "Work handed in", body: "Ali Raza · Electricity, 20 minutes", link: "#assignments", created_at: dAgo(1), read_at: null }]
  };

  const must = ({ data, error }) => { if (error) throw new Error(error.message); return data; };
  async function fn(action, body) {
    if (!live) { await wait(500); return P_FN(action, body); }
    const { data: s } = await db.auth.getSession();
    const r = await fetch(action === "mail_test" ? "/fn/mail-test" : ["approve", "reject", "send_login", "states", "offer"].includes(action) ? "/fn/approve" : "/fn/admin", { method: "POST", headers: { apikey: C.SUPABASE_KEY, Authorization: "Bearer " + (s.session && s.session.access_token), "Content-Type": "application/json" }, body: JSON.stringify({ action, ...body }) });
    const out = await r.json().catch(() => ({ ok: false, reason: "server" }));
    if (!out.ok) throw new Error({ email_taken: "That email already has an account.", admins_only: "Admins only.", code_needed: "Sign in again with your authenticator code.", self: "You can't do that to your own account.", mail_off: "The email password is not saved yet. Save GMAIL_USER and GMAIL_APP_PASSWORD in Supabase, Edge Functions, Secrets.", mail_login: "Google refused the sign-in. Make a new app password for the same Gmail address and save it again.", mail_failed: "Google could not be reached. Try again in a minute.", already: "This slip was already reviewed. Refresh the page.", payment: "That slip has no student any more.", has_login: "They already have a login. Use Reset password.", login_failed: "The login could not be made. Try again.", offer_limit: "Today's offer emails are used up. Send the rest tomorrow.", price: "That price is higher than the plan's own price.", until: "Choose a date in the next three months.", plan: "That plan isn't on sale.", slow_down: "Too many tests. Try again in an hour." }[out.reason] || "That didn't work (" + out.reason + ").");
    return out;
  }
  const approve = ({ p, ...b }) => fn(b.action, live ? b : { ...b, p });
  function P_FN(action, b) {
    if (action === "approve" || action === "send_login") return { ok: true, mailed: true, name: b.p.who, phone: b.p.phone, login: b.p.fresh ? { id: "student@example.com", password: "Kf7m-Xp2q-9dRt" } : null };
    if (action === "states") return { ok: true, states: { [S(9)]: "waiting" }, no: [S(5)], offers: { ...P.offers }, left: 100 - Object.keys(P.offers).length };
    if (action === "offer") { const results = {}; b.ids.forEach((id) => { results[id] = "sent"; P.offers[id] = { plan: b.plan, price: b.price, until: b.until, at: new Date().toISOString() }; }); return { ok: true, results, left: 100 - Object.keys(P.offers).length }; }
    if (action === "reject") return { ok: true, mailed: true };
    if (action === "create_admin") return { ok: true, email: b.email, password: "Delta-Atlas-1192", code: "NXA-2" };
    if (action === "reset_password") return { ok: true, password: "Summit-Vector-5530" };
    if (action === "set_status") { const s = P.students.find((x) => x.id === b.user_id); if (s) s.status = b.status; return { ok: true }; }
    if (action === "grant_plan") return { ok: true };
    if (action === "mail_test") return { ok: true, to: "you@example.com" };
    return { ok: true };
  }

  window.NX = { C, live, db, D, P, $, $$, esc, date, short, ago, rs, wait, btn, toast, modal, close, formHtml, onForm, table, pill, copy, wa, must, fn, approve, subName, subjects: D.subjects };
})();
