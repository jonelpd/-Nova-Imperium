# Naves e instalaciones propias de cada raza · Alpha 1.1.0 / cliente 0.9.6

Decisiones del creador (10 de diciembre de 2026): mismos roles con distinta forma de cumplirlos; **10 escalones de naves militares y 8 defensas por raza** (6 de ataque y 2 escudos), desbloqueados por nivel de astillero y tecnologías; instalaciones con la misma función y distinta arquitectura; nombres aprobados.

Cada raza tiene 22 unidades: 4 de apoyo (colonizadora, espionaje, carga, reciclaje), 10 militares y 8 defensas. Total: 88. Las misiones usan el rol (`nova.race_unit`, `nova.race_units`); un imperio solo fabrica y envía unidades de su raza. Fuente única de datos: `backend/race_catalog.py` (migraciones `races-units.sql` y `races-tiers.sql`; `combat.py` lo lee directamente).

## Escalera y desbloqueos

| Escalón | Astillero | Tecnologías |
| --- | --- | --- |
| 1 · Caza | 1 | Armamento |
| 2 · Caza pesado | 2 | Armamento, Impulsos |
| 3 · Fragata | 2 | Armamento, Blindaje |
| 4 · Bombardero | 3 | Armamento, Energía |
| 5 · Destructor | 4 | Armamento, Blindaje, Impulsos |
| 6 · Crucero | 5 | Armamento, Blindaje, Escudos |
| 7 · Crucero de batalla | 7 | Armamento, Blindaje, Escudos, Energía |
| 8 · Acorazado | 8 | Armamento, Blindaje, Escudos, Hiperespacio |
| 9 · Dreadnought | 10 | Armamento, Blindaje, Escudos, Hiperespacio, Ingeniería |
| 10 · Insignia (única) | 12 | Armamento, Blindaje, Escudos, Hiperespacio, IA |
| D1 · Ligera | 1 | Armamento |
| D2 · Pesada | 2 | Armamento, Blindaje |
| D3 · Anti-escudos | 3 | Armamento, Energía |
| D4 · Artillería | 5 | Armamento, Blindaje, Energía |
| D5 · Plasma | 8 | Armamento, Escudos, Hiperespacio |
| D6 · Fortaleza | 11 | Armamento, Blindaje, Escudos, IA |
| D7 · Escudo | 1 | Escudos |
| D8 · Escudo mayor (1 por planeta) | 6 | Escudos, Energía |

Límites: la nave insignia es única por imperio (cuenta también la que esté en vuelo o fabricándose) y el escudo mayor, uno por planeta.

## Terranos de Aster

| Rol | Unidad | Id | Metal | Cristal | Hidrógeno | Ataque | Casco | Escudo | Carga |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Colonizadora | Arca | `arca` | 900 | 500 | 200 | 0 | 100 | 20 |  |
| Espionaje | Sonda | `sonda` | 120 | 200 | 30 | 0 | 10 | 0 |  |
| Carga | Carguero | `carguero` | 400 | 200 | 100 | 5 | 80 | 10 | 1000 |
| Reciclaje | Reciclador | `reciclador` | 1.000 | 600 | 200 | 1 | 160 | 10 | 2000 |
| 1 · Caza | Caza | `caza` | 350 | 180 | 60 | 40 | 40 | 10 |  |
| 2 · Caza pesado | Halcón | `halcon` | 600 | 400 | 120 | 75 | 95 | 25 |  |
| 3 · Fragata | Fragata | `fragata` | 950 | 600 | 180 | 110 | 160 | 50 |  |
| 4 · Bombardero | Martillo | `martillo` | 800 | 550 | 220 | 150 | 85 | 20 |  |
| 5 · Destructor | Destructor | `destructor` | 1.600 | 1.100 | 400 | 230 | 310 | 90 |  |
| 6 · Crucero | Crucero | `crucero` | 2.600 | 1.800 | 700 | 390 | 540 | 170 |  |
| 7 · Crucero de batalla | Crucero de batalla | `crucero-de-batalla` | 4.200 | 3.000 | 1.100 | 660 | 860 | 270 |  |
| 8 · Acorazado | Acorazado Dominio | `acorazado-dominio` | 7.000 | 5.000 | 1.800 | 1.150 | 1.480 | 440 |  |
| 9 · Dreadnought | Titán | `titan` | 14.000 | 10.000 | 3.500 | 2.450 | 3.100 | 900 |  |
| 10 · Insignia (única) | Imperator | `imperator` | 40.000 | 30.000 | 10.000 | 6.080 | 7.840 | 2.700 |  |
| D1 · Ligera | Torreta láser | `torreta` | 250 | 120 | 0 | 45 | 60 | 0 |  |
| D2 · Pesada | Cañón de riel | `canon-de-riel` | 600 | 300 | 50 | 110 | 150 | 20 |  |
| D3 · Anti-escudos | Cañón de iones | `canon-de-iones` | 800 | 600 | 150 | 90 | 130 | 120 |  |
| D4 · Artillería | Artillería orbital | `artilleria-orbital` | 2.000 | 1.500 | 300 | 330 | 420 | 60 |  |
| D5 · Plasma | Lanzador de plasma | `lanzador-de-plasma` | 5.000 | 4.000 | 1.500 | 920 | 950 | 220 |  |
| D6 · Fortaleza | Fortaleza Bastión | `fortaleza-bastion` | 15.000 | 12.000 | 4.000 | 2.700 | 3.700 | 950 |  |
| D7 · Escudo | Generador de escudo | `generador-escudo` | 500 | 450 | 80 | 0 | 100 | 150 |  |
| D8 · Escudo mayor (1 por planeta) | Gran cúpula | `gran-cupula` | 4.000 | 4.000 | 1.000 | 0 | 1.500 | 1.800 |  |

## Veyrathi

| Rol | Unidad | Id | Metal | Cristal | Hidrógeno | Ataque | Casco | Escudo | Carga |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Colonizadora | Semilla de cristal | `semilla-cristal` | 700 | 700 | 200 | 0 | 90 | 40 |  |
| Espionaje | Eco prismático | `eco-prismatico` | 80 | 260 | 30 | 0 | 8 | 6 |  |
| Carga | Velo mercante | `velo-mercante` | 300 | 350 | 100 | 3 | 60 | 40 | 900 |
| Reciclaje | Cosechador resonante | `cosechador-resonante` | 800 | 800 | 200 | 1 | 130 | 40 | 1800 |
| 1 · Caza | Lanza de luz | `lanza-luz` | 250 | 320 | 70 | 42 | 23 | 14 |  |
| 2 · Caza pesado | Arco prismático | `arco-prismatico` | 480 | 540 | 120 | 86 | 69 | 34 |  |
| 3 · Fragata | Guardián prismático | `guardian-prismatico` | 800 | 900 | 220 | 76 | 98 | 110 |  |
| 4 · Bombardero | Lágrima ardiente | `lagrima-ardiente` | 640 | 742 | 220 | 173 | 61 | 27 |  |
| 5 · Destructor | Espada del alba | `espada-del-alba` | 1.280 | 1.485 | 400 | 209 | 176 | 122 |  |
| 6 · Crucero | Catedral de luz | `catedral-de-luz` | 2.080 | 2.430 | 700 | 354 | 307 | 230 |  |
| 7 · Crucero de batalla | Custodio celeste | `custodio-celeste` | 3.360 | 4.050 | 1.100 | 671 | 547 | 364 |  |
| 8 · Acorazado | Heraldo solar | `heraldo-solar` | 5.600 | 6.750 | 1.800 | 1.169 | 942 | 594 |  |
| 9 · Dreadnought | Santuario errante | `santuario-errante` | 11.200 | 13.500 | 3.500 | 2.491 | 1.973 | 1.215 |  |
| 10 · Insignia (única) | Corona estelar | `corona-estelar` | 32.000 | 40.500 | 10.000 | 5.340 | 4.311 | 3.645 |  |
| D1 · Ligera | Obelisco de luz | `obelisco-luz` | 200 | 220 | 20 | 45 | 34 | 10 |  |
| D2 · Pesada | Prisma ardiente | `prisma-ardiente` | 480 | 405 | 50 | 127 | 108 | 27 |  |
| D3 · Anti-escudos | Resonador de fase | `resonador-de-fase` | 640 | 810 | 150 | 104 | 94 | 162 |  |
| D4 · Artillería | Faro estelar | `faro-estelar` | 1.600 | 2.025 | 300 | 299 | 238 | 81 |  |
| D5 · Plasma | Lanza solar | `lanza-solar` | 4.000 | 5.400 | 1.500 | 935 | 605 | 297 |  |
| D6 · Fortaleza | Aguja del alba | `aguja-del-alba` | 12.000 | 16.200 | 4.000 | 2.745 | 2.355 | 1.282 |  |
| D7 · Escudo | Espejo de escudo | `espejo-escudo` | 350 | 650 | 100 | 0 | 61 | 230 |  |
| D8 · Escudo mayor (1 por planeta) | Bóveda celeste | `boveda-celeste` | 3.200 | 5.400 | 1.000 | 0 | 852 | 2.430 |  |

## Khar'Zul

| Rol | Unidad | Id | Metal | Cristal | Hidrógeno | Ataque | Casco | Escudo | Carga |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Colonizadora | Espora colonial | `espora-colonial` | 650 | 350 | 150 | 0 | 120 | 0 |  |
| Espionaje | Larva exploradora | `larva-exploradora` | 100 | 130 | 20 | 0 | 14 | 0 |  |
| Carga | Portador | `portador` | 350 | 150 | 90 | 4 | 110 | 0 | 1100 |
| Reciclaje | Devorador | `devorador` | 900 | 450 | 180 | 2 | 200 | 0 | 2200 |
| 1 · Caza | Enjambre | `enjambre` | 220 | 90 | 40 | 27 | 45 | 0 |  |
| 2 · Caza pesado | Acechador | `acechador` | 510 | 240 | 108 | 47 | 92 | 6 |  |
| 3 · Fragata | Leviatán | `leviatan` | 1.000 | 450 | 200 | 98 | 234 | 10 |  |
| 4 · Bombardero | Escupidor | `escupidor` | 680 | 330 | 198 | 95 | 82 | 5 |  |
| 5 · Destructor | Desgarrador | `desgarrador` | 1.360 | 660 | 360 | 192 | 395 | 22 |  |
| 6 · Crucero | Colmena de guerra | `colmena-de-guerra` | 2.210 | 1.080 | 630 | 326 | 689 | 42 |  |
| 7 · Crucero de batalla | Kraken | `kraken` | 3.570 | 1.800 | 990 | 516 | 1.024 | 68 |  |
| 8 · Acorazado | Behemot | `behemot` | 5.950 | 3.000 | 1.620 | 899 | 1.763 | 110 |  |
| 9 · Dreadnought | Devastador abisal | `devastador-abisal` | 11.900 | 6.000 | 3.150 | 1.915 | 3.693 | 225 |  |
| 10 · Insignia (única) | Madre del abismo | `madre-del-abismo` | 34.000 | 18.000 | 9.000 | 2.325 | 4.569 | 675 |  |
| D1 · Ligera | Espina ácida | `espina-acida` | 200 | 80 | 0 | 41 | 68 | 0 |  |
| D2 · Pesada | Lanzador de esporas | `lanzador-de-esporas` | 510 | 180 | 45 | 70 | 145 | 5 |  |
| D3 · Anti-escudos | Glándula corrosiva | `glandula-corrosiva` | 680 | 360 | 135 | 57 | 125 | 30 |  |
| D4 · Artillería | Mortero de magma | `mortero-de-magma` | 1.700 | 900 | 270 | 276 | 536 | 15 |  |
| D5 · Plasma | Fauce de lava | `fauce-de-lava` | 4.250 | 2.400 | 1.350 | 719 | 1.132 | 55 |  |
| D6 · Fortaleza | Ciudadela viviente | `ciudadela-viviente` | 12.750 | 7.200 | 3.600 | 2.110 | 4.408 | 238 |  |
| D7 · Escudo | Membrana viva | `membrana-viva` | 450 | 300 | 60 | 0 | 176 | 90 |  |
| D8 · Escudo mayor (1 por planeta) | Gran caparazón | `gran-caparazon` | 3.400 | 2.400 | 900 | 0 | 1.914 | 450 |  |

## Nexari

| Rol | Unidad | Id | Metal | Cristal | Hidrógeno | Ataque | Casco | Escudo | Carga |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Colonizadora | Núcleo semilla | `nucleo-semilla` | 850 | 550 | 250 | 0 | 100 | 25 |  |
| Espionaje | Dron espía | `dron-espia` | 140 | 180 | 40 | 0 | 12 | 4 |  |
| Carga | Transportador modular | `transportador-modular` | 420 | 220 | 120 | 5 | 85 | 15 | 1000 |
| Reciclaje | Desensamblador | `desensamblador` | 950 | 650 | 250 | 2 | 150 | 20 | 2000 |
| 1 · Caza | Interceptor | `interceptor` | 330 | 200 | 90 | 37 | 37 | 12 |  |
| 2 · Caza pesado | Vector | `vector` | 600 | 400 | 168 | 75 | 96 | 28 |  |
| 3 · Fragata | Centinela | `centinela` | 900 | 650 | 260 | 102 | 146 | 60 |  |
| 4 · Bombardero | Fragmentador | `fragmentador` | 800 | 550 | 308 | 151 | 85 | 22 |  |
| 5 · Destructor | Disruptor | `disruptor` | 1.600 | 1.100 | 560 | 207 | 279 | 99 |  |
| 6 · Crucero | Ejecutor | `ejecutor` | 2.600 | 1.800 | 980 | 352 | 487 | 187 |  |
| 7 · Crucero de batalla | Paradigma | `paradigma` | 4.200 | 3.000 | 1.540 | 640 | 834 | 297 |  |
| 8 · Acorazado | Arconte | `arconte` | 7.000 | 5.000 | 2.520 | 1.116 | 1.436 | 484 |  |
| 9 · Dreadnought | Mónada | `monada` | 14.000 | 10.000 | 4.900 | 2.377 | 3.008 | 990 |  |
| 10 · Insignia (única) | Singularidad | `singularidad` | 40.000 | 30.000 | 14.000 | 5.689 | 7.336 | 2.970 |  |
| D1 · Ligera | Torre de puntería | `torre-punteria` | 260 | 140 | 30 | 42 | 56 | 5 |  |
| D2 · Pesada | Cañón lineal | `canon-lineal` | 600 | 300 | 70 | 111 | 151 | 22 |  |
| D3 · Anti-escudos | Proyector de pulso | `proyector-de-pulso` | 800 | 600 | 210 | 91 | 131 | 132 |  |
| D4 · Artillería | Batería de precisión | `bateria-de-precision` | 2.000 | 1.500 | 420 | 298 | 379 | 66 |  |
| D5 · Plasma | Rayo de partículas | `rayo-de-particulas` | 5.000 | 4.000 | 2.100 | 893 | 922 | 242 |  |
| D6 · Fortaleza | Bastión matriz | `bastion-matriz` | 15.000 | 12.000 | 5.600 | 2.620 | 3.590 | 1.045 |  |
| D7 · Escudo | Campo de contención | `campo-contencion` | 480 | 480 | 120 | 0 | 97 | 160 |  |
| D8 · Escudo mayor (1 por planeta) | Matriz total | `matriz-total` | 4.000 | 4.000 | 1.400 | 0 | 1.352 | 1.980 |  |

## Instalaciones

| Función | Aster | Veyrathi | Khar'Zul | Nexari |
| --- | --- | --- | --- | --- |
| Metal | Mina de metal | Forja mineral | Excavadora viva | Extractor autónomo |
| Cristal | Extractor de cristal | Jardín de cristal | Glándula cristalina | Sintetizador de cristal |
| Hidrógeno | Refinería de hidrógeno | Condensador de plasma | Saco de gas | Reactor de fusión |
| Energía | Central solar | Resonador estelar | Nodo bioluminiscente | Red de energía |
| Ciencia | Laboratorio | Archivo de la luz | Cámara genética | Núcleo de cómputo |
| Astillero | Astillero | Santuario de forja | Criadero | Ensambladora orbital |

## Mecánicas raciales en combate (`combat.py`)

- **Veyrathi:** escudos ×1,15 de raza y escudos altos en todas sus naves; menos casco; costes cargados de cristal.
- **Khar'Zul:** baratos y rápidos de fabricar; desde el escalón 4 y en sus escudos vivos regeneran entre el 10 % y el 15 % del casco máximo por ronda (no resucitan unidades).
- **Nexari:** sus disparos ignoran el 25 % de los escudos enemigos; más hidrógeno en sus costes.
- **Todas las razas:** las defensas anti-escudos (D3) ignoran el 40 % del escudo enemigo en la parte del daño que aportan.

## Equilibrio

`python3 backend/balance_sim.py` enfrenta, en tres bandas de escalones (inicial 1–3, media 4–6, avanzada 7–9), flotas de igual coste en todas las combinaciones y contra las defensas de su banda, en ataque y en defensa. Las estadísticas de combate de las unidades nuevas se ajustaron automáticamente por raza y banda. Cada insignia se ajustó para caer ante una flota avanzada de unas 1,3 veces su coste: decisiva, pero no invencible. `test_races.py` exige eficiencias entre 0,85 y 1,16 y una insignia entre 1,15 y 1,6.

```
Eficiencia de intercambio por banda (1,0 = parejo):
             inicial     media  avanzada
  aster         1.00      1.00      0.97
  veyrathi      1.00      1.02      0.89
  kharzul       1.00      0.99      1.15
  nexari        1.00      1.00      1.01

Nave insignia: flota avanzada necesaria para destruirla (veces su coste):
  aster      1.38
  veyrathi   1.25
  kharzul    1.33
  nexari     1.30
```

Estas cifras miden solo combate; el ritmo de la economía y la progresión necesita partidas reales.

## Pendiente

- **Arte:** 99 ilustraciones (ver la guía de arte). Mientras tanto se muestran siluetas provisionales generadas por el motor; las instalaciones de Veyrathi, Khar'Zul y Nexari reutilizan el arte Aster con gradación de color.
- Modificadores económicos propios de cada instalación.
- Niveles de investigación (hoy cada tecnología se tiene o no), para alargar la progresión como en OGame.
- El reglamento conserva el nombre `combat-v1`: Aster contra Aster con sus unidades originales no cambia.
