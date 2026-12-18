from __future__ import annotations

import io
import json
import os
import sqlite3
import subprocess
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(HERE.parent.parent))
from tool.backup_privacy.validator import Limits, Policy, Scanner, ValidationError, fingerprint  # noqa: E402


def tar_bytes(entries: dict[str, bytes], *, link: tuple[str, str] | None = None, compressed: bool = False) -> bytes:
    out = io.BytesIO()
    with tarfile.open(fileobj=out, mode="w:gz" if compressed else "w") as tf:
        for name, data in entries.items():
            info = tarfile.TarInfo(name)
            info.size = len(data)
            tf.addfile(info, io.BytesIO(data))
        if link:
            info = tarfile.TarInfo(link[0])
            info.type = tarfile.SYMTYPE
            info.linkname = link[1]
            tf.addfile(info)
    return out.getvalue()


def sqlite_bytes(value: str) -> bytes:
    fd, name = tempfile.mkstemp(suffix=".sqlite")
    os.close(fd)
    try:
        con = sqlite3.connect(name)
        con.execute("CREATE TABLE events(payload TEXT)")
        con.execute("INSERT INTO events VALUES (?)", (value,))
        con.commit(); con.close()
        return Path(name).read_bytes()
    finally:
        Path(name).unlink(missing_ok=True)


class ScannerTests(unittest.TestCase):
    def scanner(self, *, policy: Policy | None = None, limits: Limits | None = None) -> Scanner:
        return Scanner(["Persona Ázul-42"], policy or Policy(), limits or Limits())

    def test_recursive_structured_text_and_sqlite_detection(self):
        inner = tar_bytes({
            "config.json": json.dumps({"owner": "persona_azul 42", "safe": ["ok"]}).encode(),
            "config.yaml": b"contact: synthetic.user@example.test\n",
            "history.sqlite": sqlite_bytes("password=synthetic-secret"),
        })
        scanner = self.scanner()
        scanner.scan_tar(tar_bytes({"homeassistant.tar.gz": inner}), "backup.tar")
        detectors = {f.detector for f in scanner.findings}
        self.assertIn("forbidden_identifier", detectors)
        self.assertIn("email", detectors)
        self.assertIn("credential_assignment", detectors)
        self.assertTrue(all(f.path.startswith("location:") for f in scanner.findings))
        self.assertFalse(any("config.json" in f.path for f in scanner.findings))

    def test_rejects_traversal_and_link(self):
        for archive in (tar_bytes({"../escape": b"x"}), tar_bytes({}, link=("link", "/etc/passwd"))):
            with self.subTest():
                with self.assertRaises(ValidationError) as caught:
                    self.scanner().scan_tar(archive, "bad.tar")
                self.assertNotIn("escape", str(caught.exception))
                self.assertNotIn("passwd", str(caught.exception))

    def test_rejects_member_count_size_ratio_and_depth_bombs(self):
        with self.assertRaisesRegex(ValidationError, "member count"):
            self.scanner(limits=Limits(max_members=1)).scan_tar(tar_bytes({"a": b"1", "b": b"2"}), "bad.tar")
        with self.assertRaisesRegex(ValidationError, "per-member"):
            self.scanner(limits=Limits(max_member_bytes=2)).scan_tar(tar_bytes({"a": b"123"}), "bad.tar")
        with self.assertRaisesRegex(ValidationError, "ratio"):
            self.scanner(limits=Limits(max_ratio=1)).scan_tar(tar_bytes({"large.txt": b"0" * (2 * 1024 * 1024)}, compressed=True), "bad.tar")
        nested = tar_bytes({"again.tar": tar_bytes({"x": b"ok"})})
        with self.assertRaisesRegex(ValidationError, "depth"):
            self.scanner(limits=Limits(max_depth=1)).scan_tar(nested, "bad.tar")

    def test_securetar_and_protected_metadata_fail_closed(self):
        with self.assertRaisesRegex(ValidationError, "official securetar"):
            self.scanner().scan_blob(b"SecureTar encrypted bytes", "backup.tar", 0)
        protected = tar_bytes({"backup.json": b'{"protected": true}'})
        with self.assertRaisesRegex(ValidationError, "emergency key"):
            self.scanner().scan_tar(protected, "backup.tar")
        with self.assertRaisesRegex(ValidationError, "emergency key"):
            self.scanner().scan_tar(b"not a tar", "backup.tar")

    def test_allowlist_is_exact_and_forbidden_cannot_be_allowed(self):
        value = "synthetic.user@example.test"
        policy = Policy([{"path_glob": "backup.tar!/note.txt", "detector": "email", "fingerprint": fingerprint(value)}])
        scanner = self.scanner(policy=policy)
        scanner.scan_tar(tar_bytes({"note.txt": value.encode()}), "backup.tar")
        self.assertFalse(scanner.findings)
        self.assertEqual(scanner.skipped_allowlisted, 1)
        bad = {"version": 1, "rules": [{"path_glob": "*", "detector": "forbidden_identifier", "fingerprint": "0" * 16}]}
        with tempfile.TemporaryDirectory() as td:
            p = Path(td) / "policy.json"; p.write_text(json.dumps(bad))
            with self.assertRaises(ValidationError):
                Policy.load(p)

    def test_cli_report_is_sanitized_and_checksummed(self):
        secret = "token=THIS_IS_A_SYNTHETIC_TOKEN_VALUE_1234567890"
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            backup = root / "fixture.tar"
            backup.write_bytes(tar_bytes({"note.txt": secret.encode()}))
            deny = root / "deny.txt"; deny.write_text("Persona Azul 42\n")
            report = root / "report.json"
            proc = subprocess.run([sys.executable, str(HERE / "validator.py"), str(backup), "--denylist", str(deny), "--report", str(report)], capture_output=True, text=True)
            self.assertEqual(proc.returncode, 2, proc.stderr)
            raw = report.read_text()
            result = json.loads(raw)
            self.assertEqual(result["status"], "fail")
            self.assertEqual(len(result["backup_sha256"]), 64)
            self.assertNotIn(secret, raw)
            self.assertNotIn("THIS_IS_A_SYNTHETIC", raw)


if __name__ == "__main__":
    unittest.main()
