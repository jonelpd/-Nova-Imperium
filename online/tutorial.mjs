// Alpha 1.7 · Tutorial de la primera hora. Funciones puras: el servidor decide qué está cumplido
// (empire.tutorial) y paga la recompensa; aquí solo vive la narración de cada raza y la vista.
import {CAPTAIN} from "./expeditions.mjs?v=1";

export const TUTORIAL_STEPS = 12;

const lc = t => String(t).charAt(0).toLowerCase() + String(t).slice(1);
const VOICE = Object.freeze({aster: "Órdenes de la capitana", veyrathi: "Canto de la custodia", kharzul: "Voz del enjambre", nexari: "Directiva del nodo"});

// Título, objetivo y sección del portal donde se cumple cada misión.
const META = Object.freeze({
  1: {title: "Toma el mando", anchor: "#world", goal: () => "Acepta el mando de tu primer mundo."},
  2: {title: "Metal para empezar", anchor: "#world", goal: n => "Mejora la " + lc(n("metal")) + " a nivel 2."},
  3: {title: "Energía estable", anchor: "#world", goal: n => "Mejora la " + lc(n("solar")) + " a nivel 2."},
  4: {title: "Cristal", anchor: "#world", goal: n => "Mejora el " + lc(n("cristal")) + " a nivel 2."},
  5: {title: "Combustible", anchor: "#world", goal: n => "Mejora la " + lc(n("hidrogeno")) + " a nivel 2."},
  6: {title: "Mentes despiertas", anchor: "#world", goal: n => "Construye el " + lc(n("laboratorio")) + "."},
  7: {title: "Dominar la energía", anchor: "#research-panel", goal: n => "Investiga " + n("energia") + " (nivel 1)."},
  8: {title: "Garras y cañones", anchor: "#research-panel", goal: n => "Investiga " + n("armamento") + " (nivel 1)."},
  9: {title: "El astillero", anchor: "#world", goal: n => "Construye el " + lc(n("astillero")) + "."},
  10: {title: "Primera nave de combate", anchor: "#world", goal: (n, u) => "Fabrica al menos 1 " + (u.ligera || "nave ligera") + "."},
  11: {title: "Defender el hogar", anchor: "#world", goal: (n, u) => "Construye al menos 1 " + (u.defensa_ataque || "defensa") + "."},
  12: {title: "Hacia lo desconocido", anchor: "#operations-panel", goal: n => "Investiga " + n("propulsion") + " y envía tu primera expedición."}
});

// Una línea por misión y raza, en la voz de su narrador.
const LINES = Object.freeze({
  aster: {
    1: "Comandante, Aster ya no puede sostenernos. Este mundo es lo único que nos queda: a partir de ahora usted da las órdenes.",
    2: "Sin metal no hay casco, ni refugio, ni futuro. Ponga las perforadoras a trabajar.",
    3: "Las minas se ahogan sin energía. Despliegue más paneles antes de que la red se colapse.",
    4: "El cristal alimenta nuestros ordenadores de navegación. Lo vamos a necesitar pronto.",
    5: "Cada salto entre estrellas se paga en hidrógeno. Llene los depósitos.",
    6: "Los mejores científicos de Aster sobrevivieron al éxodo. Deles un laboratorio.",
    7: "Si aprendemos a exprimir cada vatio, no volveremos a pasar frío como en los últimos inviernos de casa.",
    8: "No estamos solos ahí fuera. Prefiero que nos encuentren armados.",
    9: "Un pueblo sin naves es un pueblo atrapado. Levante el astillero.",
    10: "Mi primera nave fue un caza viejo con el blindaje remendado. La suya será mejor. Fabríquela.",
    11: "La flota se irá, pero el planeta se queda. Póngale dientes.",
    12: "Hay restos, recursos y respuestas en el espacio profundo. Envíe una expedición; yo la esperaré despierta."
  },
  veyrathi: {
    1: "La luz de nuestro sol se apaga, hijo de las estrellas. Este mundo te escucha ahora a ti.",
    2: "Hasta el cristal más puro necesita un cuerpo de metal donde cantar. Despierta las vetas.",
    3: "Bebe la luz mientras brille. Alza más espejos solares.",
    4: "El cristal guarda la memoria de los Veyrathi. Haz que vuelva a resonar.",
    5: "Nuestras naves navegan sobre corrientes de hidrógeno. Reúne la corriente.",
    6: "Las preguntas son plegarias que esperan respuesta. Abre un santuario del saber.",
    7: "Entender la energía es entender la luz misma. Estudia su canto.",
    8: "No buscamos la guerra, pero el vacío no perdona la ingenuidad. Aprende a defender la luz.",
    9: "Que el astillero sea un jardín donde germinen nuestras naves.",
    10: "Tu primera nave llevará un fragmento de nuestro sol moribundo. Dale forma.",
    11: "Un muro de luz vale más que mil lamentos. Protege este hogar.",
    12: "Más allá del último planeta se oyen ecos de los Antiguos. Envía a alguien a escucharlos."
  },
  kharzul: {
    1: "El viejo nido muere. El enjambre ha encontrado carne nueva. Tú eres la voluntad que nos guía.",
    2: "El enjambre tiene hambre de metal. Cava. Más hondo.",
    3: "Las larvas necesitan calor. Más energía para la colmena.",
    4: "El cristal endurece el caparazón. El enjambre lo quiere.",
    5: "Sin hidrógeno, las esporas no vuelan. Llena los sacos.",
    6: "Algunos de nosotros piensan. Dales una cámara donde pensar más.",
    7: "Más energía, más crías. Aprende a devorar la luz.",
    8: "Garras más afiladas. Ácido más fuerte. El enjambre debe morder.",
    9: "Hay que criar naves. Prepara el criadero.",
    10: "Haz nacer al primer cazador. Tendrá hambre.",
    11: "Que el nido tenga espinas. Lo que se acerque, morirá.",
    12: "El vacío huele a presas y a tesoros. Envía al enjambre a olfatearlo."
  },
  nexari: {
    1: "Integridad del núcleo natal: 3 % y en descenso. Protocolo de supervivencia activado. Usted es el nuevo proceso de mando.",
    2: "Materia prima insuficiente. Prioridad 1: aumentar la extracción de metal.",
    3: "Déficit energético proyectado en 4 ciclos. Ampliar la generación.",
    4: "Los núcleos lógicos requieren cristal. Optimizar la extracción.",
    5: "La propulsión depende del hidrógeno. Iniciar refinado.",
    6: "Capacidad de cálculo infrautilizada. Asignar un laboratorio.",
    7: "Eficiencia energética actual: subóptima. Investigar.",
    8: "Amenazas externas probables: 97,2 %. Desarrollar armamento.",
    9: "Fabricación orbital requerida. Construir el astillero.",
    10: "Ensamblar la primera unidad de combate. Probabilidad de éxito: alta.",
    11: "Vulnerabilidad del planeta natal detectada. Desplegar defensas.",
    12: "Datos del espacio profundo: insuficientes. Enviar una sonda expedicionaria. Recalculando el destino de nuestra especie."
  }
});

const FINALE = Object.freeze({
  aster: "Bien hecho, comandante. Ya no somos refugiados: somos un imperio.",
  veyrathi: "Tu luz ya brilla por sí misma. Los Veyrathi vuelven a cantar.",
  kharzul: "El enjambre está alimentado. El enjambre crecerá. El enjambre está satisfecho.",
  nexari: "Protocolo de arranque completado. Probabilidad de supervivencia de la especie: en aumento."
});

/**
 * Vista del tutorial a partir de empire.tutorial ({claimed, steps}).
 * names(id) → nombre de un edificio o una tecnología; units {papel: nombre} de la raza.
 */
export function tutorialView(tutorial, race = "aster", names = id => id, units = {}) {
  const r = LINES[race] ? race : "aster";
  if (!tutorial || !Array.isArray(tutorial.steps)) return null;
  const claimed = new Set((tutorial.claimed || []).map(Number));
  const base = {race: r, captain: CAPTAIN[r], voice: VOICE[r], total: TUTORIAL_STEPS, claimed: claimed.size};
  const next = tutorial.steps.find(s => !claimed.has(Number(s.step)));
  if (!next) return {...base, finished: true, title: "Primera hora completada", line: FINALE[r]};
  const n = Number(next.step), meta = META[n];
  if (!meta) return null;
  return {
    ...base, finished: false, step: n, title: meta.title, anchor: meta.anchor,
    goal: meta.goal(names, units), line: LINES[r][n], done: !!next.done, reward: next.reward || {},
    kind: next.goal, target: next.target
  };
}

/** Texto de la recompensa: "+500 metal · +250 cristal". */
export function rewardLabel(reward) {
  const fmt = v => Number(v).toLocaleString("es-ES");
  return [["metal", "metal"], ["cristal", "cristal"], ["hidrogeno", "hidrógeno"]]
    .filter(([k]) => Number(reward?.[k]) > 0).map(([k, l]) => "+" + fmt(reward[k]) + " " + l).join(" · ");
}

/**
 * Avisos del portal en vivo: misión recién cumplida (lista para cobrar) y recompensa recibida.
 * Mismo formato que live.mjs › liveNotices.
 */
export function tutorialNotices(prev, next, race = "aster") {
  const a = prev?.tutorial, b = next?.tutorial;
  if (!a || !b || prev.empire_id !== next.empire_id) return [];
  const r = LINES[race] ? race : "aster", notes = [];
  const was = new Set((a.claimed || []).map(Number)), now = new Set((b.claimed || []).map(Number));
  const doneBefore = new Set((a.steps || []).filter(s => s.done).map(s => Number(s.step)));
  for (const s of b.steps || []) {
    const n = Number(s.step);
    if (now.has(n) && !was.has(n)) {
      notes.push({tone: "great", sound: "good", key: "tutorial-claim:" + n, title: "Recompensa recibida",
        text: META[n].title + (rewardLabel(s.reward) ? ": " + rewardLabel(s.reward) + "." : ".")});
      if (n === TUTORIAL_STEPS) notes.push({tone: "great", sound: "good", key: "tutorial-finale", title: "Primera hora completada", text: FINALE[r]});
    } else if (s.done && !doneBefore.has(n) && !now.has(n)) {
      notes.push({tone: "good", sound: "good", key: "tutorial-done:" + n, title: "Misión cumplida",
        text: META[n].title + " · " + CAPTAIN[r] + " te espera para entregarte la recompensa."});
    }
  }
  return notes;
}
