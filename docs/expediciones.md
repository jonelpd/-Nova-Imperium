# Expediciones al espacio profundo (Alpha 1.5)

Como en OGame, una flota puede viajar más allá de la última órbita de un sistema (posición 16) y explorar el vacío. Puede volver con recursos, reliquias o naves abandonadas… o no volver.

## Cómo se juega

1. En el portal online, **Operaciones e informes → Expediciones al espacio profundo**.
2. Elige galaxia y sistema, la **duración de la exploración** y la flota: naves militares, cargueros, recicladores o sondas.
   - **Reconocimiento (1):** corta, sin riesgo de agujero negro.
   - **Exploración profunda (2):** mejores hallazgos; aparece el agujero negro (1,5 %).
   - **Más allá del mapa (3):** los mayores botines y los peligros más extraños.
3. Mientras la flota viaja y explora, su tarjeta muestra la fase, una barra de travesía y una **bitácora en directo** que se escribe sola. La bitácora es atmósfera: nunca adelanta el resultado.
4. Al terminar llega el **informe**: ilustración, título, relato en la voz de tu raza y lo obtenido. Si hubo combate, **Ver el combate** abre la repetición en el vacío.
5. Al regresar, el cargamento se descarga en el planeta de origen. Lo que no cabe en el almacén se pierde.

**Flotas simultáneas:** 1 + nivel de Propulsión ÷ 3 (Propulsión 3 → 2 flotas; 6 → 3; 9 → 4). Requiere Propulsión 1.
**Viaje:** distancia = galaxias × 60 + sistemas + 30; misma velocidad y tecnologías que el resto de flotas. Exploración: 45 s por nivel.
**Combustible:** (8 + distancia ÷ 5) × naves + nivel × naves × 2.

## Resultados (probabilidad base, exploración 1)

| Resultado | % | Efecto |
|---|---|---|
| Nada | 30 | La flota vuelve sin novedad |
| Recursos | 26 | 35–110 % del valor de la flota + 2 000 por nivel, hasta llenar la bodega |
| Naves abandonadas | 12 | Naves de tu raza (escalones 1–3 y carga) por el 10–35 % del valor de la flota |
| Reliquia | 3 | Como recursos ×3 |
| Retraso | 8 | El regreso tarda 1,6–2,4 veces más |
| Regreso anticipado | 6 | El regreso tarda la mitad |
| Piratas | 9 | Combate contra corsarios de otra raza (30–70 % de tu valor). Si ganas, algo de botín |
| Alienígenas | 5 | Combate contra los Vigías del Vacío (70–130 % de tu valor, naves pesadas) |
| Agujero negro | 0 / 1,5 | Solo en exploración 2–3: la flota se pierde |

Cada nivel extra de exploración resta 6 puntos a «nada» y suma 3 a recursos, 1 a naves, 1 a reliquia y 1 a alienígenas.

**Identidad de raza:** Aster +4 recursos; Veyrathi +2 reliquia; Khar'Zul +3 naves abandonadas y −3 piratas; Nexari −5 «nada», +2 regreso anticipado y +3 recursos. El reparto de los recursos encontrados también cambia por raza (los Veyrathi encuentran más cristal; los Khar'Zul, más metal e hidrógeno).

Los combates de expedición se resuelven en el servidor con un modelo de hasta 6 rondas y pérdidas proporcionales a la potencia de cada bando; el informe usa el mismo formato que las batallas, así que se puede ver la repetición.

## Seguridad y justicia

- El resultado se decide **al terminar la exploración**, no al enviar la flota: no se puede predecir eligiendo el identificador de la orden.
- La API nunca expone el resultado antes de tiempo (`outcome` vale `null` mientras la flota explora).
- Las pruebas fijan la tirada con el parámetro de sesión `nova.expedition_roll`, que la API nunca usa.

## Archivos

- `backend/expeditions.sql`: tabla, cola, resolución, combate y parche de `sync_until`.
- `backend/api.py`: orden `expedition` y lista `expeditions` / `expedition_slots` en el estado.
- `online/expeditions.mjs`: relato (4 variantes por resultado, voz por raza), bitácora de vuelo y estimaciones.
- `online/app.mjs` y `online/style.css`: panel, tarjetas en directo e informes.
- Pruebas: `backend/test_expeditions.py` y `backend/test_online.mjs`.
