# Mensajería entre jugadores (Alpha 2.0)

Panel **Comunicaciones** del portal online: mensajes privados entre imperios y canal de alianza.

## Para el jugador
- **Redactar**: escribe a cualquier imperio del mismo universo por su nombre (sin distinguir mayúsculas). No se puede escribir a imperios NPC ni a uno mismo.
- **Recibidos / Enviados / Alianza**: al abrir un mensaje recibido se marca como leído. El contador dorado de la navegación muestra los no leídos.
- **Responder** cita el mensaje original; **Borrar** elimina solo tu copia; **Bloquear** oculta todo lo que te haya enviado ese imperio y lo que envíe después (el remitente no recibe ninguna pista). Los bloqueados se gestionan al pie del panel.
- Con el portal en vivo activo, un mensaje nuevo muestra el aviso «Nuevo mensaje de X».
- El canal de alianza se habilita cuando las alianzas estén activas en el universo (`NOVA_ALLIANCE_ENABLED=1`).

## Reglas (servidor)
| Regla | Valor |
|---|---|
| Asunto | 1–80 caracteres, sin caracteres de control |
| Cuerpo | 1–2.000 caracteres; saltos de línea permitidos, tabuladores → espacios |
| Ritmo | 10 mensajes por minuto y 200 al día por imperio (HTTP 429) |
| Idempotencia | `(remitente, requestId)`: reintentar el mismo envío no lo duplica |
| Paginación | 30 por página (`before=<id>`) |

Todo se pinta con `textContent`: el texto de otro jugador nunca se interpreta como HTML.

## API
- `GET /v1/empires/{id}/messages?folder=inbox|sent|alliance[&before=<id>]`
- `POST /v1/empires/{id}/commands` con `kind`:
  - `message_send` `{to, subject, body}` o `{channel:"alliance", subject, body}`
  - `message_read` `{ids:[…]}` · `message_delete` `{id}` · `message_block` `{name, blocked}`
- El estado del imperio incluye `messages: {unread, latest:{id,from,subject}, blocked:[…]}`.

## Base de datos
`backend/messages.sql`: tablas `nova.messages` y `nova.message_blocks` con RLS y sin privilegios directos; todo pasa por funciones `SECURITY DEFINER` que comprueban la cuenta (`nova.account_id`) y serializan por imperio. Pruebas: `backend/test_messages.py`.

## Despliegue en producción
`deploy/upgrade-2.0.sql` (generado con `python3 deploy/build-upgrade-2.0.py`) se aplica **antes** de desplegar la API nueva: la instantánea del imperio llama a `nova.message_summary`. Procedimiento en `docs/northflank.md`.
