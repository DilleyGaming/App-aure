from __future__ import annotations

import hashlib
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parents[1]
ATTEST = HERE / "attest.py"
VALIDATOR = HERE.parent / "backup_privacy" / "validator.py"

class AttestationTests(unittest.TestCase):
    def test_create_verify_and_tamper_rejection(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            private = root / "private.pem"; public = root / "public.pem"
            subprocess.run(["openssl", "genpkey", "-algorithm", "ED25519", "-out", str(private)], check=True, capture_output=True)
            subprocess.run(["openssl", "pkey", "-in", str(private), "-pubout", "-out", str(public)], check=True, capture_output=True)
            encrypted = root / "ha-green.enc"; encrypted.write_bytes(b"encrypted release")
            inspection = root / "inspection.tar"; inspection.write_bytes(b"decrypted inspection")
            report = root / "privacy.json"
            report.write_text(json.dumps({
                "schema_version": 1, "validator_version": "2.0.0", "status": "pass",
                "backup_sha256": hashlib.sha256(inspection.read_bytes()).hexdigest(), "findings": [],
            }, indent=2) + "\n")
            manifest = root / "manifest.json"; signature = root / "manifest.sig"
            common = ["--encrypted", str(encrypted), "--inspection", str(inspection), "--report", str(report), "--validator", str(VALIDATOR)]
            create = subprocess.run([sys.executable, str(ATTEST), "create", *common, "--manifest", str(manifest), "--signature", str(signature), "--private-key", str(private), "--validator-version", "2.0.0", "--restore-evidence-id", "restore:fixture-001", "--tool-versions", '{"home_assistant":"2026.12.1","openssl":"3"}', "--created-utc", "2026-12-18T12:00:00Z"], capture_output=True, text=True)
            self.assertEqual(create.returncode, 0, create.stderr)
            release_id = create.stdout.strip()
            self.assertRegex(release_id, r"^ha-green-20261218T120000Z-[0-9a-f]{32}$")
            verify_cmd = [sys.executable, str(ATTEST), "verify", *common, "--manifest", str(manifest), "--signature", str(signature), "--public-key", str(public)]
            verified = subprocess.run(verify_cmd, capture_output=True, text=True)
            self.assertEqual(verified.returncode, 0, verified.stderr)
            # Canonical serialization is independently reproducible.
            obj = json.loads(manifest.read_text())
            self.assertEqual(manifest.read_bytes(), (json.dumps(obj, ensure_ascii=False, sort_keys=True, separators=(",", ":")) + "\n").encode())
            encrypted.write_bytes(b"tampered")
            rejected = subprocess.run(verify_cmd, capture_output=True, text=True)
            self.assertEqual(rejected.returncode, 3)

    def test_noncanonical_manifest_rejected_before_signature(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td); manifest = root / "manifest.json"
            manifest.write_text('{ "schema_version": 1 }\n')
            dummy = root / "x"; dummy.write_bytes(b"x")
            cmd = [sys.executable, str(ATTEST), "verify", "--encrypted", str(dummy), "--inspection", str(dummy), "--report", str(dummy), "--validator", str(dummy), "--manifest", str(manifest), "--signature", str(dummy), "--public-key", str(dummy)]
            result = subprocess.run(cmd, capture_output=True, text=True)
            self.assertEqual(result.returncode, 3)
            self.assertIn("not canonical", result.stderr)

if __name__ == "__main__": unittest.main()
