"""Aplicación HTTP aiohttp pública."""
from __future__ import annotations

import asyncio
import time
from collections import defaultdict, deque
from typing import Any

from aiohttp import web

from .config import Config
from .ha import HAClient
from .service import GuestError, GuestService
from .store import Store

SERVICE: web.AppKey[GuestService] = web.AppKey("service", GuestService)
TASKS: web.AppKey[list[asyncio.Task[Any]]] = web.AppKey("tasks", list)


class RateLimiter:
    def __init__(self) -> None:
        self.hits: dict[tuple[str, str], deque[float]] = defaultdict(deque)

    def allow(self, bucket: str, identity: str, limit: int, period: int = 60) -> bool:
        now = time.monotonic()
        values = self.hits[(bucket, identity)]
        while values and values[0] <= now - period:
            values.popleft()
        if len(values) >= limit:
            return False
        values.append(now)
        return True


LIMITER: web.AppKey[RateLimiter] = web.AppKey("limiter", RateLimiter)


@web.middleware
async def security(request: web.Request, handler: Any) -> web.StreamResponse:
    limiter = request.app[LIMITER]
    peer = request.remote or "unknown"  # No se confía en X-Forwarded-For suministrado por Internet.
    bucket, limit = ("redeem", 10) if request.path.endswith("/redeem") else ("api", 120)
    if not limiter.allow(bucket, peer, limit):
        return web.json_response({"error": "Demasiadas solicitudes"}, status=429)
    try:
        response = await handler(request)
    except GuestError as exc:
        response = web.json_response({"error": str(exc)}, status=exc.status)
    except (ValueError, TypeError, web.HTTPBadRequest):
        response = web.json_response({"error": "Solicitud inválida"}, status=400)
    except Exception:
        response = web.json_response({"error": "Error interno"}, status=502)
    response.headers.update({
        "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff",
        "Referrer-Policy": "no-referrer", "Content-Security-Policy": "default-src 'none'",
    })
    return response


def _service(request: web.Request) -> GuestService:
    return request.app[SERVICE]


def _session(request: web.Request) -> dict[str, Any]:
    return _service(request).authenticate(request.headers.get("Authorization"))


async def health(_: web.Request) -> web.Response:
    return web.json_response({"status": "ok", "version": 2})


async def redeem(request: web.Request) -> web.Response:
    body = await request.json()
    if not isinstance(body, dict) or set(body) != {"code"}:
        raise GuestError("Solicitud inválida")
    token, session = await _service(request).redeem(body["code"])
    return web.json_response({"token": token, "session": session}, status=201)


async def get_session(request: web.Request) -> web.Response:
    return web.json_response(_service(request).public_session(_session(request)))


async def entities(request: web.Request) -> web.Response:
    return web.json_response({"entities": await _service(request).entities(_session(request))})


async def action(request: web.Request) -> web.Response:
    await _service(request).action(_session(request), await request.json())
    return web.json_response({"ok": True})


async def logout(request: web.Request) -> web.Response:
    session = _session(request)
    _service(request).store.logout(session["session_id"])
    return web.json_response({"ok": True})


async def _cleanup_loop(service: GuestService) -> None:
    while True:
        await asyncio.sleep(60)
        await service.cleanup_expired()


async def create_app(config: Config | None = None, service: GuestService | None = None, run_background: bool = True) -> web.Application:
    if service is None:
        assert config is not None
        store = Store(config.db_path)
        ha = HAClient(config.hass_url, config.hass_token)
        await ha.start()
        service = GuestService(config, store, ha)
    app = web.Application(middlewares=[security], client_max_size=32 * 1024)
    app[SERVICE] = service
    app[LIMITER] = RateLimiter()
    app[TASKS] = []
    app.add_routes([
        web.get("/health", health),
        web.post("/v1/guest-invitations/redeem", redeem),
        web.get("/v1/guest/session", get_session),
        web.get("/v1/guest/entities", entities),
        web.post("/v1/guest/actions", action),
        web.post("/v1/guest/session/logout", logout),
    ])

    async def startup(_: web.Application) -> None:
        if run_background:
            await service.startup_cleanup()
            app[TASKS] = [
                asyncio.create_task(service.ha.subscribe_admin_events(service.handle_admin_event)),
                asyncio.create_task(_cleanup_loop(service)),
            ]

    async def cleanup(_: web.Application) -> None:
        for task in app[TASKS]:
            task.cancel()
        if app[TASKS]:
            await asyncio.gather(*app[TASKS], return_exceptions=True)
        await service.ha.close()
        service.store.close()

    app.on_startup.append(startup)
    app.on_cleanup.append(cleanup)
    return app
