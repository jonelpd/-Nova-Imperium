# Repetición cinematográfica de batallas (Alpha 1.2)

Cada informe de batalla del portal online incluye un botón **Ver repetición** que abre la batalla a pantalla completa y la reproduce ronda a ronda.

## Qué se ve

- **Escenario:** la flota atacante entra por la izquierda; la defensora espera delante de su planeta, con las defensas sobre la superficie y, si las tiene, el escudo planetario.
- **Fidelidad:** las bajas de cada ronda son exactamente las del informe que genera `backend/combat.py` (supervivientes por ronda de ambos bandos). Cada silueta representa a un grupo de unidades; los grupos grandes se dibujan con hasta 10 siluetas y una unidad única (la insignia) con una sola.
- **Estilo de cada raza:**
  - Aster: trazadoras doradas.
  - Veyrathi: haces de luz instantáneos.
  - Khar'Zul: proyectiles de ácido en parábola, y pulso ámbar de regeneración al final de cada ronda (escalón 3 en adelante y defensas).
  - Nexari: raíles que atraviesan el blanco y siguen de largo, igual que atraviesan escudos en el combate.
- **Escudos:** los impactos sobre un defensor con escudo planetario activo muestran un destello hexagonal; si el escudo cae, la cúpula se deshace.
- **Paneles laterales:** cada grupo con su ilustración (o la silueta provisional si aún no la tiene), unidades restantes y barra de fuerza.
- **Resultado:** victoria, derrota, empate o destrucción mutua desde el punto de vista de quien lee el informe, con el botín.

## Controles

Reiniciar, ronda anterior, reproducir o pausar, ronda siguiente, ir al resultado y velocidad (1×, 2×, ½×). Los números de ronda de la cabecera permiten saltar a cualquier ronda. Teclado: espacio (pausa), flechas (rondas) y Escape (cerrar). Con «reducir movimiento» activado en el sistema, la repetición empieza en pausa y sin sacudidas ni nubes de partículas. Un resumen de cada ronda se anuncia a los lectores de pantalla.

## Demostración sin servidor

`combate.html` reproduce tres batallas calculadas con el motor real:

1. **Asalto a Kharis IV:** Aster contra Khar'Zul, 5 rondas, gana el atacante.
2. **Emboscada en el Velo:** Veyrathi contra Nexari, 6 rondas, gana el defensor.
3. **La Madre despierta:** Khar'Zul con la Madre del abismo contra un mundo Veyrathi, 6 rondas.

Para regenerarlas tras cambiar el equilibrio: `python3 tools/gen/replay_samples.py` (genera `online/replay-samples.mjs`).

## Archivos

- `online/replay.mjs`: plan de la batalla (`planBattle`, función pura y probada) y reproductor (`openReplay`).
- `online/replay.css`: estilos (sin estilos en línea, compatible con la CSP del portal).
- `online/replay-demo.mjs`, `online/replay-samples.mjs`, `combate.html`: demostración.
- Pruebas: `backend/test_online.mjs` («battle replay follows the combat report round by round»).

No hace falta ningún cambio en el servidor: el informe ya guardaba todos los datos necesarios.
