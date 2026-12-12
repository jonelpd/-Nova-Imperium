# Flotas en el mapa galáctico 3D (Alpha 1.9)

El mapa galáctico del portal (sección «Mapa galáctico») dibuja en tiempo real todo lo que vuela:

| Vuelo | Color | Notas |
|---|---|---|
| Ataque, conquista, espionaje, transporte, colonización, reciclaje | Según la misión | Ida y vuelta |
| Expedición | Cian | Ida, exploración en órbita del punto del espacio profundo (∞) y regreso |
| Flota hostil hacia ti | Rojo con pulso | Además, la barra de alerta roja |
| Flota de otro imperio detectada por el phalanx | Naranja | Solo del escaneo más reciente de cada sistema |

- **Naves:** orientadas según su rumbo, con estela de motores y tamaño según el número de naves. Las flotas grandes llevan escoltas. Al llegar a destino o al volver a casa hay un destello.
- **Ruta:** la ruta completa se ve discontinua. Si la flota va o viene de otra galaxia, ese extremo se dibuja fuera del disco, con la etiqueta «↔ Galaxia N».
- **Sistemas propios:** ★ marca el planeta natal y ☾ los planetas con luna.
- **Interacción:**
  - al pasar el ratón por una nave se ve su ruta;
  - al pulsarla se selecciona y aparece una ficha con el tipo, la ruta, las naves, la fase, la cuenta atrás y una barra de progreso;
  - al pulsar un sistema, se explora como antes.
- **Lista «Flotas en vuelo»** bajo el mapa:
  - todos los vuelos, ordenados por el próximo hito, con cuenta atrás en vivo;
  - al pulsar uno, el mapa cambia a su galaxia, aleja la cámara y lo selecciona.

## Técnica
- `online/fleetmap.mjs` (funciones puras, probadas en `backend/test_online.mjs`):
  - `fleetFeed(snapshot)` convierte la instantánea en vuelos con línea temporal completa: salida, llegada, permanencia y regreso, en el reloj del servidor;
  - `fleetPosition(f, t)` devuelve la fase y el progreso en cada instante;
  - `fleetLine(f, t)` genera el texto de la lista.
- `online/app.mjs` publica los vuelos en `body[data-fx-fleets]`, y `assets/fx/nova-fx.js` los anima: `fleetPos` es el equivalente de `fleetPosition`, porque ese archivo no es un módulo.
- Comunicación entre la lista y el mapa: eventos `nova:fleet-focus` (de la lista al mapa) y `nova:fleet-selected` (del mapa a la lista).
- No hay cambios en el servidor: usa los datos que la API ya enviaba (misiones, expediciones, flotas entrantes, informes del phalanx y lunas).
