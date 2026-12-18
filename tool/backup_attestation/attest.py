#!/usr/bin/env python3
"""Create and verify canonical, detached-Ed25519 backup release attestations."""
from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import re
import subprocess
import sys
import unicodedata
from pathlib import Path
from typing import Any

SCHEMA_VERSION = 1
HEX64 = re.compile(r"[0-9a-f]{64}")
UTC = re.compile(r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z")

class AttestationError(Exception):
    pass

def sha256_file(path: Path) -> tuple[str, int]:
    digest = hashlib.sha256(); size = 0
    with path.open("rb") as stream:
        while chunk := stream.read(1024 * 1024):
            size += len(chunk); digest.update(chunk)
    return digest.hexdigest(), size

def _validate_json(value: Any) -> None:
    if value is None or isinstance(value, bool):
        return
    if isinstance(value, int) and not isinstance(value, bool):
        if abs(value) > 9007199254740991:
            raise AttestationError("integer outside canonical interoperable range")
        return
    if isinstance(value, str):
        if value != unicodedata.normalize("NFC", value) or any(ord(c) < 32 for c in value):
            raise AttestationError("strings must be NFC and contain no control characters")
        return
    if isinstance(value, list):
        for item in value: _validate_json(item)
        return
    if isinstance(value, dict) and all(isinstance(k, str) for k in value):
        for key, item in value.items(): _validate_json(key); _validate_json(item)
        return
    raise AttestationError("canonical JSON permits objects, arrays, strings, safe integers, booleans and null; floats are forbidden")

def canonical_bytes(value: Any) -> bytes:
    _validate_json(value)
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"), allow_nan=False).encode("utf-8") + b"\n"

def load_strict(path: Path) -> tuple[dict[str, Any], bytes]:
    raw = path.read_bytes()
    def pairs(items: list[tuple[str, Any]]) -> dict[str, Any]:
        result: dict[str, Any] = {}
        for key, value in items:
            if key in result: raise AttestationError("duplicate JSON key")
            result[key] = value
        return result
    try:
        value = json.loads(raw.decode("utf-8"), object_pairs_hook=pairs, parse_float=lambda _: (_ for _ in ()).throw(AttestationError("floats forbidden")), parse_constant=lambda _: (_ for _ in ()).throw(AttestationError("non-finite number forbidden")))
    except (UnicodeDecodeError, json.JSONDecodeError) as exc:
        raise AttestationError("manifest is not strict UTF-8 JSON") from exc
    if not isinstance(value, dict) or raw != canonical_bytes(value):
        raise AttestationError("manifest bytes are not canonical JSON")
    return value, raw

def artifact(path: Path) -> dict[str, Any]:
    digest, size = sha256_file(path)
    return {"bytes": size, "name": path.name, "sha256": digest}

def validate_manifest(m: dict[str, Any]) -> None:
    expected = {"schema_version", "release_id", "created_utc", "encrypted_backup", "decrypted_inspection", "privacy_report", "validator", "tool_versions", "restore_evidence_id"}
    if set(m) != expected or m.get("schema_version") != SCHEMA_VERSION:
        raise AttestationError("manifest schema/fields invalid")
    if not isinstance(m["created_utc"], str) or not UTC.fullmatch(m["created_utc"]): raise AttestationError("created_utc invalid")
    try:
        dt.datetime.strptime(m["created_utc"], "%Y-%m-%dT%H:%M:%SZ")
    except ValueError as exc:
        raise AttestationError("created_utc invalid") from exc
    encrypted_hash = m.get("encrypted_backup", {}).get("sha256", "")
    expected_release = f"ha-green-{m['created_utc'].replace('-', '').replace(':', '')}-{encrypted_hash[:32]}"
    if m.get("release_id") != expected_release: raise AttestationError("release_id is not canonical/collision-resistant")
    for key in ("encrypted_backup", "decrypted_inspection", "privacy_report"):
        item = m.get(key)
        if not isinstance(item, dict) or set(item) != {"bytes", "name", "sha256"} or not HEX64.fullmatch(str(item["sha256"])) or not isinstance(item["bytes"], int) or item["bytes"] < 0 or Path(str(item["name"])).name != item["name"]:
            raise AttestationError(f"{key} descriptor invalid")
    validator = m.get("validator")
    if not isinstance(validator, dict) or set(validator) != {"sha256", "version"} or not HEX64.fullmatch(str(validator["sha256"])) or not validator["version"]:
        raise AttestationError("validator descriptor invalid")
    if not isinstance(m["tool_versions"], dict) or not m["tool_versions"] or not all(isinstance(k, str) and isinstance(v, str) and v for k, v in m["tool_versions"].items()):
        raise AttestationError("tool_versions must be a non-empty string map")
    if not isinstance(m["restore_evidence_id"], str) or not re.fullmatch(r"[A-Za-z0-9._:-]{8,128}", m["restore_evidence_id"]):
        raise AttestationError("restore_evidence_id invalid")

def openssl(args: list[str]) -> None:
    try:
        result = subprocess.run(["openssl", *args], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    except OSError as exc:
        raise AttestationError("OpenSSL unavailable") from exc
    if result.returncode:
        raise AttestationError("OpenSSL signature operation failed")

def create(args: argparse.Namespace) -> None:
    report = json.loads(args.report.read_text("utf-8"))
    inspection = artifact(args.inspection)
    if report.get("status") != "pass" or report.get("backup_sha256") != inspection["sha256"]:
        raise AttestationError("privacy report must pass and bind the decrypted inspection hash")
    validator = artifact(args.validator)
    if report.get("validator_version") != args.validator_version:
        raise AttestationError("privacy report validator version mismatch")
    try: tools = json.loads(args.tool_versions)
    except json.JSONDecodeError as exc: raise AttestationError("tool versions must be JSON") from exc
    created = args.created_utc or dt.datetime.now(dt.timezone.utc).replace(microsecond=0).strftime("%Y-%m-%dT%H:%M:%SZ")
    encrypted = artifact(args.encrypted)
    manifest = {
        "schema_version": 1, "created_utc": created,
        "release_id": f"ha-green-{created.replace('-', '').replace(':', '')}-{encrypted['sha256'][:32]}",
        "encrypted_backup": encrypted, "decrypted_inspection": inspection, "privacy_report": artifact(args.report),
        "validator": {"sha256": validator["sha256"], "version": args.validator_version},
        "tool_versions": tools, "restore_evidence_id": args.restore_evidence_id,
    }
    validate_manifest(manifest)
    args.manifest.write_bytes(canonical_bytes(manifest))
    openssl(["pkeyutl", "-sign", "-rawin", "-inkey", str(args.private_key), "-in", str(args.manifest), "-out", str(args.signature)])
    print(manifest["release_id"])

def verify(args: argparse.Namespace) -> None:
    manifest, _ = load_strict(args.manifest); validate_manifest(manifest)
    openssl(["pkeyutl", "-verify", "-rawin", "-pubin", "-inkey", str(args.public_key), "-in", str(args.manifest), "-sigfile", str(args.signature)])
    for key, path in (("encrypted_backup", args.encrypted), ("decrypted_inspection", args.inspection), ("privacy_report", args.report), ("validator", args.validator)):
        actual, size = sha256_file(path)
        expected = manifest[key]
        if actual != expected["sha256"] or ("bytes" in expected and size != expected["bytes"]): raise AttestationError(f"{key} hash/size mismatch")
        if key != "validator" and path.name != expected["name"]: raise AttestationError(f"{key} filename mismatch")
    report = json.loads(args.report.read_text("utf-8"))
    if report.get("status") != "pass" or report.get("backup_sha256") != manifest["decrypted_inspection"]["sha256"] or report.get("validator_version") != manifest["validator"]["version"]:
        raise AttestationError("privacy report linkage invalid")
    print(manifest["release_id"])

def parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(description=__doc__); sub = p.add_subparsers(dest="command", required=True)
    common = argparse.ArgumentParser(add_help=False)
    for name in ("encrypted", "inspection", "report", "validator"): common.add_argument(f"--{name}", type=Path, required=True)
    c = sub.add_parser("create", parents=[common]); c.set_defaults(func=create)
    c.add_argument("--manifest", type=Path, required=True); c.add_argument("--signature", type=Path, required=True); c.add_argument("--private-key", type=Path, required=True)
    c.add_argument("--validator-version", required=True); c.add_argument("--restore-evidence-id", required=True); c.add_argument("--tool-versions", required=True); c.add_argument("--created-utc")
    v = sub.add_parser("verify", parents=[common]); v.set_defaults(func=verify)
    v.add_argument("--manifest", type=Path, required=True); v.add_argument("--signature", type=Path, required=True); v.add_argument("--public-key", type=Path, required=True)
    return p

def main(argv: list[str] | None = None) -> int:
    try:
        args = parser().parse_args(argv)
        args.func(args)
        return 0
    except (AttestationError, OSError, ValueError, json.JSONDecodeError) as exc:
        print(f"attestation error: {'I/O operation failed' if isinstance(exc, OSError) else exc}", file=sys.stderr); return 3

if __name__ == "__main__": raise SystemExit(main())
