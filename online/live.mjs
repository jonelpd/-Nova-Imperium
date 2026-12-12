// Nova Imperium · Portal en vivo (Alpha 1.6).
// Funciones puras: cuándo volver a consultar el servidor y qué ha cambiado entre dos instantáneas.
// El servidor sigue siendo la única autoridad: aquí solo se decide CUÁNDO preguntar y CÓMO contarlo.

const MISSION_LISTS = ["attacks", "spy_missions", "colonizations", "transports", "recycles"];
import {moonReportNote} from "./moons.mjs?v=1";

export const POLL_IDLE_MS = 60000;   // sin nada pendiente: vigila flotas hostiles una vez por minuto
export const DUE_GRACE_MS = 1500;    // margen para que el worker procese el evento vencido
export const MIN_DELAY_MS = 4000;

function times(snapshot) {
  const out = [];
  const add = v => { const t = Date.parse(v); if (Number.isFinite(t)) out.push(t); };
  for (const p of snapshot?.planets || []) { add(p.construction?.dueAt); add(p.manufacturing?.dueAt); }
  add(snapshot?.research_job?.dueAt);
  for (const key of MISSION_LISTS) for (const m of snapshot?.[key] || []) {
    if (m.phase === "outbound") { add(m.arrive_at); add(m.return_at); }
    else if (m.phase === "returning") add(m.return_at);
  }
  for (const x of snapshot?.expeditions || []) add(x.phase === "returning" ? x.return_at : x.explore_until);
  for (const m of snapshot?.moons || []) { add(m.upgradeDue); add(m.gateReadyAt); }
  for (const f of snapshot?.incoming || []) add(f.arrive_at);
  return out;
}

/** Milisegundos hasta la próxima consulta, medidos desde el instante del servidor `now`. */
export function nextRefreshDelay(snapshot, now) {
  const future = times(snapshot).filter(t => t + DUE_GRACE_MS > now);
  const overdue = times(snapshot).some(t => t + DUE_GRACE_MS <= now);
  if (overdue) return MIN_DELAY_MS * 2;                        // vencido pero sin procesar aún: reintenta pronto
  if (!future.length) return POLL_IDLE_MS;
  return Math.max(MIN_DELAY_MS, Math.min(POLL_IDLE_MS, Math.min(...future) + DUE_GRACE_MS - now));
}

const fmt = n => Number(n || 0).toLocaleString("es-ES");
const sum = o => Object.values(o || {}).reduce((a, b) => a + (Number(b) || 0), 0);

const EXPEDITION_NOTE = {
  nothing: ["neutral", "La expedición no encontró nada"], resources: ["good", "¡Recursos en el vacío!"], relic: ["great", "¡Reliquia de los Antiguos!"],
  ships: ["good", "Naves abandonadas reclutadas"], delay: ["warn", "La expedición se ha retrasado"], early: ["good", "La expedición vuelve antes"],
  pirates: ["danger", "Emboscada de corsarios"], aliens: ["danger", "Ataque de los Vigías del Vacío"], blackhole: ["lost", "Flota perdida en un agujero negro"],
  destroyed: ["lost", "Flota expedicionaria destruida"]
};

function reportNote(r, label) {
  const p = r.payload || {};
  switch (p.kind) {
    case "battle": {
      const won = p.outcome === (p.side === "defender" ? "defender" : "attacker");
      const draw = p.outcome === "draw";
      return {tone: draw ? "warn" : won ? "good" : "danger", title: (p.side === "defender" ? "Defensa: " : "Ataque: ") + (draw ? "empate" : won ? "victoria" : "derrota"), text: "Informe de batalla disponible. Puedes ver la repetición.", sound: won ? "good" : "alarm"};
    }
    case "expedition": { const [tone, title] = EXPEDITION_NOTE[p.outcome] || EXPEDITION_NOTE.nothing; const got = sum(p.resources);
      return {tone, title, text: got ? "Bodegas: " + fmt(got) + " unidades." : "Lee la bitácora de la expedición.", sound: ["danger", "lost"].includes(tone) ? "alarm" : "good"}; }
    case "expedition_return": return {tone: "good", title: "Expedición de vuelta", text: sum(p.delivered) ? "Descargadas " + fmt(sum(p.delivered)) + " unidades." : "La flota está en órbita.", sound: "soft"};
    case "spy": case "spy_arrival": return {tone: "neutral", title: "Informe de espionaje", text: "Tus sondas han transmitido datos.", sound: "soft"};
    case "recycle_arrival": return {tone: "good", title: "Reciclaje completado", text: "Escombros recogidos: " + fmt(sum(p.collected)) + ".", sound: "soft"};
    case "colonize_arrival": case "colonization": return {tone: "great", title: "Colonización", text: "Revisa el resultado de tu arca.", sound: "good"};
    default: return label ? {tone: "neutral", title: "Nuevo informe", text: label, sound: "soft"} : null;
  }
}

/** Avisos que provoca pasar de `prev` a `next` (vacío en la primera carga o al cambiar de imperio). */
export function liveNotices(prev, next, names = {}) {
  if (!prev || !next || prev.empire_id !== next.empire_id) return [];
  const notes = [];
  const lastId = Math.max(0, ...(prev.reports || []).map(r => Number(r.id) || 0));
  for (const r of [...(next.reports || [])].filter(r => Number(r.id) > lastId).sort((a, b) => a.id - b.id)) {
    const n = moonReportNote(r.payload, next.race_id) || reportNote(r, "Revisa tus informes."); if (n) notes.push({...n, key: "report:" + r.id});
  }
  const seen = new Set((prev.incoming || []).map(f => f.arrive_at + "|" + f.target_id));
  for (const f of next.incoming || []) if (!seen.has(f.arrive_at + "|" + f.target_id)) {
    const o = f.origin || {}, t = f.target || {};
    notes.push({tone: "danger", sound: "alarm", key: "incoming:" + f.arrive_at + f.target_id,
      title: f.conquest ? "¡Flota de conquista en camino!" : "¡Flota hostil detectada!",
      text: fmt(f.ships) + " naves desde [" + o.galaxy + ":" + o.system + ":" + o.orbit + "] hacia [" + t.galaxy + ":" + t.system + ":" + t.orbit + "]."});
  }
  if (prev.research_job && !next.research_job) {
    const id = prev.research_job.techId, lv = next.research?.[id];
    notes.push({tone: "good", sound: "good", key: "research:" + id + ":" + lv, title: "Investigación completada", text: (names[id] || id) + (lv ? " · nivel " + lv : "") + "."});
  }
  const before = new Map((prev.planets || []).map(p => [p.planetId, p]));
  for (const p of next.planets || []) {
    const old = before.get(p.planetId); if (!old) { notes.push({tone: "great", sound: "good", key: "planet:" + p.planetId, title: "Nueva colonia", text: p.type + " [" + p.galaxy + ":" + p.system + ":" + p.orbit + "]."}); continue; }
    if (old.construction && !p.construction) { const b = old.construction.buildingId; notes.push({tone: "good", sound: "soft", key: "build:" + p.planetId + b + (p.buildings?.[b] ?? ""), title: "Construcción terminada", text: (names[b] || b) + (p.buildings?.[b] ? " · nivel " + p.buildings[b] : "") + " en [" + p.galaxy + ":" + p.system + ":" + p.orbit + "]."}); }
    if (old.manufacturing && !p.manufacturing) { const u = old.manufacturing.unitId; notes.push({tone: "good", sound: "soft", key: "yard:" + p.planetId + u + (p.inventory?.[u] ?? ""), title: "Producción terminada", text: fmt(old.manufacturing.quantity) + " × " + (names[u] || u) + "."}); }
  }
  const lost = (prev.planets || []).filter(p => !(next.planets || []).some(q => q.planetId === p.planetId));
  for (const p of lost) notes.push({tone: "lost", sound: "alarm", key: "lost:" + p.planetId, title: "Planeta perdido", text: p.type + " [" + p.galaxy + ":" + p.system + ":" + p.orbit + "] ha sido conquistado."});
  return notes;
}
