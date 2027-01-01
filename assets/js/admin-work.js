/* Admin: Assignments (set work, see what came in, mark it) and Parents. */
(function () {
  const N = window.NX, { live, db, P, $, $$, esc, date, short, ago, btn, toast, modal, close, formHtml, onForm, table, pill, wa, must, fn } = N;
  const when = (d) => new Date(d).toLocaleString("en-GB", { weekday: "short", day: "numeric", month: "short", hour: "numeric", minute: "2-digit", hour12: true });
  const local = (d) => new Date(d - d.getTimezoneOffset() * 6e4).toISOString().slice(0, 16), lv = { O: "O Level", A: "A Level", Both: "O and A Level" };
  const forWho = (a) => a.student || (a.level ? `${lv[a.level]} students` : "Every student");

  // ───────── preview data ─────────
  const PW = () => P.work || (P.work = [
    { id: 2, title: "Electricity, 20 minutes", body: "Do questions 1 to 4. Show your working.", max_marks: 20, due_at: new Date(Date.now() + 2 * 864e5).toISOString(), level: "O", student: null, subject: "Physics", subject_code: "5054", for_n: 6, in_n: 2, wait_n: 1 },
    { id: 1, title: "One essay: causes of inflation", body: "", max_marks: 25, due_at: new Date(Date.now() - 864e5).toISOString(), level: "A", student: null, subject: "Economics", subject_code: "9708", for_n: 3, in_n: 3, wait_n: 0 }]);
  const PB = [{ student_id: "s-0001", name: "Ali Raza", code: "NX-10001", answer: "The current is the same at every point in a series circuit, so each lamp carries 0.4 A.", paths: [], submitted_at: new Date(Date.now() - 72e5).toISOString(), marks: null, feedback: "", late: false }, { student_id: "s-0002", name: "Sara Khan", code: "NX-10002", answer: "Resistance in parallel is less than the smallest resistor.", paths: [], submitted_at: new Date(Date.now() - 9e7).toISOString(), marks: 16, feedback: "Good method. Add the unit every time.", late: false }, { student_id: "s-0005", name: "Omar Farooq", code: "NX-10005", answer: null, paths: null, submitted_at: null, marks: null, feedback: null, late: null }];

  // ───────── assignments ─────────
  async function assignments(el, params) {
    el.innerHTML = `<div class="bar"><p class="muted">Set work here. It lands in the student's portal under Assignments, and their parent sees if it was handed in.</p><button class="btn btn-primary btn-sm" type="button" id="aN">Set work</button></div><div id="aT"></div>`;
    const subs = await N.subjectsList(); let rows = [];
    async function load() {
      rows = live ? must(await db.rpc("admin_work")) : PW();
      $("#aT", el).innerHTML = table([
        { h: "Work", v: (a) => `<div class="cell-main"><b>${esc(a.title)}</b><small>${a.subject ? `${esc(a.subject)} ${esc(a.subject_code)}, ` : ""}${a.max_marks} marks</small></div>` },
        { h: "For", v: (a) => esc(forWho(a)) },
        { h: "Due", v: (a) => `${esc(when(a.due_at))}${new Date(a.due_at) < new Date() ? '<br><small class="muted">past</small>' : ""}` },
        { h: "Handed in", v: (a) => `<span><b class="num">${a.in_n}</b> of ${Math.max(a.for_n, a.in_n)}</span>` },
        { h: "", cls: "acts-cell", v: (a) => `<div class="acts">${a.wait_n ? `<button class="btn btn-primary btn-sm" type="button" data-o="${a.id}">Mark ${a.wait_n}</button>` : `<button class="btn btn-line btn-sm" type="button" data-o="${a.id}">Open</button>`}<button class="btn btn-line btn-sm" type="button" data-e="${a.id}">Edit</button><button class="btn btn-ghost btn-sm" type="button" data-x="${a.id}">Delete</button></div>` }
      ], rows, "No work set yet. Press Set work to send the first one.");
    }
    const edit = (a, code) => {
      const to = code || (a && a.student_id) ? "one" : a && a.level ? a.level : "";
      modal(a ? "Edit this work" : "Set work", a ? forWho(a) : "Everyone it is for gets a notice straight away.", formHtml([
        { name: "title", label: "Title", value: a ? a.title : "", required: true, full: true, placeholder: "Electricity, past paper questions" },
        { name: "body", label: "What to do", type: "textarea", value: a ? a.body || "" : "", full: true, rows: 5, placeholder: "Write the questions here, or which paper to do." },
        ...(a ? [] : [{ name: "to", label: "Who is it for", type: "select", value: to, options: [["", "Every student"], ["O", "O Level students"], ["A", "A Level students"], ["one", "One student"]] }, { name: "code", label: "Student code", value: code || "", mono: true, placeholder: "NX-10001", hint: "only for one student" }]),
        { name: "subject_id", label: "Subject", type: "select", value: a ? a.subject_id || "" : "", options: [["", "No subject"], ...subs.map((s) => [s.id, `${s.level === "A" ? "A" : "O"} Level, ${s.name} ${s.code}`])] },
        { name: "max_marks", label: "Marks", type: "number", value: a ? a.max_marks : 10, min: 1, max: 200, required: true },
        { name: "due", label: "Due", type: "datetime-local", value: local(a ? new Date(a.due_at) : new Date(new Date(Date.now() + 3 * 864e5).setHours(20, 0, 0, 0))), required: true, full: true }], a ? "Save" : "Set this work"));
      onForm(async (d) => {
        const due = new Date(d.due), n = Math.round(+d.max_marks); if (!(n >= 1 && n <= 200)) throw new Error("Marks must be from 1 to 200."); if (isNaN(due)) throw new Error("Choose the day and time."); if (!a && due < new Date()) throw new Error("That time has already passed.");
        const row = { title: d.title.trim().slice(0, 140), body: d.body.trim().slice(0, 6000) || null, subject_id: +d.subject_id || null, max_marks: n, due_at: due.toISOString() };
        if (!a) { row.level = d.to === "O" || d.to === "A" ? d.to : null; row.student_id = null;
          if (d.to === "one") { const c = d.code.trim().toUpperCase(); if (!c) throw new Error("Type the student's code. It is on the Students page."); const L = live ? must(await db.rpc("admin_students", { p_q: c, p_limit: 20 })) : P.students, s = L.find((x) => (x.code || "").toUpperCase() === c); if (!s) throw new Error("No student has that code."); row.student_id = s.id; row._n = s.name; } }
        const who = row._n; delete row._n;
        if (live) must(await (a ? db.from("assignments").update(row).eq("id", a.id).select("id") : db.from("assignments").insert(row).select("id"))); else if (a) Object.assign(a, row); else PW().unshift({ ...row, id: Date.now(), student: who || null, subject: (subs.find((s) => s.id === row.subject_id) || {}).name, subject_code: (subs.find((s) => s.id === row.subject_id) || {}).code, for_n: who ? 1 : 9, in_n: 0, wait_n: 0 });
        toast(a ? "Saved." : "Work set. They have been told."); load();
      });
      const t = $("#f_to"), c = $("#f_code"); if (t && c) { const f = c.closest(".field"), sh = () => (f.hidden = t.value !== "one"); t.addEventListener("change", sh); sh(); }
    };
    $("#aN", el).onclick = () => edit(null);
    $("#aT", el).onclick = async (e) => {
      const d = e.target.dataset, a = rows.find((x) => x.id === +(d.o || d.e || d.x)); if (!a) return;
      if (d.e) return edit(a);
      if (d.o) return board(a, load);
      modal("Delete this work?", a.title, `<p>${a.in_n ? `${a.in_n} handed-in answer${a.in_n > 1 ? "s" : ""} and the marks go with it. ` : ""}This can't be undone.</p><div class="row" style="margin-top:18px"><button class="btn btn-primary" type="button" id="delY">Delete it</button><button class="btn btn-line" type="button" data-close>Keep it</button></div>`);
      $("#delY").onclick = async (ev) => { btn(ev.target, "loading"); try { if (live) must(await db.from("assignments").delete().eq("id", a.id)); else P.work = PW().filter((x) => x.id !== a.id); close(); toast("Deleted."); load(); N.refreshCounts(); } catch (er) { btn(ev.target, "error", 1500); toast(er.message); } };
    };
    await load(); if (params && params.student) edit(null, params.student);
  }

  // everyone the work is for: what came in, and a place to mark it
  async function board(a, after) {
    const L = live ? must(await db.rpc("assignment_board", { p_assignment: a.id })) : PB, inn = L.filter((s) => s.submitted_at), out = L.filter((s) => !s.submitted_at), all = inn.flatMap((s) => s.paths || []), url = {};
    if (live && all.length) { const { data } = await db.storage.from("answers").createSignedUrls(all, 7200); (data || []).forEach((d) => (url[d.path] = d.signedUrl)); }
    const files = (s) => (s.paths || []).length ? `<div class="mp-pg">${s.paths.map((p, i) => !url[p] ? "" : /\.pdf$/i.test(p) ? `<a class="btn btn-line btn-sm" target="_blank" rel="noopener" href="${esc(url[p])}">Open the PDF</a>` : `<a target="_blank" rel="noopener" href="${esc(url[p])}"><img src="${esc(url[p])}" alt="Page ${i + 1}" loading="lazy"></a>`).join("")}</div>` : "";
    const body = modal(a.title, `${forWho(a)}, due ${when(a.due_at)}`, `${a.body ? `<section class="mp"><h3>What you set</h3><p>${esc(a.body)}</p></section>` : ""}
      ${inn.map((s) => `<section class="mp"><h3>${esc(s.name)} <small class="muted">${esc(ago(s.submitted_at))}${s.late ? ", late" : ""}</small></h3>${s.answer ? `<p>${esc(s.answer)}</p>` : ""}${files(s)}
        <form class="wm" data-s="${esc(s.student_id)}"><div class="field"><label for="w${esc(s.student_id)}">Mark, out of ${a.max_marks}</label><input class="input num" id="w${esc(s.student_id)}" name="m" type="number" step="0.5" min="0" max="${a.max_marks}" value="${s.marks == null ? "" : +s.marks}"></div><div class="field"><label for="c${esc(s.student_id)}">Comment</label><input class="input" id="c${esc(s.student_id)}" name="c" maxlength="2000" value="${esc(s.feedback || "")}"></div><button class="btn ${s.marks == null ? "btn-primary" : "btn-line"}" type="submit">${s.marks == null ? "Send mark" : "Change mark"}</button></form></section>`).join("") || '<div class="empty">Nothing handed in yet.</div>'}
      ${out.length ? `<section class="mp"><h3>Not in yet</h3><p>${out.map((s) => esc(s.name || s.code)).join(", ")}</p></section>` : ""}`, { wide: true });
    body.onsubmit = async (e) => { e.preventDefault(); const f = e.target, b = f.querySelector("button"), m = f.m.value === "" ? NaN : +f.m.value; if (!(m >= 0 && m <= a.max_marks)) { toast(`Type a mark from 0 to ${a.max_marks}.`); f.m.focus(); return; }
      btn(b, "loading"); try { if (live) must(await db.rpc("mark_work", { p_assignment: a.id, p_student: f.dataset.s, p_marks: m, p_feedback: f.c.value })); else { const s = L.find((x) => x.student_id === f.dataset.s); if (s.marks == null) a.wait_n = Math.max(0, a.wait_n - 1); s.marks = m; s.feedback = f.c.value; } btn(b, null); b.textContent = "Change mark"; b.className = "btn btn-line"; toast("Mark sent. The student has been told."); after(); N.refreshCounts(); } catch (er) { btn(b, "error", 1500); toast(er.message); } };
  }

  // ───────── parents ─────────
  const PP = () => P.parents || (P.parents = [{ id: "p-1", name: "Mrs Raza", email: "parent1@example.com", phone: "+92 300 7654321", status: "active", created_at: new Date(Date.now() - 2 * 864e5).toISOString(), children: [{ name: "Ali Raza", code: "NX-10001", level: "A" }] }, { id: "p-2", name: "Mr Khan", email: "parent2@example.com", phone: "+92 321 7654321", status: "active", created_at: new Date(Date.now() - 9 * 864e5).toISOString(), children: [] }]);
  async function parents(el) {
    el.innerHTML = `<div class="bar"><input class="input" id="pq" type="search" placeholder="Search a parent or a child" aria-label="Search a parent or a child"><span class="muted" id="pc"></span></div><div id="pT"></div>`;
    let all = [], rows = [];
    const paint = () => { const q = $("#pq", el).value.trim().toLowerCase(); rows = all.filter((p) => !q || [p.name, p.email, p.phone, ...p.children.flatMap((c) => [c.name, c.code])].join(" ").toLowerCase().includes(q)); $("#pc", el).textContent = `${rows.length} shown`;
      $("#pT", el).innerHTML = table([
        { h: "Parent", v: (p) => `<div class="cell-main"><b>${esc(p.name || "No name")}</b><small>${esc(p.email)}</small></div>` }, { h: "WhatsApp", v: (p) => `<span class="num">${esc(p.phone || "—")}</span>` },
        { h: "Children", v: (p) => p.children.length ? p.children.map((c) => `${esc(c.name)} <small class="mono muted">${esc(c.code)}</small>`).join("<br>") : '<span class="muted">None connected</span>' }, { h: "Joined", v: (p) => esc(short(p.created_at)) },
        { h: "", cls: "acts-cell", v: (p) => `<div class="acts">${p.status !== "active" ? pill("suspended") : ""}<button class="btn btn-line btn-sm" type="button" data-p="${esc(p.id)}">Manage</button></div>` }
      ], rows, q ? "No parents match." : "No parents yet. They show up here the moment they sign up."); };
    const load = async () => { all = live ? must(await db.rpc("admin_parents")) : PP(); paint(); };
    $("#pq", el).oninput = paint;
    $("#pT", el).onclick = (e) => { const p = rows.find((x) => x.id === e.target.dataset.p); if (!p) return;
      const body = modal(p.name || "Parent", `${p.email}, ${p.phone || "no phone"}`, `<div class="stack"><div>${p.children.length ? p.children.map((c) => `<div class="plc"><div class="cell-main"><b>${esc(c.name)}</b><small>${esc(c.code)}, ${esc(lv[c.level] || c.level || "")}</small></div><a class="btn btn-line btn-sm" href="#students?q=${encodeURIComponent(c.code)}">Open</a></div>`).join("") : '<p class="muted">No child connected. They need the parent code from their child\'s portal, under Parents.</p>'}</div>
        <div class="row">${p.phone ? `<a class="btn btn-primary btn-sm" target="_blank" rel="noopener" href="${esc(wa(p.phone, `Hello ${(p.name || "").split(" ")[0]}, this is YourExaminer. `))}">WhatsApp</a>` : ""}<button class="btn btn-line btn-sm" type="button" id="prp">Reset password</button><button class="btn btn-ghost btn-sm" type="button" id="psu">${p.status === "active" ? "Suspend account" : "Re-activate account"}</button></div><div id="pout"></div></div>`);
      body.querySelector("#prp").onclick = async (ev) => { btn(ev.target, "loading"); try { const r = await fn("reset_password", { user_id: p.id }); btn(ev.target, null); body.querySelector("#pout").innerHTML = N.credBox({ Email: p.email, "New password": r.password }, p.phone, `Your YourExaminer password was reset.\nEmail: ${p.email}\nPassword: ${r.password}\nSign in: ${N.C.STUDENT_SITE}/parent`); } catch (er) { btn(ev.target, "error", 1500); toast(er.message); } };
      body.querySelector("#psu").onclick = async (ev) => { const st = p.status === "active" ? "suspended" : "active"; btn(ev.target, "loading"); try { await fn("set_status", { user_id: p.id, status: st }); p.status = st; close(); toast(st === "suspended" ? "Account suspended." : "Account active again."); load(); } catch (er) { btn(ev.target, "error", 1500); toast(er.message); } }; };
    await load();
  }

  Object.assign(N.adminViews, { assignments: { title: "Assignments", run: assignments, count: "work_to_mark" }, parents: { title: "Parents", run: parents } });
})();
