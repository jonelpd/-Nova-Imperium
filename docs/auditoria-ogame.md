# Auditoría de jugabilidad frente al ciclo clásico de OGame

Fecha: 10 de diciembre de 2026 · Base revisada: `backend/` (SQL, worker, `combat.py`, `api.py`) y cliente `online/`.
Objetivo: conservar el bucle que hace adictivo a OGame (producir → mejorar → construir flota → enviar misiones → arriesgar y recuperar), con identidad propia de Nova Imperium.

Leyenda: ✅ implementado en servidor · 🟡 parcial o tras bandera cerrada · ❌ ausente

| Pilar de OGame | Estado en Nova | Notas | Propuesta Nova (identidad propia) |
|---|---|---|---|
| Producción continua de 3 recursos + energía | ✅ | Metal, cristal, hidrógeno, energía; liquidación por tiempo transcurrido. | Mantener. |
| Edificios con coste exponencial y cola | ✅ | 6 instalaciones, una obra a la vez. | Añadir almacenes por recurso y fábrica de robots/nanitas (acelera obras): son las decisiones de inversión clásicas. |
| Árbol de investigación | ✅ | 11 tecnologías con niveles (Alpha 1.3): coste ×2 por nivel, efectos crecientes, laboratorio creciente. | Ramas propias por raza (ver abajo). |
| Economía racial | ✅ | `nova.race_economy` (Alpha 1.3): rendimiento propio por recurso y energía. | Bonificaciones de instalaciones por nivel. |
| Astillero y defensas | ✅ | 5 naves y 2 defensas. | Ampliar a ~10 naves y ~6 defensas, con una nave insignia por raza. |
| Colonización | ✅ | Arca, límite de expediciones. | Mantener; tamaño de planeta (campos) según órbita, como OGame. |
| Espionaje | ✅ | Sondas, informes según tecnología. | Informe como escaneo holográfico (visual). |
| Transporte | ✅ | Con descarga idempotente. | Mantener. |
| Ataque con combate en rondas | 🟡 | `combat.py` (6 rondas, deterministas, con historial por ronda); PvP tras `NOVA_PVP_ENABLED`. | **Repetición cinematográfica del combate** usando `rounds` del informe. |
| Botín (50 %, capacidad de carga) | 🟡 | `loot.sql`, tras bandera PvP. | Mantener. |
| Fuego rápido (rapidfire) | ❌ | Documentado como pendiente. | Equivalente propio: «ventajas tácticas» por clase (piedra-papel-tijera), más legibles que el rapidfire. |
| Campos de escombros + recicladores | ✅ | `debris.sql` (Alpha 1.0.8): 30 % del metal y cristal de las naves destruidas de ambos bandos; reciclador con 2.000 de carga. | Visibles en el planetario y en las cartas del sistema. |
| Lunas (por escombros) + falange + salto cuántico | ✅ | Alpha 1.8: 1 % por 20.000 de escombros (máx. 20 %), base, phalanx y salto con nombres por raza. | Destruir lunas con una nave especial (estrella de la muerte) en una fase posterior. |
| Expediciones a lo desconocido | ✅ | Alpha 1.5: órbita 16, 9 resultados (recursos, reliquia, naves, retraso, regreso anticipado, piratas, alienígenas, agujero negro), bitácora en directo e informes ilustrados. | Eventos raros por galaxia. |
| Protección de principiantes | ✅ | `protection_until` validado al lanzar y al resolver. | Añadir regla por diferencia de puntos (OGame: 5×), además del tiempo. |
| Ataques en alianza (SAC) y defensa aliada | ❌ | Hay alianzas y diplomacia. | Fase posterior. |
| Clasificación | ✅ | `expansion-ranking.sql`. | Separar puntos de economía, investigación y flota. |
| Alianzas y diplomacia | ✅ | `alliances.sql`, `diplomacy.sql`. | Mantener. |
| Mercado / comercio | ✅ | `market.sql`. | Mantener. |
| Conquista de colonias | 🟡 | `conquest.sql`, tras bandera. | Diferencia respecto de OGame (que no la tiene): mantener como rasgo propio, con guarnición. |
| Imperios NPC | ✅ | `npc.sql`, `npc_worker.py`. | Usar también como piratas de expedición. |
| Modo vacaciones / inactivos | ❌ | — | Necesario antes de una beta pública. |
| Vista de flotas en movimiento y alerta de ataque entrante | 🟡 | Misiones con temporizadores en «Operaciones». | **Visual:** estelas en el mapa y alerta roja en la cabina. |

## Identidad asimétrica (lo que OGame no tiene)
- **Aster:** logística (carga +, combustible −) y una nave insignia de transporte armado.
- **Veyrathi:** escudos +15 % ya en `RACE_SHIELD`; investigación más rápida; cúpula de escudo planetaria.
- **Khar'Zul:** escudos −5 % ya en `RACE_SHIELD`; colonización y crecimiento rápidos; naves que se regeneran entre rondas.
- **Nexari:** precisión (daño mínimo garantizado), dependencia energética; drones automatizados.

## Orden recomendado (jugabilidad)
1. ~~Campos de escombros + reciclador~~ (hecho en Alpha 1.0.8).
2. ~~Expediciones (con piratas NPC).~~ Hecho en Alpha 1.5.
3. Repetición cinematográfica del combate (ya hay datos de rondas).
4. Ventajas tácticas entre clases y ampliación del catálogo de naves.
5. Protección por puntos, vacaciones e inactivos (antes de la beta pública).
6. Lunas/anclas orbitales y ataques de alianza.

Nada de lo anterior está implementado salvo lo marcado ✅/🟡; las cifras raciales son propuestas pendientes de balance.
