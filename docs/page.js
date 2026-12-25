
const $ = (q, from = document) => from.querySelector(q);
const calm = matchMedia("(prefers-reduced-motion: reduce)");
const seconds = () => performance.now() / 1000;
const pointer = { x: innerWidth / 2, y: innerHeight, moved: false };
addEventListener("pointermove", (e) => { pointer.x = e.clientX; pointer.y = e.clientY; pointer.moved = true; }, { passive: true });

/** Draws `paint` on a canvas for as long as it can be seen. */
function scene(canvas, paint) {
  const ctx = canvas.getContext("2d");
  let running = false, seen = false;
  const frame = () => {
    if (!seen) { running = false; return; }
    const dpr = Math.min(devicePixelRatio || 1, 2), w = canvas.clientWidth, h = canvas.clientHeight;
    if (canvas.width !== Math.round(w * dpr) || canvas.height !== Math.round(h * dpr)) { canvas.width = Math.round(w * dpr); canvas.height = Math.round(h * dpr); }
    ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    ctx.clearRect(0, 0, w, h);
    paint(ctx, w, h, seconds());
    requestAnimationFrame(frame);
  };
  new IntersectionObserver(([e]) => { seen = e.isIntersecting; if (seen && !running) { running = true; requestAnimationFrame(frame); } }).observe(canvas);
}
/** Follows a target like a spring, a step at a time. */
class Follow {
  constructor(value = 0, stiff = 170, damp = 14) { Object.assign(this, { value, stiff, damp, to: value, speed: 0, at: seconds() }); }
  step(now) {
    let left = Math.min(0.05, now - this.at); this.at = now;
    if (calm.matches) { this.speed = 0; return (this.value = this.to); }
    for (; left > 0; left -= 0.008) { const dt = Math.min(left, 0.008); this.speed += ((this.to - this.value) * this.stiff - this.speed * this.damp) * dt; this.value += this.speed * dt; }
    return this.value;
  }
}
function lookAt(canvas, x, y) {
  const r = canvas.getBoundingClientRect(), dx = pointer.x - r.left - x, dy = pointer.y - r.top - y, d = Math.hypot(dx, dy) || 1, far = Math.min(1, d / 160);
  return { x: (dx / d) * far, y: (dy / d) * far };
}

// MARK: His belly, where every eaten link ends up

const links = [
  ["instagram.com/reel/gnocchi", "Recipes", "Garlic butter gnocchi in one pan"],
  ["x.com/i/status/18460", "Design", "A field guide to variable fonts"],
  ["x.com/i/status/20713", "AI", "What small models are surprisingly good at"],
  ["instagram.com/p/hips", "Fitness", "Ten minute hip mobility for desk days"],
  ["x.com/i/status/21150", "Design", "Icons that still work at 12 pixels"],
  ["instagram.com/reel/dal", "Recipes", "Weeknight dal with crispy garlic"],
  ["instagram.com/p/runs", "Fitness", "Your first 5K, one week at a time"],
  ["x.com/i/status/21988", "AI", "Reading a research paper in three passes"],
];
let next = 0;
const serve = () => links[next++ % links.length];
const eaten = new Map(); // address to section
const pockets = new Map(), pocketsEl = $(".pockets");

function tilt() { return `${(Math.random() * 5 - 2.5).toFixed(1)}deg`; }
function pocket(name, fresh) {
  const el = document.createElement("div"), h = document.createElement("h3"), ul = document.createElement("ul");
  el.className = fresh ? "pocket new" : "pocket"; h.textContent = name; el.append(h, ul);
  pocketsEl.insertBefore(el, $(".pocket.add"));
  pockets.set(name, ul);
}
// Links he ate further up wait until his belly is in view, so they are seen landing.
const falling = [];
let bellySeen = false, dropping = 0;
function dropNext() {
  dropping = 0;
  if (!bellySeen || !falling.length) return;
  swallow(...falling.shift());
  dropping = setTimeout(dropNext, 220);
}
new IntersectionObserver(([e]) => { bellySeen = e.isIntersecting; if (bellySeen && !dropping) dropping = setTimeout(dropNext, 250); }, { threshold: 0.6 }).observe(pocketsEl);
function land(section, title) { falling.push([section, title]); if (bellySeen && !dropping) dropNext(); }

function swallow(section, title, fresh = true) {
  const li = document.createElement("li"), ul = pockets.get(section);
  li.textContent = title; li.style.setProperty("--tilt", tilt()); if (fresh) li.className = "new";
  ul.prepend(li);
  while (ul.children.length > 4) ul.lastChild.remove();
}
const add = document.createElement("form");
add.className = "pocket add";
add.innerHTML = '<input aria-label="Add a section" placeholder="+ Add yours" maxlength="24" autocomplete="off">';
pocketsEl.append(add);
add.addEventListener("submit", (e) => {
  e.preventDefault();
  const input = $("input", add), name = input.value.trim();
  if (name && ![...pockets.keys()].some((k) => k.toLowerCase() === name.toLowerCase())) pocket(name, true);
  input.value = ""; 
});
for (const name of ["Design", "AI", "Recipes", "Fitness"]) pocket(name);
const before = { Design: ["A calmer way to pick colours", "Spacing, explained with bricks"], AI: ["Prompts you can test", "What a context window is", "Agents without the hype"], Recipes: ["No-knead bread", "Lemon pasta, ten minutes"], Fitness: ["Stretches for a long flight", "Better sleep, no gadgets"] };
for (const [name, titles] of Object.entries(before)) for (const title of titles) swallow(name, title, false);

// MARK: Hero

const hero = $(".hero"), stage = $(".stage"), strips = $(".strips"), bubble = $(".bubble");
const ink = document.createElement("canvas").getContext("2d");
let meal = null, chewed = null, hungry = new Follow(0, 220, 18), nudge = new Follow(0, 260, 9), saying = 0;

const small = () => hero.clientWidth <= 820;
function sizes() {
  const w = hero.clientWidth, h = hero.clientHeight, big = small() ? 3.4 : 2.75;
  const him = small() ? Math.min(w / 88, h / 178) : Math.min(w / 215, h / 128, 8.8);
  // He hangs from the top of the window itself.
  return { w, h, big, him, unit: him / big, edge: 2 * him };
}

// The letters of the headline get out of his way.
const glyphs = [];
for (const word of document.querySelectorAll("h1 b")) {
  const text = word.textContent; word.textContent = "";
  for (const ch of text) { const i = document.createElement("i"); i.textContent = ch; word.append(i); glyphs.push({ el: i, x: new Follow(0, 190, 13), y: new Follow(0, 190, 13), r: new Follow(0, 190, 13) }); }
}
function measure() {
  document.documentElement.style.setProperty("--strip", `${(sizes().unit * 25).toFixed(1)}px`);
  const top = hero.getBoundingClientRect();
  for (const g of glyphs) { const t = g.el.style.transform; g.el.style.transform = ""; const r = g.el.getBoundingClientRect(); g.cx = r.left + r.width / 2 - top.left; g.cy = r.top + r.height / 2 - top.top; g.el.style.transform = t; }
}

// Links that reach the top of the window don't slide out of it. They fold up like paper against the edge, then pop away.
// Drawn on their own fixed layer, so nothing else on the page moves.
const crushed = new Map(), crush = document.createElement("canvas"), crushInk = crush.getContext("2d");
crush.className = "crush"; crush.setAttribute("aria-hidden", "true"); crush.style.display = "none"; hero.append(crush);

/** The strip as a ribbon, pressed into folds. `fold` runs from 0, flat, to 1. Its top is at 0. */
function folded(length, tilt, fold) {
  const press = clamp(fold / 0.75, -0.15, 1.1), bend = 1.12 * press, bits = [], r = (HEIGHT / 2) * (1 - 0.3 * press);
  const cap = (v) => (v >= 9 ? 1 : Math.sqrt(Math.max(0, 1 - (1 - v / 9) ** 2)) * 0.72 + 0.28), turns = Math.max(2, Math.round(length / 62));
  let x = 0, y = 0;
  for (let d = 0; d <= length; d++) {
    const angle = tilt * (1 - clamp(press * 2)) + bend * Math.cos((d / length) * turns * 2 * Math.PI);
    bits.push({ x, y, angle, half: r * Math.min(cap(d), cap(length - d)) });
    x += Math.cos(angle); y += Math.sin(angle);
  }
  const top = Math.min(...bits.map((b) => b.y - Math.cos(b.angle) * b.half)), low = Math.max(...bits.map((b) => b.y + Math.cos(b.angle) * b.half));
  return { bits: bits.map((b) => ({ ...b, x: b.x - x / 2, y: b.y - top })), tall: low - top };
}
// He hangs from the window, not the page. Scrolling pulls him down by his arms until his grip goes and he drops into the mouth below.
const cling = { pull: new Follow(0, 170, 13), off: new Follow(0, 130, 15), on: true, fell: -10, shown: false };
const scrolled = () => Math.max(0, -hero.getBoundingClientRect().top);
const reach = () => Math.min(innerHeight, hero.clientHeight) * (small() ? 0.17 : 0.36); // How far the page moves before his grip goes.
const arm = () => (small() ? 4 : 13); // How far his arms stretch.
const fallen = (now) => innerHeight * 2.6 * (now - cling.fell) ** 2;
/** Keeps track of him while the page moves. True when he has to be drawn on the window's layer. */
function hold(now, s) {
  if (calm.matches || meal) return false;
  if (cling.on && s > reach()) { cling.on = false; cling.fell = now; }
  else if (!cling.on && s < reach() * 0.85) { cling.on = true; cling.off.value = Math.min(fallen(now), innerHeight); cling.off.speed = 0; cling.off.at = now; }
  cling.pull.to = cling.on ? clamp(s / reach()) : 1;
  const u = cling.pull.step(now), off = cling.off.step(now);
  if (!cling.on) return fallen(now) < innerHeight * 1.1;
  return s > 0.5 || Math.abs(u) > 0.004 || Math.abs(off) > 0.5;
}
function drawClinging(ctx, w, now) {
  const { him, edge } = sizes(), u = cling.pull.value, mouth = hungry.step(now), kick = nudge.step(now), t = cling.on ? 0 : now - cling.fell;
  const drop = cling.on ? cling.off.value : fallen(now), snap = clamp(t / 0.12), hang = Math.max(-1, arm() * u) * (1 - 0.6 * snap);
  // One paw goes first.
  const lost = ease((u - 0.68) / 0.16), sway = lost * (1 - snap) * (0.3 + 0.08 * Math.sin(now * 9)) + snap * 0.25 * Math.sin(t * 9), panic = Math.max(ease((u - 0.45) / 0.4), snap);
  const eyes = pointer.moved && panic < 0.1 ? lookAt(crush, w / 2, edge + 15 * him) : { x: 0.5 * (1 - panic), y: 0.9 - 1.9 * panic };
  const paws = [-1, 1].map((side) => {
    const free = side > 0 ? Math.max(lost, snap) : snap, wave = Math.sin(now * 17 + side) * 3;
    return { side, x: side * (31 + 8 * free), y: free * (hang + 15 - 21 * snap + wave), turn: side * 0.5 * free * (1 - 1.6 * snap) };
  });
  ctx.save(); ctx.translate(w / 2, edge + drop); ctx.scale(him, him); ctx.lineCap = "round";
  const thick = clamp(u * 7) * (8 - 2.4 * u);
  if (thick > 0.3) for (const p of paws) {
    ctx.beginPath(); ctx.moveTo(p.x, p.y + 3); ctx.quadraticCurveTo(p.x - p.side * 2, (p.y + hang + 8) / 2 + 2, p.side * 17, hang + 9);
    ctx.strokeStyle = color.ink; ctx.lineWidth = thick + 3.4 * clamp(u * 7); ctx.stroke(); ctx.strokeStyle = color.mint; ctx.lineWidth = thick; ctx.stroke();
  }
  ctx.save(); ctx.translate(0, hang);
  drawHanging(ctx, { time: now, look: eyes, active: mouth > 0.5, mouth: 0.1 + Math.max(clamp(mouth, 0, 1.2) * 0.6, panic * 0.75), squash: -0.13 * u * (1 - 0.4 * snap) - 0.08 * snap, swing: kick * 0.35 + sway, wag: -kick * 1.4 + Math.sin(now * 2.2) * 0.06 - 0.35 * snap });
  ctx.restore();
  for (const p of paws) {
    ctx.save(); ctx.translate(p.x, p.y); ctx.rotate(-p.turn);
    round(ctx, -6.5, -4, 13, 14.5, 5.5, color.mint, 1.8);
    ctx.strokeStyle = color.ink; ctx.lineWidth = 1.2;
    for (const i of [-2, 2]) { ctx.beginPath(); ctx.moveTo(i, 6.6); ctx.lineTo(i, 9.4); ctx.stroke(); }
    ctx.restore();
  }
  ctx.restore();
}
function crushLoop() {
  requestAnimationFrame(crushLoop);
  const page = hero.getBoundingClientRect(), now = seconds(), { unit } = sizes(), jobs = [];
  if (page.bottom > 0 && !calm.matches) {
    const plate = strips.offsetParent.getBoundingClientRect();
    for (const [el, c] of crushed) {
      const w = el.offsetWidth, h = el.offsetHeight, reach = (w / 2) * Math.abs(Math.sin(c.tilt)) + (h / 2) * Math.cos(c.tilt);
      const top = plate.top + el.offsetTop + h / 2 - reach, to = c.held ? 0 : clamp(-top / (h * 1.35));
      // One that arrives while out of sight starts out already gone.
      if (c.fold.value < 0) { c.fold.value = to; c.fold.at = now; }
      const was = c.fold.value; c.fold.to = to;
      const fold = Math.max(0, c.fold.step(now) + (to ? 0 : 1e-9)), on = !c.held && (to > 0 || fold > 0.012);
      if (was < 0.86 && fold >= 0.86) c.popped = now;
      el.classList.toggle("caught", on);
      const age = now - c.popped, x = plate.left + el.offsetLeft + w / 2;
      if (on && (fold < 1 || age < 0.3)) jobs.push({ c, x, top: Math.max(0, top), fold, age });
    }
  }
  // Finishes his meal even when the first screen is out of view.
  if (meal && now - meal.began >= meal.plan.end) done(meal);
  cling.shown = hold(now, Math.max(0, -page.top)) && page.bottom > 0;
  crush.style.display = jobs.length || cling.shown ? "" : "none";
  // He falls in front of the lip, into the open mouth.
  crush.style.zIndex = cling.shown && (!cling.on || cling.off.value > 20) ? 7 : "";
  if (!jobs.length && !cling.shown) return;
  const dpr = Math.min(devicePixelRatio || 1, 2), w = crush.clientWidth, h = crush.clientHeight, ctx = crushInk;
  if (crush.width !== Math.round(w * dpr) || crush.height !== Math.round(h * dpr)) { crush.width = Math.round(w * dpr); crush.height = Math.round(h * dpr); }
  ctx.setTransform(dpr, 0, 0, dpr, 0, 0); ctx.clearRect(0, 0, w, h);
  for (const { c, x, top, fold, age } of jobs) {
    const type = letters(ctx, c.text), away = ease((fold - 0.74) / 0.24);
    if (away < 1) {
      const { bits, tall } = folded(type.length, c.tilt, fold);
      ctx.save(); ctx.translate(x, top); ctx.scale(unit, unit); ctx.translate(0, -(tall + 3) * away); ctx.scale(1 - 0.45 * away, 1);
      drawStrip(ctx, { strip: () => bits, eaten: () => 0, sign: 1, length: type.length }, type, 0);
      ctx.restore();
    }
    if (age < 0.3) {
      const u = age / 0.3, near = 10 + 26 * (1 - (1 - u) ** 2), far = near + 13 * (1 - u);
      ctx.save(); ctx.translate(x, 0); ctx.scale(unit, unit); ctx.strokeStyle = color.ink; ctx.lineWidth = 3.4; ctx.lineCap = "round"; ctx.beginPath();
      for (const a of [0.35, 0.95, 1.57, 2.19, 2.79]) { ctx.moveTo(Math.cos(a) * near * 1.5, Math.sin(a) * near); ctx.lineTo(Math.cos(a) * far * 1.5, Math.sin(a) * far); }
      ctx.stroke(); ctx.restore();
    }
  }
  if (cling.shown) drawClinging(ctx, w, now);
}

const refills = new Set();
let byKeyboard = false;
addEventListener("keydown", () => { byKeyboard = true; }, true);
addEventListener("pointerdown", () => { byKeyboard = false; }, true);
const spots = () => (small() ? [["0%", "0%", -4], ["20%", "52%", 3]] : [["0%", "8%", -4], ["56%", "0%", 4], ["6%", "50%", 3], ["53%", "36%", -3]]);
function putStrip(spot, fresh) {
  const [text, section, title] = serve(), el = document.createElement("button"), slash = text.indexOf("/");
  el.className = fresh ? "strip new" : "strip";
  el.type = "button"; el.setAttribute("aria-label", `Feed him ${text}`);
  el.append(text.slice(0, slash)); const rest = document.createElement("span"); rest.textContent = text.slice(slash); el.append(rest);
  el.style.left = spot[0]; el.style.top = spot[1]; el.style.setProperty("--tilt", `${spot[2]}deg`);
  strips.append(el);
  crushed.set(el, { fold: new Follow(-1, 300, 21), tilt: (spot[2] * Math.PI) / 180, text, popped: -10 });
  const take = () => {
    if (meal) return;
    const r = el.getBoundingClientRect(), top = hero.getBoundingClientRect();
    feed(text, section, title, { x: r.left + r.width / 2 - top.left, y: r.top + r.height / 2 - top.top }, (spot[2] * Math.PI) / 180);
    const other = el.nextElementSibling || el.previousElementSibling;
    if (byKeyboard && document.activeElement === el) other?.focus({ preventScroll: true });
    crushed.delete(el); el.remove();
    refills.add(setTimeout(() => putStrip(spot, true), 5200));
  };
  let from = null, moved = false;
  el.addEventListener("pointerdown", (e) => { from = { x: e.clientX, y: e.clientY }; moved = false; el.setPointerCapture(e.pointerId); });
  el.addEventListener("pointermove", (e) => {
    if (!from) return;
    const dx = e.clientX - from.x, dy = e.clientY - from.y;
    if (Math.hypot(dx, dy) > 5) moved = true;
    if (moved) crushed.get(el).held = true;
    if (moved) el.style.translate = `${dx}px ${dy}px`;
  });
  const drop = () => { if (from && moved) { if (meal) { el.style.translate = ""; crushed.get(el).held = false; } else take(); } from = null; };
  el.addEventListener("pointerup", drop); el.addEventListener("pointercancel", drop);
  el.addEventListener("click", () => { if (!moved) take(); });
  el.addEventListener("pointerenter", () => { hungry.to = 1; }); el.addEventListener("pointerleave", () => { hungry.to = 0; });
}

function feed(text, section, title, source, angle = 0, key = text) {
  const { w, h, big, unit, edge, him } = sizes(), type = letters(ink, text);
  hush();
  hungry.to = 0;
  const at = { x: source.x / unit, y: source.y / unit };
  // He sets off from wherever he is in the window, or from above it if he has already dropped.
  const s = calm.matches ? 0 : scrolled(), from = s + (cling.on ? cling.off.value + arm() * cling.pull.value * him : s ? -70 * him : 0);
  meal = { home: from, grip: cling.on ? s : from, type, key, section, title, text, began: seconds(), plan: new Slurp({ length: type.length, area: { width: w / unit, height: h / unit }, home: { x: w / 2 / unit, y: (edge + 11.2 * him + from) / unit }, source: at, tilt: angle, big, left: source.x > w / 2, reduced: calm.matches }) };
}
function done(m) {
  meal = null;
  if (!calm.matches) {
    // Wherever the page went meanwhile, he takes hold of the window again.
    const s = scrolled(), now = seconds();
    cling.on = s <= reach(); cling.fell = -10;
    cling.off.value = m.home - s; cling.off.speed = 0; cling.off.at = now;
    cling.pull.value = 0; cling.pull.speed = 0; cling.pull.at = now;
  }
  if (!m.section && !eaten.has(m.key)) return ask(m);
  file(m, m.section);
}
function file(m, section) {
  if (eaten.has(m.key)) return say(`Already in ${eaten.get(m.key)}`);
  eaten.set(m.key, section);
  land(section, m.title);
  full.to = Math.min(1, full.to + 0.2);
  say(`Saved to ${section}`);
}
function place() {
  const { edge, him } = sizes();
  const s = calm.matches ? 0 : scrolled(), top = s > reach() ? s + 28 : s + edge + (49 + arm() * clamp(s / reach())) * him;
  bubble.hidden = true; void bubble.offsetWidth; bubble.hidden = false;
  // Never below the first screen, where it couldn't be reached.
  bubble.style.top = `${Math.min(top, hero.clientHeight - bubble.offsetHeight - 24)}px`;
}
function say(words) { bubble.textContent = words; place(); clearTimeout(saying); saying = setTimeout(hush, 2600); }
function hush() { clearTimeout(saying); bubble.hidden = true; }
function ask(m) {
  clearTimeout(saying);
  bubble.textContent = "Where does this go?";
  const row = document.createElement("div");
  for (const name of pockets.keys()) { const b = document.createElement("button"); b.textContent = name; b.type = "button"; b.onclick = () => { file(m, name); if (byKeyboard) $("input", feedForm).focus({ preventScroll: true }); }; row.append(b); }
  bubble.append(row); place();
  if (byKeyboard) $("button", row).focus({ preventScroll: true });
}

const feedForm = $(".feed");
feedForm.addEventListener("submit", (e) => {
  e.preventDefault();
  if (meal) return;
  const input = $("input", feedForm), raw = input.value.trim();
  let url = null;
  try { url = new URL(/^https?:\/\//i.test(raw) ? raw : `https://${raw}`); } catch { /* handled below */ }
  if (!url || !url.hostname.includes(".") || /\s/.test(raw)) { feedForm.classList.remove("no"); void feedForm.offsetWidth; feedForm.classList.add("no"); input.focus(); return; }
  const host = url.hostname.replace(/^www\./, ""), whole = host + (url.pathname === "/" ? "" : url.pathname), text = whole.length > 26 ? `${whole.slice(0, 19)}…${whole.slice(-5)}` : whole;
  const r = feedForm.getBoundingClientRect(), top = hero.getBoundingClientRect();
  feed(text, null, whole.length > 44 ? `${whole.slice(0, 43)}…` : whole, { x: r.left + r.width / 2 - top.left, y: r.top - top.top - 20 }, 0, host + url.pathname + url.search);
  input.value = ""; input.blur();
});

const full = new Follow(0.15, 120, 9);

scene(stage, (ctx, w, h, now) => {
  const { him, unit, edge } = sizes(), x = w / 2, t = meal ? now - meal.began : 0;
  // He swings a little as his paws catch the edge.
  if (meal && !meal.landed && t >= meal.plan.end - 0.07) { meal.landed = true; nudge.speed = 10; }
  if (meal && t >= meal.plan.end) done(meal);
  const mouth = hungry.step(now), kick = nudge.step(now);
  let holding = 1;
  if (meal && !meal.plan.reduced) {
    const { plan } = meal, launch = clamp((t / plan.caught - 0.07) / 0.12), back = clamp((t - plan.gulped) / (plan.end - plan.gulped) * 4 - 3);
    holding = 1 - launch + back;
  } else if (cling.shown || (!cling.on && !calm.matches)) holding = 0; // He is on the window's layer, or has dropped.
  else {
    ctx.save(); ctx.translate(x, edge); ctx.scale(him, him);
    const look = pointer.moved && !calm.matches ? lookAt(stage, x, edge + 15 * him) : { x: 0.5, y: 0.9 };
    drawHanging(ctx, { time: calm.matches ? 1 : now, look, active: mouth > 0.5, mouth: 0.1 + clamp(mouth, 0, 1.2) * 0.6, swing: kick * 0.35, wag: -kick * 1.4 + Math.sin(now * 2.2) * (calm.matches ? 0 : 0.06) });
    ctx.restore();
  }
  // While he eats, his paws wait where he left from.
  const at = meal ? meal.grip : 0;
  if (holding > 0.02) { ctx.save(); ctx.beginPath(); ctx.rect(0, at + edge - 5 * him, w, h); ctx.clip(); ctx.translate(x, at + edge); ctx.scale(him, him); drawPaws(ctx, holding); ctx.restore(); }
  let body = null;
  const falling = !meal && cling.shown && !cling.on;
  if (falling) body = { x: x / unit, y: (scrolled() + fallen(now) + 22 * him) / unit };
  if (meal) { ctx.save(); ctx.scale(unit, unit); drawMeal(ctx, meal.plan, meal.type, t, now); ctx.restore(); body = meal.plan.body(t); }
  for (const g of glyphs) {
    let dx = 0, dy = 0, turn = 0;
    if (body && (falling || !meal.plan.reduced)) {
      const ax = g.cx - body.x * unit, ay = g.cy - body.y * unit, d = Math.hypot(ax, ay) || 1, push = clamp(1 - d / (56 * him)) * 24 * him;
      dx = (ax / d) * push; dy = (ay / d) * push; turn = clamp((dx / him) * 1.2, -16, 16);
    }
    g.x.to = dx; g.y.to = dy; g.r.to = turn;
    const vx = g.x.step(now), vy = g.y.step(now), vr = g.r.step(now);
    g.el.style.transform = Math.abs(vx) + Math.abs(vy) + Math.abs(vr) < 0.05 ? "" : `translate(${vx.toFixed(1)}px,${vy.toFixed(1)}px) rotate(${vr.toFixed(1)}deg)`;
  }
});

// MARK: Mouth

const cavity = $(".cavity"), jaws = { top: $(".jaw.top"), bottom: $(".jaw.bottom") }, morsel = $(".morsel"), sayEl = $(".say");
const keys = Object.fromEntries([...document.querySelectorAll(".key")].map((k) => [k.dataset.key, k]));
let bite = -10, tasty = null;
function plateUp(fresh) {
  tasty = serve();
  const el = document.createElement("div"); el.className = fresh ? "strip new" : "strip"; el.textContent = tasty[0];
  morsel.replaceChildren(el);
}
function jawsMove() {
  const now = seconds(), r = cavity.getBoundingClientRect(), t = now - bite, h = r.height;
  // They open as he comes into view, and snap shut on a bite.
  const open = clamp((innerHeight - r.top) / (innerHeight * 0.9)), rest = calm.matches ? 0 : (1 - open) * 170;
  const shut = calm.matches ? 0 : t < 0.13 ? -0.14 * Math.sin((t / 0.13) * Math.PI / 2)
    : t < 0.21 ? -0.14 + 1.14 * ((t - 0.13) / 0.08) ** 2 : t < 0.33 ? 1 - 0.05 * Math.sin(((t - 0.21) / 0.12) * Math.PI) : 1 - spring(t - 0.33, 13, 0.55);
  const jolt = calm.matches || t < 0.21 || t > 0.6 ? 0 : 9 * Math.exp(-(t - 0.21) * 12) * Math.cos((t - 0.21) * 55);
  cavity.style.translate = jolt ? `0 ${jolt.toFixed(1)}px` : "";
  // The words get squashed between his teeth.
  sayEl.style.setProperty("--flat", 1 - 0.94 * clamp(shut, -0.05, 1)); sayEl.style.setProperty("--wide", 1 + 0.12 * clamp(shut, -0.3, 1));
  jaws.top.style.setProperty("--top", `${rest + shut * (h / 2 - 170)}px`);
  jaws.bottom.style.setProperty("--bottom", `${-rest - shut * (h / 2 - 150)}px`);
}
let mouthSeen = false;
function mouthLoop() { if (!mouthSeen) return; jawsMove(); requestAnimationFrame(mouthLoop); }
new IntersectionObserver(([e]) => { const was = mouthSeen; mouthSeen = e.isIntersecting; if (mouthSeen && !was) mouthLoop(); }).observe(cavity);

function press() {
  for (const k of Object.values(keys)) { k.classList.add("down"); setTimeout(() => k.classList.remove("down"), 170); }
  if (seconds() - bite < 1 || !tasty) return;
  bite = seconds();
  const [text, section, title] = tasty; tasty = null;
  setTimeout(() => { morsel.replaceChildren(); if (!eaten.has(text)) { eaten.set(text, section); land(section, title); full.to = Math.min(1, full.to + 0.2); } }, 230);
  setTimeout(() => plateUp(true), 900);
}
for (const k of Object.values(keys)) k.addEventListener("click", press);
addEventListener("keydown", (e) => {
  if (e.key === "Alt" && mouthSeen) keys.Alt.classList.add("down");
  if (e.altKey && e.code === "KeyX" && !e.repeat && !e.target.closest?.("input")) {
    e.preventDefault();
    const top = hero.getBoundingClientRect();
    if (top.bottom > innerHeight * 0.5) { if (!meal) $(".strip", strips)?.click(); } else if (mouthSeen) press();
  }
});
addEventListener("keyup", (e) => { if (e.key === "Alt") keys.Alt.classList.remove("down"); });

// MARK: Why, a race between saving a link yourself and handing it to him

const race = $(".race"), slow = [...race.querySelectorAll(".slow li")], fast = [...race.querySelectorAll(".fast li")];
const pulled = new Follow(0, 150, 24), handed = new Follow(0, 150, 24);
let ateAt = null;
/** A way through the stops, with a loop in every stretch when it is the slow one. */
function trail(stops, loop) {
  const spots = stops.map((el) => ({ x: el.offsetLeft, y: el.offsetTop }));
  return (at) => {
    const i = Math.min(spots.length - 2, Math.floor(at)), u = at - i, a = spots[i], b = spots[i + 1], way = Math.sign(b.x - a.x) || 1, turn = 2 * Math.PI * u;
    return { x: a.x + (b.x - a.x) * u + way * loop * Math.sin(turn), y: a.y + (b.y - a.y) * ease(u) + (i % 2 ? 1 : -1) * loop * (1 - Math.cos(turn)) * 0.8 };
  };
}
function parcel(ctx, p, tilt, size = 1) {
  ctx.save(); ctx.translate(p.x, p.y); ctx.rotate(tilt); ctx.scale(size, size);
  round(ctx, -27, -15, 54, 30, 11, color.coral, 3.5);
  ctx.lineWidth = 4; ctx.lineCap = "round"; ctx.beginPath(); ctx.moveTo(-13, 0); ctx.lineTo(13, 0); ctx.stroke(); ctx.restore();
}
/** The line up to `from` is done, the rest is still to go. */
function road(ctx, long, end, from) {
  for (const [a, b, ink] of [[from, end, "#dcd2b3"], [0, from, color.ink]]) {
    if (b - a < 0.001) continue;
    ctx.strokeStyle = ink; ctx.beginPath();
    for (let s = a; s < b; s += 0.02) { const p = long(s); ctx.lineTo(p.x, p.y); }
    const p = long(b); ctx.lineTo(p.x, p.y); ctx.stroke();
  }
}
// Scrolling is what moves the link. The long way takes the whole section, his way is over in a moment.
scene($("canvas", race), (ctx, w, h, now) => {
  const tight = w < 700, end = 4.9999, long = trail(slow, tight ? 24 : w < 1150 ? w * 0.022 : 72), k = tight ? 2.3 : 4.2, top = race.getBoundingClientRect().top, H = innerHeight;
  const him = { x: fast[1].offsetLeft + (tight ? w * 0.47 : w * 0.24), y: fast[1].offsetTop - (tight ? 0 : 6) }, last = { x: him.x - 21 * k, y: him.y + 3.5 * k };
  const start = 0.75 * H - slow[0].offsetTop, stop = 0.3 * H - slow[5].offsetTop, go = 0.88 * H - fast[0].offsetTop;
  pulled.to = calm.matches ? 1 : clamp((start - top) / (start - stop)); handed.to = calm.matches ? 1 : clamp((go - top) / (go - Math.min(go - 0.13 * H, 0.9 * H - fast[1].offsetTop)));
  const legs = clamp(pulled.step(now)) * 5, leg = Math.min(4, Math.floor(legs)), at = Math.min(end, leg + ease((legs - leg - 0.14) / 0.72));
  const f = clamp(handed.step(now)) * 2, a = ease((f - 0.1) / 0.75), b = clamp((f - 1.1) / 0.85);
  if (b < 1) ateAt = null; else ateAt ??= calm.matches ? -10 : now;
  ctx.lineCap = ctx.lineJoin = "round"; ctx.lineWidth = 5;
  road(ctx, long, end, at);
  const one = { x: fast[0].offsetLeft, y: fast[0].offsetTop }, two = { x: fast[1].offsetLeft, y: fast[1].offsetTop };
  road(ctx, (s) => { const [m, n, v] = s < 1 ? [one, two, s] : [two, last, s - 1]; return { x: m.x + (n.x - m.x) * v, y: m.y + (n.y - m.y) * v }; }, 2, a + b);
  slow.forEach((el, i) => el.classList.toggle("on", !calm.matches && pulled.value > 0.005 && Math.abs(at - i) < 0.12));
  const p = long(at), ahead = long(Math.min(end, at + 0.02));
  if (at % 1 > 0.12 && at % 1 < 0.88) parcel(ctx, p, clamp(Math.atan2(ahead.y - p.y, Math.abs(ahead.x - p.x) + 6), -0.7, 0.7));
  const ate = ateAt === null ? -1 : now - ateAt;
  fast[0].classList.toggle("on", !calm.matches && f > 0.01 && a < 0.12); fast[1].classList.toggle("on", !calm.matches && a > 0.88 && b < 0.3);
  const near = ate < 0 ? ease((f - 0.9) / 0.4) : 0, chew = ate > 0 && ate < 0.8 ? Math.abs(Math.sin(ate * 13)) * 0.35 * (1 - ate / 0.8) : 0;
  const squash = ate > 0 && !calm.matches ? 0.16 * Math.exp(-ate * 5) * Math.sin(ate * 18) : 0;
  const [m, n, v] = b > 0 ? [two, last, b] : [one, two, a], q = { x: m.x + (n.x - m.x) * v, y: m.y + (n.y - m.y) * v };
  if (ate < 0 && ((a > 0.12 && a < 0.88) || b > 0.2)) parcel(ctx, q, 0, 1 - 0.35 * clamp((b - 0.7) / 0.3));
  ctx.save(); ctx.translate(him.x, him.y + 26 * k); ctx.scale(-k, k); ctx.translate(0, -26 * (1 - squash));
  // Once he's done he watches the other one struggle.
  const other = calm.matches ? { x: 0, y: -1 } : { x: clamp((p.x - him.x) / 260, -1, 1), y: clamp((p.y - him.y) / 160, -1, 1) };
  drawLinkling(ctx, { time: calm.matches ? 1 : now, mouth: 0.1 + near * 0.8 + chew, squash, look: ate > 0 ? { x: -other.x, y: other.y } : { x: 1, y: 0.2 }, wag: calm.matches ? 0 : Math.sin(now * 2.2) * 0.08 });
  ctx.restore();
});

// MARK: Uses, where he hands a link back

const asks = [...document.querySelectorAll(".ask")], kept = ["Garlic butter gnocchi", "A guide to variable fonts", "What small models do well", "Ten minute hip mobility"];
let showing = 0, shown = 0, askedAt = -10;
asks.forEach((ask, i) => $("button", ask).addEventListener("click", () => {
  if (i === showing) return;
  shown = showing; showing = i; askedAt = seconds();
  asks.forEach((a, j) => { $("button", a).setAttribute("aria-expanded", j === i); $("p", a).hidden = j !== i; });
}));
scene($(".uses canvas"), (ctx, w, h, now) => {
  const k = Math.min(w / 142, h / 62), unit = k * 0.42, t = now - askedAt, back = clamp(t / 0.26), first = calm.matches || back === 1;
  const type = letters(ctx, kept[first ? showing : shown]), lead = 30; // The part he keeps between his teeth.
  type.length += lead; for (const l of type.list) l.middle += lead;
  const out = calm.matches || askedAt < 0 ? 1 : first ? spring(t - 0.42, 12, 0.5) : 1 - back * back;
  const x = 27 * k, y = h * 0.52, seen = Math.max(0, Math.min(type.length, type.length * out)), stretch = Math.max(0, out - 1) * type.length;
  const gulp = calm.matches ? 0 : first ? 0.14 * Math.exp(-(t - 0.26) * 7) * Math.sin((t - 0.26) * 20) : 0, lean = first && t < 0.42 ? 0.05 : 0;
  const bits = []; let bx = 0, by = 0;
  for (let d = 0; d <= seen; d++) {
    const angle = calm.matches ? 0 : Math.sin(d * 0.032 - now * 3) * 0.2 * Math.min(1, d / 70), v = seen - d;
    bits.push({ x: bx, y: by, angle, half: (HEIGHT / 2) * (v >= 9 ? 1 : Math.sqrt(Math.max(0, 1 - (1 - v / 9) ** 2)) * 0.72 + 0.28) });
    bx += Math.cos(angle) * (1 + stretch / Math.max(1, seen)); by += Math.sin(angle);
  }
  const ribbon = { strip: () => bits, eaten: () => type.length - seen, sign: 1, length: type.length };
  const strip = () => { ctx.save(); ctx.translate(x + 14 * k, y + 2.5 * k); ctx.scale(unit, unit); drawStrip(ctx, ribbon, type, 0); ctx.restore(); };
  ctx.fillStyle = "#dba41c"; ctx.beginPath(); ctx.ellipse(x + k, y + 26 * k, 23 * k, 2.6 * k, 0, 0, 7); ctx.fill();
  strip();
  const base = ctx.getTransform();
  ctx.save(); ctx.translate(x, y + 26 * k); ctx.scale(k, k); ctx.translate(0, -26 * (1 - gulp - lean));
  drawLinkling(ctx, { time: calm.matches ? 1 : now, mouth: 0.3 + (first && t > 0.36 ? 0.5 * Math.exp(-(t - 0.36) * 4) : 0), squash: gulp + lean, look: { x: 1, y: 0.1 }, wag: calm.matches ? 0 : Math.sin(now * 2) * 0.08 + gulp * 2, inMouth: () => { ctx.save(); ctx.setTransform(base); strip(); ctx.restore(); } });
  ctx.restore();
});

// MARK: The little Mac

const mac = $(".screen"), macCanvas = $("canvas", mac), hot = $(".hot"), panel = $(".panel"), arrow = $(".pointer");
let near = false, touched = false, opened = false, movedAt = -10, isOut = false;
const setOpen = (on) => { opened = on; panel.classList.toggle("open", on); hot.setAttribute("aria-expanded", on); };
mac.addEventListener("pointerenter", (e) => { if (e.pointerType === "mouse") { touched = true; setOpen(false); } });
mac.addEventListener("pointerleave", (e) => { if (e.pointerType === "mouse") { near = false; setOpen(false); touched = false; } });
hot.addEventListener("pointerenter", (e) => { if (e.pointerType === "mouse") near = true; });
hot.addEventListener("pointerleave", (e) => { if (e.pointerType === "mouse") near = false; });
hot.addEventListener("click", () => { touched = true; setOpen(!opened); near = opened || near; });
hot.addEventListener("focus", () => { if (hot.matches(":focus-visible")) { touched = true; near = true; } });
hot.addEventListener("blur", () => { near = false; setOpen(false); touched = false; });

/** Shows the trick by itself until someone tries it. */
function demo(now) {
  const t = now % 7, go = (a, b) => { const u = clamp((t - a) / (b - a)); return u * u * (3 - 2 * u); }, there = go(0.8, 1.7) - go(4.8, 5.7);
  return { x: 0.74 - 0.2 * there, y: 0.62 - 0.57 * there, over: t > 1.6 && t < 5, open: t > 2.9 && t < 4.7 };
}
scene(macCanvas, (ctx, w, h, now) => {
  const self = demo(calm.matches ? 3 : now), want = touched ? near || opened : self.over;
  arrow.style.display = touched ? "none" : ""; arrow.style.transform = `translate(${self.x * w}px,${self.y * h}px)`;
  if (!touched && !calm.matches) panel.classList.toggle("open", self.open);
  if (want !== isOut) { isOut = want; movedAt = now; }
  const t = now - movedAt, k = w / 250, edge = w * 0.056, x = w / 2;
  let out = isOut ? spring(t, 13, 0.42) : 1 + 0.1 * Math.sin(clamp(t / 0.12) * Math.PI) - clamp((t / 0.34 - 0.25) / 0.75) ** 2, swing = isOut && t < 3 ? 0.34 * Math.exp(-2.1 * t) * Math.sin(8.5 * t) : 0;
  if (calm.matches) { out = isOut ? 1 : 0; swing = 0; }
  const look = touched && !calm.matches ? lookAt(macCanvas, x, edge + 15 * k) : { x: 0.3, y: 0.6 };
  ctx.save(); ctx.translate(x, edge); ctx.scale(k, k);
  ctx.save(); ctx.beginPath(); ctx.rect(-100, 0, 200, 200); ctx.clip();
  drawHanging(ctx, { out, swing, time: calm.matches ? 1 : now, look, active: true });
  if (out < 0.4) {
    const drop = clamp(1 - out / 0.4) * 9 - 4;
    ctx.strokeStyle = color.ink; ctx.lineWidth = 5.4; ctx.beginPath(); ctx.moveTo(0, -6); ctx.lineTo(0, drop); ctx.stroke();
    ctx.strokeStyle = color.mintDark; ctx.lineWidth = 2.4; ctx.stroke();
    ctx.fillStyle = color.amber; ctx.strokeStyle = color.ink; ctx.lineWidth = 1.8; ctx.beginPath(); ctx.arc(0, drop + 3, 5, 0, 7); ctx.fill(); ctx.stroke();
  }
  ctx.restore();
  ctx.fillStyle = color.ink; ctx.beginPath(); ctx.roundRect(-42, -30, 84, 30, 5); ctx.fill();
  if (out > 0) { ctx.beginPath(); ctx.rect(-60, -5, 120, 40); ctx.clip(); drawPaws(ctx, out); }
  ctx.restore();
});

// MARK: Coming soon

const keen = new Follow(0, 200, 15);
$(".button").addEventListener("pointerenter", () => { hungry.to = 1; }); $(".button").addEventListener("pointerleave", () => { hungry.to = 0; });
const last = $(".last"), lastCanvas = $("canvas", last), FALL = 0.5;
// The headline is cut into letters, so his landing can shake them.
const title = $("h2", last), jumpy = [];
title.setAttribute("aria-label", title.textContent);
title.replaceChildren(...title.textContent.split(" ").flatMap((word) => {
  const b = document.createElement("b"); b.setAttribute("aria-hidden", "true");
  for (const ch of word) { const i = document.createElement("i"); i.textContent = ch; b.append(i); jumpy.push({ el: i, y: new Follow(0, 230, 9), r: new Follow(0, 230, 9), hit: true }); }
  return [b, " "];
}));
let dropped = null;
new IntersectionObserver(([e]) => { if (!e.isIntersecting) dropped = null; }).observe(last);
scene(lastCanvas, (ctx, w, h, now) => {
  const slim = w <= 820, k = slim ? Math.min(w / 66, 6.2) : Math.min(w / 104, h / 78, 15), x = slim ? w / 2 : w * (w < 1200 ? 0.74 : 0.7), y = h - 31 * k;
  // Come close and he opens wide.
  const box = lastCanvas.getBoundingClientRect(); keen.to = pointer.moved && Math.hypot(pointer.x - box.left - x, pointer.y - box.top - y) < 34 * k ? 1 : 0;
  // He waits until the ground is in view, then falls in.
  if (dropped === null && (calm.matches || box.top + y + 26 * k < innerHeight * 1.08)) { dropped = calm.matches ? -10 : now; for (const j of jumpy) j.hit = calm.matches; }
  const t = dropped === null ? -1 : now - dropped, since = t - FALL, up = t < 0 ? 1 : 1 - clamp(t / FALL) ** 2, high = up * (y + 40 * k);
  const thud = calm.matches || t < 0 ? 0 : since < 0 ? -0.14 : 0.25 * Math.exp(-since * 6.5) * Math.cos(since * 15);
  jumpy.forEach((j, i) => {
    // The ones nearest to him go first.
    if (!j.hit && since > 0.009 * (jumpy.length - i)) { j.hit = true; j.y.at = j.r.at = now; j.y.speed = -(small() ? 560 : 1000) - 340 * ((i * 7) % 5) / 4; j.r.speed = (i % 2 ? 1 : -1) * (140 + 45 * (i % 3)); }
    const vy = j.y.step(now), vr = j.r.step(now);
    j.el.style.transform = Math.abs(vy) + Math.abs(vr) < 0.05 && Math.abs(j.y.speed) < 1 ? "" : `translateY(${vy.toFixed(1)}px) rotate(${vr.toFixed(1)}deg)`;
  });
  const belly = full.step(now), breath = calm.matches ? 0 : Math.sin(now * 1.8) * 0.012, mouth = keen.step(now);
  ctx.fillStyle = "#c9492f"; ctx.beginPath(); ctx.ellipse(x, y + 25.5 * k, 25 * k * (1 - 0.7 * up), 3 * k * (1 - 0.7 * up), 0, 0, 7); ctx.fill();
  if (since > 0 && since < 0.4 && !calm.matches) {
    const v = since / 0.4, away = 28 + 16 * (1 - (1 - v) ** 2);
    for (const side of [-1, 1]) for (const [i, lift] of [[0, 1], [1, 7]]) oval(ctx, x + side * k * (away + i * 5), y + k * (25 - lift * v), 2.6 * k * (1 - v), 2.6 * k * (1 - v), "#ffb29e", 0);
  }
  if (up >= 1) return;
  ctx.save(); ctx.translate(x, y + 26 * k - high); ctx.scale(1 - breath, 1 + breath); ctx.translate(0, -26 * k); ctx.scale(-k, k);
  const look = pointer.moved && !calm.matches ? lookAt(lastCanvas, x, y) : { x: -0.8, y: -0.4 };
  drawLinkling(ctx, { time: calm.matches ? 1 : now, fat: belly, squash: thud, mouth: 0.1 + Math.max(clamp(mouth, 0, 1.2) * 0.8, since < 0 ? 0.7 : 0), look: { x: -look.x, y: look.y }, line: 1.6, wag: calm.matches ? 0 : Math.sin(now * 1.8) * 0.08 - thud * 1.6 });
  ctx.restore();
});

// MARK: Start

document.fonts.ready.then(async () => {
  await Promise.all([document.fonts.load("600 13px Figtree"), document.fonts.load("400 13px Figtree")]);
  layStrips();
  crushLoop();
  plateUp();
});
let laid = null;
function layStrips() {
  measure();
  if (laid === small()) return;
  laid = small(); next = 0;
  for (const t of refills) clearTimeout(t);
  refills.clear(); crushed.clear(); strips.replaceChildren();
  for (const s of spots()) putStrip(s);
}
addEventListener("resize", () => { if (laid === null) return; layStrips(); if (meal) { const m = meal; meal = null; if (m.section) file(m, m.section); else ask(m); } });
