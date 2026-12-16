"""Configuración exclusivamente mediante variables de entorno."""
from __future__ import annotations

import base64
import os
from dataclasses import dataclass


@dataclass(frozen=True)
class Config:
    hass_url: str
    hass_token: str
    vault_key: bytes
    issuer: str
    db_path: str
    host: str = "127.0.0.1"
    port: int = 8099
    session_seconds: int = 86400
    poll_seconds: float = 2.0

    @classmethod
    def from_env(cls) -> "Config":
        def env(primary: str, fallback: str | None = None) -> str:
            value = os.getenv(primary) or (os.getenv(fallback) if fallback else None)
            if not value:
                raise RuntimeError(f"Falta la variable {primary}" + (f" (o {fallback})" if fallback else ""))
            return value

        raw_key = env("AURE_VAULT_KEY", "AURE_GUEST_VAULT_KEY")
        try:
            key = base64.urlsafe_b64decode(raw_key + "=" * (-len(raw_key) % 4))
        except Exception as exc:
            raise RuntimeError("AURE_VAULT_KEY debe ser base64url") from exc
        if len(key) < 32:
            raise RuntimeError("AURE_VAULT_KEY debe contener al menos 256 bits")
        hass_url = env("HASS_URL", "AURE_GUEST_HASS_URL").rstrip("/")
        issuer = env("AURE_GUEST_ISSUER")
        if not issuer.startswith("https://"):
            raise RuntimeError("AURE_GUEST_ISSUER debe ser HTTPS")
        return cls(
            hass_url=hass_url,
            hass_token=env("HASS_TOKEN", "AURE_GUEST_HASS_TOKEN"),
            vault_key=key,
            issuer=issuer.rstrip("/"),
            db_path=os.getenv("AURE_GUEST_DB", "guest_gateway.sqlite3"),
            host=os.getenv("AURE_GUEST_HOST", "127.0.0.1"),
            port=int(os.getenv("AURE_GUEST_PORT", "8099")),
            session_seconds=int(os.getenv("AURE_GUEST_SESSION_SECONDS", "86400")),
            poll_seconds=float(os.getenv("AURE_GUEST_POLL_SECONDS", "2")),
        )
