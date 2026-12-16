from __future__ import annotations

import base64
import math
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from guest_gateway.config import Config
from guest_gateway.ha import HAClient, HAError
from guest_gateway.policy import validate_action
from guest_gateway.store import Store


class ClientTests(unittest.IsolatedAsyncioTestCase):
    async def test_config_environment_validation_and_aliases(self):
        key = base64.urlsafe_b64encode(b"k" * 32).rstrip(b"=").decode()
        values = {"AURE_GUEST_HASS_URL": "http://ha/", "AURE_GUEST_HASS_TOKEN": "t", "AURE_GUEST_VAULT_KEY": key, "AURE_GUEST_ISSUER": "https://issuer/"}
        with patch.dict(os.environ, values, clear=True):
            config = Config.from_env()
        self.assertEqual("http://ha", config.hass_url)
        self.assertEqual("https://issuer", config.issuer)
        for bad in ({}, {**values, "AURE_GUEST_ISSUER": "http://bad"}, {**values, "AURE_GUEST_VAULT_KEY": "eA"}):
            with patch.dict(os.environ, bad, clear=True), self.assertRaises(RuntimeError):
                Config.from_env()

    async def test_ha_command_wrappers_and_admin(self):
        client = HAClient("http://ha", "token")
        commands = []

        async def command(body):
            commands.append(body)
            kind = body["type"]
            if kind == "config/auth/list":
                return {"users": [{"id": "a", "is_active": True, "group_ids": ["system-admin"]}, {"id": "off", "is_active": False, "group_ids": ["system-admin"]}]}
            if kind == "config/auth/create": return {"id": "guest"}
            if kind.endswith("area_registry/list"): return [{"area_id": "x"}]
            return []

        calls = []
        async def json_call(method, path, **kwargs):
            calls.append((method, path, kwargs))
            return []

        client.ws_command = command  # type: ignore[method-assign]
        client._json = json_call  # type: ignore[method-assign]
        self.assertTrue(await client.is_admin("a"))
        self.assertFalse(await client.is_admin("off"))
        self.assertFalse(await client.is_admin(None))
        self.assertEqual("guest", await client.create_guest_user())
        await client.delete_user("guest")
        areas, entities, devices = await client.registries()
        self.assertEqual([{"area_id": "x"}], areas)
        self.assertEqual([], entities + devices)
        await client.states()
        await client.call_service("light", "turn_on", {"entity_id": "light.x"})
        await client.fire_event("done", {"ok": True})
        self.assertEqual("/api/events/done", calls[-1][1])
        self.assertEqual("ws://ha/api/websocket", client._ws_url())

        async def no_id(_): return {}
        client.ws_command = no_id  # type: ignore[method-assign]
        with self.assertRaises(HAError):
            await client.create_guest_user()

    def test_action_value_validation(self):
        light = {"entity_id": "light.x", "attributes": {}}
        valid = [
            ("turn_on", {"brightness": 255}), ("turn_on", {"brightness_pct": 0}),
            ("turn_on", {"color_temp_kelvin": 3000}), ("turn_on", {"rgb_color": [0, 1, 255]}),
            ("turn_on", {"transition": 1.5}),
        ]
        for service, data in valid:
            self.assertEqual("light.x", validate_action(light, service, data)["entity_id"])
        invalid = [
            {"brightness": True}, {"brightness": 300}, {"color_temp_kelvin": 1},
            {"rgb_color": [0, 999, 0]}, {"transition": math.inf}, {"transition": 301},
        ]
        for data in invalid:
            with self.assertRaises(ValueError):
                validate_action(light, "turn_on", data)
        climate = {"entity_id": "climate.x", "attributes": {"hvac_modes": ["cool"]}}
        self.assertEqual("cool", validate_action(climate, "set_hvac_mode", {"hvac_mode": "cool"})["hvac_mode"])
        with self.assertRaises(ValueError): validate_action(climate, "set_hvac_mode", {"hvac_mode": "heat"})
        media = {"entity_id": "media_player.x", "attributes": {"source_list": ["HDMI"]}}
        validate_action(media, "select_source", {"source": "HDMI"})
        validate_action(media, "volume_mute", {"is_volume_muted": True})
        validate_action(media, "volume_set", {"volume_level": 0.5})
        for service, data in (("select_source", {"source": "evil"}), ("volume_mute", {"is_volume_muted": 1}), ("volume_set", {"volume_level": 2})):
            with self.assertRaises(ValueError): validate_action(media, service, data)

    def test_store_undo_logout_cleanup_helpers(self):
        with tempfile.TemporaryDirectory() as tmp:
            store = Store(str(Path(tmp) / "x.sqlite"))
            iid = store.create_invitation("code", 9999999999, ["a"], ["light"], 1)
            claimed = store.claim("code", "token", 9999999999, 2)
            self.assertEqual(iid, claimed["id"])
            store.set_ha_user(iid, "u")
            self.assertEqual(["u"], store.stale_user_ids(10000000000))
            store.undo_claim(iid)
            self.assertIsNone(store.session("token", 2))
            claimed = store.claim("code", "token2", 9999999999, 3)
            session = store.session("token2", 3)
            store.logout(session["session_id"], 4)
            self.assertIsNone(store.session("token2", 4))
            store.clear_ha_user("missing")
            store.remove_user_records([])
            store.close()


if __name__ == "__main__":
    unittest.main()
