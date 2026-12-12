// Alpha 1.8 · Lunas. Funciones puras (vista, nombres por raza, avisos) y el dibujo procedural de la luna.
// El servidor manda: niveles, costes, alcance del phalanx y recarga del salto cuántico llegan en empire.moons.

export const MOON_FACILITIES = Object.freeze(["base", "phalanx", "gate"]);

// Cada raza ve su luna a su manera.
export const MOON_NAMES = Object.freeze({
  aster: {moon: "Luna", base: "Base lunar", phalanx: "Sensor phalanx", gate: "Salto cuántico",
    lore: "Roca gris marcada por el impacto de mil batallas. Los ingenieros de Aster ya han trazado dónde irán las cúpulas."},
  veyrathi: {moon: "Luna cristalina", base: "Santuario lunar", phalanx: "Ojo resonante", gate: "Puerta de luz",
    lore: "Los escombros fundidos se han cristalizado en órbita. Las custodias dicen que la luna canta en frecuencias que solo ellas oyen."},
  kharzul: {moon: "Nido lunar", base: "Colmena lunar", phalanx: "Antenas del enjambre", gate: "Túnel de esporas",
    lore: "El enjambre ya excava galerías en la roca. Pronto la luna será otra boca hambrienta."},
  nexari: {moon: "Satélite forja", base: "Núcleo orbital", phalanx: "Matriz de escucha", gate: "Puente de fase",
    lore: "Masa orbital reaprovechable: 100 %. Iniciando la conversión en satélite de cálculo."}
});

const FACILITY_INFO = Object.freeze({
  base: "Requisito de las demás instalaciones. Hasta nivel 10.",
  phalanx: "Detecta las flotas que van o vienen de un sistema cercano (alcance: nivel² − 1 sistemas). Cada escaneo cuesta 1.000 de hidrógeno.",
  gate: "Mueve naves al instante hasta otra luna tuya con salto. Se recarga durante 1 hora."
});

const REQUIRES = Object.freeze({phalanx: ["base", 1], gate: ["base", 2]});
const MAX = Object.freeze({base: 10, phalanx: 10, gate: 1});

export const moonNames = race => MOON_NAMES[race] || MOON_NAMES.aster;

/** Vista de una luna: instalaciones con su estado, coste y si se pueden mejorar ahora. */
export function moonView(moon, race, resources = {}, now = Date.now()) {
  if (!moon) return null;
  const N = moonNames(race);
  const busy = !!(moon.upgrade && Date.parse(moon.upgradeDue) > now);
  const facilities = MOON_FACILITIES.map(id => {
    const level = Number(moon[id]) || 0, next = moon.next?.[id] || null, req = REQUIRES[id];
    const missing = req && (Number(moon[req[0]]) || 0) < req[1] ? N[req[0]] + " " + req[1] : null;
    const short = next ? ["metal", "cristal", "hidrogeno"].filter(k => Number(resources[k] ?? 0) < Number(next[k] ?? 0)) : [];
    let block = null;
    if (level >= MAX[id] || !next) block = "Nivel máximo";
    else if (busy) block = moon.upgrade === id ? "Mejorando" : "Luna ocupada";
    else if (missing) block = "Requiere " + missing;
    else if (short.length) block = "Recursos insuficientes";
    return {id, name: N[id], info: FACILITY_INFO[id], level, max: MAX[id], next, block, upgrading: busy && moon.upgrade === id};
  });
  const gateCharging = moon.gateReadyAt && Date.parse(moon.gateReadyAt) > now ? Date.parse(moon.gateReadyAt) - now : 0;
  return {planetId: moon.planetId, name: N.moon, lore: N.lore, sizeKm: moon.sizeKm, busy, upgradeDue: moon.upgradeDue,
    facilities, phalanxRange: moon.phalanxRange ?? null, hasPhalanx: (Number(moon.phalanx) || 0) > 0,
    hasGate: (Number(moon.gate) || 0) > 0, gateCharging};
}

/** Lunas destino posibles para un salto desde `fromId`. */
export function jumpTargets(moons, fromId, now = Date.now()) {
  return (moons || []).filter(m => m.planetId !== fromId && Number(m.gate) > 0 && !(m.gateReadyAt && Date.parse(m.gateReadyAt) > now));
}

const PHALANX_KIND = Object.freeze({attack: "Ataque", transport: "Transporte", spy: "Espionaje", colonize: "Colonización", recycle: "Reciclaje"});

/** Líneas legibles de un escaneo del phalanx. */
export function phalanxLines(movements) {
  const c = x => "[" + x.galaxy + ":" + x.system + ":" + x.orbit + "]";
  return (movements || []).map(m => ({
    kind: m.kind, hostile: m.kind === "attack",
    text: (PHALANX_KIND[m.kind] || m.kind) + " de " + m.empire + " · " + c(m.origin) + (m.phase === "returning" ? " ← " : " → ") + c(m.target) +
      " · " + Number(m.ships).toLocaleString("es-ES") + " naves",
    eta: m.eta
  }));
}

/** Aviso para el portal en vivo cuando nace una luna o llega un escaneo. */
export function moonReportNote(payload, race) {
  const N = moonNames(race);
  if (payload?.kind === "moon") return {tone: "great", sound: "good", title: "¡Ha nacido una " + N.moon.toLowerCase() + "!",
    text: "Los escombros de la batalla se han unido en órbita: " + Number(payload.sizeKm).toLocaleString("es-ES") + " km de diámetro."};
  if (payload?.kind === "phalanx") { const n = (payload.movements || []).length;
    return {tone: n ? "warn" : "neutral", sound: "soft", title: "Escaneo del phalanx",
      text: "Sistema " + payload.galaxy + ":" + payload.system + " · " + (n ? n + " movimientos detectados." : "Sin movimientos.")}; }
  return null;
}

// ------------------------------------------------------------------ Dibujo procedural (canvas 2D)
function rng(seed) { let s = (Number(seed) >>> 0) || 1; return () => (s = (s * 1664525 + 1013904223) >>> 0) / 4294967296; }

const TINT = Object.freeze({
  aster: {base: [168, 170, 176], dark: [52, 54, 60], accent: [255, 196, 120]},
  veyrathi: {base: [176, 196, 214], dark: [40, 56, 78], accent: [130, 230, 255]},
  kharzul: {base: [150, 128, 132], dark: [46, 30, 40], accent: [210, 90, 160]},
  nexari: {base: [150, 162, 170], dark: [26, 36, 44], accent: [80, 255, 210]}
});

/** Dibuja una luna (esfera iluminada, cráteres y el sello de la raza) en un contexto 2D. */
export function drawMoon(ctx, size, seed = 1, race = "aster", developed = 0) {
  const T = TINT[race] || TINT.aster, R = size * .44, cx = size / 2, cy = size / 2, rand = rng(seed);
  const rgb = (c, a = 1) => "rgba(" + c[0] + "," + c[1] + "," + c[2] + "," + a + ")";
  ctx.clearRect(0, 0, size, size);
  // Halo
  const halo = ctx.createRadialGradient(cx, cy, R * .9, cx, cy, R * 1.25);
  halo.addColorStop(0, rgb(T.accent, .18)); halo.addColorStop(1, rgb(T.accent, 0));
  ctx.fillStyle = halo; ctx.beginPath(); ctx.arc(cx, cy, R * 1.25, 0, 7); ctx.fill();
  ctx.save(); ctx.beginPath(); ctx.arc(cx, cy, R, 0, 7); ctx.clip();
  // Cuerpo con luz desde arriba a la izquierda
  const body = ctx.createRadialGradient(cx - R * .45, cy - R * .45, R * .1, cx, cy, R * 1.05);
  body.addColorStop(0, rgb(T.base.map(v => Math.min(255, v + 50))));
  body.addColorStop(.55, rgb(T.base)); body.addColorStop(1, rgb(T.dark));
  ctx.fillStyle = body; ctx.fillRect(0, 0, size, size);
  // Mares oscuros
  for (let i = 0; i < 5; i++) {
    const x = cx + (rand() - .5) * R * 1.4, y = cy + (rand() - .5) * R * 1.4, r = R * (.18 + rand() * .3);
    const g = ctx.createRadialGradient(x, y, 0, x, y, r); g.addColorStop(0, rgb(T.dark, .35)); g.addColorStop(1, rgb(T.dark, 0));
    ctx.fillStyle = g; ctx.beginPath(); ctx.arc(x, y, r, 0, 7); ctx.fill();
  }
  // Cráteres con borde iluminado
  for (let i = 0; i < 26; i++) {
    const a = rand() * Math.PI * 2, d = Math.sqrt(rand()) * R * .95, x = cx + Math.cos(a) * d, y = cy + Math.sin(a) * d, r = R * (.025 + rand() ** 2 * .13);
    ctx.fillStyle = rgb(T.dark, .45); ctx.beginPath(); ctx.arc(x, y, r, 0, 7); ctx.fill();
    ctx.strokeStyle = rgb(T.base.map(v => Math.min(255, v + 60)), .45); ctx.lineWidth = Math.max(.6, r * .18);
    ctx.beginPath(); ctx.arc(x + r * .12, y + r * .12, r, Math.PI * 1.05, Math.PI * 1.85); ctx.stroke();
  }
  // Sello de la raza
  ctx.strokeStyle = rgb(T.accent, .55); ctx.fillStyle = rgb(T.accent, .9); ctx.lineWidth = Math.max(1, size / 180);
  if (race === "veyrathi") for (let i = 0; i < 7; i++) { // vetas de cristal
    let x = cx + (rand() - .5) * R, y = cy + (rand() - .5) * R; ctx.beginPath(); ctx.moveTo(x, y);
    for (let k = 0; k < 4; k++) { x += (rand() - .5) * R * .5; y += (rand() - .5) * R * .5; ctx.lineTo(x, y); } ctx.stroke();
  } else if (race === "kharzul") for (let i = 0; i < 9; i++) { // galerías orgánicas
    const x = cx + (rand() - .5) * R * 1.3, y = cy + (rand() - .5) * R * 1.3; ctx.beginPath();
    ctx.ellipse(x, y, R * (.04 + rand() * .06), R * (.02 + rand() * .04), rand() * 3, 0, 7); ctx.stroke();
  } else if (race === "nexari") { // rejilla de cálculo
    for (let k = -3; k <= 3; k++) { ctx.beginPath(); ctx.ellipse(cx, cy, R, Math.abs(k) * R / 3.2 + .1, 0, 0, 7); ctx.globalAlpha = .25; ctx.stroke(); }
    ctx.globalAlpha = 1;
  }
  // Luces de las instalaciones (más cuanto más desarrollada)
  for (let i = 0; i < Math.min(40, developed * 4); i++) {
    const a = rand() * Math.PI * 2, d = Math.sqrt(rand()) * R * .85, x = cx + Math.cos(a) * d, y = cy + Math.sin(a) * d;
    ctx.globalAlpha = .5 + rand() * .5; ctx.beginPath(); ctx.arc(x, y, Math.max(.8, size / 260), 0, 7); ctx.fill();
  }
  ctx.globalAlpha = 1;
  // Terminador (lado nocturno)
  const night = ctx.createLinearGradient(cx - R, cy - R, cx + R, cy + R);
  night.addColorStop(.45, "rgba(0,0,0,0)"); night.addColorStop(1, "rgba(0,0,6,.78)");
  ctx.fillStyle = night; ctx.fillRect(0, 0, size, size);
  ctx.restore();
}
