"""Primitivas de tokens: jamás se persiste el secreto en claro."""
from __future__ import annotations

import base64
import hashlib
import hmac
import secrets


def new_secret() -> str:
    return base64.urlsafe_b64encode(secrets.token_bytes(32)).rstrip(b"=").decode("ascii")


def digest(key: bytes, purpose: str, value: str) -> str:
    return hmac.new(key, purpose.encode() + b"\0" + value.encode(), hashlib.sha256).hexdigest()


def constant_equal(left: str, right: str) -> bool:
    return hmac.compare_digest(left, right)
