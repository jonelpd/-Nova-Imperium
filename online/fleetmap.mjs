// Alpha 1.9 · Flotas en el mapa galáctico 3D. Funciones puras: convierten la instantánea del servidor en
// una lista de vuelos con línea temporal completa (salida, llegada, permanencia y regreso), que el mapa
// de assets/fx/nova-fx.js anima fotograma a fotograma. Los tiempos van en milisegundos del reloj del servidor.

export const FLEET_KINDS = Object.freeze({
  attack: "Ataque", conquer: "Conquista", spy: "Espionaje", transport: "Transporte", colonize: "Colonización",
  recycle: "Reciclaje", expedition: "Expedición", incoming: "Flota hostil", sighted: "Flota detectada"
});

const at = c => c && Number.isInteger(c.galaxy) && Number.isInteger(c.system)
  ? {g: c.galaxy, s: c.system, o: Number.isInteger(c.orbit) ? c.orbit : 0} : null;
const ms = v => { const t = Date.parse(v); return Number.isFinite(t) ? t : NaN; };
const count = m => m?.fleet && typeof m.fleet === "object"
  ? Object.values(m.fleet).reduce((a, b) => a + (Number(b) || 0), 0) : Number(m?.ships) || 0;

/**
 * Vuelos de la instantánea. Cada vuelo: {id, kind, own, from, to, depart, arrive, hold, ret, ships, who}
 *  - depart → arrive: ida; arrive → hold: en destino (explorando o combatiendo); hold → ret: regreso.
 *  - Un vuelo sin regreso (flota hostil, flota detectada de ida) desaparece al llegar.
 */
export function fleetFeed(snapshot, now = Date.now()) {
  if (!snapshot) return {own: [], fleets: []};
  const serverNow = ms(snapshot.server_time) || now;
  const fleets = [];
  const push = f => { if (f.from && f.to && Number.isFinite(f.arrive)) fleets.push(f); };
  // Misiones propias de ida y vuelta (el viaje de vuelta dura lo mismo que el de ida).
  const lists = [["attacks", m => m.conquest ? "conquer" : "attack"], ["spy_missions", "spy"], ["colonizations", "colonize"], ["transports", "transport"], ["recycles", "recycle"]];
  for (const [key, kind] of lists) for (const m of snapshot[key] || []) {
    if (!m || m.phase === "done" || m.phase === "holding") continue;
    const arrive = ms(m.arrive_at), ret = ms(m.return_at), leg = Number.isFinite(ret) ? Math.max(1000, ret - arrive) : 60000;
    push({id: key + ":" + (m.mission_id ?? m.id ?? fleets.length), kind: typeof kind === "function" ? kind(m) : kind, own: true,
      from: at(m.origin), to: at(m.target), depart: arrive - leg, arrive, hold: arrive, ret: Number.isFinite(ret) ? ret : NaN, ships: count(m)});
  }
  // Expediciones: ida, exploración en el espacio profundo (más allá de la órbita 15) y regreso.
  for (const x of snapshot.expeditions || []) {
    if (!x || x.phase === "done" || x.phase === "lost") continue;
    const arrive = ms(x.arrive_at), hold = ms(x.explore_until), ret = ms(x.return_at), travel = (Number(x.travel_seconds) || 60) * 1000;
    push({id: "expedition:" + x.mission_id, kind: "expedition", own: true, from: at(x.origin), to: at(x.target),
      depart: arrive - travel, arrive, hold: Number.isFinite(hold) ? hold : arrive, ret: Number.isFinite(ret) ? ret : NaN, ships: count(x)});
  }
  // Flotas hostiles que vienen hacia nosotros: sin hora de salida conocida, se dibujan desde la instantánea.
  for (const m of snapshot.incoming || []) {
    const arrive = ms(m?.arrive_at); if (!Number.isFinite(arrive)) continue;
    push({id: "incoming:" + (m.target_id ?? "") + ":" + m.arrive_at, kind: "incoming", own: false, from: at(m.origin), to: at(m.target),
      depart: Math.min(serverNow, arrive - 60000), arrive, hold: arrive, ret: NaN, ships: Number(m.ships) || 0, conquest: !!m.conquest});
  }
  // Movimientos ajenos vistos por el sensor phalanx (el escaneo más reciente de cada sistema).
  const scanned = new Set();
  for (const r of snapshot.reports || []) {
    const p = r?.payload; if (p?.kind !== "phalanx") continue;
    const key = p.galaxy + ":" + p.system; if (scanned.has(key)) continue; scanned.add(key);
    const seen = ms(r.created_at) || serverNow;
    for (const [i, m] of (p.movements || []).entries()) {
      const eta = ms(m.eta); if (!Number.isFinite(eta) || eta <= serverNow) continue;
      const back = m.phase === "returning";
      push({id: "sighted:" + key + ":" + i + ":" + m.eta, kind: "sighted", mission: m.kind, own: false, who: m.empire,
        from: at(m.origin), to: at(m.target), depart: back ? NaN : seen, arrive: back ? seen : eta, hold: back ? seen : eta, ret: back ? eta : NaN,
        ships: Number(m.ships) || 0});
    }
  }
  const moons = new Set((snapshot.moons || []).map(m => String(m.planetId)));
  const own = (snapshot.planets || []).map(p => ({g: p.galaxy, s: p.system, o: p.orbit, home: !!p.homeworld, moon: moons.has(String(p.planetId))}));
  return {own, fleets};
}

/**
 * Dónde está un vuelo en el instante t: {stage, p, left}. stage es outbound (p de 0 a 1 entre origen y destino),
 * holding (en destino), returning (p de 0 a 1 de vuelta al origen) o done. left: ms hasta el siguiente hito.
 */
export function fleetPosition(f, t) {
  const hasRet = Number.isFinite(f.ret);
  if (Number.isFinite(f.depart) && t < f.arrive) {
    return {stage: "outbound", p: clamp01((t - f.depart) / Math.max(1, f.arrive - f.depart)), left: f.arrive - t};
  }
  if (t < f.hold) return {stage: "holding", p: 1, left: f.hold - t};
  if (hasRet && t < f.ret) {
    const start = Number.isFinite(f.hold) ? f.hold : f.arrive;
    return {stage: "returning", p: clamp01((t - start) / Math.max(1, f.ret - start)), left: f.ret - t};
  }
  return {stage: "done", p: 1, left: 0};
}
const clamp01 = v => Math.max(0, Math.min(1, v));

/** Texto de una línea de la lista de flotas. */
export function fleetLine(f, t) {
  const pos = fleetPosition(f, t), c = x => x ? x.g + ":" + x.s + ":" + (x.o === 16 ? "∞" : x.o) : "?";
  const name = f.kind === "sighted" ? (FLEET_KINDS[f.mission] || "Flota") + " de " + (f.who || "otro imperio") : FLEET_KINDS[f.kind] || f.kind;
  const stage = {outbound: "en camino a", holding: f.kind === "expedition" ? "explorando" : "en", returning: "regresando a", done: "completada"}[pos.stage];
  const where = pos.stage === "returning" ? c(f.from) : c(f.to);
  return {name, stage, where, route: c(f.from) + " → " + c(f.to), left: Math.max(0, Math.round(pos.left / 1000)), ships: f.ships, pos};
}
