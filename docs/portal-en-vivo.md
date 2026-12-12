# Portal en vivo (Alpha 1.6)

El portal online se actualiza solo: ya no hace falta pulsar «Actualizar desde el servidor».

## Cuándo consulta al servidor
`online/live.mjs › nextRefreshDelay()` busca el próximo vencimiento de la instantánea: construcciones, fabricación, investigación, ataques, espionaje, colonización, transportes, reciclaje, expediciones (fin de exploración y regreso) y flotas hostiles entrantes.

- Consulta 1,5 s después del vencimiento, para dar margen al worker.
- Nunca consulta antes de 4 s.
- Si algo ya venció pero el servidor aún no lo ha procesado, reintenta a los 8 s.
- Sin nada pendiente, consulta una vez por minuto para detectar flotas hostiles.
- Si hay un error de red, espera 15 s, 30 s, 45 s… hasta un máximo de 2 min.

La actualización automática nunca interrumpe al jugador:
- Espera mientras escribe en un campo del puesto de mando o mientras hay una orden en curso.
- Se detiene con la pestaña oculta y se reanuda al volver a ella.
- El borrador de expedición (destino, exploración y flota) se conserva entre actualizaciones.

## Avisos
`liveNotices()` compara la instantánea anterior con la nueva y devuelve avisos con tono, sonido y una clave única (cada aviso se muestra una sola vez):

| Evento | Tono |
|---|---|
| Informe nuevo de combate, expedición, regreso, espionaje, reciclaje o colonización | Según el resultado |
| Flota hostil o de conquista en camino | Peligro (alarma) |
| Investigación completada, construcción o producción terminadas | Bueno |
| Planeta nuevo / planeta perdido | Bueno / peligro |

Cada aviso aparece de tres maneras:
- Una tarjeta apilada arriba a la derecha (`aria-live`) que se cierra sola a los 8 s, o a los 14 s si es de peligro.
- Un sonido, si el sonido del juego está activo.
- Si la pestaña está oculta, el contador `(n)` en el título y una notificación del sistema (cuando el jugador la ha permitido).

El botón **● En vivo** pausa o reanuda la actualización automática y muestra la cuenta atrás hasta la próxima comprobación. La preferencia se guarda en el navegador.

Pruebas: `node --test backend/test_online.mjs` (prueba «live portal»).
