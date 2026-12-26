# Offline vulnerability bundles

The Management Console's **Security Scanner** (4.0.0+, premium feature `security_scanner`) checks the
packages installed on servers against known vulnerabilities. It gets that data in one of two ways:

- **Online**: the console downloads the data itself (it needs internet access).
- **Offline**: an administrator uploads a bundle. The bundles are published here every night.

## Download

Every night, the workflow [`vulndb-bundle.yml`](../.github/workflows/vulndb-bundle.yml) builds one bundle
per supported system and publishes it on the rolling release
**[vulndb](https://github.com/AtGlance-system/AtGlance/releases/tag/vulndb)**:

| File | What it is |
|---|---|
| `atglance-vulndb-<system>.jsonl.gz` | The advisories of one system, for example `atglance-vulndb-Debian-12.jsonl.gz`, `atglance-vulndb-Ubuntu-22.04-LTS.jsonl.gz`, `atglance-vulndb-Rocky-Linux-9.jsonl.gz`. Each one also holds the CISA Known Exploited Vulnerabilities list |
| `index.json` | Every bundle with its system, advisory count, size and SHA-256 |
| `SHA256SUMS` | Checksums of the bundles (`sha256sum -c SHA256SUMS`) |

Direct link to one bundle:

```
https://github.com/AtGlance-system/AtGlance/releases/download/vulndb/atglance-vulndb-Debian-12.jsonl.gz
```

Supported systems: Debian (and Raspberry Pi OS, which uses Debian's data), Ubuntu, Alpine, Rocky Linux and
AlmaLinux, every version the feeds hold. RHEL, SUSE, Windows and macOS have no free feed.

## Import

1. In the console, open **Settings > Security Scanner > Vulnerability data held**. It lists the systems your
   servers run that have no data yet, each with a link to its bundle here.
2. Download those bundles on any machine with internet access and check them:
   `sha256sum -c SHA256SUMS --ignore-missing`.
3. Upload each one with **Import bundle**, or on the console host run
   `docker exec ce-atglance-app php artisan security:vulndb import /path/to/bundle.jsonl.gz`.

An import replaces the data of the system in the bundle and keeps the others; the servers on that system are
scanned again. Import the bundles again from time to time (new vulnerabilities appear every day).

## Sources

- OSV advisories of the distributions: `https://osv-vulnerabilities.storage.googleapis.com/<Distribution>/all.zip`
  ([osv.dev](https://osv.dev), Google, public).
- CISA Known Exploited Vulnerabilities catalog:
  `https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json`.

## Build it yourself

[`build_bundle.py`](build_bundle.py) needs only Python 3.9+:

```
python3 vulndb/build_bundle.py out --split                     # one bundle per system, as published
python3 vulndb/build_bundle.py my.jsonl.gz --ecosystem Debian:12 --ecosystem Ubuntu:22.04:LTS
```

It writes the same rows as the console's own `php artisan security:vulndb bundle`. The format
(`atglance-vulndb/1`) is gzip JSON lines: a header line, one line per advisory range, and one line per
known exploited CVE.
