// Linkling himself. The shape and the way he eats come from the Mac app (LinklingView.swift and Slurp.swift).
// Everything is worked out from the time alone, so any moment can be drawn in any order.

const color = { mint: "#6ae8b8", mintDark: "#27a883", ink: "#161616", amber: "#ffa62b", coral: "#ff7a5c", paper: "#ffffff", tooth: "#fffbe8", yellow: "#ffc93c" };

const clamp = (v, a = 0, b = 1) => Math.min(b, Math.max(a, v));
const ease = (v) => { const u = clamp(v); return u * u * (3 - 2 * u); };
/** A damped spring from 0 to 1, t seconds after it was let go. */
function spring(t, speed, damping) {
  if (t <= 0) return 0;
  const d = speed * Math.sqrt(1 - damping * damping);
  return 1 - Math.exp(-damping * speed * t) * (Math.cos(d * t) + ((damping * speed) / d) * Math.sin(d * t));
}

const HEIGHT = 25;

/** One link eaten like a noodle. `big` is how much larger he is than in the app, compared with the strip. */
class Slurp {
  constructor({ length, area, home, source, tilt = 0, big = 1, left, reduced }) {
    Object.assign(this, { length, area, home, source, tilt, big, reduced });
    this.sign = left ? -1 : 1;
    this.reach = 15 * big;
    this.mouthY = 3.5 * big;
    this.caught = reduced ? 0.25 : 1.35;
    this.eatenAt = this.caught + (reduced ? 0.35 : 0.8 + length / 600);
    this.gulped = this.eatenAt + (reduced ? 0 : 0.5);
    this.end = this.gulped + (reduced ? 0.1 : 0.85);
    const roomFor = length + 48 * big;
    // He bites one end, so his body and the strip both have to fit.
    const x = source.x + this.sign * Math.min(area.width * 0.2, 260);
    const min = this.sign > 0 ? roomFor - length / 2 : length / 2 + 14, max = this.sign > 0 ? area.width - length / 2 - 14 : area.width - roomFor + length / 2;
    this.target = { x: min < max ? clamp(x, min, max) : area.width / 2 + this.sign * 20 * big, y: clamp(source.y - Math.min(130, area.height * 0.2), 60 * big, area.height - 34 * big) };
  }
  tugs(t) {
    const u = clamp((t - this.caught) / (this.eatenAt - this.caught));
    if (this.reduced) return { eaten: ease(u), pull: 0 };
    const a = clamp(u / 0.2), b = clamp((u - 0.25) / 0.22), c = clamp((u - 0.52) / 0.48), pulse = (v) => 4 * v * (1 - v);
    return { eaten: 0.13 * ease(a) + 0.2 * ease(b) + 0.67 * c ** 1.9, pull: Math.max(pulse(a), pulse(b), c > 0 && c < 1 ? Math.min(1, c * 5) : 0) };
  }
  eaten(t) { return this.length * this.tugs(t).eaten; }
  swell(t) { return this.reduced ? 1 : 1 + 0.13 * this.tugs(t).eaten * (1 - spring(t - this.eatenAt - 0.14, 17, 0.5)); }
  pose(t) {
    if (t < this.caught) { const u = ease((t / this.caught - 0.1) / 0.9); // He crouches, then stretches as he lets go.
      const v = t / this.caught, crouch = 0.17 * Math.sin(clamp(v / 0.1) * Math.PI), leap = 0.15 * Math.sin(clamp((v - 0.1) / 0.24) * Math.PI);
      return { mouth: 0.25 + 0.75 * u * u, squash: 0.07 * Math.sin(u * Math.PI) + crouch - leap }; }
    if (t < this.eatenAt) { const snap = Math.exp(-(t - this.caught) * 16), { pull } = this.tugs(t); return { mouth: 0.28 + 0.22 * pull + 0.5 * snap, squash: -0.055 * pull + 0.09 * snap }; }
    if (t < this.gulped) { const s = t - this.eatenAt; return { mouth: 0.3 * Math.exp(-s * 22) + 0.13 * Math.abs(Math.sin(s * 13)), squash: 0.17 * Math.exp(-s * 6) * Math.sin(s * 19) }; }
    return { mouth: 0.12, squash: 0.09 * Math.sin(clamp((t - this.gulped) / (this.end - this.gulped)) * Math.PI) };
  }
  middle(t) {
    if (this.reduced) return this.source;
    const v = ease((t / this.caught - 0.14) / 0.86);
    return { x: this.source.x + (this.target.x - this.source.x) * v, y: this.source.y + (this.target.y - this.source.y) * v + 34 * Math.sin(2 * Math.PI * v) };
  }
  standing(t) { return { x: this.target.x + this.sign * (0.3 * this.eaten(t) - this.length / 2 - this.reach), y: this.target.y - this.mouthY }; }
  body(t) {
    const { home, sign, big } = this;
    if (this.reduced) return home;
    if (t < this.caught) {
      const u = t / this.caught, launch = ease((u - 0.08) / 0.54), prey = this.middle(t - 0.2 * (1 - ease(u)));
      const p = { x: prey.x - sign * (this.length / 2 + this.reach), y: prey.y - this.mouthY + 26 * big * Math.sin(Math.PI * launch) * 0.6 };
      return { x: home.x + (p.x - home.x) * launch, y: home.y + (p.y - home.y) * launch };
    }
    if (t < this.gulped) return this.standing(t);
    const v = ease((t - this.gulped) / (this.end - this.gulped)), from = this.standing(this.gulped);
    return { x: from.x + (home.x - from.x) * v + sign * 40 * Math.sin(Math.PI * v), y: from.y + (home.y - from.y) * v + 15 * big * Math.sin(Math.PI * v) };
  }
  /** The strip still outside him, one entry per point of length, from the end nearest his mouth. Bent by turning, never stretched. */
  strip(t) {
    const left = this.length - this.eaten(t);
    if (left < 1.5) return [];
    const held = this.reduced ? 0 : ease((t - this.caught + 0.24) / 0.24), { pull } = this.tugs(t);
    const before = this.middle(t - 0.03), now = this.middle(t);
    const climb = Math.atan2(now.y - before.y, Math.max(3, Math.abs(now.x - before.x))) * 0.3 * (1 - held) * ease(t / 0.4);
    const lying = this.sign * this.tilt * (1 - ease(t / 0.45)), loose = 1 - clamp(left / 150);
    const free = this.reduced ? 0 : 0.34 * ease(t / 0.5) * (1 - held), whip = this.reduced ? 0 : held * (0.15 * (1 - 0.7 * pull) + 0.62 * loose * loose);
    const bits = [], r = HEIGHT / 2, cap = (v) => (v >= 9 ? 1 : Math.sqrt(Math.max(0, 1 - (1 - v / 9) ** 2)) * 0.72 + 0.28);
    let x = 0, y = 0;
    for (let d = 0; d <= Math.floor(left); d++) {
      const wave = Math.sin((d * 2 * Math.PI) / 145 + t * 10.5);
      const angle = lying + climb + wave * (free * (0.35 + 0.65 * (1 - d / left)) + whip * Math.min(1, Math.max(0, d - 14) / 60));
      const lips = 0.5 + 0.5 * ease((d - 8) / 30), near = cap(d) * (1 - held) + lips * held;
      bits.push({ x, y, angle, half: r * Math.min(near, cap(left - d)) });
      x += Math.cos(angle); y += Math.sin(angle);
    }
    const half = bits[Math.floor(bits.length / 2)], body = this.body(t), s = this.sign;
    const mouth = { x: body.x + s * this.reach, y: body.y + this.mouthY };
    const sx = (now.x - s * half.x) * (1 - held) + mouth.x * held, sy = (now.y - half.y) * (1 - held) + mouth.y * held;
    return bits.map((b) => ({ x: sx + s * b.x, y: sy + b.y, angle: s * b.angle, half: b.half }));
  }
}

// MARK: The strip

const FONT = '600 13px Figtree, sans-serif', FONT_QUIET = '400 13px Figtree, sans-serif', PAD = 13;

function letters(ctx, text) {
  const slash = text.indexOf("/"), site = slash < 0 ? text.length : slash;
  let x = PAD;
  const list = [...text].map((ch, i) => {
    const font = i < site ? FONT : FONT_QUIET;
    ctx.font = font;
    const width = ctx.measureText(ch).width, middle = x + width / 2;
    x += width;
    return { ch, font, middle };
  });
  return { list, length: x + PAD };
}

function drawStrip(ctx, meal, type, t) {
  const strip = meal.strip(t);
  if (strip.length < 3) return;
  const edge = (b, s) => [b.x - Math.sin(b.angle) * b.half * s, b.y + Math.cos(b.angle) * b.half * s];
  ctx.beginPath();
  strip.forEach((b, i) => ctx[i ? "lineTo" : "moveTo"](...edge(b, 1)));
  for (let i = strip.length - 1; i >= 0; i--) ctx.lineTo(...edge(strip[i], -1));
  ctx.closePath();
  ctx.fillStyle = color.paper; ctx.fill();
  ctx.strokeStyle = color.ink; ctx.lineWidth = 1.3; ctx.lineJoin = "round"; ctx.stroke();
  ctx.fillStyle = color.ink; ctx.textAlign = "center"; ctx.textBaseline = "middle";
  const gone = meal.eaten(t);
  for (const l of type.list) {
    const bit = strip[Math.floor((meal.sign > 0 ? l.middle : meal.length - l.middle) - gone)];
    if (!bit) continue;
    const scale = bit.half / (HEIGHT / 2);
    ctx.save(); ctx.translate(bit.x, bit.y); ctx.rotate(bit.angle); ctx.scale(scale, scale);
    ctx.font = l.font; ctx.fillText(l.ch, 0, 0.8); ctx.restore();
  }
}

// MARK: Drawing him

const path = (d) => new Path2D(d);
const BODY = path("M-24 2C-27 -8 -24 -16 -15 -20.5C-6 -25 4 -25 13 -21.5C22 -18 25.5 -12 25.5 -4C25.5 4 27 10 21 16C16 21.5 9 23.5 0 23.5C-13 23.5 -21 14 -24 2Z");
const SHADE = path("M-36 0C-24 13 -12 17.5 0 17.5C14 17.5 24 10 27 -8L40 30L-36 34Z");
const SHINE = path("M-18.5 -10.5C-14 -17.5 -7 -20.5 -1 -20.5");
const ANTENNA = path("M-10 -21C-12 -27 -8 -29 -14 -32");

function round(ctx, x, y, w, h, r, fill, line = 0) {
  ctx.beginPath(); ctx.roundRect(x, y, w, h, r); ctx.fillStyle = fill; ctx.fill();
  if (line) { ctx.strokeStyle = color.ink; ctx.lineWidth = line; ctx.stroke(); }
}
function oval(ctx, x, y, rx, ry, fill, line = 0) {
  ctx.beginPath(); ctx.ellipse(x, y, rx, ry, 0, 0, 7); ctx.fillStyle = fill; ctx.fill();
  if (line) { ctx.strokeStyle = color.ink; ctx.lineWidth = line; ctx.stroke(); }
}

/** Draws him around 0,0, about 50 wide. `look` runs from -1 to 1 each way. */
function drawLinkling(ctx, { mouth = 0.1, squash = 0, time = 0, look = { x: 0, y: 0 }, running = false, blink = true, fat = 0, wag = 0, line = 2, inMouth } = {}) {
  ctx.save();
  ctx.scale(1 + squash, 1 - squash);
  ctx.lineCap = ctx.lineJoin = "round";
  const step = running ? Math.sin(time * 24) * 2.6 : 0;
  round(ctx, -17 - fat * 3, 16 + step, 13, 10.5, 4.5, color.mintDark, line);
  round(ctx, 3 + fat * 3, 16 - step, 14, 10.5, 4.5, color.mintDark, line);

  ctx.save();
  ctx.translate(-10, -21); ctx.rotate(wag); ctx.translate(10, 21);
  ctx.strokeStyle = color.ink; ctx.lineWidth = 2.4 + line * 1.5; ctx.stroke(ANTENNA);
  ctx.strokeStyle = color.mintDark; ctx.lineWidth = 2.2; ctx.stroke(ANTENNA);
  oval(ctx, -13.5, -32.5, 4.4, 4.4, color.amber, line);
  ctx.restore();

  ctx.save();
  // A full belly widens him below the eyes.
  if (fat) { ctx.scale(1 + 0.16 * fat, 1 + 0.03 * fat); }
  ctx.fillStyle = color.mint; ctx.fill(BODY);
  ctx.save(); ctx.clip(BODY); ctx.fillStyle = "#45cf9f"; ctx.fill(SHADE); ctx.restore();
  ctx.strokeStyle = color.ink; ctx.lineWidth = line; ctx.stroke(BODY);
  ctx.strokeStyle = "#ffffff"; ctx.globalAlpha = 0.85; ctx.lineWidth = 2.4; ctx.stroke(SHINE); ctx.globalAlpha = 1;
  ctx.restore();

  const cycle = time % 5.1, shut = blink && cycle > 4.84 && cycle < 5;
  for (const x of [-9, 4]) {
    if (shut) { round(ctx, x - 4.6, -5.8, 9.2, 1.8, 0.9, color.ink); continue; }
    oval(ctx, x, -5, 4.6, 5.3, color.ink);
    oval(ctx, x + 0.4 + look.x * 1.9, -5.6 + look.y * 2.4, 1.75, 1.75, "#fff");
  }
  oval(ctx, -15, 3.6, 3.6, 2, color.coral);

  ctx.save();
  if (!running) { ctx.translate(1.7, -0.6); ctx.scale(0.84, 0.88); }
  const h = 7.8 + mouth * 15.5, w = 21.5 + mouth * 2, top = 3.5 - h / 2, jaw = new Path2D();
  jaw.roundRect(10, top, w, h, 6);
  ctx.fillStyle = color.ink; ctx.fill(jaw);
  ctx.save(); ctx.clip(jaw);
  oval(ctx, 19, top + h + 1.6 - mouth * 3.4, 7, 4.4, color.coral);
  inMouth?.();
  ctx.fillStyle = color.tooth;
  const fang = (x, y, l, b) => { ctx.beginPath(); ctx.moveTo(x - b / 2, y); ctx.quadraticCurveTo(x - b * 0.16, y + l * 0.9, x + 0.3, y + l); ctx.quadraticCurveTo(x + b * 0.3, y + l * 0.8, x + b / 2, y); ctx.fill(); };
  fang(16.3, top, 5 + mouth * 2.3, 6); fang(25.2, top, 5.6 + mouth * 2.6, 6.2);
  if (mouth > 0.32) fang(26.4, top + h, -4.4, 5.2);
  ctx.restore();
  ctx.strokeStyle = color.ink; ctx.lineWidth = line; ctx.stroke(jaw);
  ctx.restore();
  ctx.restore();
}

/** Hanging upside down by his paws. `out` runs from 0, tucked behind the notch, to 1. */
function drawHanging(ctx, { out = 1, swing = 0, time = 0, active = false, body = true, look, mouth, squash = 0, wag = 0, line } = {}) {
  if (body && out > 0) {
    ctx.save();
    ctx.translate(0, (active ? 11.2 : 8.7) + Math.sin(time * 2.2) * 0.8 - 56 * (1 - out));
    ctx.rotate(Math.PI + swing);
    drawLinkling(ctx, { mouth: mouth ?? (active ? 0.38 : 0.1), squash: squash + clamp((1 - out) * 0.25, -0.1, 0.1), time, look: look && { x: -look.x, y: -look.y }, wag, line });
    ctx.restore();
  }
}
function drawPaws(ctx, out = 1) {
  const y = -16 * (1 - Math.min(1, out));
  ctx.lineCap = "round";
  for (const side of [-1, 1]) {
    round(ctx, side * 31 - 6.5, y - 4, 13, 14.5, 5.5, color.mint, 1.8);
    ctx.strokeStyle = color.ink; ctx.lineWidth = 1.2;
    for (const i of [-2, 2]) { ctx.beginPath(); ctx.moveTo(side * 31 + i, y + 6.6); ctx.lineTo(side * 31 + i, y + 9.4); ctx.stroke(); }
  }
}

/** A whole meal at time t. The context is in strip units. */
function drawMeal(ctx, meal, type, t, time) {
  if (meal.reduced) {
    ctx.globalAlpha = 1 - ease((t - meal.caught) / (meal.eatenAt - meal.caught)); drawStrip(ctx, meal, type, 0); ctx.globalAlpha = 1;
    return;
  }
  const { big } = meal, launch = ease((t / meal.caught - 0.08) / 0.17), tuck = ease(((t - meal.gulped) / (meal.end - meal.gulped) - 0.73) / 0.27), away = launch * (1 - tuck);
  drawStrip(ctx, meal, type, t);
  // Drops as the end of the strip snaps in.
  const age = t - meal.eatenAt + 0.03;
  if (age > 0 && age < 0.45) {
    const from = meal.body(meal.eatenAt);
    [[70, -120], [120, -60], [95, 20], [40, -165]].forEach(([vx, vy], i) => {
      const r = big * (i % 2 ? 1.8 : 2.6) * (1 - (age / 0.45) ** 2);
      oval(ctx, from.x + meal.sign * big * (32 + vx * age), from.y + big * (3 + vy * age + 420 * age * age), r, r, i === 1 ? color.amber : color.paper, 1.2);
    });
  }
  const p = meal.body(t), returning = t > meal.gulped + 0.1, side = away < 0.25 ? 1 : returning ? (p.x > meal.home.x ? -1 : 1) : meal.sign;
  if (t < meal.caught || returning) {
    const past = meal.body(Math.max(0, t - 0.048)), speed = Math.hypot(p.x - past.x, p.y - past.y) / big;
    if (speed > 4) {
      ctx.save(); ctx.translate(p.x, p.y); ctx.rotate(Math.atan2(p.y - past.y, p.x - past.x)); ctx.scale(big, big);
      ctx.strokeStyle = color.ink; ctx.lineWidth = 2; ctx.lineCap = "round"; ctx.globalAlpha = away;
      for (const j of [-1, 0, 1]) { ctx.beginPath(); ctx.moveTo(-31, j * 10); ctx.lineTo(-31 - Math.min(24, speed) * (j ? 0.55 : 1), j * 10); ctx.stroke(); }
      ctx.restore();
    }
  }
  const scale = big * meal.swell(t), base = ctx.getTransform();
  ctx.save(); ctx.translate(p.x, p.y); ctx.rotate((1 - away) * Math.PI * side); ctx.scale(side * scale, scale);
  drawLinkling(ctx, { ...meal.pose(t), time, look: { x: 1, y: 0.2 }, running: away > 0.2, blink: false, inMouth: () => {
    if (t < meal.caught - 0.1) return;
    ctx.save(); ctx.setTransform(base); drawStrip(ctx, meal, type, t); ctx.restore();
  } });
  ctx.restore();
}
