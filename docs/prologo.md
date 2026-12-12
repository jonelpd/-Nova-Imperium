# Prólogo cinematográfico (Alpha 1.4)

Vídeo de 64 s en formato panorámico (2,39:1) con subtítulos en inglés incrustados: el colapso del Sector Nova y el éxodo de las cuatro razas.

| Tiempo | Plano | Subtítulo |
|---|---|---|
| 0–6,6 s | Galaxia Nova Prime | Four civilizations rose among the stars of the Nova Sector. |
| 6,6–12,6 | Galaxia roja, moribunda | Then the sector began to die. Its suns dimmed. Its worlds broke apart. |
| 12,6–20,2 | Comandante Aster · Arca | The Aster watched their oceans boil... / ...and loaded what was left of humanity into the arks. |
| 20,2–27,4 | Resonador que se apaga · Veyrathi | On Veyrath, the singing crystals fell silent. / Without their light, the Veyrathi would fade forever. |
| 27,4–34,6 | Fauce de lava · Madre del abismo | The molten homeworld of the Khar'Zul devoured its own brood. / The Hive Mother awoke, and the swarm took flight. |
| 34,6–41,8 | Nexari · Singularidad | The Nexari calculated ten billion futures. / Only one of them ended in survival: expansion. |
| 41,8–49,4 | Las cuatro naves colonizadoras | Four exoduses. Four fleets. One universe. |
| 49,4–55,6 | Devastador abisal · Disruptor | But habitable worlds are few... and every one of them will be fought for. |
| 55,6–64 | Amanecer orbital y título | NOVA IMPERIUM · Conquer the stars — or vanish with them |

## En el juego

- `index.html` ofrece el prólogo la primera vez (se recuerda en `localStorage`). «Ver el prólogo» reproduce con sonido; «Saltar» o Escape lo cierran; espacio o clic pausa.
- Siempre disponible: botón dorado 🎬 abajo a la derecha del juego, enlace «Ver el prólogo» en la cabecera móvil, en `razas.html` y en el portal online. Cualquier elemento con `data-fx-prologue` lo abre; desde código, `NovaFX.prologue(true)`.
- Archivos: `assets/video/prologo.mp4` (1280×720, H.264 + AAC, ~20 MB), `prologo-poster.jpg`, `prologo.en.vtt` (los subtítulos en texto).

## Cómo se genera

Todo sale de las ilustraciones del juego (`assets/hd/`) con movimientos de cámara, gradación de color por raza, partículas (estrellas, brasas, polvo), grano de película, viñeteado y bandas cinemascope. La banda sonora (drones, pulso que se acelera, impactos en los cortes y acorde mayor sobre el título) se sintetiza.

```
python3 tools/intro/score.py          # banda sonora → score.wav
python3 tools/intro/render.py subs    # vídeo por segmentos
```
Los planos y subtítulos están en `tools/intro/film.py` (listas `SHOTS` y `SUBS`); al sustituir ilustraciones por versiones nuevas basta con volver a generarlo.
