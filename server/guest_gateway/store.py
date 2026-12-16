"""Persistencia SQLite y operaciones atómicas de invitaciones/sesiones."""
from __future__ import annotations

import json
import os
import sqlite3
import threading
import time
import uuid
from pathlib import Path
from typing import Any


SCHEMA = """
PRAGMA journal_mode=WAL;
PRAGMA foreign_keys=ON;
CREATE TABLE IF NOT EXISTS invitations (
 id TEXT PRIMARY KEY, code_hash TEXT NOT NULL UNIQUE, created_at INTEGER NOT NULL,
 expires_at INTEGER NOT NULL, revoked_at INTEGER, redeemed_at INTEGER,
 areas_json TEXT NOT NULL, scopes_json TEXT NOT NULL, ha_user_id TEXT
);
CREATE TABLE IF NOT EXISTS sessions (
 id TEXT PRIMARY KEY, token_hash TEXT NOT NULL UNIQUE, invitation_id TEXT NOT NULL UNIQUE,
 created_at INTEGER NOT NULL, expires_at INTEGER NOT NULL, revoked_at INTEGER,
 FOREIGN KEY(invitation_id) REFERENCES invitations(id) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS idx_sessions_token ON sessions(token_hash);
"""


class Store:
    def __init__(self, path: str):
        Path(path).parent.mkdir(parents=True, exist_ok=True)
        self.db = sqlite3.connect(path, check_same_thread=False, isolation_level=None)
        self.db.row_factory = sqlite3.Row
        self._lock = threading.RLock()
        with self.db:
            self.db.executescript(SCHEMA)
        # La base no contiene secretos en claro, pero sí metadatos de acceso.
        for suffix in ("", "-wal", "-shm"):
            try:
                os.chmod(path + suffix, 0o600)
            except FileNotFoundError:
                pass

    def close(self) -> None:
        self.db.close()

    @staticmethod
    def _row(row: sqlite3.Row | None) -> dict[str, Any] | None:
        if row is None:
            return None
        result = dict(row)
        for key in ("areas_json", "scopes_json"):
            if key in result:
                result[key.removesuffix("_json")] = json.loads(result.pop(key))
        return result

    def create_invitation(self, code_hash: str, expires_at: int, areas: list[str], scopes: list[str], now: int | None = None) -> str:
        now = int(time.time()) if now is None else now
        invitation_id = str(uuid.uuid4())
        with self.db:
            self.db.execute(
                "INSERT INTO invitations VALUES(?,?,?,?,NULL,NULL,?,?,NULL)",
                (invitation_id, code_hash, now, expires_at, json.dumps(areas), json.dumps(scopes)),
            )
        return invitation_id

    def list_invitations(self) -> list[dict[str, Any]]:
        rows = self.db.execute("SELECT * FROM invitations ORDER BY created_at DESC").fetchall()
        return [self._row(row) for row in rows]  # type: ignore[misc]

    def claim(self, code_hash: str, token_hash: str, session_expires: int, now: int | None = None) -> dict[str, Any] | None:
        """Canje de un solo uso. BEGIN IMMEDIATE serializa procesos concurrentes."""
        now = int(time.time()) if now is None else now
        with self._lock:
            try:
                self.db.execute("BEGIN IMMEDIATE")
                row = self.db.execute(
                    "SELECT * FROM invitations WHERE code_hash=? AND redeemed_at IS NULL AND revoked_at IS NULL AND expires_at>?",
                    (code_hash, now),
                ).fetchone()
                if row is None:
                    self.db.execute("ROLLBACK")
                    return None
                invitation_id = row["id"]
                self.db.execute("UPDATE invitations SET redeemed_at=? WHERE id=?", (now, invitation_id))
                self.db.execute(
                    "INSERT INTO sessions VALUES(?,?,?,?,?,NULL)",
                    (str(uuid.uuid4()), token_hash, invitation_id, now, min(session_expires, row["expires_at"])),
                )
                self.db.execute("COMMIT")
                return self._row(row)
            except Exception:
                if self.db.in_transaction:
                    self.db.execute("ROLLBACK")
                raise

    def undo_claim(self, invitation_id: str) -> None:
        with self._lock, self.db:
            self.db.execute("DELETE FROM sessions WHERE invitation_id=?", (invitation_id,))
            self.db.execute("UPDATE invitations SET redeemed_at=NULL,ha_user_id=NULL WHERE id=?", (invitation_id,))

    def set_ha_user(self, invitation_id: str, user_id: str) -> None:
        with self.db:
            self.db.execute("UPDATE invitations SET ha_user_id=? WHERE id=?", (user_id, invitation_id))

    def session(self, token_hash: str, now: int | None = None) -> dict[str, Any] | None:
        now = int(time.time()) if now is None else now
        row = self.db.execute(
            """SELECT s.id session_id,s.expires_at session_expires,s.revoked_at session_revoked,
                      i.* FROM sessions s JOIN invitations i ON i.id=s.invitation_id
               WHERE s.token_hash=? AND s.revoked_at IS NULL AND i.revoked_at IS NULL
                 AND s.expires_at>? AND i.expires_at>?""",
            (token_hash, now, now),
        ).fetchone()
        return self._row(row)

    def revoke(self, invitation_id: str, now: int | None = None) -> str | None:
        now = int(time.time()) if now is None else now
        with self.db:
            row = self.db.execute("SELECT ha_user_id FROM invitations WHERE id=?", (invitation_id,)).fetchone()
            if not row:
                return None
            self.db.execute("UPDATE invitations SET revoked_at=COALESCE(revoked_at,?) WHERE id=?", (now, invitation_id))
            self.db.execute("UPDATE sessions SET revoked_at=COALESCE(revoked_at,?) WHERE invitation_id=?", (now, invitation_id))
            return row["ha_user_id"] or ""

    def logout(self, session_id: str, now: int | None = None) -> None:
        with self.db:
            self.db.execute("UPDATE sessions SET revoked_at=COALESCE(revoked_at,?) WHERE id=?", (int(time.time()) if now is None else now, session_id))

    def stale_user_ids(self, now: int | None = None) -> list[str]:
        now = int(time.time()) if now is None else now
        rows = self.db.execute(
            "SELECT ha_user_id FROM invitations WHERE ha_user_id IS NOT NULL AND (expires_at<=? OR revoked_at IS NOT NULL)", (now,)
        ).fetchall()
        return [r[0] for r in rows]

    def clear_ha_user(self, user_id: str) -> None:
        with self.db:
            self.db.execute("UPDATE invitations SET ha_user_id=NULL WHERE ha_user_id=?", (user_id,))

    def remove_user_records(self, user_ids: list[str]) -> None:
        if not user_ids:
            return
        marks = ",".join("?" for _ in user_ids)
        with self.db:
            self.db.execute(f"DELETE FROM invitations WHERE ha_user_id IN ({marks})", user_ids)
