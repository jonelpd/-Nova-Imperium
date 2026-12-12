// Nova Imperium · Repetición cinematográfica de batallas (Alpha 1.2)
// Reproduce ronda a ronda el informe que genera backend/combat.py: cada informe
// guarda los supervivientes de ambos bandos tras cada ronda y la potencia de
// fuego, así que la animación es fiel al resultado real. Sin dependencias y sin
// estilos en línea: compatible con la CSP estricta de online.html.

export const MILITARY = ["ligera","caza_pesado","pesada","bombardero","destructor","crucero","crucero_batalla","acorazado","dreadnought","insignia"];
export const DEFENSES = ["defensa_ataque","defensa_pesada","defensa_ionica","defensa_artilleria","defensa_plasma","defensa_fortaleza","defensa_escudo","defensa_escudo_mayor"];
const SUPPORT = {colonizadora:16, espionaje:7, carga:15, reciclaje:17};
const SUPPORT_ORDER = ["carga","reciclaje","colonizadora","espionaje"];
const UNARMED = new Set(["colonizadora","espionaje","carga","reciclaje","defensa_escudo","defensa_escudo_mayor"]);
export const RACE_STYLE = {
  aster:   {name:"Aster",    hull:["#c3cfdb","#5d6c7d","#28323e"], trim:"#e8c581", glow:"#5fb4ff", shot:"#ffd98a", shotGlow:"#6fbfff", atmo:"#4f9cff", planet:["#3b6f9e","#14283f"]},
  veyrathi:{name:"Veyrathi", hull:["#ffffff","#dcd6f2","#8e86b8"], trim:"#b7f3ff", glow:"#c79bff", shot:"#f4fdff", shotGlow:"#9fe8ff", atmo:"#b58cff", planet:["#7b8fd6","#2a2a5c"]},
  kharzul: {name:"Khar'Zul", hull:["#a8434f","#6a1f2b","#2c0b12"], trim:"#ffb347", glow:"#ffb347", shot:"#c6ff4a", shotGlow:"#7dff3a", atmo:"#ff7a3a", planet:["#8a3424","#2a0d08"]},
  nexari:  {name:"Nexari",   hull:["#d5dee6","#4a545e","#15191d"], trim:"#c9d6df", glow:"#3ff6e0", shot:"#b8fff6", shotGlow:"#3ff6e0", atmo:"#3ff6e0", planet:["#5d6b78","#1a2026"]}
};
const style = race => RACE_STYLE[race] || RACE_STYLE.aster;

export const isDefense = role => String(role || "").startsWith("defensa");
export function unitSize(role){
  const m = MILITARY.indexOf(role); if (m >= 0) return 12 + m * 4.8;
  const d = DEFENSES.indexOf(role); if (d >= 0) return 13 + Math.min(d, 5) * 3.2;
  return SUPPORT[role] || 12;
}
/** Cuántas siluetas representan a un grupo (una silueta puede valer por varias unidades). */
export function spriteBudget(count){ return count > 0 ? Math.min(count, 10, Math.max(1, Math.ceil(Math.sqrt(count) * 1.25))) : 0; }
/** Siluetas visibles cuando quedan `count` de `count0` unidades; nunca 0 si sobrevive alguna. */
export function visibleSprites(k, count0, count){
  if (!(count > 0) || !(count0 > 0)) return 0;
  return Math.max(1, Math.min(k, Math.round(k * count / count0)));
}
const roleRank = role => { const m = MILITARY.indexOf(role); if (m >= 0) return m; const d = DEFENSES.indexOf(role); if (d >= 0) return 20 + d; return 40 + SUPPORT_ORDER.indexOf(role); };
const fmt = n => new Intl.NumberFormat("es-ES", {useGrouping: "always"}).format(n);
const num = v => { const n = Number(v); return Number.isFinite(n) && n > 0 ? n : 0; };

/**
 * Convierte un informe de batalla en un plan reproducible.
 * lookup(id) → {name, role, race, art} (art: hay ilustración pintada en assets/hd/<id>.webp).
 */
export function planBattle(report, lookup = () => ({})){
  const info = id => ({name: id, role: "ligera", race: "aster", art: false, ...(lookup(id) || {})});
  const initial = key => {
    const r = report?.[key] || {}, init = {};
    for (const src of [r.survivors, r.losses]) for (const [id, v] of Object.entries(src || {})) init[id] = (init[id] || 0) + num(v);
    return init;
  };
  const rounds = Array.isArray(report?.rounds) ? report.rounds : [];
  const build = key => {
    const init = initial(key), ids = Object.keys(init).filter(id => init[id] > 0);
    const votes = {};
    for (const id of ids) { const r = info(id).race; votes[r] = (votes[r] || 0) + init[id]; }
    const race = Object.entries(votes).sort((a, b) => b[1] - a[1])[0]?.[0] || "aster";
    const groups = ids.map(id => { const u = info(id); return {id, name: u.name, role: u.role, race: u.race || race, art: !!u.art, defense: isDefense(u.role), count0: init[id], k: spriteBudget(init[id]), size: unitSize(u.role)}; })
      .sort((a, b) => roleRank(a.role) - roleRank(b.role) || a.id.localeCompare(b.id));
    const total = groups.reduce((s, g) => s + g.k, 0), cap = 64;
    if (total > cap) for (const g of groups) g.k = Math.max(1, Math.floor(g.k * cap / total));
    const field = key === "attacker" ? "attackerRemaining" : "defenderRemaining";
    const states = [init, ...rounds.map(r => { const s = {}; for (const id of ids) s[id] = num(r?.[field]?.[id]); return s; })];
    return {race, groups, states};
  };
  const attacker = build("attacker"), defender = build("defender");
  const frames = rounds.map((r, i) => ({
    round: Number(r?.round) || i + 1,
    fire: {attacker: num(r?.attackerFireTicks), defender: num(r?.defenderFireTicks)},
    before: {attacker: attacker.states[i], defender: defender.states[i]},
    after: {attacker: attacker.states[i + 1], defender: defender.states[i + 1]}
  }));
  return {
    title: report?.title || "", coords: report?.coords || "", outcome: report?.outcome || "draw", deepSpace: !!report?.deepSpace,
    viewer: report?.side === "defender" ? "defender" : "attacker",
    loot: report?.loot || null, conquest: report?.conquest || null,
    sides: {attacker, defender}, frames
  };
}

const plural = (n, name) => fmt(n) + " × " + name;
function lossList(side, before, after){
  return side.groups.map(g => [g, (before[g.id] || 0) - (after[g.id] || 0)]).filter(([, n]) => n > 0).map(([g, n]) => plural(n, g.name));
}
const join = list => list.length > 1 ? list.slice(0, -1).join(", ") + " y " + list.at(-1) : list[0] || "";
/** Resumen en texto de una ronda (se anuncia a lectores de pantalla). */
export function roundSummary(plan, i){
  const f = plan.frames[i]; if (!f) return "";
  const la = lossList(plan.sides.attacker, f.before.attacker, f.after.attacker), ld = lossList(plan.sides.defender, f.before.defender, f.after.defender);
  return "Ronda " + f.round + ". Atacante: " + (la.length ? "pierde " + join(la) : "sin bajas") + ". Defensor: " + (ld.length ? "pierde " + join(ld) : "sin bajas") + ".";
}
/** Resultado contado desde el punto de vista de quien lee el informe. */
export function outcomeLabel(plan){
  if (plan.outcome === "draw") return {title: "Empate", tone: "draw", text: "Ningún bando logra imponerse tras " + plan.frames.length + " rondas."};
  if (plan.outcome === "mutual_destruction") return {title: "Destrucción mutua", tone: "loss", text: "Ambas fuerzas quedan aniquiladas."};
  const won = plan.outcome === plan.viewer;
  const who = plan.outcome === "attacker" ? "El atacante" : "El defensor";
  return {title: won ? "Victoria" : "Derrota", tone: won ? "win" : "loss", text: who + " domina el campo tras " + plan.frames.length + (plan.frames.length === 1 ? " ronda." : " rondas.")};
}

/* ---------------------------------------------------------------- dibujo -- */
const W = 1280, H = 720;
function rng(seed){ let s = 0; for (const c of String(seed)) s = (s * 31 + c.charCodeAt(0)) >>> 0; s = s || 1; return () => ((s = (s * 1664525 + 1013904223) >>> 0) / 4294967296); }
const glyphCache = new Map();
/** Silueta de nave o defensa, prerenderizada mirando a la derecha (o hacia arriba si es defensa). */
export function glyph(race, role, size){
  const key = race + "|" + role + "|" + Math.round(size);
  if (glyphCache.has(key)) return glyphCache.get(key);
  const st = style(race), pad = size * 1.5, c = document.createElement("canvas");
  c.width = c.height = Math.ceil((size + pad) * 2);
  const g = c.getContext("2d"), s = size; g.translate(c.width / 2, c.height / 2);
  const hull = (x0, y0, x1, y1) => { const gr = g.createLinearGradient(x0, y0, x1, y1); gr.addColorStop(0, st.hull[0]); gr.addColorStop(.45, st.hull[1]); gr.addColorStop(1, st.hull[2]); return gr; };
  const glow = (x, y, r, col) => { const gr = g.createRadialGradient(x, y, 0, x, y, r); gr.addColorStop(0, "#ffffff"); gr.addColorStop(.25, col); gr.addColorStop(1, col + "00"); g.fillStyle = gr; g.beginPath(); g.arc(x, y, r, 0, Math.PI * 2); g.fill(); };
  const big = s > 24;
  if (isDefense(role)) {
    const shield = role.includes("escudo");
    g.fillStyle = hull(0, -s, 0, s * .6);
    g.beginPath(); g.moveTo(-s * .9, s * .55); g.lineTo(-s * .7, 0); g.quadraticCurveTo(0, -s * .55, s * .7, 0); g.lineTo(s * .9, s * .55); g.closePath(); g.fill();
    g.strokeStyle = st.trim; g.lineWidth = Math.max(1, s * .06); g.stroke();
    if (shield) { glow(0, -s * .25, s * .9, st.glow); g.strokeStyle = st.glow; g.lineWidth = Math.max(1, s * .08); g.beginPath(); g.moveTo(0, -s * .2); g.lineTo(0, -s * 1.05); g.stroke(); }
    else {
      g.save(); g.rotate(-Math.PI / 4); g.fillStyle = st.hull[1];
      const bl = s * (role === "defensa_artilleria" || role === "defensa_fortaleza" ? 1.15 : .95);
      g.fillRect(0, -s * .09, bl, s * .18);
      if (role === "defensa_artilleria" || role === "defensa_fortaleza") { g.fillRect(0, -s * .32, bl * .9, s * .12); g.fillRect(0, s * .2, bl * .9, s * .12); }
      g.restore(); glow(0, -s * .1, s * .45, st.glow);
    }
    glyphCache.set(key, c); return c;
  }
  g.shadowColor = st.glow; g.shadowBlur = s * .35;
  if (race === "veyrathi") {
    g.fillStyle = hull(0, -s * .5, 0, s * .5);
    g.beginPath(); g.moveTo(s, 0); g.bezierCurveTo(s * .35, -s * .55, -s * .55, -s * .5, -s * .85, -s * .12); g.lineTo(-s * .55, 0); g.lineTo(-s * .85, s * .12); g.bezierCurveTo(-s * .55, s * .5, s * .35, s * .55, s, 0); g.fill();
    g.fillStyle = st.hull[0];
    for (const d of [-1, 1]) { g.beginPath(); g.moveTo(s * .1, d * s * .25); g.quadraticCurveTo(-s * .45, d * s * .95, -s * .95, d * s * .7); g.quadraticCurveTo(-s * .4, d * s * .5, s * .1, d * s * .25); g.fill(); }
    g.shadowBlur = 0; glow(s * .1, 0, s * .38, st.trim); glow(-s * .8, 0, s * .3, st.glow);
  } else if (race === "kharzul") {
    g.fillStyle = hull(0, -s * .5, 0, s * .5);
    g.beginPath(); g.ellipse(0, 0, s * .95, s * .42, 0, 0, Math.PI * 2); g.fill();
    g.shadowBlur = 0; g.strokeStyle = st.hull[2]; g.lineWidth = Math.max(1, s * .05);
    for (let i = -2; i <= 2; i++) { g.beginPath(); g.ellipse(i * s * .3, 0, s * .12, s * .38, 0, -Math.PI / 2, Math.PI / 2); g.stroke(); }
    g.strokeStyle = st.hull[0]; g.lineWidth = Math.max(1, s * .07);
    for (const d of [-1, 1]) { g.beginPath(); g.moveTo(s * .85, d * s * .12); g.quadraticCurveTo(s * 1.2, d * s * .3, s * 1.05, d * s * .5); g.stroke(); }
    g.strokeStyle = st.hull[1]; g.lineWidth = Math.max(1, s * .05);
    for (const d of [-.25, 0, .25]) { g.beginPath(); g.moveTo(-s * .9, d * s); g.quadraticCurveTo(-s * 1.3, d * s * 1.6 + s * .15, -s * 1.6, d * s * 2); g.stroke(); }
    for (let i = 0; i < (big ? 6 : 3); i++) glow(-s * .5 + i * s * .2, (i % 2 ? -1 : 1) * s * .14, s * .12, st.glow);
  } else if (race === "nexari") {
    g.fillStyle = hull(0, -s * .5, 0, s * .5);
    g.beginPath(); g.moveTo(s, 0); g.lineTo(s * .35, -s * .38); g.lineTo(-s * .6, -s * .38); g.lineTo(-s * .85, 0); g.lineTo(-s * .6, s * .38); g.lineTo(s * .35, s * .38); g.closePath(); g.fill();
    g.shadowBlur = 0; g.strokeStyle = st.trim; g.lineWidth = Math.max(1, s * .04); g.stroke();
    g.strokeStyle = st.glow; g.lineWidth = Math.max(1, s * .05);
    g.beginPath(); g.moveTo(-s * .5, 0); g.lineTo(s * .6, 0); g.moveTo(-s * .2, -s * .2); g.lineTo(s * .2, -s * .2); g.moveTo(-s * .2, s * .2); g.lineTo(s * .2, s * .2); g.stroke();
    g.beginPath(); g.ellipse(-s * .78, 0, s * .16, s * .55, 0, 0, Math.PI * 2); g.stroke();
    glow(-s * .9, 0, s * .32, st.glow);
  } else {
    g.fillStyle = hull(0, -s * .5, 0, s * .5);
    g.beginPath(); g.moveTo(s, 0); g.lineTo(-s * .15, -s * .42); g.lineTo(-s * .78, -s * .36); g.lineTo(-s * .6, 0); g.lineTo(-s * .78, s * .36); g.lineTo(-s * .15, s * .42); g.closePath(); g.fill();
    g.shadowBlur = 0; g.strokeStyle = st.trim; g.lineWidth = Math.max(1, s * .06);
    g.beginPath(); g.moveTo(s * .82, 0); g.lineTo(-s * .55, 0); g.stroke();
    if (big) { g.fillStyle = st.hull[0]; for (let i = 0; i < 3; i++) { g.beginPath(); g.arc(s * (.35 - i * .3), (i % 2 ? -1 : 1) * s * .16, s * .07, 0, Math.PI * 2); g.fill(); } }
    for (const d of [-1, 1]) glow(-s * .75, d * s * .2, s * .26, st.glow);
  }
  glyphCache.set(key, c); return c;
}

/* ------------------------------------------------------------ escenario -- */
function layout(plan){
  const sprites = [];
  const place = (sideKey) => {
    const side = plan.sides[sideKey], att = sideKey === "attacker", rand = rng(plan.title + sideKey);
    const ships = side.groups.filter(g => !g.defense), defs = side.groups.filter(g => g.defense);
    const n = ships.length, front = att ? 560 : 720, span = 420, gap = n > 1 ? Math.min(78, span / (n - 1)) : 0;
    ships.forEach((g, c) => {
      const x0 = att ? front - c * gap : front + c * gap, sp = Math.max(g.size * 1.45, Math.min(56, 460 / Math.max(1, g.k - 1)));
      const cols = g.k * sp > 540 ? 2 : 1, perCol = Math.ceil(g.k / cols);
      for (let i = 0; i < g.k; i++) {
        const col = Math.floor(i / perCol), row = i % perCol, h = (Math.min(perCol, g.k - col * perCol) - 1) * sp;
        sprites.push({side: sideKey, g, idx: i, x: x0 + (att ? -1 : 1) * col * sp * .9 + (rand() - .5) * 10, y: 372 - h / 2 + row * sp + (c % 2 ? sp * .35 : 0) + (rand() - .5) * 8, phase: rand() * 6.28, dead: false, flash: 0});
      }
    });
    const slots = defs.reduce((s, g) => s + g.k, 0);
    let slot = 0;
    for (const g of defs) for (let i = 0; i < g.k; i++, slot++) {
      const a = Math.PI + (slots > 1 ? (slot / (slots - 1) - .5) * 1.25 : 0);
      sprites.push({side: sideKey, g, idx: i, ground: true, x: PLANET.x + Math.cos(a) * (PLANET.r - 6), y: PLANET.y + Math.sin(a) * (PLANET.r - 6), angle: a, phase: rand() * 6.28, dead: false, flash: 0});
    }
  };
  place("attacker"); place("defender");
  return sprites;
}
const PLANET = {x: 1560, y: 380, r: 560};

/* -------------------------------------------------------------- reproductor -- */
export function openReplay(plan, {art = id => "assets/hd/" + id + ".webp", onClose} = {}){
  const reduce = matchMedia("(prefers-reduced-motion: reduce)").matches;
  const opener = document.activeElement;
  const el = (tag, cls, text) => { const n = document.createElement(tag); if (cls) n.className = cls; if (text !== undefined) n.textContent = text; return n; };
  const root = el("div", "replay"); root.setAttribute("role", "dialog"); root.setAttribute("aria-modal", "true");
  root.setAttribute("aria-label", "Repetición de batalla" + (plan.title ? ": " + plan.title : ""));
  root.dataset.attacker = plan.sides.attacker.race; root.dataset.defender = plan.sides.defender.race;
  const head = el("header", "replay-head"), titles = el("div", "replay-titles");
  titles.append(el("small", undefined, "REPETICIÓN DE BATALLA" + (plan.coords ? " · " + plan.coords : "")), el("h2", undefined, plan.title || (plan.viewer === "attacker" ? "Tu ataque contra " : "Defensa frente a ") + style(plan.sides[plan.viewer === "attacker" ? "defender" : "attacker"].race).name));
  const dots = el("ol", "replay-rounds"); dots.setAttribute("aria-label", "Rondas");
  const close = el("button", "replay-close", "✕"); close.type = "button"; close.setAttribute("aria-label", "Cerrar repetición");
  head.append(titles, dots, close);
  const stage = el("div", "replay-stage"), canvas = el("canvas"); canvas.setAttribute("role", "img");
  canvas.setAttribute("aria-label", "Animación de la batalla entre " + style(plan.sides.attacker.race).name + " y " + style(plan.sides.defender.race).name);
  const banner = el("div", "replay-banner"); banner.setAttribute("aria-hidden", "true");
  stage.append(canvas, banner);
  const panels = {};
  for (const key of ["attacker", "defender"]) {
    const side = plan.sides[key], aside = el("aside", "replay-side is-" + key); aside.dataset.race = side.race;
    const mine = plan.viewer === key;
    aside.append(el("h3", undefined, (key === "attacker" ? "Atacante" : "Defensor") + (mine ? " · tú" : "")), el("p", "replay-race", style(side.race).name));
    const list = el("ul"), rows = {};
    for (const g of side.groups) {
      const li = el("li"), thumb = g.art ? el("img") : el("canvas");
      if (g.art) { thumb.src = art(g.id); thumb.alt = ""; thumb.loading = "lazy"; }
      else { thumb.width = 112; thumb.height = 64; const t = thumb.getContext("2d"), gl = glyph(g.race, g.role, 22); t.fillStyle = "#050b14"; t.fillRect(0, 0, 112, 64); t.drawImage(gl, 56 - gl.width / 2, 32 - gl.height / 2); }
      thumb.className = "replay-thumb";
      const name = el("span", "replay-name", g.name), count = el("span", "replay-count"), bar = el("span", "replay-bar"), fill = el("span");
      bar.append(fill); li.append(thumb, name, count, bar); list.append(li); rows[g.id] = {li, count, fill};
    }
    aside.append(list); panels[key] = rows;
    if (!side.groups.length) aside.append(el("p", "replay-empty", "Sin fuerzas en el campo."));
    root.append(aside);
  }
  const controls = el("footer", "replay-controls");
  const btn = (text, label) => { const b = el("button", undefined, text); b.type = "button"; b.setAttribute("aria-label", label); b.title = label; controls.append(b); return b; };
  const bRestart = btn("⟲", "Reiniciar"), bPrev = btn("◀", "Ronda anterior"), bPlay = btn("❚❚", "Pausa"), bNext = btn("▶", "Ronda siguiente"), bEnd = btn("⏭", "Ir al resultado"), bSpeed = btn("1×", "Velocidad de reproducción");
  const live = el("p", "replay-live"); live.setAttribute("aria-live", "polite");
  root.append(head, stage, controls, live);
  root.insertBefore(head, root.firstChild);
  document.body.append(root); document.documentElement.classList.add("replay-open");
  const roundDots = [];
  plan.frames.forEach((f, i) => { const li = el("li"), b = el("button", undefined, String(f.round)); b.type = "button"; b.setAttribute("aria-label", "Ir a la ronda " + f.round); b.addEventListener("click", () => seek(i, true)); li.append(b); dots.append(li); roundDots.push(b); });
  { const li = el("li"), b = el("button", "is-result", "★"); b.type = "button"; b.setAttribute("aria-label", "Ver resultado"); b.addEventListener("click", () => seek(plan.frames.length, false)); li.append(b); dots.append(li); roundDots.push(b); }

  // Estado
  const ctx = canvas.getContext("2d"), sprites = layout(plan), byGroup = new Map();
  for (const s of sprites) { const k = s.side + "|" + s.g.id; if (!byGroup.has(k)) byGroup.set(k, []); byGroup.get(k).push(s); }
  const shieldGroups = plan.sides.defender.groups.filter(g => g.role.startsWith("defensa_escudo"));
  let round = -1, u = 0, playing = !reduce, speed = 1, last = performance.now(), raf = 0, shake = 0, introT = reduce ? 1 : 0, shots = [], fx = [], deaths = [], shieldAlpha = 0, shieldBreak = 0;
  const ROUND_S = 4.4, INTRO_S = 1.8;
  const stars = (() => { const c = document.createElement("canvas"); c.width = W; c.height = H; const g = c.getContext("2d"), r = rng(plan.title + "stars");
    const neb = (x, y, rad, col) => { const gr = g.createRadialGradient(x, y, 0, x, y, rad); gr.addColorStop(0, col); gr.addColorStop(1, "#0000"); g.fillStyle = gr; g.fillRect(0, 0, W, H); };
    g.fillStyle = "#02050b"; g.fillRect(0, 0, W, H);
    neb(260, 200, 520, style(plan.sides.attacker.race).glow + "1c"); neb(1000, 520, 560, style(plan.sides.defender.race).atmo + "22"); neb(640, 360, 380, "#ffffff08");
    for (let i = 0; i < 520; i++) { const b = r(); g.fillStyle = "rgba(255,255,255," + (b * b * .9 + .05).toFixed(3) + ")"; const sz = b > .97 ? 1.8 : b > .85 ? 1.2 : .7; g.fillRect(r() * W, r() * H, sz, sz); }
    if (plan.deepSpace) { neb(980, 360, 420, "#7e5cff1a"); neb(1100, 200, 260, "#3ff6e012"); return c; }
    // planeta defensor
    const st = style(plan.sides.defender.race), pg = g.createRadialGradient(PLANET.x - PLANET.r * .55, PLANET.y - PLANET.r * .2, PLANET.r * .1, PLANET.x, PLANET.y, PLANET.r);
    pg.addColorStop(0, st.planet[0]); pg.addColorStop(.7, st.planet[1]); pg.addColorStop(1, "#000");
    g.save(); g.shadowColor = st.atmo; g.shadowBlur = 60; g.fillStyle = pg; g.beginPath(); g.arc(PLANET.x, PLANET.y, PLANET.r, 0, Math.PI * 2); g.fill(); g.restore();
    g.save(); g.beginPath(); g.arc(PLANET.x, PLANET.y, PLANET.r, 0, Math.PI * 2); g.clip();
    for (let i = 0; i < 60; i++) { const a = Math.PI * (.6 + r() * .8), d = PLANET.r * (.3 + r() * .7); g.fillStyle = "rgba(255,255,255," + (r() * .05).toFixed(3) + ")"; g.beginPath(); g.ellipse(PLANET.x + Math.cos(a) * d, PLANET.y + Math.sin(a) * d, 40 + r() * 120, 8 + r() * 20, a, 0, Math.PI * 2); g.fill(); }
    g.restore();
    g.strokeStyle = st.atmo + "aa"; g.lineWidth = 3; g.beginPath(); g.arc(PLANET.x, PLANET.y, PLANET.r + 2, 0, Math.PI * 2); g.stroke();
    return c; })();

  function aliveFor(state){
    for (const s of sprites) s.dead = s.idx >= visibleSprites(s.g.k, s.g.count0, state[s.side][s.g.id] || 0), s.flash = 0;
  }
  function stateAt(i){ return i < plan.frames.length ? plan.frames[i].before : {attacker: plan.sides.attacker.states.at(-1), defender: plan.sides.defender.states.at(-1)}; }
  function updatePanels(state){
    for (const key of ["attacker", "defender"]) for (const g of plan.sides[key].groups) {
      const r = panels[key][g.id], n = state[key][g.id] || 0;
      r.count.textContent = fmt(n) + " / " + fmt(g.count0);
      r.fill.style.width = (100 * n / g.count0).toFixed(1) + "%";
      r.li.classList.toggle("is-lost", n === 0);
    }
    const sh = shieldGroups.reduce((s, g) => s + (state.defender[g.id] || 0), 0);
    shieldAlpha = sh > 0 ? 1 : 0;
  }
  function planRound(i){
    shots = []; deaths = [];
    const f = plan.frames[i]; if (!f) return;
    const r = rng(plan.title + "round" + i);
    for (const key of ["attacker", "defender"]) {
      const foe = key === "attacker" ? "defender" : "attacker";
      for (const g of plan.sides[foe].groups) {
        const list = byGroup.get(foe + "|" + g.id) || [], vb = visibleSprites(g.k, g.count0, f.before[foe][g.id] || 0), va = visibleSprites(g.k, g.count0, f.after[foe][g.id] || 0);
        for (const s of list) if (s.idx >= va && s.idx < vb) deaths.push({s, t: .5 + r() * .32});
      }
      const shooters = sprites.filter(s => s.side === key && !s.dead && !UNARMED.has(s.g.role));
      const targets = sprites.filter(s => s.side === foe && !s.dead);
      if (!f.fire[key] || !shooters.length || !targets.length) continue;
      const n = Math.min(70, Math.max(8, Math.round(shooters.length * 1.4)));
      const doomed = deaths.filter(d => d.s.side === foe);
      for (let j = 0; j < n; j++) {
        const from = shooters[Math.floor(r() * shooters.length)], d = j < doomed.length ? doomed[j] : null;
        const to = d ? d.s : targets[Math.floor(r() * targets.length)], dur = .1 + r() * .12;
        const t0 = d ? Math.max(.06, d.t - dur - .04 - r() * .15) : .06 + r() * .52;
        shots.push({from, to, t0, dur, race: from.g.race, done: false, off: (r() - .5) * to.g.size * .5});
      }
    }
  }
  function seek(i, play){
    round = Math.max(0, Math.min(i, plan.frames.length)); u = 0; fx = []; shake = 0; introT = 1; shieldBreak = 0;
    aliveFor(stateAt(round)); updatePanels(stateAt(round)); planRound(round);
    if (round >= plan.frames.length) { playing = false; showResult(); } else { banner.className = "replay-banner"; banner.textContent = ""; if (play !== undefined) playing = play; flashBanner("RONDA " + plan.frames[round].round); }
    syncUi();
  }
  function flashBanner(text){ banner.textContent = text; banner.className = "replay-banner is-round"; void banner.offsetWidth; banner.classList.add("is-on"); }
  function showResult(){
    const o = outcomeLabel(plan), loot = plan.loot && (num(plan.loot.metal) + num(plan.loot.cristal) + num(plan.loot.hidrogeno)) > 0
      ? "Botín: " + ["metal", "cristal", "hidrogeno"].map(k => fmt(num(plan.loot[k])) + " " + (k === "hidrogeno" ? "hidrógeno" : k)).join(" · ") : "";
    banner.replaceChildren(el("strong", undefined, o.title), el("span", undefined, o.text), ...(loot ? [el("span", "replay-loot", loot)] : []));
    banner.className = "replay-banner is-result is-" + o.tone; void banner.offsetWidth; banner.classList.add("is-on");
    live.textContent = o.title + ". " + o.text + (loot ? " " + loot + "." : "");
  }
  function syncUi(){
    bPlay.textContent = playing ? "❚❚" : "▶"; bPlay.setAttribute("aria-label", playing ? "Pausa" : "Reproducir"); bPlay.title = bPlay.getAttribute("aria-label");
    bPrev.disabled = round <= 0 && u < .15; bNext.disabled = round >= plan.frames.length; bEnd.disabled = round >= plan.frames.length;
    roundDots.forEach((b, i) => { b.classList.toggle("is-current", i === round); b.classList.toggle("is-past", i < round); if (i === round) b.setAttribute("aria-current", "step"); else b.removeAttribute("aria-current"); });
  }
  function endRound(){
    const f = plan.frames[round];
    for (const d of deaths) if (!d.s.dead) explode(d.s);
    aliveFor(f.after); updatePanels(f.after);
    if (plan.sides.defender.race && shieldGroups.length && shieldGroups.every(g => (f.before.defender[g.id] || 0) > 0 && !(f.after.defender[g.id] > 0))) shieldBreak = 1;
    live.textContent = roundSummary(plan, round);
    round++; u = 0;
    if (round >= plan.frames.length) { playing = false; showResult(); }
    else { planRound(round); flashBanner("RONDA " + plan.frames[round].round); }
    syncUi();
  }
  function explode(s){
    s.dead = true; const st = style(s.g.race), n = reduce ? 4 : Math.round(8 + s.g.size * .9), r = rng(s.g.id + s.idx + round);
    const p = pos(s);
    fx.push({type: "flash", x: p.x, y: p.y, r: s.g.size * 2.4, life: .35, max: .35, col: "#fff2d6"});
    fx.push({type: "ring", x: p.x, y: p.y, r0: s.g.size * .5, r1: s.g.size * 3.2, life: .55, max: .55, col: st.glow});
    for (let i = 0; i < n; i++) { const a = r() * 6.283, v = 40 + r() * 170 * (s.g.size / 20); fx.push({type: "spark", x: p.x, y: p.y, vx: Math.cos(a) * v, vy: Math.sin(a) * v, life: .5 + r() * .7, max: 1.2, col: r() > .5 ? "#ffd27a" : st.glow, w: 1 + r() * 2}); }
    for (let i = 0; i < (reduce ? 1 : Math.ceil(s.g.size / 8)); i++) { const a = r() * 6.283; fx.push({type: "debris", x: p.x, y: p.y, vx: Math.cos(a) * 18, vy: Math.sin(a) * 18, rot: r() * 6, vr: (r() - .5) * 3, size: 2 + r() * s.g.size * .18, life: 3, max: 3, col: st.hull[1]}); }
    if (!reduce) shake = Math.min(14, shake + s.g.size * .22);
  }
  function pos(s, t = performance.now() / 1000){
    if (s.ground) return {x: s.x, y: s.y};
    const att = s.side === "attacker", k = Math.min(1, introT), e = 1 - Math.pow(1 - k, 3);
    const dx = att ? -(1 - e) * 700 : (1 - e) * 260;
    return {x: s.x + dx + Math.sin(t * .35 + s.phase) * 3, y: s.y + Math.sin(t * .8 + s.phase) * 2.5};
  }
  function drawShot(sh, k){
    const a = pos(sh.from), b0 = pos(sh.to), b = {x: b0.x + sh.off * .3, y: b0.y + sh.off}, st = style(sh.race);
    ctx.save(); ctx.globalCompositeOperation = "lighter"; ctx.lineCap = "round";
    if (sh.race === "veyrathi" || sh.race === "nexari") {
      const alpha = k < 1 ? Math.min(1, k * 4) : Math.max(0, 1 - (k - 1) * 5);
      if (alpha <= 0) { ctx.restore(); return; }
      let ex = b.x, ey = b.y;
      if (sh.race === "nexari") { const dx = b.x - a.x, dy = b.y - a.y, l = Math.hypot(dx, dy) || 1; ex = b.x + dx / l * 60; ey = b.y + dy / l * 60; }
      ctx.globalAlpha = alpha; ctx.strokeStyle = st.shotGlow; ctx.lineWidth = sh.race === "nexari" ? 3 : 5; ctx.shadowColor = st.shotGlow; ctx.shadowBlur = 12;
      ctx.beginPath(); ctx.moveTo(a.x, a.y); ctx.lineTo(ex, ey); ctx.stroke();
      ctx.strokeStyle = st.shot; ctx.lineWidth = 1.2; ctx.shadowBlur = 0; ctx.beginPath(); ctx.moveTo(a.x, a.y); ctx.lineTo(ex, ey); ctx.stroke();
    } else if (sh.race === "kharzul") {
      if (k > 1) { ctx.restore(); return; }
      const mx = (a.x + b.x) / 2, my = Math.min(a.y, b.y) - 80 - Math.abs(a.x - b.x) * .08;
      const q = (t) => ({x: (1 - t) * (1 - t) * a.x + 2 * (1 - t) * t * mx + t * t * b.x, y: (1 - t) * (1 - t) * a.y + 2 * (1 - t) * t * my + t * t * b.y});
      for (let i = 0; i < 5; i++) { const p = q(Math.max(0, k - i * .04)); ctx.globalAlpha = 1 - i * .18; ctx.fillStyle = i ? st.shotGlow : st.shot; ctx.shadowColor = st.shotGlow; ctx.shadowBlur = i ? 0 : 10; ctx.beginPath(); ctx.arc(p.x, p.y, 5.5 - i * .8, 0, 6.283); ctx.fill(); }
    } else {
      if (k > 1) { ctx.restore(); return; }
      const t1 = Math.min(1, k), t0 = Math.max(0, k - .22);
      const p0 = {x: a.x + (b.x - a.x) * t0, y: a.y + (b.y - a.y) * t0}, p1 = {x: a.x + (b.x - a.x) * t1, y: a.y + (b.y - a.y) * t1};
      ctx.strokeStyle = st.shotGlow; ctx.lineWidth = 4; ctx.globalAlpha = .55; ctx.beginPath(); ctx.moveTo(p0.x, p0.y); ctx.lineTo(p1.x, p1.y); ctx.stroke();
      ctx.strokeStyle = st.shot; ctx.lineWidth = 1.6; ctx.globalAlpha = 1; ctx.beginPath(); ctx.moveTo(p0.x, p0.y); ctx.lineTo(p1.x, p1.y); ctx.stroke();
    }
    ctx.restore();
  }
  function impact(sh){
    const b0 = pos(sh.to), x = b0.x + sh.off * .3, y = b0.y + sh.off, st = style(sh.race);
    sh.to.flash = 1;
    const shielded = sh.to.side === "defender" && shieldAlpha > 0;
    if (shielded) fx.push({type: "hex", x: x - 8, y, r: 12 + sh.to.g.size * .4, life: .45, max: .45, col: style(plan.sides.defender.race).glow});
    fx.push({type: "flash", x, y, r: 10 + sh.to.g.size * .3, life: .18, max: .18, col: st.shot});
    if (!reduce) for (let i = 0; i < 3; i++) fx.push({type: "spark", x, y, vx: (Math.random() - .5) * 140, vy: (Math.random() - .5) * 140, life: .3, max: .3, col: st.shotGlow, w: 1.2});
  }
  function regenPulse(){
    for (const s of sprites) if (!s.dead && s.g.race === "kharzul" && (MILITARY.indexOf(s.g.role) >= 2 || s.g.defense)) {
      const p = pos(s); fx.push({type: "ring", x: p.x, y: p.y, r0: s.g.size * .6, r1: s.g.size * 1.5, life: .6, max: .6, col: "#ffb347"});
    }
  }
  function draw(){
    const now = performance.now(), dt = Math.min(.05, (now - last) / 1000) * speed; last = now;
    if (introT < 1) introT = Math.min(1, introT + dt / INTRO_S);
    else if (playing && round < plan.frames.length) {
      const prev = u; u += dt / ROUND_S;
      for (const sh of shots) if (!sh.done && u >= sh.t0 + sh.dur) { sh.done = true; impact(sh); }
      for (const d of deaths) if (!d.s.dead && u >= d.t) explode(d.s);
      if (prev < .9 && u >= .9 && plan.frames[round]) regenPulse();
      if (u >= 1) endRound();
    }
    // tamaño del lienzo
    const box = stage.getBoundingClientRect(), fw = Math.max(1, Math.floor(Math.min(box.width, box.height * 16 / 9))), fh = Math.floor(fw * 9 / 16);
    if (canvas.style.width !== fw + "px") { canvas.style.width = fw + "px"; canvas.style.height = fh + "px"; }
    const dpr = Math.min(2, devicePixelRatio || 1), cw = Math.round(fw * dpr), ch = Math.round(fh * dpr);
    if (cw && (canvas.width !== cw || canvas.height !== ch)) { canvas.width = cw; canvas.height = ch; }
    const sc = Math.min(canvas.width / W, canvas.height / H);
    ctx.setTransform(1, 0, 0, 1, 0, 0); ctx.fillStyle = "#02050b"; ctx.fillRect(0, 0, canvas.width, canvas.height);
    const sx = (Math.random() - .5) * shake, sy = (Math.random() - .5) * shake; shake = Math.max(0, shake - dt * 40);
    ctx.setTransform(sc, 0, 0, sc, (canvas.width - W * sc) / 2 + sx * sc, (canvas.height - H * sc) / 2 + sy * sc);
    ctx.drawImage(stars, 0, 0);
    // escudo planetario
    if (shieldAlpha > 0 || shieldBreak > 0) {
      const st = style(plan.sides.defender.race), a = shieldAlpha > 0 ? .5 + Math.sin(now / 600) * .08 : shieldBreak;
      ctx.save(); ctx.globalCompositeOperation = "lighter"; ctx.globalAlpha = Math.max(0, a);
      const gr = ctx.createRadialGradient(PLANET.x, PLANET.y, PLANET.r, PLANET.x, PLANET.y, PLANET.r + 70);
      gr.addColorStop(0, st.glow + "00"); gr.addColorStop(.75, st.glow + "33"); gr.addColorStop(1, st.glow + "00");
      ctx.fillStyle = gr; ctx.beginPath(); ctx.arc(PLANET.x, PLANET.y, PLANET.r + 70, 0, 6.283); ctx.fill();
      ctx.strokeStyle = st.glow; ctx.lineWidth = 1.5; ctx.setLineDash(shieldAlpha > 0 ? [] : [14, 18]); ctx.beginPath(); ctx.arc(PLANET.x, PLANET.y, PLANET.r + 52 + (1 - a) * 40, 0, 6.283); ctx.stroke();
      ctx.restore();
      if (shieldAlpha === 0) shieldBreak = Math.max(0, shieldBreak - dt * .8);
    }
    const t = now / 1000;
    for (const s of sprites) {
      if (s.dead) continue;
      const p = pos(s, t), gl = glyph(s.g.race, s.g.role, s.g.size);
      ctx.save(); ctx.translate(p.x, p.y);
      if (s.ground) ctx.rotate(s.angle + Math.PI / 2); else if (s.side === "defender") ctx.scale(-1, 1);
      if (introT < 1 && s.side === "defender" && !s.ground) ctx.globalAlpha = introT;
      ctx.drawImage(gl, -gl.width / 2, -gl.height / 2);
      if (s.flash > 0) { ctx.globalCompositeOperation = "lighter"; ctx.globalAlpha = s.flash * .7; ctx.drawImage(gl, -gl.width / 2, -gl.height / 2); s.flash = Math.max(0, s.flash - dt * 6); }
      ctx.restore();
    }
    if (round < plan.frames.length) for (const sh of shots) { if (u >= sh.t0) drawShot(sh, (u - sh.t0) / sh.dur); }
    ctx.save(); ctx.globalCompositeOperation = "lighter";
    fx = fx.filter(f => (f.life -= dt) > 0);
    for (const f of fx) {
      const k = f.life / f.max;
      if (f.type === "spark") { f.x += f.vx * dt; f.y += f.vy * dt; f.vx *= .96; f.vy *= .96; ctx.globalAlpha = k; ctx.fillStyle = f.col; ctx.fillRect(f.x, f.y, f.w, f.w); }
      else if (f.type === "flash") { ctx.globalAlpha = k; const gr = ctx.createRadialGradient(f.x, f.y, 0, f.x, f.y, f.r); gr.addColorStop(0, f.col); gr.addColorStop(1, f.col + "00"); ctx.fillStyle = gr; ctx.beginPath(); ctx.arc(f.x, f.y, f.r, 0, 6.283); ctx.fill(); }
      else if (f.type === "ring") { ctx.globalAlpha = k * .8; ctx.strokeStyle = f.col; ctx.lineWidth = 2; ctx.beginPath(); ctx.arc(f.x, f.y, f.r1 - (f.r1 - f.r0) * k, 0, 6.283); ctx.stroke(); }
      else if (f.type === "hex") { ctx.globalAlpha = k; ctx.strokeStyle = f.col; ctx.lineWidth = 1.5; ctx.beginPath(); for (let i = 0; i < 7; i++) { const a = i * Math.PI / 3, rr = f.r * (1.4 - k * .4); ctx[i ? "lineTo" : "moveTo"](f.x + Math.cos(a) * rr, f.y + Math.sin(a) * rr); } ctx.stroke(); }
      else if (f.type === "debris") { ctx.globalCompositeOperation = "source-over"; f.x += f.vx * dt; f.y += f.vy * dt; f.rot += f.vr * dt; ctx.globalAlpha = Math.min(1, k * 2) * .8; ctx.save(); ctx.translate(f.x, f.y); ctx.rotate(f.rot); ctx.fillStyle = f.col; ctx.fillRect(-f.size / 2, -f.size / 3, f.size, f.size * .66); ctx.restore(); ctx.globalCompositeOperation = "lighter"; }
    }
    ctx.restore();
    raf = requestAnimationFrame(draw);
  }

  // Controles
  const finish = () => { cancelAnimationFrame(raf); removeEventListener("keydown", onKey, true); root.remove(); document.documentElement.classList.remove("replay-open"); opener?.focus?.(); onClose?.(); };
  const onKey = e => {
    if (e.key === "Escape") { e.preventDefault(); finish(); }
    else if (e.key === " " && e.target.tagName !== "BUTTON") { e.preventDefault(); togglePlay(); }
    else if (e.key === "ArrowRight") { e.preventDefault(); if (round < plan.frames.length) seek(round + 1, playing); }
    else if (e.key === "ArrowLeft") { e.preventDefault(); seek(u > .15 ? round : round - 1, playing); }
    else if (e.key === "Tab") { const f = [...root.querySelectorAll("button:not(:disabled)")]; if (!f.length) return; const i = f.indexOf(document.activeElement); if (e.shiftKey && i <= 0) { e.preventDefault(); f.at(-1).focus(); } else if (!e.shiftKey && i === f.length - 1) { e.preventDefault(); f[0].focus(); } }
  };
  function togglePlay(){ if (round >= plan.frames.length) { seek(0, true); return; } playing = !playing; syncUi(); }
  close.addEventListener("click", finish);
  bPlay.addEventListener("click", togglePlay);
  bRestart.addEventListener("click", () => { introT = reduce ? 1 : 0; seek(0, true); introT = reduce ? 1 : 0; });
  bPrev.addEventListener("click", () => seek(u > .15 ? round : round - 1, playing));
  bNext.addEventListener("click", () => seek(round + 1, playing));
  bEnd.addEventListener("click", () => seek(plan.frames.length, false));
  bSpeed.addEventListener("click", () => { speed = speed === 1 ? 2 : speed === 2 ? .5 : 1; bSpeed.textContent = (speed === .5 ? "½" : speed) + "×"; });
  addEventListener("keydown", onKey, true);
  if (plan.frames.length) { seek(0, !reduce); introT = reduce ? 1 : 0; } else seek(0, false);
  close.focus();
  raf = requestAnimationFrame(t => { last = t; draw(t); });
  return {close: finish, seek, get round(){ return round; }, get playing(){ return playing; }};
}
