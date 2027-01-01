/* Admin panel boot: sign-in, role, side rail, hash router, notification bell. */
(async function () {
  const N = window.NX;
  const { live, db, P, $, $$, esc, ago, btn, toast, must } = N;
  let views = null, groups = null, counts = {};
  $("#siteLink").href = N.C.STUDENT_SITE;

  async function whoAmI() {
    if (!live) { try { return JSON.parse(sessionStorage.getItem("nx-admin-preview")); } catch (e) { return null; } }
    const { data } = await db.auth.getSession(); if (!data.session) return null;
    const { data: p } = await db.from("profiles").select("id, role, code, full_name, email, status").eq("id", data.session.user.id).maybeSingle();
    return p;
  }

  // ───────── sign in ─────────
  const form = $("#loginForm");
  form.addEventListener("submit", async (e) => {
    e.preventDefault(); const b = form.querySelector("[type=submit]"); $("#lErr").hidden = true;
    if (!live) { $("#lErr").textContent = "Preview mode: no database connected. Use the buttons below to look around."; $("#lErr").hidden = false; return; }
    btn(b, "loading");
    const { error } = await db.auth.signInWithPassword({ email: $("#lEmail").value.trim(), password: $("#lPass").value });
    btn(b, null);
    if (error) { $("#lErr").textContent = "That email and password don't match."; $("#lErr").hidden = false; return; }
    boot();
  });
  if (!live) { $("#previewRoles").hidden = false; $$("[data-preview]").forEach((b) => b.addEventListener("click", () => {
    const admin = b.dataset.preview === "admin";
    sessionStorage.setItem("nx-admin-preview", JSON.stringify(admin ? { id: "a-1", role: "admin", code: "NXA-1", full_name: "Hashir", email: "nexlyr.solutions@gmail.com", status: "active" } : { id: "t-0001", role: "teacher", code: "NXT-101", full_name: "Sample Physics Teacher", email: "physics@example.com", status: "active" }));
    boot();
  })); }
  document.addEventListener("click", async (e) => { if (!e.target.closest("[data-signout]")) return; if (live) await db.auth.signOut(); sessionStorage.removeItem("nx-admin-preview"); location.hash = ""; location.reload(); });

  // ───────── rail ─────────
  const IC = { overview: "home", visitors: "stats", leads: "bell", payments: "card", mock: "check", teachers: "people", growth: "up", students: "people", billing: "money", checks: "check", notes: "notes", lectures: "play", plans: "card", subjects: "courses", ai: "gear", settings: "gear", register: "register", assignments: "work", marks: "reports", live: "live", page: "web", look: "look" }, SD = window.NX_DASH; let bar = null;
  const ALL = () => groups.flatMap((g) => g[1]);
  function build() { if (bar) bar.destroy(); bar = SD.shell({ side: $("#side"), groups: groups.map(([g, k]) => [g, k.map((x) => [x, views[x].title, IC[x] || "home", null, { overview: "Home", payments: "Slips", assignments: "Set work", checks: "Reports" }[x]])]), bar: N.me.role === "admin" ? ["overview", "visitors", "payments", "students"] : ["overview", "students", "assignments", "checks"], me: { name: N.me.full_name || N.me.code, sub: N.me.email || N.me.code, used: 1, limit: 1 }, foot: '<div class="ds-foot"><button type="button" data-signout>Sign out</button></div>' }); $("[data-dock]").closest(".ds-foot").remove(); $("#side").insertAdjacentHTML("afterbegin", `<a class="ds-brand" href="#overview"><img src="/assets/img/panel-logo.svg" alt="" width="42" height="42"><span>YourExaminer<small>${N.me.role === "admin" ? "Admin" : "Teacher panel"}</small></span></a>`); mark(); }
  function rail() { if (!bar) build(); ALL().forEach((k) => views[k].count && bar.count(k, counts[views[k].count] || 0)); }
  const mark = () => bar && bar.mark(route().v);
  N.refreshCounts = async () => {
    if (N.me.role !== "admin") return;
    try { counts = live ? { ...must(await db.rpc("admin_overview")), new_leads: (await db.from("leads").select("id", { count: "exact", head: true }).eq("status", "new")).count } : { new_leads: 2, pending_payments: P.payments.filter((p) => p.status === "pending").length, pending_teachers: P.applications.filter((a) => a.status === "pending").length }; } catch (e) {}
    rail();
  };
  $("#md").onclick = () => { const R = document.documentElement, go = () => { R.dataset.mode = R.dataset.mode === "light" ? "dark" : "light"; try { localStorage.setItem("nx-panel-mode", R.dataset.mode); } catch (e) {} }; document.startViewTransition && !matchMedia("(prefers-reduced-motion:reduce)").matches ? document.startViewTransition(go) : go(); };

  // ───────── router ─────────
  function route() {
    const [v, q] = location.hash.slice(1).split("?");
    return { v: views && views[v] ? v : "overview", params: Object.fromEntries(new URLSearchParams(q || "")) };
  }
  let token = 0;
  async function show() {
    const { v, params } = route(), my = ++token, was = $("#view"), el = was.cloneNode(false);
    was.replaceWith(el);   // a slow page still loading writes to the old element, never over the new one
    $("#viewTitle").textContent = views[v].title; document.title = `${views[v].title} · YourExaminer admin`; mark();
    el.innerHTML = `<div class="skel" style="height:96px"></div><div class="skel" style="height:320px"></div>`;
    try { await views[v].run(el, params); if (my !== token) return; }
    catch (e) { if (my === token) el.innerHTML = `<div class="note note-bad"><span><b>This page didn't load.</b> ${esc(e.message || "")} <button class="link" type="button" onclick="location.reload()">Reload</button></span></div>`; }
    el.focus({ preventScroll: true }); window.scrollTo(0, 0);
  }
  window.addEventListener("hashchange", () => { $("#bellPanel").hidden = true; if ($("#m").classList.contains("open")) N.close(); if (views) show(); });

  // ───────── bell ─────────
  let notes = [];
  async function bell() {
    notes = live ? (await db.from("notifications").select("id, title, body, link, created_at, read_at").order("created_at", { ascending: false }).limit(30)).data || [] : P.notifications;
    paintBell();
  }
  // what a notice is about decides its icon and which filter shows it
  const KIND = (n) => { const t = `${n.link || ""} ${n.title || ""}`.toLowerCase(); return /pay|slip|bill|invoice|plan/.test(t) ? ["card", "Money"] : /teach|appl/.test(t) ? ["people", "People"] : /lead|student|join|parent/.test(t) ? ["user", "People"] : /check|mark|report|review|answer/.test(t) ? ["check", "Marking"] : ["bell", "Other"]; };
  let bf = "All";
  function paintBell() {
    const un = notes.filter((n) => !n.read_at).length, G = ["All", ...["Money", "People", "Marking", "Other"].filter((g) => notes.some((n) => KIND(n)[1] === g))]; if (!G.includes(bf)) bf = "All";
    $("#bellN").hidden = !un; $("#bellN").textContent = un > 9 ? "9+" : un; $("#bell").setAttribute("aria-label", un ? `Notifications, ${un} new` : "Notifications"); $("#bell").classList.toggle("ring", !!un);
    $("#bellU").textContent = un ? `${un} new` : "All read"; $("#bellRead").hidden = !un; $("#bellF").hidden = G.length < 3; $("#bellF").innerHTML = G.map((g) => `<button type="button" data-g="${g}" aria-pressed="${g === bf}">${g}</button>`).join("");
    const L = notes.filter((n) => bf === "All" || KIND(n)[1] === bf), day = (n) => (new Date(n.created_at).toDateString() === new Date().toDateString() ? "Today" : "Earlier"); let was = "";
    $("#bellList").innerHTML = L.length ? L.map((n) => { const d = day(n), h = d === was ? "" : `<li class="bh">${(was = d)}</li>`; return `${h}<li class="bi${n.read_at ? "" : " un"}"><button type="button" data-link="${esc(n.link || "")}"><i>${SD.ic(KIND(n)[0])}</i><span><b>${esc(n.title)}</b>${n.body ? `<em>${esc(n.body)}</em>` : ""}<small>${esc(ago(n.created_at))}</small></span></button></li>`; }).join("") : `<li class="be"><i>${SD.ic("tick")}</i><b>You're all caught up.</b><small>New slips, leads and teachers land here.</small></li>`;
  }
  async function readAll() { const ids = notes.filter((n) => !n.read_at).map((n) => n.id); notes.forEach((n) => (n.read_at = n.read_at || new Date().toISOString())); if (live && ids.length) await db.from("notifications").update({ read_at: new Date().toISOString() }).in("id", ids); bell(); }
  $("#bell").addEventListener("click", (e) => { e.stopPropagation(); const p = $("#bellPanel"); p.hidden = !p.hidden; $("#bell").setAttribute("aria-expanded", !p.hidden); });
  $("#bellF").addEventListener("click", (e) => { const b = e.target.closest("[data-g]"); if (b) { e.stopPropagation(); bf = b.dataset.g; paintBell(); } });
  document.addEventListener("keydown", (e) => { if (e.key === "Escape" && !$("#bellPanel").hidden) { $("#bellPanel").hidden = true; $("#bell").focus(); } });
  document.addEventListener("click", (e) => { if (!e.target.closest("#bellPanel, #bell")) $("#bellPanel").hidden = true; });
  $("#bellRead").addEventListener("click", readAll);
  $("#bellList").addEventListener("click", (e) => { const li = e.target.closest("[data-link]"); if (li && li.dataset.link) { location.hash = li.dataset.link.replace(/^\/?#?/, ""); $("#bellPanel").hidden = true; readAll(); } });

  // ───────── boot ─────────
  async function boot() {
    const me = await whoAmI();
    if (!me) { $("#login").hidden = false; $("#shell").hidden = true; return; }
    const NOT = { student: ["This is a student account. Students use", "/portal", "the student portal"], parent: ["This is a parent account. Parents use", "/parent", "the parent page"] }[me.role];
    if (NOT || me.status !== "active") {
      $("#login").hidden = false; $("#shell").hidden = true;
      $("#lErr").innerHTML = NOT ? `${NOT[0]} <a class="link" href="${esc(N.C.STUDENT_SITE)}${NOT[1]}">${NOT[2]}</a>.` : "This account is paused. Contact YourExaminer.";
      $("#lErr").hidden = false; if (live) await db.auth.signOut(); return;
    }
    N.me = me;
    views = me.role === "admin" ? N.adminViews : N.teacherViews; groups = me.role === "admin" ? N.adminGroups : N.teacherGroups;
    $("#login").hidden = true; $("#shell").hidden = false;
    rail(); show(); bell(); N.refreshCounts();
    $("#md").setAttribute("aria-label", "Switch between light and dark"); if (live) db.channel("bell:" + me.id).on("postgres_changes", { event: "INSERT", schema: "public", table: "notifications", filter: "recipient_id=eq." + me.id }, (p) => { toast(p.new.title); bell(); N.refreshCounts(); }).subscribe();
  }
  boot();
})();
