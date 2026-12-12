# Publicar Nova Imperium (Alpha abierta)

Dirección del juego: **https://jonelpd.github.io/-Nova-Imperium/online.html**
(portada con demo individual: https://jonelpd.github.io/-Nova-Imperium/)

## Estado de la apertura (12-12-2026)
- **Registro público activo**: `online/config.mjs` con `registrationEnabled:true` y `NOVA_PUBLIC_ACCESS=1` en el grupo de secretos `nova-alpha-access` (solo API). Cualquier cuenta con correo verificado puede jugar; las anónimas y las no verificadas siguen rechazadas en el servidor.
- **Verificación por correo** con Supabase (proyecto compartido con NovaQuest; correos vía Brevo). El enlace del correo vuelve a `online.html` gracias a `redirect_to`, permitido en *Auth → URL Configuration*. La *Site URL* del proyecto no se tocó (es la de NovaQuest).
- **Condiciones y privacidad**: `condiciones.html` y `privacidad.html`, aceptación obligatoria para crear cuenta.
- Para volver a modo solo invitación: borrar `NOVA_PUBLIC_ACCESS` del grupo (la lista `NOVA_ALPHA_ALLOWED_USERS` vuelve a mandar) y poner `registrationEnabled:false`.

## Enlazar desde tu web
Botón o banner (HTML que puedes pegar en cualquier página):

```html
<a href="https://jonelpd.github.io/-Nova-Imperium/online.html"
   style="display:inline-block;padding:14px 26px;border-radius:8px;background:linear-gradient(#f3d28c,#b8862f);color:#14100a;font:700 18px system-ui;text-decoration:none;box-shadow:0 0 18px #e8c58188">
  Jugar a Nova Imperium
</a>
```

Las cabeceras de la página llevan Open Graph: al compartir el enlace en redes aparece título, descripción e imagen.

## Dominio propio (opcional)
Para servir el juego en, por ejemplo, `juego.tudominio.com`:
1. En el DNS del dominio, crear un registro `CNAME` `juego` → `jonelpd.github.io`.
2. En GitHub → repositorio → *Settings → Pages → Custom domain*, poner `juego.tudominio.com` y activar *Enforce HTTPS*.
3. Cambiar `NOVA_ALLOWED_ORIGIN` de la API a `https://juego.tudominio.com` (o añadirlo), añadir `https://juego.tudominio.com/online.html` a las *Redirect URLs* de Supabase y actualizar las URLs `og:` de `online.html` e `index.html`.

## Antes de crecer
- Completar en `privacidad.html` la identidad legal del responsable (nombre o razón social y NIF) exigida por la LSSI/RGPD.
- Plan gratuito de Northflank: 0,2 vCPU / 512 MB para la API. Vigilar *Metrics*; si hay muchos jugadores a la vez, subir el plan.
- Supabase limita los correos de verificación por hora (*Auth → Rate Limits*); revisar si llegan muchos registros.
