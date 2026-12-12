# Lunas (Alpha 1.8)

## Nacimiento
Cada batalla que deja escombros junto a un planeta sin luna puede crear una:
- **1 % de probabilidad por cada 20.000 unidades de escombros**, con un máximo del 20 % (unos 400.000 de escombros).
- El diámetro va de 2.000 a 9.000 km y crece con la probabilidad.
- La luna es del dueño del planeta y cambia de manos con él si el planeta es conquistado.
- El informe de batalla del atacante muestra la probabilidad y, si nace la luna, su tamaño. El dueño del planeta recibe un informe propio («Ha nacido una luna»).
- La vista de galaxia muestra ☾ en los planetas con luna.

## Instalaciones
Se pagan con los recursos del planeta que está bajo la luna. Solo puede haber una mejora a la vez por luna, y se completa sola al vencer, sin worker.

| Instalación | Niveles | Requisito | Coste del nivel L+1 (metal · cristal · hidrógeno) | Tiempo |
|---|---|---|---|---|
| Base lunar | 1-10 | — | 4.000 · 8.000 · 2.000 × 2^L | 90 s × (L+1) |
| Sensor phalanx | 1-10 | Base 1 | 4.000 · 8.000 · 4.000 × 2^L | 120 s × (L+1) |
| Salto cuántico | 1 | Base 2 | 40.000 · 80.000 · 40.000 | 600 s |

Nombres por raza:

| Raza | Luna | Base | Phalanx | Salto |
|---|---|---|---|---|
| Aster | Luna | Base lunar | Sensor phalanx | Salto cuántico |
| Veyrathi | Luna cristalina | Santuario lunar | Ojo resonante | Puerta de luz |
| Khar'Zul | Nido lunar | Colmena lunar | Antenas del enjambre | Túnel de esporas |
| Nexari | Satélite forja | Núcleo orbital | Matriz de escucha | Puente de fase |

## Sensor phalanx
- **Alcance:** nivel² − 1 sistemas dentro de la misma galaxia. El nivel 1 solo cubre el propio sistema.
- **Coste:** 1.000 de hidrógeno por escaneo.
- **Muestra** las flotas de cualquier jugador que salen o se dirigen a planetas del sistema escaneado: ataques, transportes, espionaje, colonización y reciclaje. Para cada una indica el tipo, el imperio, el origen, el destino, la hora de llegada y el número de naves.
- **Resultado:** queda guardado como informe.

## Salto cuántico
- **Qué hace:** mueve al instante las naves (no las defensas) del planeta de una luna al planeta de otra luna propia.
- **Requisito:** las dos lunas necesitan salto cuántico.
- **Recarga:** después del salto, las dos lunas tardan 1 hora en recargarse.

## Técnica
- **Servidor:** `backend/moons.sql`.
  - Funciones `queue_moon_build`, `phalanx_scan` y `moon_jump`. Son idempotentes por `requestId` y bloquean el imperio mientras trabajan.
  - Disparador `battle_moon`, que se ejecuta después de `battle_debris`.
  - Para las pruebas, la tirada se puede fijar con `nova.moon_roll`.
- **Instantánea:** `empire.moons` incluye los niveles efectivos, la mejora en curso, la recarga, el alcance y el coste siguiente.
- **API:** órdenes `moon_build {planetId, facility}`, `phalanx {planetId, galaxy, system}` y `moon_jump {planetId, targetId, fleet}`.
- **Cliente:** `online/moons.mjs` contiene la vista, los nombres por raza, los avisos del portal en vivo y la luna dibujada a mano (con cráteres, vetas de cristal, galerías orgánicas o rejilla de cálculo según la raza, y luces que aumentan con el desarrollo).

Pruebas:
- `python3 backend/test_moons.py`: nacimiento, instalaciones, phalanx, salto y propiedad.
- `node --test backend/test_online.mjs`: prueba «moons».
