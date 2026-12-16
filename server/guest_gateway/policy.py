"""Política de mínimo privilegio para entidades, estados y servicios."""
from __future__ import annotations

import math
from typing import Any

SCOPES = frozenset({"light", "climate", "cover", "music", "tv"})
DENIED_DOMAINS = frozenset({
    "alarm_control_panel", "lock", "camera", "switch", "fan", "script", "scene",
    "automation", "conversation", "button", "input_button", "number", "input_number",
    "select", "input_select", "remote", "vacuum", "update", "person", "device_tracker",
})
SERVICES: dict[str, dict[str, frozenset[str]]] = {
    "light": {
        "turn_on": frozenset({"brightness", "brightness_pct", "color_temp_kelvin", "rgb_color", "transition"}),
        "turn_off": frozenset({"transition"}), "toggle": frozenset({"transition"}),
    },
    "climate": {
        "set_temperature": frozenset({"temperature", "target_temp_high", "target_temp_low", "hvac_mode"}),
        "set_hvac_mode": frozenset({"hvac_mode"}), "turn_on": frozenset(), "turn_off": frozenset(),
    },
    "cover": {
        "open_cover": frozenset(), "close_cover": frozenset(), "stop_cover": frozenset(),
        "set_cover_position": frozenset({"position"}),
    },
    "media_player": {
        "turn_on": frozenset(), "turn_off": frozenset(), "media_play": frozenset(),
        "media_pause": frozenset(), "media_stop": frozenset(), "media_next_track": frozenset(),
        "media_previous_track": frozenset(), "volume_up": frozenset(), "volume_down": frozenset(),
        "volume_set": frozenset({"volume_level"}), "volume_mute": frozenset({"is_volume_muted"}),
        "select_source": frozenset({"source"}),
    },
}
SAFE_ATTRIBUTES = frozenset({
    "friendly_name", "icon", "device_class", "supported_features", "brightness", "color_mode",
    "color_temp_kelvin", "rgb_color", "min_color_temp_kelvin", "max_color_temp_kelvin",
    "current_temperature", "temperature", "target_temp_high", "target_temp_low", "hvac_mode",
    "hvac_modes", "hvac_action", "current_position", "volume_level", "is_volume_muted",
    "media_title", "media_artist", "source", "source_list",
})


def media_scope(entity: dict[str, Any]) -> str:
    attrs = entity.get("attributes") or {}
    device_class = str(attrs.get("device_class", "")).lower()
    name = (entity.get("entity_id", "") + " " + str(attrs.get("friendly_name", ""))).lower()
    return "tv" if device_class in {"tv", "receiver"} or any(x in name for x in ("tv", "television")) else "music"


def entity_scope(entity: dict[str, Any]) -> str | None:
    domain = str(entity.get("entity_id", "")).partition(".")[0]
    if domain in DENIED_DOMAINS:
        return None
    if domain in {"light", "climate", "cover"}:
        if domain == "cover":
            attrs = entity.get("attributes") or {}
            text = " ".join((str(attrs.get("device_class", "")), entity.get("entity_id", ""), str(attrs.get("friendly_name", "")))).lower()
            if any(word in text for word in ("garage", "door", "gate", "puerta", "portón", "porton")):
                return None
        return domain
    if domain == "media_player":
        return media_scope(entity)
    return None


def entity_area(entity_id: str, entity_registry: list[dict[str, Any]], device_registry: list[dict[str, Any]]) -> str | None:
    entry = next((e for e in entity_registry if e.get("entity_id") == entity_id), None)
    if not entry:
        return None
    if entry.get("area_id"):
        return str(entry["area_id"])
    device_id = entry.get("device_id")
    device = next((d for d in device_registry if d.get("id") == device_id), None)
    return str(device["area_id"]) if device and device.get("area_id") else None


def allowed(entity: dict[str, Any], areas: list[str], scopes: list[str], entity_registry: list[dict[str, Any]], device_registry: list[dict[str, Any]]) -> bool:
    scope = entity_scope(entity)
    return bool(scope and scope in scopes and entity_area(entity.get("entity_id", ""), entity_registry, device_registry) in areas)


def sanitize(entity: dict[str, Any]) -> dict[str, Any]:
    attrs = entity.get("attributes") or {}
    return {
        "entity_id": entity.get("entity_id"), "state": entity.get("state"),
        "last_changed": entity.get("last_changed"),
        "attributes": {key: value for key, value in attrs.items() if key in SAFE_ATTRIBUTES},
    }


def validate_action(entity: dict[str, Any], service: str, data: Any) -> dict[str, Any]:
    domain = str(entity.get("entity_id", "")).partition(".")[0]
    allowed_services = SERVICES.get(domain, {})
    if service not in allowed_services or not isinstance(data, dict):
        raise ValueError("Servicio no permitido")
    extra = set(data) - allowed_services[service]
    if extra:
        raise ValueError("Atributos no permitidos")
    attrs = entity.get("attributes") or {}
    for key, value in data.items():
        if isinstance(value, bool) and key != "is_volume_muted":
            raise ValueError("Valor no permitido")
        if key in {"brightness", "brightness_pct", "color_temp_kelvin", "position"}:
            limits = {"brightness": (0, 255), "brightness_pct": (0, 100), "color_temp_kelvin": (1000, 10000), "position": (0, 100)}[key]
            if not isinstance(value, int) or not limits[0] <= value <= limits[1]:
                raise ValueError("Valor fuera de rango")
        elif key in {"transition", "temperature", "target_temp_high", "target_temp_low", "volume_level"}:
            if not isinstance(value, (int, float)) or not math.isfinite(value):
                raise ValueError("Valor numérico inválido")
            if key == "transition" and not 0 <= value <= 300:
                raise ValueError("Valor fuera de rango")
            if key == "volume_level" and not 0 <= value <= 1:
                raise ValueError("Valor fuera de rango")
        elif key == "rgb_color":
            if not isinstance(value, list) or len(value) != 3 or any(not isinstance(x, int) or isinstance(x, bool) or not 0 <= x <= 255 for x in value):
                raise ValueError("Color inválido")
        elif key == "is_volume_muted":
            if not isinstance(value, bool):
                raise ValueError("Valor booleano inválido")
        elif key in {"hvac_mode", "source"}:
            options = attrs.get("hvac_modes" if key == "hvac_mode" else "source_list", [])
            if not isinstance(value, str) or value not in options:
                raise ValueError("Opción no permitida")
        elif isinstance(value, (dict, list, bytes)) or (isinstance(value, str) and len(value) > 256):
            raise ValueError("Valor no permitido")
    return {"entity_id": entity["entity_id"], **data}
