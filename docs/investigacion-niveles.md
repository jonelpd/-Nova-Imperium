# Investigación por niveles y economía racial (Alpha 1.3)

## Investigación por niveles

Como en OGame, cada tecnología se investiga una y otra vez para subir de nivel. El servidor (`backend/research-levels.sql`) es la única autoridad; el portal solo muestra estimaciones con la misma fórmula (`researchStep` en `online/management.mjs`).

**Coste del nivel N:** coste base × 2^(N−1). **Duración:** duración base × 1,5^(N−1), ajustada por raza. **Laboratorio requerido:** laboratorio base + (N−1) div 2. Las tecnologías previas solo necesitan nivel 1.

| Tecnología | Máximo | Efecto |
|---|---|---|
| Propulsión | 10 | Permite viajar. Cada nivel adicional: +5 % de velocidad |
| Energía | 12 | Nivel 1: +25 % de energía de las centrales; +5 % por nivel adicional |
| Ingeniería | 10 | Nivel 1: construcción un 15 % más rápida; un 5 % más por nivel adicional (como mucho, la mitad del tiempo) |
| Impulsos | 10 | Nivel 1: +35 % de velocidad; +10 % por nivel adicional |
| Hiperespacio | 8 | Nivel 1: +65 % de velocidad; +15 % por nivel adicional |
| Espionaje | 1 | Permite enviar sondas |
| Armamento | 15 | +10 % de ataque por nivel |
| Escudos | 15 | Nivel 1: +20 %; +10 % por nivel adicional |
| Blindaje | 15 | +10 % de casco por nivel |
| Inteligencia artificial | 10 | Nivel 1: +15 % de producción; +3 % por nivel adicional |
| Terraformación | 8 | Nivel 1: almacén de 150 000; +25 000 por nivel adicional |

El nivel 1 de cada tecnología rinde exactamente igual que antes, así que las partidas existentes no cambian al instalar la migración. El combate recibe los niveles de ambos bandos (`{"armamento": 6, ...}`); el formato antiguo (lista de tecnologías) sigue siendo válido y equivale a nivel 1.

## Economía racial

Cada raza tiene su propio rendimiento por recurso (`nova.race_economy`), visible en la telemetría del planeta y en `razas.html`:

| Raza | Metal | Cristal | Hidrógeno | Energía de centrales | Consumo |
|---|---|---|---|---|---|
| Aster | +10 % | +10 % | +10 % | base | base |
| Veyrathi | −5 % | +25 % | +5 % | +10 % | +10 % |
| Khar'Zul | +20 % | −10 % | +15 % | base | −5 % |
| Nexari | +15 % | +15 % | +15 % | +10 % | +25 % |

Los tiempos de construcción, investigación y viaje por raza no cambian.

## Cómo está hecho

- `nova.tech_level(imperio, tecnología)` devuelve el nivel (0 si no se ha investigado).
- `nova.research_cost(tecnología, nivel)` calcula coste, duración base y laboratorio.
- La migración reescribe automáticamente la versión instalada de cada función que consultaba la investigación: «tener la tecnología» pasa a ser «nivel ≥ 1», la velocidad de flota y la ingeniería escalan con el nivel, y la instantánea de combate lleva niveles. Si quedara alguna comprobación antigua, la migración se detiene con un error.
- Pruebas: `backend/test_research_levels.py` (niveles, costes, laboratorio, máximos, velocidad, combate y economía racial), `backend/test_research.py` y `backend/test_online.mjs`.
