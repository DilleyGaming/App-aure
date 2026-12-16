# Gateway de invitados Auré v2

Servicio separado para exponer a invitados un subconjunto mínimo de Home Assistant sin entregarles una credencial de HA. Python 3.11, `aiohttp` y SQLite; no contiene secretos.

## Seguridad y modelo

- El código QR y el token de sesión tienen 256 bits aleatorios. SQLite conserva únicamente HMAC-SHA-256 con una clave del operador y propósitos separados.
- El canje usa `BEGIN IMMEDIATE`: es atómico y de un solo uso, incluso con solicitudes concurrentes.
- Caducidad, revocación y cierre de sesión se comprueban en servidor en cada petición.
- Al canjear se crea mediante `config/auth/create` el usuario HA local **Invitado Auré**, sin grupos ni credenciales. Se elimina al revocar/caducar. La credencial administrativa nunca sale del proceso.
- Los eventos administrativos vuelven a consultar `config/auth/list` y exigen que `event.context.user_id` pertenezca a `system-admin`.
- Solo se aceptan entidades de las áreas indicadas y scopes `light`, `climate`, `cover`, `music` y `tv`. Se deniegan explícitamente garajes/puertas/portones, alarmas, cerraduras, cámaras, switches, ventiladores, scripts, escenas, automatizaciones, conversación, ajustes y otros dominios no permitidos.
- Servicios, atributos, tipos y rangos de cada acción están en allowlist. Los estados también se reducen a atributos no sensibles.
- Cuerpo máximo de 32 KiB, respuestas `no-store`, errores sin detalles internos y limitación de frecuencia en memoria por conexión remota. No se confía en `X-Forwarded-For`.

## Configuración

Instalar desde `server/`:

```bash
python3 -m venv guest_gateway/.venv
. guest_gateway/.venv/bin/activate
pip install -r guest_gateway/requirements.txt
export HASS_URL='http://127.0.0.1:8123'
export HASS_TOKEN='token-de-un-administrador-de-ha'
export AURE_VAULT_KEY="$(python -c 'import secrets,base64; print(base64.urlsafe_b64encode(secrets.token_bytes(32)).rstrip(b"=").decode())')"
export AURE_GUEST_ISSUER='https://invitados.example.ts.net'
export AURE_GUEST_DB='/var/lib/aure-guest/guest.sqlite3'
python -m guest_gateway
```

Alternativas soportadas: `AURE_GUEST_HASS_URL`, `AURE_GUEST_HASS_TOKEN` y `AURE_GUEST_VAULT_KEY`. Opcionales: `AURE_GUEST_HOST` (por defecto `127.0.0.1`), `AURE_GUEST_PORT` (`8099`), `AURE_GUEST_SESSION_SECONDS` y `AURE_GUEST_POLL_SECONDS`. `AURE_GUEST_ISSUER` debe ser HTTPS. Proteja la clave y el token con el gestor de secretos del servicio; el archivo SQLite debe ser accesible solo por su usuario.

Para Tailscale Funnel, mantenga este proceso en localhost y publique el puerto mediante Funnel. No termine exponiendo directamente el puerto ni confíe en cabeceras reenviadas aportadas por el cliente.

## Contrato administrativo por eventos HA

El servicio escucha:

- `aure_guest_create`: `{request_id, areas, scopes, ttl_seconds}`. Responde `aure_guest_created` con `{request_id, ok, invitation_id, expires_at, qr_uri}`. `ttl_seconds`: 60 segundos a 30 días.
- `aure_guest_list`: `{request_id}`. Responde `aure_guest_listed` con metadatos, nunca código, token ni QR.
- `aure_guest_revoke`: `{request_id, invitation_id}`. Responde `aure_guest_revoked`.

Todas las respuestas conservan `request_id`. `qr_uri` tiene la forma `aure://guest/redeem?v=2&issuer=<https>&code=<256bit>` y solo aparece al crear. En errores se devuelve `ok: false` y un mensaje sin secretos.

Al arrancar se ejecuta una migración idempotente que elimina usuarios cuyo nombre coincide exactamente con `Invitado · ... · YYYY-MM-DD`, limpia registros vinculados conocidos y procesa usuarios v2 caducados/revocados.

## API pública

- `POST /v1/guest-invitations/redeem` — JSON `{ "code": "..." }`; devuelve una vez el token del gateway.
- `GET /v1/guest/session` — Bearer del gateway.
- `GET /v1/guest/entities` — estados filtrados.
- `POST /v1/guest/actions` — `{entity_id, service, data}`.
- `POST /v1/guest/session/logout`.
- `GET /health`.

No hay WebSocket público en v2: el cliente debe consultar `entities` por polling. Esto reduce superficie de ataque, pero implica latencia y tráfico proporcional al intervalo del cliente. `AURE_GUEST_POLL_SECONDS` queda reservado para coordinación de despliegue; el servidor no impone el intervalo.

## Pruebas y cobertura

Desde `server/`:

```bash
PYTHONPATH=server python3 -m unittest discover -s server/guest_gateway/tests -v
PYTHONPATH=. python -m coverage run --source=guest_gateway -m unittest discover -s guest_gateway/tests
python -m coverage report -m
```

Las pruebas usan HA falso y cubren canje concurrente de uso único, expiración, revocación, áreas/scopes, filtrado, denegaciones, eventos admin, migración y ciclo HTTP/logout.

## Riesgos operativos conocidos

- La clasificación `tv` usa `device_class` y, como compatibilidad, nombre/id con “tv/television”; revise nombres ambiguos. Todo media player restante se considera `music`.
- El rate limit es por proceso y no compartido entre réplicas; Funnel puede ocultar IPs detrás de una misma conexión. Para varias réplicas se necesita limitador externo.
- HA cambia ocasionalmente sus comandos WS internos `config/auth/*`; valide contra la versión de HA del despliegue.
- Una caída de HA impide crear/controlar y puede retrasar la eliminación de usuarios. La limpieza se reintenta cada minuto mientras el registro siga vinculado.
- Haga copia segura de SQLite y mantenga reloj del host sincronizado; expiraciones dependen del tiempo del servidor.
