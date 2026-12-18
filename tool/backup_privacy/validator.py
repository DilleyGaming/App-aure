#!/usr/bin/env python3
"""Offline, fail-closed privacy validator for *decrypted* Home Assistant backups.

The scanner never extracts archives. Reports contain detector names, sanitized
location tokens and one-way fingerprints only; matched values are never emitted.
"""
from __future__ import annotations

import argparse
import fnmatch
import hashlib
import io
import json
import os
import re
import sqlite3
import sys
import tarfile
import tempfile
import unicodedata
from dataclasses import dataclass, field
from pathlib import Path, PurePosixPath
from typing import Any, Iterable

VERSION = "2.0.0"
LOGICAL_ROOT = "backup"
ARCHIVE_SUFFIXES = (".tar", ".tar.gz", ".tgz")
TEXT_SUFFIXES = {".txt", ".log", ".conf", ".cfg", ".ini", ".json", ".yaml", ".yml", ".xml", ".csv", ".md", ".storage"}
SQLITE_SUFFIXES = {".db", ".sqlite", ".sqlite3"}

GENERIC_PATTERNS = {
    "email": re.compile(r"(?i)\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b"),
    "ipv4_nonlocal": re.compile(r"(?<!\d)(?!(?:127|0)\.)(?!(?:10|192\.168)\.)(?!(?:172\.(?:1[6-9]|2\d|3[01]))\.)(?:\d{1,3}\.){3}\d{1,3}(?!\d)"),
    "mac_address": re.compile(r"(?i)\b(?:[0-9a-f]{2}[:-]){5}[0-9a-f]{2}\b"),
    "credential_assignment": re.compile(r"(?i)\b(?:password|passwd|secret|token|api[_-]?key|client[_-]?secret)\s*[:=]\s*[^\s,}\]]{4,}"),
    "bearer_token": re.compile(r"(?i)\bbearer\s+[a-z0-9._~+/-]{12,}={0,2}"),
    "long_secret": re.compile(r"\b[A-Za-z0-9_+/=-]{40,}\b"),
}

class ValidationError(Exception):
    """The input cannot be proven safe to inspect."""

@dataclass
class Limits:
    max_depth: int = 4
    max_members: int = 20_000
    max_member_bytes: int = 64 * 1024 * 1024
    max_total_bytes: int = 512 * 1024 * 1024
    max_ratio: int = 200
    max_sql_rows: int = 100_000
    max_input_bytes: int = 1024 * 1024 * 1024
    max_metadata_bytes: int = 64 * 1024

@dataclass
class Budget:
    members: int = 0
    expanded_bytes: int = 0
    sql_rows: int = 0

@dataclass
class Finding:
    path: str
    detector: str
    fingerprint: str
    source: str

@dataclass
class Policy:
    rules: list[dict[str, str]] = field(default_factory=list)
    binary_rules: list[dict[str, str]] = field(default_factory=list)

    @classmethod
    def load(cls, path: Path | None) -> "Policy":
        if not path:
            return cls()
        data = json.loads(path.read_text(encoding="utf-8"))
        if set(data) - {"version", "rules", "binary_rules"} or data.get("version") not in (1, 2) or not isinstance(data.get("rules"), list):
            raise ValidationError("allowlist must be JSON policy version 1/2 with a rules array")
        rules = []
        for rule in data["rules"]:
            if not isinstance(rule, dict) or set(rule) != {"path_glob", "detector", "fingerprint"}:
                raise ValidationError("each allowlist rule requires only path_glob, detector, fingerprint")
            if rule["detector"] == "forbidden_identifier":
                raise ValidationError("forbidden_identifier findings cannot be allowlisted")
            if not re.fullmatch(r"[0-9a-f]{16}", str(rule["fingerprint"])):
                raise ValidationError("allowlist fingerprint must be 16 lowercase hex characters")
            rules.append({k: str(v) for k, v in rule.items()})
        binary_rules = []
        for rule in data.get("binary_rules", []):
            if data.get("version") != 2 or not isinstance(rule, dict) or set(rule) != {"sha256", "type"}:
                raise ValidationError("binary rules require policy version 2 and exactly sha256,type")
            if not re.fullmatch(r"[0-9a-f]{64}", str(rule["sha256"])) or not re.fullmatch(r"[a-z0-9][a-z0-9.+-]*/[a-z0-9][a-z0-9.+-]*", str(rule["type"])):
                raise ValidationError("binary rule sha256/type is invalid")
            binary_rules.append({k: str(v) for k, v in rule.items()})
        return cls(rules, binary_rules)

    def allows(self, finding: Finding) -> bool:
        return any(fnmatch.fnmatch(finding.path, r["path_glob"]) and finding.detector == r["detector"] and finding.fingerprint == r["fingerprint"] for r in self.rules)

    def allows_binary(self, data: bytes, media_type: str) -> bool:
        digest = hashlib.sha256(data).hexdigest()
        return any(r == {"sha256": digest, "type": media_type} for r in self.binary_rules)

def normalize(value: str) -> str:
    value = unicodedata.normalize("NFKD", value).casefold()
    return "".join(c for c in value if c.isalnum())

def fingerprint(value: str) -> str:
    return hashlib.sha256(value.encode("utf-8", "replace")).hexdigest()[:16]

def location_ref(path: str) -> str:
    """Return a useful but non-reversible location token for reports/errors."""
    leaf = path.rsplit("!/", 1)[-1].split(":", 1)[0]
    suffix = "".join(Path(leaf).suffixes[-2:])[:16]
    suffix = suffix if re.fullmatch(r"(?:\.[A-Za-z0-9]{1,8}){0,2}", suffix) else ""
    return f"location:{fingerprint(path)}{suffix}"

def safe_member_name(name: str) -> bool:
    p = PurePosixPath(name.replace("\\", "/"))
    return bool(name) and not p.is_absolute() and ".." not in p.parts and not re.match(r"^[A-Za-z]:", name)

class Scanner:
    def __init__(self, forbidden: Iterable[str], policy: Policy, limits: Limits):
        normalized = {normalize(x) for x in forbidden if normalize(x)}
        if not normalized:
            raise ValidationError("denylist is empty; provide at least one forbidden identifier")
        self.forbidden = normalized
        self.policy = policy
        self.limits = limits
        self.budget = Budget()
        self.findings: list[Finding] = []
        self.skipped_allowlisted = 0

    def add(self, path: str, detector: str, value: str, source: str) -> None:
        item = Finding(path, detector, fingerprint(value), source)
        if self.policy.allows(item):
            self.skipped_allowlisted += 1
        else:
            item.path = location_ref(path)
            if not any((x.path, x.detector, x.fingerprint) == (item.path, item.detector, item.fingerprint) for x in self.findings):
                self.findings.append(item)

    def scan_text(self, text: str, path: str, source: str = "text") -> None:
        normalized = normalize(text)
        for denied in self.forbidden:
            if denied in normalized:
                self.add(path, "forbidden_identifier", denied, source)
        for detector, pattern in GENERIC_PATTERNS.items():
            for match in pattern.finditer(text):
                self.add(path, detector, match.group(0), source)

    def scan_object(self, obj: Any, path: str, location: str = "$") -> None:
        if isinstance(obj, dict):
            for key, value in obj.items():
                self.scan_text(str(key), f"{path}:{location}.{key}", "structured_key")
                self.scan_object(value, path, f"{location}.{key}")
        elif isinstance(obj, list):
            for i, value in enumerate(obj):
                self.scan_object(value, path, f"{location}[{i}]")
        elif obj is not None:
            self.scan_text(str(obj), f"{path}:{location}", "structured_value")

    def consume(self, amount: int) -> None:
        if amount < 0 or amount > self.limits.max_member_bytes:
            raise ValidationError(f"archive member exceeds per-member limit ({self.limits.max_member_bytes} bytes)")
        self.budget.expanded_bytes += amount
        if self.budget.expanded_bytes > self.limits.max_total_bytes:
            raise ValidationError(f"expanded data exceeds total limit ({self.limits.max_total_bytes} bytes)")

    def scan_sqlite(self, data: bytes, path: str) -> None:
        if not data.startswith(b"SQLite format 3\x00"):
            raise ValidationError(f"file named as SQLite has invalid header: {location_ref(path)}")
        with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=True) as tmp:
            tmp.write(data); tmp.flush()
            uri = f"file:{tmp.name}?mode=ro&immutable=1"
            con = sqlite3.connect(uri, uri=True)
            try:
                con.execute("PRAGMA query_only=ON")
                tables = con.execute("SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name COLLATE BINARY").fetchall()
                for (table,) in tables:
                    self.scan_text(str(table), f"{path}:schema.table", "sqlite_metadata")
                    quoted = '"' + str(table).replace('"', '""') + '"'
                    columns = con.execute(f"PRAGMA table_info({quoted})").fetchall()
                    for column in columns:
                        self.scan_text(str(column[1]), f"{path}:schema.column", "sqlite_metadata")
                    # Prefer declared primary-key order; otherwise sort by every
                    # column. Duplicate rows are indistinguishable to the scanner.
                    primary = [c for c in sorted(columns, key=lambda item: item[5]) if c[5]]
                    ordering = primary or columns
                    order = ",".join('"' + str(c[1]).replace('"', '""') + '" COLLATE BINARY' for c in ordering)
                    cur = con.execute(f"SELECT * FROM {quoted}" + (f" ORDER BY {order}" if order else ""))
                    for row_index, row in enumerate(cur):
                        self.budget.sql_rows += 1
                        if self.budget.sql_rows > self.limits.max_sql_rows:
                            raise ValidationError("SQLite row limit exceeded")
                        for col_index, value in enumerate(row):
                            if isinstance(value, bytes):
                                value = value.decode("utf-8", "replace")
                            self.scan_text(str(value), f"{path}:{table}[{row_index}][{col_index}]", "sqlite")
            except sqlite3.DatabaseError as exc:
                raise ValidationError(f"unsafe or malformed SQLite file {location_ref(path)}") from exc
            finally:
                con.close()

    def scan_blob(self, data: bytes, path: str, depth: int) -> None:
        lower = path.casefold()
        if depth > self.limits.max_depth:
            raise ValidationError("nested archive depth limit exceeded")
        if data.startswith((b"SecureTar", b"securetar")):
            raise ValidationError("encrypted SecureTar detected; decrypt with Home Assistant's official securetar tooling and the emergency key before validation")
        if lower.endswith(ARCHIVE_SUFFIXES) or (len(data) > 262 and data[257:262] == b"ustar"):
            self.scan_tar(data, path, depth)
        elif Path(lower).suffix in SQLITE_SUFFIXES or data.startswith(b"SQLite format 3\x00"):
            self.scan_sqlite(data, path)
        elif lower.endswith(".json"):
            try:
                self.scan_object(json.loads(data.decode("utf-8")), path)
            except (UnicodeDecodeError, json.JSONDecodeError) as exc:
                raise ValidationError(f"invalid JSON in {location_ref(path)}: {exc.__class__.__name__}") from exc
        elif Path(lower).suffix in TEXT_SUFFIXES or is_probably_text(data):
            try:
                text = data.decode("utf-8", "strict")
            except UnicodeDecodeError as exc:
                raise ValidationError(f"declared text is not valid UTF-8 at {location_ref(path)}") from exc
            # YAML is scanned as key/value text even without an unsafe/object-constructing YAML loader.
            self.scan_text(text, path, "yaml" if lower.endswith((".yaml", ".yml")) else "text")
        else:
            media_type = detect_binary_type(data)
            if not self.policy.allows_binary(data, media_type):
                raise ValidationError(f"uninspectable binary requires exact sha256/type allowlist: {media_type} at {location_ref(path)}")

    def scan_tar(self, data: bytes, path: str, depth: int = 0) -> None:
        compressed = max(len(data), 1)
        try:
            tf = tarfile.open(fileobj=io.BytesIO(data), mode="r:*")
        except tarfile.ReadError as exc:
            if depth == 0:
                raise ValidationError("input is not a readable decrypted tar; encrypted SecureTar requires official securetar tooling and the emergency key") from exc
            raise ValidationError(f"nested archive {location_ref(path)} is unreadable or encrypted; decrypt SecureTar only with Home Assistant's official securetar tooling and the emergency key") from exc
        with tf:
            members = tf.getmembers()
            declared = sum(m.size for m in members if m.isfile())
            if declared > compressed * self.limits.max_ratio and declared > 1024 * 1024:
                raise ValidationError(f"archive expansion ratio exceeds {self.limits.max_ratio}:1 at {location_ref(path)}")
            for member in members:
                self.budget.members += 1
                if self.budget.members > self.limits.max_members:
                    raise ValidationError("archive member count limit exceeded")
                if not safe_member_name(member.name):
                    raise ValidationError(f"unsafe archive path rejected: {location_ref(path + '!/' + member.name)}")
                metadata_path = f"{path}!/{member.name}:tar_metadata"
                self.scan_text(member.name, metadata_path, "tar_name")
                self.scan_text(member.uname or "", metadata_path, "tar_uname")
                self.scan_text(member.gname or "", metadata_path, "tar_gname")
                metadata_size = sum(len(str(k).encode("utf-8", "replace")) + len(str(v).encode("utf-8", "replace")) for k, v in member.pax_headers.items())
                if metadata_size > self.limits.max_metadata_bytes:
                    raise ValidationError("tar PAX metadata exceeds safe limit")
                for key in sorted(member.pax_headers):
                    value = str(member.pax_headers[key])
                    if any(ord(c) < 32 and c not in "\t\n\r" for c in str(key) + value):
                        raise ValidationError("tar PAX metadata contains unsafe control characters")
                    self.scan_text(str(key), metadata_path, "tar_pax_key")
                    self.scan_text(value, metadata_path, "tar_pax_value")
                if member.issym() or member.islnk() or member.isdev() or member.isfifo():
                    raise ValidationError(f"links/devices/FIFOs are forbidden in backup archives: {location_ref(path + '!/' + member.name)}")
                if not (member.isfile() or member.isdir()):
                    raise ValidationError(f"unsupported tar member type: {location_ref(path + '!/' + member.name)}")
                if member.isfile():
                    self.consume(member.size)
                    stream = tf.extractfile(member)
                    if stream is None:
                        raise ValidationError(f"could not read archive member: {location_ref(path + '!/' + member.name)}")
                    blob = stream.read(self.limits.max_member_bytes + 1)
                    if len(blob) != member.size:
                        raise ValidationError(f"archive member size mismatch: {location_ref(path + '!/' + member.name)}")
                    child = f"{path}!/{member.name}"
                    # HA marks protected backups in backup.json; fail before claiming a pass.
                    if member.name.endswith("backup.json"):
                        try:
                            metadata = json.loads(blob.decode("utf-8"))
                            if metadata.get("protected") is True or metadata.get("encrypted") is True:
                                raise ValidationError("encrypted/protected HA backup detected; use official securetar plus the emergency key to produce a decrypted inspection copy")
                        except json.JSONDecodeError:
                            pass
                    self.scan_blob(blob, child, depth + 1)

def is_probably_text(data: bytes) -> bool:
    try:
        text = data.decode("utf-8", "strict")
    except UnicodeDecodeError:
        return False
    return not any(ord(c) < 32 and c not in "\t\n\r" for c in text)


def detect_binary_type(data: bytes) -> str:
    signatures = (
        (b"\x89PNG\r\n\x1a\n", "image/png"),
        (b"\xff\xd8\xff", "image/jpeg"),
        (b"GIF87a", "image/gif"), (b"GIF89a", "image/gif"),
        (b"RIFF", "application/riff"), (b"%PDF-", "application/pdf"),
        (b"PK\x03\x04", "application/zip"),
    )
    return next((kind for magic, kind in signatures if data.startswith(magic)), "application/octet-stream")


def read_outer(path: Path, limit: int) -> tuple[bytes, str]:
    """Read once in bounded chunks while computing the outer checksum."""
    digest = hashlib.sha256()
    chunks: list[bytes] = []
    total = 0
    with path.open("rb") as stream:
        while chunk := stream.read(1024 * 1024):
            total += len(chunk)
            if total > limit:
                raise ValidationError(f"input exceeds maximum size ({limit} bytes)")
            digest.update(chunk)
            chunks.append(chunk)
    return b"".join(chunks), digest.hexdigest()


def load_denylist(path: Path) -> list[str]:
    values = []
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            values.append(line)
    return values

def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("backup", type=Path, help="decrypted HA backup tar")
    p.add_argument("--denylist", required=True, type=Path, help="runtime file: one forbidden identifier per line")
    p.add_argument("--allowlist", type=Path, help="reviewed JSON allowlist policy")
    p.add_argument("--report", type=Path, help="write sanitized JSON report (default: stdout)")
    p.add_argument("--max-total-mib", type=int, default=512)
    p.add_argument("--max-input-mib", type=int, default=1024, help="maximum outer input size")
    return p

def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    try:
        if not args.backup.is_file():
            raise ValidationError("backup path must be a regular file")
        if args.max_input_mib <= 0 or args.max_total_mib <= 0:
            raise ValidationError("size limits must be positive")
        limits = Limits(max_total_bytes=args.max_total_mib * 1024 * 1024, max_input_bytes=args.max_input_mib * 1024 * 1024)
        scanner = Scanner(load_denylist(args.denylist), Policy.load(args.allowlist), limits)
        outer, checksum = read_outer(args.backup, limits.max_input_bytes)
        scanner.scan_tar(outer, LOGICAL_ROOT)
        status = "fail" if scanner.findings else "pass"
        report = {
            "schema_version": 1,
            "validator_version": VERSION,
            "status": status,
            "backup_sha256": checksum,
            "findings": [vars(x) for x in sorted(scanner.findings, key=lambda x: (x.path, x.detector, x.fingerprint))],
            "allowlisted_count": scanner.skipped_allowlisted,
            "stats": vars(scanner.budget),
        }
        output = json.dumps(report, indent=2, ensure_ascii=True) + "\n"
        if args.report:
            args.report.write_text(output, encoding="utf-8")
        else:
            sys.stdout.write(output)
        return 2 if scanner.findings else 0
    except (OSError, ValueError, ValidationError, json.JSONDecodeError) as exc:
        # OSError text can expose host paths and account names.
        message = "I/O operation failed" if isinstance(exc, OSError) else str(exc)
        report = {"schema_version": 1, "validator_version": VERSION, "status": "error", "error": message}
        output = json.dumps(report, indent=2, ensure_ascii=True) + "\n"
        if getattr(args, "report", None):
            try:
                args.report.write_text(output, encoding="utf-8")
            except OSError:
                # Do not let a second I/O failure produce a traceback with paths.
                sys.stderr.write(json.dumps({"schema_version": 1, "validator_version": VERSION, "status": "error", "error": "I/O operation failed"}, indent=2) + "\n")
        else:
            sys.stderr.write(output)
        return 3

if __name__ == "__main__":
    raise SystemExit(main())
