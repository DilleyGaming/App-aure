# Backup release attestation

`attest.py` binds one encrypted release artifact to the exact decrypted inspection copy, passing privacy report, validator bytes/version, recorded tool versions, and restore evidence ID. It uses a detached Ed25519 signature through OpenSSL 3; no Python dependency or private key is stored here.

## Canonical JSON v1

The signed manifest is UTF-8 with no BOM, exactly one trailing LF, object keys sorted by Unicode code point, no insignificant whitespace (`separators=(",", ":")`), NFC strings without control characters, and JSON `null`/booleans/strings/arrays/objects/safe integers only. Floats, duplicate keys, non-finite numbers, integers outside ±(2^53−1), and noncanonical input bytes are rejected. The detached signature covers the complete canonical file, including its LF.

`release_id` is fixed as `ha-green-<compact-created-UTC>-<first-32-hex-of-encrypted-SHA256>` (128 hash bits plus timestamp), making release filenames collision-resistant. Use it as the basename of the delivery directory.

```bash
# One-time, offline; publish only release-public.pem.
openssl genpkey -algorithm ED25519 -out /offline/release-private.pem
openssl pkey -in /offline/release-private.pem -pubout -out release-public.pem

python3 tool/backup_attestation/attest.py create \
  --encrypted ha-green-master.tar --inspection decrypted-inspection.tar \
  --report privacy-report.json --validator tool/backup_privacy/validator.py \
  --validator-version 2.0.0 --restore-evidence-id restore:2026-001 \
  --tool-versions '{"home_assistant":"2026.12.1","openssl":"3.5.5","securetar":"<exact>"}' \
  --private-key /offline/release-private.pem --manifest manifest.json --signature manifest.sig

python3 tool/backup_attestation/attest.py verify \
  --encrypted ha-green-master.tar --inspection decrypted-inspection.tar \
  --report privacy-report.json --validator tool/backup_privacy/validator.py \
  --manifest manifest.json --signature manifest.sig --public-key release-public.pem
```

Verification is fail-closed: canonical schema, Ed25519 signature, names, sizes, every SHA-256, privacy `pass`, inspection/report linkage, and validator version are checked. The private key and decrypted inspection copy must never ship with the public release; perform verification in the isolated custody environment before destroying inspection data.

Run tests: `python3 -m unittest discover -s tool/backup_attestation/tests -v`.
