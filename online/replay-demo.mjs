// Página de demostración de la repetición de batallas (combate.html).
import {planBattle, openReplay, outcomeLabel, RACE_STYLE} from "./replay.mjs?v=1";
import {DEMO_BATTLES, DEMO_CATALOG} from "./replay-samples.mjs?v=1";

const lookup = id => { const c = DEMO_CATALOG[id]; return c && {name: c[0], role: c[1], race: c[2], art: !!c[3]}; };
const el = (tag, cls, text) => { const n = document.createElement(tag); if (cls) n.className = cls; if (text !== undefined) n.textContent = text; return n; };
const hero = side => [...side.groups].filter(g => g.art && !g.defense).sort((a, b) => b.size - a.size)[0] || side.groups.find(g => g.art);
const list = document.getElementById("battles");
DEMO_BATTLES.forEach((report, i) => {
  const plan = planBattle(report, lookup), o = outcomeLabel({...plan, viewer: "attacker"});
  const card = el("article", "demo-battle"), art = el("div", "demo-art");
  for (const side of [plan.sides.attacker, plan.sides.defender]) { const h = hero(side), img = el("img"); img.alt = ""; img.src = h ? "assets/hd/" + h.id + ".webp" : "assets/hd/race-" + side.race + ".webp"; art.append(img); }
  art.append(el("span", undefined, "VS"));
  const body = el("div", "demo-body");
  const a = RACE_STYLE[plan.sides.attacker.race].name, d = RACE_STYLE[plan.sides.defender.race].name;
  const units = s => s.groups.reduce((n, g) => n + g.count0, 0).toLocaleString("es-ES");
  body.append(el("h2", undefined, plan.title), el("p", undefined, a + " (" + units(plan.sides.attacker) + " unidades) ataca a " + d + " (" + units(plan.sides.defender) + ")"),
    el("p", undefined, plan.frames.length + " rondas · " + (plan.outcome === "attacker" ? "gana el atacante" : plan.outcome === "defender" ? "gana el defensor" : o.title.toLowerCase())));
  const b = el("button", undefined, "▶ Ver repetición"); b.type = "button";
  b.addEventListener("click", () => openReplay(plan));
  body.append(b); card.append(art, body); list.append(card);
  if (new URLSearchParams(location.search).get("auto") === String(i + 1)) openReplay(plan);
});
