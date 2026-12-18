# Privacy validator for HA backup inspection copies

This standard-library Python tool validates a **decrypted inspection copy** of a Home Assistant backup without extracting it. It recursively scans tar archives, JSON, YAML/text and SQLite; rejects traversal, links and resource bombs; and emits only sanitized value fingerprints and non-reversible location tokens.

```bash
cp tool/backup_privacy/denylist.example.txt /secure/location/denylist.txt
# Edit locally; do not commit real identifiers.
python3 tool/backup_privacy/validator.py decrypted-backup.tar \
  --denylist /secure/location/denylist.txt --report privacy-report.json
```

Exit codes: `0` pass, `2` privacy finding, `3` invalid/unsafe/encrypted input. A pass applies only to the exact `backup_sha256` in the report.

## Allowlisting

`--allowlist policy.json` accepts version-1 JSON rules with exactly `path_glob`, `detector`, and the report's 16-character value `fingerprint`. `path_glob` is matched internally against the archive path (not the sanitized location token). The policy is intentionally narrow: all three fields must match, and `forbidden_identifier` can never be allowed. Review and version the policy; do not put raw sensitive values in it. The example fingerprint is deliberately inert.

## SecureTar

An encrypted/protected backup is rejected. Decrypt a temporary inspection copy only with Home Assistant's official securetar path and the correct emergency key, validate it offline, then securely remove it. This tool does not guess formats, keys, or claim to decrypt SecureTar.

Run tests with:

```bash
python3 -m unittest discover -s tool/backup_privacy/tests -v
```
