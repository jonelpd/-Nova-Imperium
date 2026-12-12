// Nova Imperium · Expediciones al espacio profundo (Alpha 1.5).
// Narrativa, bitácora de vuelo y resúmenes de informe. Funciones puras: sin DOM ni red.
// La bitácora de vuelo se genera a partir del identificador de la misión y del tiempo: es atmósfera,
// nunca revela el resultado (que el servidor decide al terminar la exploración).

export const EXPLORE_LEVELS = Object.freeze([
  {level: 1, label: "Reconocimiento", detail: "Exploración corta. Riesgo bajo: no hay agujeros negros."},
  {level: 2, label: "Exploración profunda", detail: "Mejores hallazgos. Aparece el riesgo de agujero negro."},
  {level: 3, label: "Más allá del mapa", detail: "Los mayores botines y los peligros más extraños."}
]);

export const CAPTAIN = Object.freeze({aster: "Capitana Ilse Varga", veyrathi: "Custodia Aelith", kharzul: "Mente del enjambre", nexari: "Nodo de mando 7-Θ"});
const VOICE = Object.freeze({
  aster: "Diario de a bordo",
  veyrathi: "Canto de la travesía",
  kharzul: "Memoria del enjambre",
  nexari: "Registro de cálculo"
});

export const OUTCOMES = Object.freeze({
  nothing:   {title: "El vacío guarda silencio", tone: "neutral", art: "bg-purple"},
  resources: {title: "Yacimiento a la deriva", tone: "good", art: "bg-asteroids"},
  relic:     {title: "Reliquia de los Antiguos", tone: "great", art: "tech-terraformacion"},
  ships:     {title: "Naves abandonadas", tone: "good", art: null},
  delay:     {title: "Atrapados en la tormenta", tone: "warn", art: "galaxy-oblivion"},
  early:     {title: "Corriente gravitatoria", tone: "good", art: "tech-hiperespacio"},
  pirates:   {title: "Emboscada de corsarios", tone: "danger", art: null},
  aliens:    {title: "Los Vigías del Vacío", tone: "danger", art: null},
  blackhole: {title: "Horizonte de sucesos", tone: "lost", art: "singularidad"},
  destroyed: {title: "Flota perdida", tone: "lost", art: null}
});

// Cuatro variantes por resultado; el servidor elige la variante (0-3).
const STORY = Object.freeze({
  nothing: [
    "Barrimos el sector durante horas. Solo polvo frío y el eco de nuestras propias balizas. Volvemos a casa con las manos vacías.",
    "Una señal prometedora resultó ser el reflejo de una estrella muerta. El vacío no tenía nada que ofrecernos esta vez.",
    "Encontramos los restos de una baliza antigua, demasiado erosionada para leerla. Nada más. La tripulación guarda silencio en el regreso.",
    "Los sensores registraron algo enorme moviéndose fuera de alcance. Cuando llegamos, ya no estaba. Ni rastro."
  ],
  resources: [
    "Un asteroide metálico partido por la mitad flotaba entre la niebla. Llenamos las bodegas hasta donde pudimos.",
    "Seguimos un rastro de cristal hasta un campo de fragmentos de un planeta destruido. Hay riqueza aquí para quien llegue primero.",
    "Una nube de hidrógeno condensado rodeaba una enana marrón. La cosechamos antes de que la corriente la dispersara.",
    "Hallamos un convoy de carga abandonado hace siglos, con sus contenedores intactos. Lo que no cupo, se quedó en el vacío."
  ],
  relic: [
    "Bajo una capa de hielo de mil años, un artefacto de los Antiguos todavía emitía luz. Su aleación vale más que una flota.",
    "Una esfera perfecta orbitaba sin estrella. Al tocarla se abrió como una flor y reveló cámaras llenas de materiales desconocidos.",
    "Los mapas de los Antiguos marcaban este punto con un símbolo que nadie supo leer. Ahora sabemos por qué: es un tesoro.",
    "Encontramos una biblioteca sellada flotando en el vacío. Sus muros están hechos de cristal puro y metal sin óxido."
  ],
  ships: [
    "Una flota fantasma de nuestra propia estirpe derivaba en silencio. Sus núcleos aún respondían. Ahora vuelven a casa con nosotros.",
    "En un cementerio de naves, algunas seguían vivas, esperando órdenes desde hacía generaciones. Las hemos reclamado.",
    "Un astillero abandonado al borde del sector guardaba cascos sin estrenar. Bastó con encender los motores.",
    "Recibimos una llamada de auxilio de hace cien años. La tripulación ya no estaba, pero las naves sí."
  ],
  delay: [
    "Una tormenta de iones nos envolvió y nos desvió de rumbo. La flota está a salvo, pero el regreso tardará más de lo previsto.",
    "Una anomalía gravitatoria dobló el espacio a nuestro alrededor. Hemos perdido días que nadie sabe explicar.",
    "Los motores se congelaron al cruzar una nebulosa fría. Reparamos en marcha y emprendemos un regreso lento.",
    "Un campo de minas olvidado nos obligó a rodear medio sistema. Llegaremos tarde, pero llegaremos."
  ],
  early: [
    "Encontramos una corriente gravitatoria que nos lanza de vuelta a casa a una velocidad imposible.",
    "Un pulsar alineado con nuestro rumbo nos dio el impulso que necesitábamos. Regresamos antes de lo previsto.",
    "Una ruta antigua, marcada por balizas aún activas, acorta el viaje de vuelta a la mitad.",
    "El hiperespacio se abrió como un río a nuestro favor. La flota vuelve antes de tiempo."
  ],
  pirates: [
    "Salieron de detrás de una luna rota, con las balizas apagadas: corsarios renegados. Hubo que abrirse paso a fuego.",
    "Una falsa llamada de auxilio era un cebo. Los corsarios nos esperaban en formación de emboscada.",
    "Mientras explorábamos un pecio, sus dueños volvieron. No venían a negociar.",
    "Una banda de saqueadores llevaba días siguiéndonos. Atacaron en cuanto bajamos la guardia."
  ],
  aliens: [
    "Naves de una forma que nadie había visto se materializaron alrededor de la flota. No respondieron a ningún saludo.",
    "Los Vigías del Vacío custodian estos límites. Cruzamos una línea invisible y nos lo hicieron saber.",
    "Un silencio total en todas las frecuencias, y luego luz. Los Vigías no toleran intrusos.",
    "Algo antiguo despertó al notar nuestra presencia. Su flota no lleva emblemas, solo armas."
  ],
  blackhole: [
    "La señal se cortó en mitad de una frase. Lo último que registraron los sensores fue la luz curvándose hacia un punto negro.",
    "La flota se acercó demasiado a un horizonte de sucesos invisible. No queda nada que rescatar.",
    "Un agujero negro sin disco de acreción, imposible de detectar. La flota ha desaparecido.",
    "El último mensaje decía: «El cielo se está doblando». Después, nada."
  ],
  destroyed: [
    "La flota luchó hasta la última nave. No hubo supervivientes.",
    "Los enemigos no dejaron a nadie atrás. Perdimos todas las naves.",
    "Fue una masacre. Ninguna nave regresará.",
    "Las balizas de emergencia se apagaron una a una. La flota ha caído."
  ]
});

// Frase de apertura en la voz de cada raza.
const OPENING = Object.freeze({
  aster: "Informe de la flota expedicionaria.",
  veyrathi: "La luz nos guía más allá de las estrellas conocidas.",
  kharzul: "El enjambre olfatea el vacío. El enjambre recuerda.",
  nexari: "Cálculo completado. Transmitiendo resultado."
});

export function expeditionStory(payload) {
  const outcome = Object.hasOwn(STORY, payload?.outcome) ? payload.outcome : "nothing";
  const v = Number.isInteger(payload?.variant) ? ((payload.variant % 4) + 4) % 4 : 0;
  const race = Object.hasOwn(OPENING, payload?.race) ? payload.race : "aster";
  return {
    outcome, race, voice: VOICE[race], captain: CAPTAIN[race],
    title: OUTCOMES[outcome].title, tone: OUTCOMES[outcome].tone,
    opening: OPENING[race], text: STORY[outcome][v]
  };
}

/** Ilustración del informe: la nave encontrada o enemiga si existe, si no la del resultado. */
export function expeditionArt(payload, hasArt = () => true) {
  const pick = obj => Object.entries(obj || {}).filter(([, n]) => Number(n) > 0).map(([id]) => id).find(hasArt);
  if (payload?.outcome === "ships") return pick(payload.found) || "bg-blue";
  if (["pirates", "aliens", "destroyed"].includes(payload?.outcome)) return pick(payload.battle?.defender?.losses) || pick(payload.battle?.defender?.survivors) || "bg-purple";
  return (OUTCOMES[payload?.outcome] || OUTCOMES.nothing).art || "bg-purple";
}

/** Fase en el instante `now` (ms), según los tiempos del servidor. */
export function expeditionPhase(x, now) {
  if (!x) return null;
  if (x.phase === "returning") return now < Date.parse(x.return_at) ? "returning" : "arriving";
  const arrive = Date.parse(x.arrive_at), until = Date.parse(x.explore_until);
  if (now < arrive) return "outbound";
  if (now < until) return "exploring";
  return "waiting";
}

export const PHASE_LABEL = Object.freeze({
  outbound: "Rumbo al espacio profundo", exploring: "Explorando el vacío", waiting: "Exploración terminada · esperando informe",
  returning: "Regresando a casa", arriving: "Entrando en órbita"
});

/** Progreso 0..1 de la fase actual. */
export function phaseProgress(x, now) {
  const ph = expeditionPhase(x, now), t = v => Date.parse(v);
  const span = ph === "outbound" ? [t(x.arrive_at) - travelMs(x), t(x.arrive_at)]
    : ph === "exploring" ? [t(x.arrive_at), t(x.explore_until)]
    : ph === "returning" ? [t(x.explore_until), t(x.return_at)] : null;
  if (!span) return 1;
  return Math.max(0, Math.min(1, (now - span[0]) / Math.max(1, span[1] - span[0])));
}
function travelMs(x) { const n = Number(x.travel_seconds); return Number.isFinite(n) && n > 0 ? n * 1000 : 60000; }

function hash(str) { let h = 2166136261; for (const c of String(str)) { h ^= c.charCodeAt(0); h = Math.imul(h, 16777619); } return h >>> 0; }
const SCAN = Object.freeze([
  "Sondas desplegadas en abanico. Barrido de largo alcance en curso.",
  "Lecturas débiles de metal en el cuadrante norte.",
  "Interferencias en todas las frecuencias. Los sensores recalibran.",
  "Un objeto frío a la deriva. Analizando su composición.",
  "Rastro de iones antiguo. Alguien pasó por aquí hace mucho.",
  "La niebla se espesa. Reducimos velocidad.",
  "Señal intermitente en una banda que no reconocemos.",
  "Sombras en el radar que aparecen y desaparecen.",
  "Microimpactos en el casco. Nada grave.",
  "Los sistemas de navegación reportan una curvatura extraña del espacio."
]);

/**
 * Bitácora de vuelo visible en `now`: entradas con su hora. Determinista por misión y tiempo;
 * no depende del resultado (que aún no existe mientras la flota explora).
 */
export function flightLog(x, now) {
  if (!x) return [];
  const t = v => Date.parse(v), h = hash(x.mission_id), start = t(x.arrive_at) - travelMs(x);
  const g = x.target?.galaxy, s = x.target?.system;
  const entries = [
    [start, "Flota en formación. Rumbo a las coordenadas [" + g + ":" + s + ":16]."],
    [start + travelMs(x) * .18, "Salto al hiperespacio completado."],
    [t(x.arrive_at), "Llegada al espacio profundo. Ninguna estrella cercana."]
  ];
  const until = t(x.explore_until), span = until - t(x.arrive_at), n = 2 + Number(x.explore || 1);
  for (let i = 0; i < n; i++) entries.push([t(x.arrive_at) + span * (i + 1) / (n + 1), SCAN[(h + i * 7) % SCAN.length]]);
  entries.push([until, "Exploración completada. Transmitiendo informe al mando."]);
  if (x.phase === "returning" && x.return_at) {
    entries.push([until + (t(x.return_at) - until) * .25, "Rumbo a casa. Motores al máximo."]);
    entries.push([t(x.return_at), "Contacto visual con el planeta de origen."]);
  }
  return entries.filter(([at]) => at <= now).map(([at, text]) => ({at, text}));
}

/** Combustible estimado (misma fórmula que el servidor), para mostrar antes de enviar. */
export function expeditionFuel(ships, distance, explore) {
  const n = Math.max(0, Number(ships) || 0), d = Math.max(0, Number(distance) || 0), e = Math.max(1, Math.min(3, Number(explore) || 1));
  return Math.max(10, Math.ceil((8 + d / 5) * n + e * n * 2));
}
export function deepSpaceDistance(origin, galaxy, system) {
  return Math.abs(origin.galaxy - galaxy) * 60 + Math.abs(origin.system - system) + 30;
}
