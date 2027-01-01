/* Students, "Free accounts": pick some of them and email an offer. Sends five at a time through /fn/approve; the price is kept on
   each student's sign-in record, so their portal and their slip show the same amount (see supabase/functions/approve). */
(function () {
  const N = window.NX;
  const { live, db, D, $, esc, date, short, rs, btn, toast, modal, must } = N;
  // why a free student can't get an offer now, or "" when they can
  const WHY = { said_no: "said no to offers", unconfirmed: "email not confirmed", closed: "account not open", just_sent: "offer sent today", paid: "has a plan now", failed: "email didn't go" };
  function why(s) {
    const S = N.sent || {}, o = (S.offers || {})[s.id];
    return s.status !== "active" || N.noLogin[s.id] === "waiting" ? "closed" : (S.no || []).includes(s.id) ? "said_no" : N.unconf[s.id] ? "unconfirmed" : o && Date.parse(o.at) > Date.now() - 864e5 ? "just_sent" : "";
  }
  const tag = (s) => { const o = ((N.sent || {}).offers || {})[s.id], w = why(s); return (w ? N.pill(w === "said_no" ? "rejected" : "pending", WHY[w]) : "") + (o && w !== "just_sent" ? N.pill("active", `offer sent ${short(o.at)}`) : ""); };
  const many = (n) => `${n} student${n === 1 ? "" : "s"}`;

  async function open(list, done) {
    const plans = (live ? must(await db.from("plans").select("*").eq("audience", "student").eq("active", true).order("sort")) : D.plans.filter((p) => p.audience === "student")).filter((p) => p.price_pkr > 0);
    const left = (N.sent || {}).left, iso = (n) => new Date(Date.now() + 18e6 + n * 864e5).toISOString().slice(0, 10);
    const body = modal("Send an offer", `${many(list.length)} on the free account. ${left} offer emails left today.`, `
      <form class="form" id="of" novalidate>
        <div class="field"><label for="ofP">Plan</label><select class="select" id="ofP">${plans.map((p) => `<option value="${esc(p.id)}">${esc(p.name)}, ${esc(rs(p.price_pkr))}${p.whole_period ? " once" : " a month"}</option>`).join("")}</select></div>
        <div class="grid-2"><div class="field"><label for="ofO">Amount off (Rs)</label><input class="input" id="ofO" type="number" inputmode="numeric" min="0" step="50" value="0"></div>
        <div class="field"><label for="ofR">They pay (Rs)</label><input class="input" id="ofR" type="number" inputmode="numeric" min="100" step="50"></div></div>
        <div class="field"><label for="ofU">Open until</label><input class="input" id="ofU" type="date" min="${iso(0)}" max="${iso(89)}" value="${iso(7)}"></div>
        <div class="field"><label for="ofN">Your message <small>(optional)</small></label><textarea class="textarea" id="ofN" rows="3" maxlength="600" placeholder="Left empty, we write one line for you."></textarea></div>
        <p class="hint" id="ofH"></p>
        <h3>The email</h3><div class="of-m" id="ofV"></div>
        <p class="note note-bad" id="ofE" hidden></p>
        <button class="btn btn-primary" type="submit">Send to ${many(list.length)}</button>
      </form>`, { wide: true });
    const q = (x) => body.querySelector(x), plan = () => plans.find((p) => p.id === q("#ofP").value), first = (list[0].name || "").split(" ")[0];
    const paint = () => {
      const p = plan(), price = +q("#ofR").value, less = price < p.price_pkr, until = q("#ofU").value ? date(q("#ofU").value + "T12:00:00") : "", note = q("#ofN").value.trim();
      q("#ofH").textContent = less ? `The lower price counts ${p.whole_period ? "once" : "for the first month only"}, until ${until}. After that it is ${rs(p.price_pkr)}${p.whole_period ? "" : " a month"}.` : "No amount off: the email shows the normal price.";
      q("#ofV").innerHTML = `<small>Subject: ${esc(less ? `${p.name} for ${rs(price)}, until ${until}` : `More papers with ${p.name}`)}</small><b>${esc(less ? `${p.name} for ${rs(price)}.` : `More papers with ${p.name}.`)}</b><p>Hi ${esc(first)},</p><p>${esc(note || `You have a free account with us. Here is what ${p.name} gives you.`).replace(/\n/g, "<br>")}</p>
        <p><b>Price:</b> ${esc(less ? `${rs(price)}${p.whole_period ? "" : " for your first month"}, instead of ${rs(p.price_pkr)}` : `${rs(p.price_pkr)}${p.whole_period ? " once" : " a month"}`)}</p><ul>${(p.features || []).slice(0, 4).map((f) => `<li>${esc(f)}</li>`).join("")}</ul><small>A button to their portal, and a "Stop these emails" link, come at the end.</small>`;
    };
    const fromOff = () => { q("#ofR").value = plan().price_pkr - Math.max(0, +q("#ofO").value || 0); paint(); };
    q("#ofP").onchange = fromOff; q("#ofO").oninput = fromOff; q("#ofR").oninput = () => { q("#ofO").value = Math.max(0, plan().price_pkr - (+q("#ofR").value || 0)); paint(); }; q("#ofU").onchange = paint; q("#ofN").oninput = paint; fromOff();
    q("#of").onsubmit = async (e) => {
      e.preventDefault(); const p = plan(), price = Math.round(+q("#ofR").value), until = q("#ofU").value, bad = (t) => { q("#ofE").textContent = t; q("#ofE").hidden = !t; };
      if (!(price >= 100 && price <= p.price_pkr)) return bad(`The price has to be between Rs 100 and ${rs(p.price_pkr)}.`);
      if (!(until >= iso(0) && until <= iso(89))) return bad("Choose a date in the next three months.");
      if (list.length > left) return bad(`Only ${left} offer emails are left today. Pick fewer students, or send the rest tomorrow.`);
      bad(""); const b = q("#of [type=submit]"), got = {}; btn(b, "loading"); q("#of").querySelectorAll("input,select,textarea").forEach((x) => (x.disabled = true)); let stop = "";
      const say = () => `${Object.values(got).filter((x) => x === "sent").length} of ${list.length} sent. Keep this page open.`; q("#ofH").textContent = say();
      for (let i = 0; i < list.length && !stop; i += 5) {
        const ids = list.slice(i, i + 5).map((s) => s.id);
        try { const r = await N.fn("offer", { ids, plan: p.id, price, until, note: q("#ofN").value.trim() }); Object.assign(got, r.results); N.sent.left = r.left; q("#ofH").textContent = say(); } catch (er) { stop = er.message; }
      }
      const sent = Object.values(got).filter((x) => x === "sent").length, rest = list.filter((s) => got[s.id] !== "sent");
      toast(`Offer sent to ${many(sent)}.`);
      if (q("#of")) body.innerHTML = `<div class="stack"><p class="note ${sent ? "" : "note-bad"}"><span><b>Sent to ${many(sent)}.</b> ${sent ? "Their portal shows the offer now, and the slip they send will carry this price." : ""}</span></p>${stop ? `<p class="note note-bad">${esc(stop)}</p>` : ""}${rest.length ? `<h3>Not sent</h3><div class="of-l">${rest.map((s) => `<div class="cell-main"><b>${esc(s.name)}</b><small>${esc(WHY[got[s.id]] || "not tried")}</small></div>`).join("")}</div>` : ""}</div>`;
      done();
    };
  }
  N.offers = { why, tag, open };
})();
