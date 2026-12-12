// Alpha 2.0 · Mensajería entre jugadores (funciones puras: validación, avisos y presentación).
// El portal pinta todo con textContent: nunca se interpreta HTML de otro jugador.

export const MESSAGE_LIMITS = Object.freeze({subject: 80, body: 2000, name: [3, 40]});
export const FOLDERS = Object.freeze({inbox: "Recibidos", sent: "Enviados", alliance: "Alianza"});

// Mismas reglas que el servidor: saltos de línea normalizados, tabuladores como espacios, sin caracteres de control.
export function cleanBody(text) {
  return String(text ?? "").replace(/\r\n?/g, "\n").replace(/\t/g, "  ").replace(/^[ \n]+|[ \n]+$/g, "");
}
const len = s => Array.from(s).length;
const CONTROL_SUBJECT = /[\u0000-\u001f\u007f]/;
const CONTROL_BODY = /[\u0000-\u0009\u000b-\u001f\u007f]/;

// Devuelve {ok:true, body} con la orden lista, o {ok:false, error} con el motivo en español.
export function validateDraft({to, subject, body, channel} = {}, self = "") {
  const s = String(subject ?? "").trim(), b = cleanBody(body);
  if (channel !== "alliance") {
    const n = String(to ?? "").trim();
    if (len(n) < MESSAGE_LIMITS.name[0] || len(n) > MESSAGE_LIMITS.name[1]) return {ok: false, error: "Indica el nombre del imperio destinatario (3–40 caracteres)."};
    if (self && n.toLowerCase() === String(self).toLowerCase()) return {ok: false, error: "No puedes escribirte a ti mismo."};
    if (CONTROL_SUBJECT.test(n)) return {ok: false, error: "El nombre contiene caracteres no válidos."};
  }
  if (!s) return {ok: false, error: "Escribe un asunto."};
  if (len(s) > MESSAGE_LIMITS.subject) return {ok: false, error: "El asunto admite como máximo " + MESSAGE_LIMITS.subject + " caracteres."};
  if (CONTROL_SUBJECT.test(s)) return {ok: false, error: "El asunto contiene caracteres no válidos."};
  if (!b) return {ok: false, error: "El mensaje está vacío."};
  if (len(b) > MESSAGE_LIMITS.body) return {ok: false, error: "El mensaje admite como máximo " + MESSAGE_LIMITS.body + " caracteres."};
  if (CONTROL_BODY.test(b)) return {ok: false, error: "El mensaje contiene caracteres no válidos."};
  return {ok: true, body: channel === "alliance" ? {kind: "message_send", channel: "alliance", subject: s, body: b} : {kind: "message_send", to: String(to).trim(), subject: s, body: b}};
}

// Respuesta: asunto con «Re:» una sola vez y la cita del original, recortada para no pasar del límite.
export function replyDraft(m) {
  const subject = /^re:/i.test(m.subject) ? m.subject : ("Re: " + m.subject);
  const quoted = String(m.body).split("\n").slice(0, 12).map(l => "> " + l).join("\n");
  return {to: m.from, subject: Array.from(subject).slice(0, MESSAGE_LIMITS.subject).join(""), body: "\n\n" + Array.from(quoted).slice(0, 600).join("")};
}

// Aviso en vivo cuando llega correo nuevo entre dos instantáneas.
export function messageNotices(prev, next) {
  if (!prev || !next || prev.empire_id !== next.empire_id) return [];
  const a = prev.messages, b = next.messages;
  if (!b?.latest || Number(b.unread) <= 0) return [];
  if (a?.latest && Number(a.latest.id) >= Number(b.latest.id)) return [];
  const extra = Math.max(0, Number(b.unread) - Number(a?.unread || 0) - 1);
  return [{tone: "good", sound: "soft", key: "message:" + b.latest.id, title: "Nuevo mensaje de " + b.latest.from,
    text: "«" + b.latest.subject + "»" + (extra ? " · y " + extra + " más" : "") + "."}];
}

export function unreadLabel(summary) {
  const n = Number(summary?.unread) || 0;
  return n ? (n > 99 ? "99+" : String(n)) : "";
}

// Fecha relativa breve (respecto a la hora del servidor).
export function whenLabel(iso, nowIso) {
  const t = Date.parse(iso), now = Date.parse(nowIso);
  if (!Number.isFinite(t) || !Number.isFinite(now)) return "";
  const s = Math.max(0, Math.round((now - t) / 1000));
  if (s < 60) return "ahora";
  if (s < 3600) return "hace " + Math.floor(s / 60) + " min";
  if (s < 86400) return "hace " + Math.floor(s / 3600) + " h";
  if (s < 86400 * 7) return "hace " + Math.floor(s / 86400) + " d";
  return new Date(t).toISOString().slice(0, 10);
}

// Mensajes de error de la API → texto para el jugador.
export function messageError(status) {
  return ({400: "El servidor rechazó el mensaje: revisa asunto y texto.", 403: "El canal de alianza aún no está activo en este universo.",
    404: "No existe ningún imperio con ese nombre en este universo.", 409: "No perteneces a ninguna alianza.",
    429: "Estás enviando demasiados mensajes. Espera un minuto."})[status] || "No se pudo completar. Inténtalo de nuevo; no se duplicará el envío.";
}
