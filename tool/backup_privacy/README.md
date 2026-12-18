# Privacy validator for HA backup inspection copies

This standard-library Python tool validates a **decrypted inspection copy** of a Home Assistant backup without extracting it. It recursively scans tar archives, normalized member names, owner/group and bounded PAX metadata, JSON, YAML/text, and deterministically ordered SQLite rows/schema. It rejects traversal, links, unknown binaries, and resource bombs; reports contain only one-way value fingerprints and non-reversible location tokens.

```bash
cp tool/backup_privacy/denylist.example.txt /secure/location/denylist.txt
# Edit locally; do not commit real identifiers.
python3 tool/backup_privacy/validator.py decrypted-backup.tar \
  --denylist /secure/location/denylist.txt --report privacy-report.json \
  --max-input-mib 1024 --max-total-mib 512
```

Exit codes: `0` pass, `2` privacy finding, `3` invalid/unsafe/encrypted input. The outer input is read once in bounded chunks while SHA-256 is calculated. A pass applies only to the exact `backup_sha256` in the report. Finding location fingerprints always start at logical root `backup`, so renaming the same outer file does not change the report.

## Allowlisting

`--allowlist policy.json` supports legacy version 1 and version 2. Text rules require exactly `path_glob`, `detector`, and the report's 16-character value `fingerprint`; paths use constant root `backup`. All fields must match, and `forbidden_identifier` can never be allowed.

Binary content that is not a supported tar or SQLite format fails closed. A version-2 `binary_rules` entry may permit reviewed content only by its **full 64-character SHA-256 and detected media type**. Both must match exactly; no path glob or wildcard is accepted. Review/version policy files and never place raw sensitive values in them.

## SecureTar

An encrypted/protected backup is rejected. Decrypt a temporary inspection copy only with Home Assistant's official securetar path and the correct emergency key, validate it offline, then securely remove it. This tool does not guess formats, keys, or claim to decrypt SecureTar.

Run tests with:

```bash
python3 -m unittest discover -s tool/backup_privacy/tests -v
```
