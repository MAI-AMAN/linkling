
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
  const him = small() ? Math.min(w / 80, h / 165) : Math.min(w / 215, h / 128, 8.8);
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
  crush.style.display = jobs.length ? "" : "none";
  if (!jobs.length) return;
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
  meal = { type, key, section, title, text, began: seconds(), plan: new Slurp({ length: type.length, area: { width: w / unit, height: h / unit }, home: { x: w / 2 / unit, y: (edge + 11.2 * him) / unit }, source: at, tilt: angle, big, left: source.x > w / 2, reduced: calm.matches }) };
}
function done(m) {
  meal = null;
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
  bubble.style.top = `${edge + 49 * him}px`;
  bubble.hidden = true; void bubble.offsetWidth; bubble.hidden = false;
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
  } else {
    ctx.save(); ctx.translate(x, edge); ctx.scale(him, him);
    const look = pointer.moved && !calm.matches ? lookAt(stage, x, edge + 15 * him) : { x: 0.5, y: 0.9 };
    drawHanging(ctx, { time: calm.matches ? 1 : now, look, active: mouth > 0.5, mouth: 0.1 + clamp(mouth, 0, 1.2) * 0.6, swing: kick * 0.35, wag: -kick * 1.4 + Math.sin(now * 2.2) * (calm.matches ? 0 : 0.06) });
    ctx.restore();
  }
  if (holding > 0.02) { ctx.save(); ctx.beginPath(); ctx.rect(0, edge - 5 * him, w, h); ctx.clip(); ctx.translate(x, edge); ctx.scale(him, him); drawPaws(ctx, holding); ctx.restore(); }
  let body = null;
  if (meal) { ctx.save(); ctx.scale(unit, unit); drawMeal(ctx, meal.plan, meal.type, t, now); ctx.restore(); body = meal.plan.body(t); }
  for (const g of glyphs) {
    let dx = 0, dy = 0, turn = 0;
    if (body && !meal.plan.reduced) {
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
const SLOW = 1.5, LAP = SLOW * 5 + 3;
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
scene($("canvas", race), (ctx, w, h, now) => {
  const t = calm.matches ? LAP - 0.5 : now % LAP, tight = w < 700, long = trail(slow, tight ? 24 : w < 1150 ? w * 0.022 : 72), k = tight ? 2.3 : 4.2;
  const him = { x: fast[1].offsetLeft + (tight ? w * 0.47 : w * 0.24), y: fast[1].offsetTop - (tight ? 0 : 6) };
  ctx.lineCap = ctx.lineJoin = "round"; ctx.strokeStyle = color.ink; ctx.lineWidth = 5;
  ctx.beginPath(); for (let s = 0; s <= 5.0001; s += 0.02) { const p = long(Math.min(s, 4.9999)); ctx.lineTo(p.x, p.y); } ctx.stroke();
  ctx.beginPath(); ctx.moveTo(fast[0].offsetLeft, fast[0].offsetTop); ctx.lineTo(fast[1].offsetLeft, fast[1].offsetTop); ctx.lineTo(him.x - 20 * k, him.y + 3.5 * k); ctx.stroke();
  // It rests at every stop on the long way round.
  const leg = Math.min(4, Math.floor(t / SLOW)), at = Math.min(4.9999, leg + ease((t - leg * SLOW - 0.35) / (SLOW - 0.35)));
  slow.forEach((el, i) => el.classList.toggle("on", !calm.matches && Math.abs(at - i) < 0.12));
  const p = long(at), ahead = long(Math.min(4.9999, at + 0.02)), moving = at % 1 > 0.12 && at % 1 < 0.88;
  if (moving) parcel(ctx, p, clamp(Math.atan2(ahead.y - p.y, Math.abs(ahead.x - p.x) + 6), -0.7, 0.7));
  // His way is over in a second and a half.
  const a = ease((t - 0.35) / 0.5), b = clamp((t - 1) / 0.4), ate = t - 1.4, last = { x: him.x - 21 * k, y: him.y + 3.5 * k };
  fast[0].classList.toggle("on", !calm.matches && a < 0.15); fast[1].classList.toggle("on", !calm.matches && a > 0.85 && b < 0.3);
  const near = ease((t - 0.8) / 0.3) * (ate < 0 ? 1 : 0), chew = ate > 0 && ate < 0.8 ? Math.abs(Math.sin(ate * 13)) * 0.35 * (1 - ate / 0.8) : 0;
  const squash = ate > 0 && !calm.matches ? 0.16 * Math.exp(-ate * 5) * Math.sin(ate * 18) : 0;
  const from = b > 0 ? fast[1] : fast[0], s = b > 0 ? b * b : a, goal = b > 0 ? last : { x: fast[1].offsetLeft, y: fast[1].offsetTop };
  const q = { x: from.offsetLeft + (goal.x - from.offsetLeft) * s, y: from.offsetTop + (goal.y - from.offsetTop) * s };
  if (ate < 0 && ((a > 0.12 && a < 0.88) || b > 0.2)) parcel(ctx, q, 0, 1 - 0.35 * clamp((b - 0.7) / 0.3));
  ctx.save(); ctx.translate(him.x, him.y + 26 * k); ctx.scale(-k, k); ctx.translate(0, -26 * (1 - squash));
  // Once he's done he watches the other one struggle.
  const other = calm.matches ? { x: 0, y: -1 } : { x: clamp((p.x - him.x) / 260, -1, 1), y: clamp((p.y - him.y) / 160, -1, 1) };
  drawLinkling(ctx, { time: now, mouth: 0.1 + near * 0.8 + chew, squash, look: ate > 0 ? { x: -other.x, y: other.y } : { x: 1, y: 0.2 }, wag: calm.matches ? 0 : Math.sin(now * 2.2) * 0.08 });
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
  drawLinkling(ctx, { time: now, mouth: 0.3 + (first && t > 0.36 ? 0.5 * Math.exp(-(t - 0.36) * 4) : 0), squash: gulp + lean, look: { x: 1, y: 0.1 }, wag: calm.matches ? 0 : Math.sin(now * 2) * 0.08 + gulp * 2, inMouth: () => { ctx.save(); ctx.setTransform(base); strip(); ctx.restore(); } });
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
const lastCanvas = $(".last canvas");
scene(lastCanvas, (ctx, w, h, now) => {
  const slim = w <= 820, k = slim ? Math.min(w / 66, 6.2) : Math.min(w / 96, h / 72, 15), x = slim ? w / 2 : w * 0.7, y = h - 31 * k;
  // Come close and he opens wide.
  const box = lastCanvas.getBoundingClientRect(); keen.to = pointer.moved && Math.hypot(pointer.x - box.left - x, pointer.y - box.top - y) < 34 * k ? 1 : 0;
  const belly = full.step(now), breath = calm.matches ? 0 : Math.sin(now * 1.8) * 0.012, mouth = keen.step(now);
  ctx.fillStyle = "#c9492f"; ctx.beginPath(); ctx.ellipse(x, y + 25.5 * k, 25 * k, 3 * k, 0, 0, 7); ctx.fill();
  ctx.save(); ctx.translate(x, y + 26 * k); ctx.scale(1 - breath, 1 + breath); ctx.translate(0, -26 * k); ctx.scale(-k, k);
  const look = pointer.moved && !calm.matches ? lookAt(lastCanvas, x, y) : { x: -0.8, y: -0.4 };
  drawLinkling(ctx, { time: now, fat: belly, mouth: 0.1 + clamp(mouth, 0, 1.2) * 0.8, look: { x: -look.x, y: look.y }, line: 1.6, wag: calm.matches ? 0 : Math.sin(now * 1.8) * 0.08 });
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
