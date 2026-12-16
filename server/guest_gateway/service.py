"""Lógica de negocio del gateway de invitados v2."""
from __future__ import annotations

import asyncio
import re
import time
from typing import Any
from urllib.parse import urlencode

from . import policy
from .config import Config
from .crypto import digest, new_secret
from .ha import HAClient
from .store import Store

LEGACY_USER = re.compile(r"^Invitado · .+ · \d{4}-\d{2}-\d{2}$")
EVENT_RESPONSE = {
    "aure_guest_create": "aure_guest_created",
    "aure_guest_list": "aure_guest_listed",
    "aure_guest_revoke": "aure_guest_revoked",
}


class GuestError(Exception):
    def __init__(self, message: str, status: int = 400):
        super().__init__(message)
        self.status = status


class GuestService:
    def __init__(self, config: Config, store: Store, ha: HAClient):
        self.config, self.store, self.ha = config, store, ha

    def _hash_code(self, code: str) -> str:
        return digest(self.config.vault_key, "invitation", code)

    def _hash_token(self, token: str) -> str:
        return digest(self.config.vault_key, "session", token)

    async def startup_cleanup(self) -> None:
        """Migración idempotente: borra usuarios legacy exactos y sus registros conocidos."""
        users = await self.ha.users()
        legacy_ids = [str(u["id"]) for u in users if LEGACY_USER.fullmatch(str(u.get("name", "")))]
        for user_id in legacy_ids:
            await self.ha.delete_user(user_id)
        self.store.remove_user_records(legacy_ids)
        await self.cleanup_expired()

    async def cleanup_expired(self) -> None:
        for user_id in self.store.stale_user_ids():
            try:
                await self.ha.delete_user(user_id)
            except Exception:
                continue
            self.store.clear_ha_user(user_id)

    async def create_invitation(self, data: dict[str, Any]) -> dict[str, Any]:
        if not isinstance(data, dict):
            raise GuestError("Solicitud inválida")
        areas, scopes = data.get("areas"), data.get("scopes")
        if not isinstance(areas, list) or not areas or not all(isinstance(x, str) for x in areas):
            raise GuestError("areas debe ser una lista no vacía")
        if not isinstance(scopes, list) or not scopes or not all(x in policy.SCOPES for x in scopes):
            raise GuestError("scopes inválidos")
        if len(areas) > 50 or len(set(areas)) != len(areas) or len(set(scopes)) != len(scopes):
            raise GuestError("areas/scopes duplicados o excesivos")
        known_areas, _, _ = await self.ha.registries()
        known_ids = {a.get("area_id") or a.get("id") for a in known_areas}
        if not set(areas) <= known_ids:
            raise GuestError("Área desconocida")
        now = int(time.time())
        ttl = data.get("ttl_seconds", 86400)
        if not isinstance(ttl, int) or isinstance(ttl, bool) or ttl < 60 or ttl > 30 * 86400:
            raise GuestError("ttl_seconds fuera de rango")
        expires_at = now + ttl
        code = new_secret()
        invitation_id = self.store.create_invitation(self._hash_code(code), expires_at, areas, scopes, now)
        query = urlencode({"v": "2", "issuer": self.config.issuer, "code": code})
        return {"invitation_id": invitation_id, "expires_at": expires_at, "qr_uri": f"aure://guest/redeem?{query}"}

    def list_invitations(self) -> list[dict[str, Any]]:
        result = []
        for item in self.store.list_invitations():
            result.append({k: item[k] for k in ("id", "created_at", "expires_at", "revoked_at", "redeemed_at", "areas", "scopes")})
        return result

    async def revoke(self, invitation_id: Any) -> None:
        if not isinstance(invitation_id, str):
            raise GuestError("invitation_id inválido")
        user_id = self.store.revoke(invitation_id)
        if user_id is None:
            raise GuestError("Invitación no encontrada", 404)
        if user_id:
            await self.ha.delete_user(user_id)
            self.store.clear_ha_user(user_id)

    async def redeem(self, code: Any) -> tuple[str, dict[str, Any]]:
        if not isinstance(code, str) or len(code) < 40 or len(code) > 64:
            raise GuestError("Código inválido", 401)
        token = new_secret()
        now = int(time.time())
        invitation = self.store.claim(self._hash_code(code), self._hash_token(token), now + self.config.session_seconds, now)
        if not invitation:
            raise GuestError("Código inválido, usado, revocado o caducado", 401)
        try:
            user_id = await self.ha.create_guest_user()
            self.store.set_ha_user(invitation["id"], user_id)
        except Exception:
            self.store.undo_claim(invitation["id"])
            raise
        session = self.store.session(self._hash_token(token), now)
        assert session
        return token, self.public_session(session)

    def authenticate(self, authorization: str | None) -> dict[str, Any]:
        if not authorization or not authorization.startswith("Bearer "):
            raise GuestError("No autorizado", 401)
        token = authorization[7:]
        if len(token) < 40 or len(token) > 64:
            raise GuestError("No autorizado", 401)
        session = self.store.session(self._hash_token(token))
        if not session:
            raise GuestError("Sesión inválida o caducada", 401)
        return session

    @staticmethod
    def public_session(session: dict[str, Any]) -> dict[str, Any]:
        return {"expires_at": session["session_expires"], "areas": session["areas"], "scopes": session["scopes"]}

    async def entities(self, session: dict[str, Any]) -> list[dict[str, Any]]:
        states, registries = await asyncio.gather(self.ha.states(), self.ha.registries())
        area_registry, entity_registry, device_registry = registries
        area_names = {
            str(area.get("area_id") or area.get("id")): str(area.get("name") or area.get("area_id") or area.get("id"))
            for area in area_registry
            if area.get("area_id") or area.get("id")
        }
        result: list[dict[str, Any]] = []
        for entity in states:
            if not policy.allowed(entity, session["areas"], session["scopes"], entity_registry, device_registry):
                continue
            area_id = policy.entity_area(str(entity.get("entity_id", "")), entity_registry, device_registry)
            item = policy.sanitize(entity)
            item["area_id"] = area_id
            item["area_name"] = area_names.get(area_id or "", area_id)
            result.append(item)
        return result

    async def action(self, session: dict[str, Any], body: Any) -> None:
        if not isinstance(body, dict) or set(body) - {"entity_id", "service", "data"}:
            raise GuestError("Acción inválida")
        entity_id, service, data = body.get("entity_id"), body.get("service"), body.get("data", {})
        if not isinstance(entity_id, str) or not isinstance(service, str):
            raise GuestError("Acción inválida")
        states, registries = await asyncio.gather(self.ha.states(), self.ha.registries())
        entity = next((e for e in states if e.get("entity_id") == entity_id), None)
        _, entity_registry, device_registry = registries
        if not entity or not policy.allowed(entity, session["areas"], session["scopes"], entity_registry, device_registry):
            raise GuestError("Entidad no permitida", 403)
        try:
            clean = policy.validate_action(entity, service, data)
        except ValueError as exc:
            raise GuestError(str(exc), 403) from exc
        await self.ha.call_service(entity_id.partition(".")[0], service, clean)

    async def handle_admin_event(self, event: dict[str, Any]) -> None:
        event_type = event.get("event_type")
        if event_type not in EVENT_RESPONSE:
            return
        raw_data = event.get("data")
        data: dict[str, Any] = raw_data if isinstance(raw_data, dict) else {}
        request_id = data.get("request_id")
        if not isinstance(request_id, str) or len(request_id) > 128:
            return  # Sin correlación segura no se emite respuesta.
        response: dict[str, Any] = {"request_id": request_id, "ok": False}
        try:
            if not await self.ha.is_admin((event.get("context") or {}).get("user_id")):
                raise GuestError("Administrador requerido", 403)
            if event_type == "aure_guest_create":
                response.update(await self.create_invitation(data))
            elif event_type == "aure_guest_list":
                response["invitations"] = self.list_invitations()
            else:
                await self.revoke(data.get("invitation_id"))
                response["invitation_id"] = data.get("invitation_id")
            response["ok"] = True
        except GuestError as exc:
            response["error"] = str(exc)
        except Exception:
            response["error"] = "Error interno"
        await self.ha.fire_event(EVENT_RESPONSE[event_type], response)
