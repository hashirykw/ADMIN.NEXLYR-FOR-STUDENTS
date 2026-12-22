// Theme switch and themed dropdowns for the inner pages. The native <select> stays in the form and stays in sync.
(function () {
  const root = document.documentElement, m = document.getElementById("mode");
  if (m) m.onclick = () => { const v = root.dataset.mode === "dark" ? "light" : "dark"; root.dataset.mode = v; try { localStorage.setItem("nx-mode", v); } catch (e) {} };
  let open = null, n = 0; const shut = (f) => { if (!open) return; const o = open; open = null; o.menu.remove(); o.btn.setAttribute("aria-expanded", "false"); if (f) o.btn.focus(); };
  document.addEventListener("pointerdown", (e) => { if (open && !open.box.contains(e.target)) shut(); });
  function dress(s) {
    if (s.dataset.nsel) return; s.dataset.nsel = ++n; const box = document.createElement("div"), btn = document.createElement("button"); box.className = "nsel"; btn.type = "button"; btn.setAttribute("aria-haspopup", "listbox"); btn.setAttribute("aria-expanded", "false");
    btn.innerHTML = '<span></span><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M6 9l6 6 6-6"/></svg>'; s.before(box); box.append(s, btn); s.tabIndex = -1; s.setAttribute("aria-hidden", "true");
    const lab = s.id && document.querySelector(`label[for="${s.id}"]`), name = () => (lab ? lab.textContent.trim() : ""), cap = () => { const o = s.options[s.selectedIndex]; btn.firstChild.textContent = o ? o.text : ""; btn.setAttribute("aria-label", (name() ? name() + ": " : "") + (o ? o.text : "")); btn.disabled = s.disabled; };
    if (lab) lab.addEventListener("click", (e) => { e.preventDefault(); btn.focus(); }); s.addEventListener("focus", () => btn.focus());
    const d = Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, "value"); Object.defineProperty(s, "value", { configurable: true, get() { return d.get.call(s); }, set(v) { d.set.call(s, v); cap(); } });
    s.addEventListener("change", cap); new MutationObserver(cap).observe(s, { childList: true, attributes: true, attributeFilter: ["disabled"] }); if (s.form) s.form.addEventListener("reset", () => setTimeout(cap)); cap();
    const show = () => {
      shut(); const menu = document.createElement("div"); menu.className = "nsel-m"; const L = [...s.options].map((o, i) => ({ t: o.text, i })), find = L.length > 9; let list = L, at = Math.max(0, s.selectedIndex);
      menu.innerHTML = (find ? '<input type="search" placeholder="Search" aria-label="Search the list" autocomplete="off">' : "") + `<ul role="listbox" tabindex="-1" id="nl${n}"></ul>`; const ul = menu.querySelector("ul"), q = menu.querySelector("input");
      const draw = () => { ul.innerHTML = ""; list.forEach((x, k) => { const li = document.createElement("li"); li.setAttribute("role", "option"); li.setAttribute("aria-selected", x.i === s.selectedIndex); li.textContent = x.t; li.className = k === at ? "at" : ""; li.onpointermove = () => { if (at !== k) { at = k; [...ul.children].forEach((c, j) => c.classList.toggle("at", j === k)); } }; li.onclick = () => pick(k); ul.append(li); }); if (!list.length) ul.innerHTML = "<li>Nothing matches</li>"; const c = ul.children[at]; if (c) c.scrollIntoView({ block: "nearest" }); };
      const pick = (k) => { if (!list[k]) return; s.selectedIndex = list[k].i; shut(true); s.dispatchEvent(new Event("input", { bubbles: true })); s.dispatchEvent(new Event("change", { bubbles: true })); };
      box.append(menu); btn.setAttribute("aria-expanded", "true"); open = { box, btn, menu }; draw(); const r = btn.getBoundingClientRect(); if (innerHeight - r.bottom < 340 && r.top > 380) menu.classList.add("up");
      if (q) { q.oninput = (e) => { e.stopPropagation(); const v = q.value.trim().toLowerCase(); list = L.filter((x) => x.t.toLowerCase().includes(v)); at = 0; draw(); }; if (matchMedia("(hover:hover)").matches) q.focus(); else ul.focus({ preventScroll: true }); } else ul.focus({ preventScroll: true });
      menu.onkeydown = (e) => { if (e.key === "Escape" || e.key === "Tab") { if (e.key === "Escape") { e.preventDefault(); e.stopPropagation(); } return shut(true); } if (e.key === "Enter") { e.preventDefault(); return pick(at); } if (!/Arrow(Up|Down)|Home|End/.test(e.key)) return; e.preventDefault(); at = e.key === "Home" ? 0 : e.key === "End" ? list.length - 1 : Math.min(list.length - 1, Math.max(0, at + (e.key === "ArrowDown" ? 1 : -1))); draw(); };
    };
    btn.onclick = () => (open && open.btn === btn ? shut(true) : show()); btn.onkeydown = (e) => { if (/Arrow(Up|Down)/.test(e.key)) { e.preventDefault(); show(); } };
  }
  const all = () => document.querySelectorAll("select.select").forEach(dress); all(); new MutationObserver(all).observe(document.body, { childList: true, subtree: true });
})();
