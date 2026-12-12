# Tutorial de la primera hora (Alpha 1.7)

Doce misiones encadenadas guían al jugador en su primera hora. Las narra el personaje de su raza:

| Raza | Narrador | Voz |
|---|---|---|
| Terranos de Aster | Capitana Ilse Varga | Militar y pragmática, la superviviente del éxodo |
| Veyrathi | Custodia Aelith | Luminosa, ritual, cristal y canto |
| Khar'Zul | Mente del enjambre | Habla en plural, hambre y crecimiento |
| Nexari | Nodo de mando 7-Θ | Cálculo, porcentajes y protocolos |

## Misiones

| # | Misión | Objetivo | Recompensa (metal · cristal · hidrógeno) |
|---|---|---|---|
| 1 | Toma el mando | Aceptar el mando | 500 · 250 · 0 |
| 2 | Metal para empezar | Mina de metal 2 | 300 · 150 · 0 |
| 3 | Energía estable | Central solar 2 | 350 · 200 · 0 |
| 4 | Cristal | Extractor de cristal 2 | 400 · 250 · 50 |
| 5 | Combustible | Refinería de hidrógeno 2 | 450 · 300 · 100 |
| 6 | Mentes despiertas | Laboratorio 1 | 600 · 400 · 100 |
| 7 | Dominar la energía | Energía 1 | 500 · 400 · 150 |
| 8 | Garras y cañones | Armamento 1 | 600 · 350 · 150 |
| 9 | El astillero | Astillero 1 | 800 · 500 · 200 |
| 10 | Primera nave de combate | 1 nave ligera de la raza | 900 · 600 · 250 |
| 11 | Defender el hogar | 1 defensa de ataque de la raza | 900 · 600 · 250 |
| 12 | Hacia lo desconocido | Propulsión y una expedición enviada | 2000 · 1500 · 800 |

En total, unos 13.000 recursos: ayudan a arrancar sin desequilibrar el universo.

## Cómo funciona
- **Servidor** (`backend/tutorial.sql`):
  - `tutorial_steps()` define las misiones.
  - `tutorial_goal_met()` comprueba el estado real del imperio: edificios, investigación, inventario por papel y expediciones.
  - `tutorial_status()` se incluye en la instantánea como `empire.tutorial`.
  - `claim_tutorial()` cobra las misiones en orden y una sola vez (clave primaria por imperio y misión). Antes procesa lo que ya haya vencido y entrega la recompensa en el planeta natal, respetando el almacén (`capped` indica si se perdió algo por falta de espacio).
- **API:** orden `{"kind":"tutorial_claim","requestId":…,"step":n}`. Errores 409:
  - «Completa antes la misión anterior»;
  - «Objetivo de la misión sin cumplir»;
  - «Recompensa ya cobrada».
- **Cliente** (`online/tutorial.mjs`): narración por raza, vista del panel y avisos del portal en vivo («Misión cumplida», «Recompensa recibida», «Primera hora completada»). El panel muestra:
  - la ilustración de lo que hay que construir o fabricar, con el aspecto de la raza;
  - el botón «Ir allí» a la sección correcta;
  - la barra de progreso de 12 tramos;
  - un botón para plegarlo.

Pruebas: `python3 backend/test_tutorial.py` (orden, propiedad, primera hora completa y límite de almacén) y `node --test backend/test_online.mjs` (prueba «tutorial»).
