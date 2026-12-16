"""Cliente mínimo de Home Assistant (REST + WebSocket autenticado)."""
from __future__ import annotations

import asyncio
import json
from collections.abc import Awaitable, Callable
from typing import Any
from urllib.parse import urlparse, urlunparse

import aiohttp


class HAError(RuntimeError):
    pass


class HAClient:
    def __init__(self, base_url: str, token: str, session: aiohttp.ClientSession | None = None):
        self.base_url = base_url.rstrip("/")
        self.token = token
        self.session = session
        self._own_session = session is None

    async def start(self) -> None:
        if self.session is None:
            self.session = aiohttp.ClientSession(headers={"Authorization": f"Bearer {self.token}"})

    async def close(self) -> None:
        if self._own_session and self.session:
            await self.session.close()

    async def _json(self, method: str, path: str, **kwargs: Any) -> Any:
        assert self.session
        async with self.session.request(method, self.base_url + path, **kwargs) as response:
            if response.status >= 400:
                raise HAError(f"Home Assistant respondió {response.status}")
            return await response.json()

    async def states(self) -> list[dict[str, Any]]:
        return await self._json("GET", "/api/states")

    async def call_service(self, domain: str, service: str, data: dict[str, Any]) -> Any:
        return await self._json("POST", f"/api/services/{domain}/{service}", json=data)

    def _ws_url(self) -> str:
        p = urlparse(self.base_url)
        return urlunparse(("wss" if p.scheme == "https" else "ws", p.netloc, "/api/websocket", "", "", ""))

    async def ws_command(self, command: dict[str, Any]) -> Any:
        assert self.session
        async with self.session.ws_connect(self._ws_url(), heartbeat=30) as ws:
            hello = await ws.receive_json()
            if hello.get("type") != "auth_required":
                raise HAError("Handshake WS inválido")
            await ws.send_json({"type": "auth", "access_token": self.token})
            auth = await ws.receive_json()
            if auth.get("type") != "auth_ok":
                raise HAError("Autenticación WS rechazada")
            await ws.send_json({"id": 1, **command})
            result = await ws.receive_json()
            if result.get("type") != "result" or not result.get("success"):
                raise HAError("Comando WS rechazado")
            return result.get("result")

    async def users(self) -> list[dict[str, Any]]:
        result = await self.ws_command({"type": "config/auth/list"})
        return result if isinstance(result, list) else result.get("users", [])

    async def is_admin(self, user_id: str | None) -> bool:
        if not user_id:
            return False
        user = next((u for u in await self.users() if u.get("id") == user_id), None)
        return bool(user and user.get("is_active", True) and "system-admin" in user.get("group_ids", []))

    async def create_guest_user(self) -> str:
        result = await self.ws_command({"type": "config/auth/create", "name": "Invitado Auré", "group_ids": [], "local_only": True})
        user_id = result.get("id") if isinstance(result, dict) else result
        if not user_id:
            raise HAError("HA no devolvió id del usuario")
        return str(user_id)

    async def delete_user(self, user_id: str) -> None:
        await self.ws_command({"type": "config/auth/delete", "user_id": user_id})

    async def registries(self) -> tuple[list[dict[str, Any]], list[dict[str, Any]], list[dict[str, Any]]]:
        areas, entities, devices = await asyncio.gather(
            self.ws_command({"type": "config/area_registry/list"}),
            self.ws_command({"type": "config/entity_registry/list"}),
            self.ws_command({"type": "config/device_registry/list"}),
        )
        return areas, entities, devices

    async def fire_event(self, event_type: str, data: dict[str, Any]) -> None:
        await self._json("POST", f"/api/events/{event_type}", json=data)

    async def subscribe_admin_events(self, callback: Callable[[dict[str, Any]], Awaitable[None]]) -> None:
        """Bucle reconectable; solo entrega los tres eventos administrativos."""
        assert self.session
        while True:
            try:
                async with self.session.ws_connect(self._ws_url(), heartbeat=30) as ws:
                    await ws.receive_json()
                    await ws.send_json({"type": "auth", "access_token": self.token})
                    if (await ws.receive_json()).get("type") != "auth_ok":
                        raise HAError("Autenticación WS rechazada")
                    for ident, event_type in enumerate(("aure_guest_create", "aure_guest_list", "aure_guest_revoke"), 1):
                        await ws.send_json({"id": ident, "type": "subscribe_events", "event_type": event_type})
                        answer = await ws.receive_json()
                        if not answer.get("success"):
                            raise HAError("No se pudo suscribir")
                    async for message in ws:
                        if message.type == aiohttp.WSMsgType.TEXT:
                            payload = json.loads(message.data)
                            if payload.get("type") == "event":
                                await callback(payload["event"])
                        elif message.type in {aiohttp.WSMsgType.ERROR, aiohttp.WSMsgType.CLOSED}:
                            break
            except asyncio.CancelledError:
                raise
            except Exception:
                await asyncio.sleep(2)
