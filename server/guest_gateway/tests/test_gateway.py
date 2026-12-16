from __future__ import annotations

import asyncio
import tempfile
import time
import unittest
from pathlib import Path
from urllib.parse import parse_qs, urlparse

from aiohttp.test_utils import TestClient, TestServer

from guest_gateway.app import create_app
from guest_gateway.config import Config
from guest_gateway.service import GuestError, GuestService
from guest_gateway.store import Store


class FakeHA:
    def __init__(self) -> None:
        self.created = 0
        self.deleted: list[str] = []
        self.calls: list[tuple[str, str, dict]] = []
        self.fired: list[tuple[str, dict]] = []
        self.admin = True
        self.user_list = [
            {"id": "admin", "name": "Admin", "group_ids": ["system-admin"], "is_active": True},
            {"id": "legacy", "name": "Invitado · Ana · 2025-01-02", "group_ids": []},
            {"id": "keep", "name": "Invitado Auré", "group_ids": []},
        ]
        self.areas = [{"area_id": "salon", "name": "Salón"}, {"area_id": "dormitorio", "name": "Dormitorio"}]
        self.entity_registry = [
            {"entity_id": "light.lampara", "area_id": "salon"},
            {"entity_id": "climate.ac", "area_id": "salon"},
            {"entity_id": "cover.puerta_garage", "area_id": "salon"},
            {"entity_id": "media_player.tv_salon", "area_id": "salon"},
            {"entity_id": "media_player.altavoz", "area_id": "salon"},
            {"entity_id": "switch.secreto", "area_id": "salon"},
            {"entity_id": "light.otra", "area_id": "dormitorio"},
        ]
        self.states_data = [
            {"entity_id": "light.lampara", "state": "on", "last_changed": "x", "attributes": {"friendly_name": "Lámpara", "brightness": 100, "secret": "NO"}},
            {"entity_id": "climate.ac", "state": "cool", "attributes": {"friendly_name": "AC"}},
            {"entity_id": "cover.puerta_garage", "state": "closed", "attributes": {"device_class": "garage", "friendly_name": "Garaje"}},
            {"entity_id": "media_player.tv_salon", "state": "on", "attributes": {"device_class": "tv"}},
            {"entity_id": "media_player.altavoz", "state": "playing", "attributes": {"friendly_name": "Altavoz"}},
            {"entity_id": "switch.secreto", "state": "on", "attributes": {}},
            {"entity_id": "light.otra", "state": "on", "attributes": {}},
        ]

    async def close(self): pass
    async def users(self): return self.user_list
    async def is_admin(self, user_id): return self.admin and user_id == "admin"
    async def registries(self): return self.areas, self.entity_registry, []
    async def states(self): return self.states_data
    async def create_guest_user(self):
        self.created += 1
        await asyncio.sleep(0)
        return f"guest-{self.created}"
    async def delete_user(self, user_id): self.deleted.append(user_id)
    async def call_service(self, domain, service, data): self.calls.append((domain, service, data))
    async def fire_event(self, event_type, data): self.fired.append((event_type, data))
    async def subscribe_admin_events(self, callback): await asyncio.Future()


class ServiceTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.config = Config("http://ha", "admin-token", b"k" * 32, "https://guest.example", str(Path(self.tmp.name) / "db.sqlite"), session_seconds=3600)
        self.store = Store(self.config.db_path)
        self.ha = FakeHA()
        self.service = GuestService(self.config, self.store, self.ha)  # type: ignore[arg-type]

    async def asyncTearDown(self):
        self.store.close()
        self.tmp.cleanup()

    async def invitation(self, **overrides):
        data = {"areas": ["salon"], "scopes": ["light"], "ttl_seconds": 3600, **overrides}
        made = await self.service.create_invitation(data)
        code = parse_qs(urlparse(made["qr_uri"]).query)["code"][0]
        self.assertNotIn(code, str(self.store.list_invitations()))
        return made, code

    async def test_concurrent_redeem_is_single_use_and_no_ha_credential(self):
        _, code = await self.invitation()
        results = await asyncio.gather(self.service.redeem(code), self.service.redeem(code), return_exceptions=True)
        successes = [r for r in results if not isinstance(r, Exception)]
        failures = [r for r in results if isinstance(r, GuestError)]
        self.assertEqual(1, len(successes))
        self.assertEqual(1, len(failures))
        token, public = successes[0]
        self.assertGreaterEqual(len(token), 40)
        self.assertEqual(["light"], public["scopes"])
        self.assertNotIn("hass", str(successes[0]).lower())
        self.assertEqual(1, self.ha.created)

    async def test_expiry_and_revoke_invalidate_server_side(self):
        _, code = await self.invitation()
        token, _ = await self.service.redeem(code)
        session = self.service.authenticate("Bearer " + token)
        await self.service.revoke(session["id"])
        with self.assertRaises(GuestError):
            self.service.authenticate("Bearer " + token)
        self.assertEqual(["guest-1"], self.ha.deleted)
        expired = "x" * 43
        self.store.create_invitation(self.service._hash_code(expired), int(time.time()) - 1, ["salon"], ["light"])
        with self.assertRaises(GuestError):
            await self.service.redeem(expired)

    async def test_areas_scopes_filter_and_attribute_redaction(self):
        _, code = await self.invitation(scopes=["light", "cover", "tv"])
        token, _ = await self.service.redeem(code)
        entities = await self.service.entities(self.service.authenticate("Bearer " + token))
        ids = {e["entity_id"] for e in entities}
        self.assertEqual({"light.lampara", "media_player.tv_salon"}, ids)
        lamp = next(e for e in entities if e["entity_id"] == "light.lampara")
        self.assertNotIn("secret", lamp["attributes"])
        self.assertEqual("salon", lamp["area_id"])
        self.assertEqual("Salón", lamp["area_name"])

    async def test_actions_allowlist_and_denials(self):
        _, code = await self.invitation(scopes=["light"])
        token, _ = await self.service.redeem(code)
        session = self.service.authenticate("Bearer " + token)
        await self.service.action(session, {"entity_id": "light.lampara", "service": "turn_on", "data": {"brightness_pct": 50}})
        self.assertEqual(("light", "turn_on", {"entity_id": "light.lampara", "brightness_pct": 50}), self.ha.calls[-1])
        denied = [
            {"entity_id": "switch.secreto", "service": "turn_on", "data": {}},
            {"entity_id": "light.otra", "service": "turn_on", "data": {}},
            {"entity_id": "light.lampara", "service": "turn_on", "data": {"evil": 1}},
            {"entity_id": "light.lampara", "service": "remove", "data": {}},
        ]
        for action in denied:
            with self.assertRaises(GuestError):
                await self.service.action(session, action)

    async def test_admin_events_validate_admin_and_do_not_leak_qr_in_list(self):
        await self.service.handle_admin_event({"event_type": "aure_guest_create", "data": {"request_id": "r1", "areas": ["salon"], "scopes": ["light"], "ttl_seconds": 60}, "context": {"user_id": "admin"}})
        event_type, created = self.ha.fired[-1]
        self.assertEqual("aure_guest_created", event_type)
        self.assertIn("qr_uri", created)
        await self.service.handle_admin_event({"event_type": "aure_guest_list", "data": {"request_id": "r2"}, "context": {"user_id": "admin"}})
        listed = self.ha.fired[-1][1]
        self.assertNotIn("qr_uri", str(listed))
        self.assertNotIn("code_hash", str(listed))
        self.ha.admin = False
        await self.service.handle_admin_event({"event_type": "aure_guest_list", "data": {"request_id": "r3"}, "context": {"user_id": "intruder"}})
        self.assertFalse(self.ha.fired[-1][1]["ok"])

    async def test_legacy_migration_exact_pattern_is_idempotent(self):
        await self.service.startup_cleanup()
        await self.service.startup_cleanup()
        self.assertEqual(["legacy", "legacy"], self.ha.deleted)
        self.assertNotIn("keep", self.ha.deleted)


class HttpTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        config = Config("http://ha", "token", b"z" * 32, "https://guest.example", str(Path(self.tmp.name) / "db.sqlite"))
        self.store = Store(config.db_path)
        self.ha = FakeHA()
        self.service = GuestService(config, self.store, self.ha)  # type: ignore[arg-type]
        app = await create_app(service=self.service, run_background=False)
        self.client = TestClient(TestServer(app))
        await self.client.start_server()

    async def asyncTearDown(self):
        await self.client.close()
        self.tmp.cleanup()

    async def test_http_lifecycle_security_headers_and_logout(self):
        health = await self.client.get("/health")
        self.assertEqual(200, health.status)
        self.assertEqual("no-store", health.headers["Cache-Control"])
        made = await self.service.create_invitation({"areas": ["salon"], "scopes": ["light"], "ttl_seconds": 60})
        code = parse_qs(urlparse(made["qr_uri"]).query)["code"][0]
        redeemed = await self.client.post("/v1/guest-invitations/redeem", json={"code": code})
        self.assertEqual(201, redeemed.status)
        token = (await redeemed.json())["token"]
        headers = {"Authorization": "Bearer " + token}
        self.assertEqual(200, (await self.client.get("/v1/guest/session", headers=headers)).status)
        self.assertEqual(200, (await self.client.post("/v1/guest/session/logout", headers=headers)).status)
        self.assertEqual(401, (await self.client.get("/v1/guest/session", headers=headers)).status)


if __name__ == "__main__":
    unittest.main()
