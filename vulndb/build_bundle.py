#!/usr/bin/env python3
"""Build an AtGlance offline vulnerability bundle (format atglance-vulndb/1).

The Management Console's Security Scanner checks the packages installed on servers against this
data. Upload the bundle in Settings > Security Scanner > Vulnerability data held > Import bundle,
or run `php artisan security:vulndb import <file>` on the console.

Sources (public, no account needed):
  - OSV advisories: https://osv-vulnerabilities.storage.googleapis.com/<Distribution>/all.zip
  - CISA Known Exploited Vulnerabilities:
    https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json

The rows are the same as the console's own `php artisan security:vulndb bundle` writes
(App\\Plugins\\SecurityScanner\\Vulnerability\\OsvFeed::rows): keep the two in step.

Usage:
  python3 build_bundle.py OUT_DIR --split                    # one bundle per system (the nightly release)
  python3 build_bundle.py OUT.jsonl.gz                       # every supported system in one file
  python3 build_bundle.py OUT.jsonl.gz --family Debian       # one distribution family
  python3 build_bundle.py OUT.jsonl.gz --ecosystem Debian:12 --ecosystem Ubuntu:22.04:LTS

Python 3.9+ standard library only.
"""

from __future__ import annotations

import argparse
import datetime as dt
import gzip
import hashlib
import json
import math
import os
import re
import sys
import tempfile
import urllib.request
import zipfile

FORMAT = "atglance-vulndb/1"
OSV_URL = os.environ.get("OSV_URL", "https://osv-vulnerabilities.storage.googleapis.com").rstrip("/")
KEV_URL = os.environ.get("KEV_URL", "https://www.cisa.gov/sites/default/files/feeds/known_exploited_vulnerabilities.json")

# OSV bucket folder => the ecosystem names the console asks for (Ecosystems::forOs).
FAMILIES = {
    "Debian": re.compile(r"^Debian:\d+$"),
    "Ubuntu": re.compile(r"^Ubuntu:\d{2}\.\d{2}(:LTS)?$"),
    "Alpine": re.compile(r"^Alpine:v\d+\.\d+$"),
    "Rocky Linux": re.compile(r"^Rocky Linux:\d+$"),
    "AlmaLinux": re.compile(r"^AlmaLinux:\d+$"),
}

UA = "atglance-vulndb-bundle/1"

# PHP trim() characters (not every Unicode space, so a no-break space stays).
PHP_TRIM = " \t\n\r\0\x0b"


def download(url: str, path: str, timeout: int = 600) -> None:
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=timeout) as resp, open(path, "wb") as out:
        while True:
            chunk = resp.read(1 << 20)
            if not chunk:
                break
            out.write(chunk)


# CVSS 3.0 / 3.1 base score (Cvss.php).
_W = {
    "AV": {"N": 0.85, "A": 0.62, "L": 0.55, "P": 0.2},
    "AC": {"L": 0.77, "H": 0.44},
    "UI": {"N": 0.85, "R": 0.62},
    "C": {"H": 0.56, "L": 0.22, "N": 0.0},
    "I": {"H": 0.56, "L": 0.22, "N": 0.0},
    "A": {"H": 0.56, "L": 0.22, "N": 0.0},
}


def _round_up(x: float) -> float:
    i = int(round(x * 100000))
    return i / 100000.0 if i % 10000 == 0 else (math.floor(i / 10000) + 1) / 10.0


def cvss_score(vector: str) -> float | None:
    if not re.match(r"^CVSS:3\.[01]/", vector):
        return None
    m: dict[str, str] = {}
    for part in vector[9:].split("/"):
        k, _, v = part.partition(":")
        m[k] = v
    if any(k not in m for k in ("AV", "AC", "PR", "UI", "S", "C", "I", "A")):
        return None
    changed = m["S"] == "C"
    pr = {"N": 0.85, "L": 0.68 if changed else 0.62, "H": 0.5 if changed else 0.27}.get(m["PR"])
    w = {k: _W[k].get(m[k]) for k in _W}
    if pr is None or any(v is None for v in w.values()):
        return None
    iss = 1 - ((1 - w["C"]) * (1 - w["I"]) * (1 - w["A"]))
    impact = 7.52 * (iss - 0.029) - 3.25 * ((iss - 0.02) ** 15) if changed else 6.42 * iss
    if impact <= 0:
        return 0.0
    exploitability = 8.22 * w["AV"] * w["AC"] * pr * w["UI"]
    total = 1.08 * (impact + exploitability) if changed else impact + exploitability
    return _round_up(min(total, 10))


def cvss_band(score: float | None) -> str | None:
    if score is None:
        return None
    if score >= 9.0:
        return "critical"
    if score >= 7.0:
        return "high"
    if score >= 4.0:
        return "medium"
    if score > 0.0:
        return "low"
    return None


def record_severity(record: dict) -> tuple[float | None, str | None]:
    best = None
    for s in record.get("severity") or []:
        if str(s.get("type", "")).startswith("CVSS_V3"):
            score = cvss_score(str(s.get("score", "")))
            if score is not None and (best is None or score > best):
                best = score
    if best is None:
        label = str((record.get("database_specific") or {}).get("severity", "")).lower()
        label = "medium" if label == "moderate" else label
        return None, label if label in ("critical", "high", "medium", "low") else None
    return best, cvss_band(best)


_LABELS = {"moderate": "medium", "medium": "medium", "important": "high", "high": "high", "critical": "critical",
           "low": "low", "negligible": "low", "unimportant": "low"}


def ecosystem_severity(affected: dict) -> str | None:
    candidates = [str(s.get("score", "")) for s in affected.get("severity") or []]
    candidates.append(str((affected.get("ecosystem_specific") or {}).get("urgency", "")))
    candidates.append(str((affected.get("ecosystem_specific") or {}).get("severity", "")))
    candidates.append(str((affected.get("database_specific") or {}).get("severity", "")))
    for label in candidates:
        label = _LABELS.get(label.replace("*", "").strip().lower())
        if label is not None:
            return label
    return None


def _unique(items: list[str]) -> list[str]:
    seen: set[str] = set()
    return [x for x in items if not (x in seen or seen.add(x))]


def rows(record: dict) -> list[dict]:
    rid = str(record.get("id") or "")
    if rid == "" or "withdrawn" in record:
        return []
    aliases = [str(a) for a in record.get("aliases") or [] if str(a).startswith("CVE-")]
    if rid.startswith("CVE-"):
        aliases.insert(0, rid)
    aliases = _unique(aliases)
    score, severity = record_severity(record)
    summary = str(record.get("summary") or "")
    if summary == "":
        summary = next((line for line in str(record.get("details") or "").split("\n") if line != ""), "")
    summary = summary.strip(PHP_TRIM)[:300]
    modified = record.get("modified")
    out = []
    for affected in record.get("affected") or []:
        pkg = affected.get("package") or {}
        ecosystem, package = str(pkg.get("ecosystem") or ""), str(pkg.get("name") or "")
        if ecosystem == "" or package == "":
            continue
        sev = severity if severity is not None else ecosystem_severity(affected)
        for rng in affected.get("ranges") or []:
            if rng.get("type") != "ECOSYSTEM":
                continue
            introduced = None
            for event in rng.get("events") or []:
                if "introduced" in event:
                    introduced = str(event["introduced"])
                elif "fixed" in event or "last_affected" in event:
                    out.append({"e": ecosystem, "p": package, "id": rid, "a": aliases, "i": introduced,
                                "f": str(event["fixed"]) if "fixed" in event else None, "s": sev, "c": score, "t": summary, "m": modified})
                    introduced = None
            if introduced is not None:
                out.append({"e": ecosystem, "p": package, "id": rid, "a": aliases, "i": introduced,
                            "f": None, "s": sev, "c": score, "t": summary, "m": modified})
    return out


def kev_rows() -> list[dict] | None:
    try:
        req = urllib.request.Request(KEV_URL, headers={"User-Agent": UA, "Accept": "application/json"})
        with urllib.request.urlopen(req, timeout=120) as resp:
            catalog = json.load(resp)
    except Exception as e:  # a missing KEV list never stops the vulnerability data
        print(f"warning: no KEV list ({e})", file=sys.stderr)
        return None
    if not isinstance(catalog.get("vulnerabilities"), list):
        return None
    out: dict[str, dict] = {}
    for v in catalog["vulnerabilities"]:
        cve = str(v.get("cveID", "")).strip().upper()
        if not re.match(r"^CVE-\d{4}-\d{4,}$", cve):
            continue
        date = str(v.get("dateAdded", ""))
        name = v.get("vulnerabilityName")
        out[cve] = {"k": cve, "d": date if re.match(r"^\d{4}-\d{2}-\d{2}$", date) else None,
                    "n": str(name)[:255] if name is not None else None}
    return list(out.values())


def dumps(obj: dict) -> str:
    return json.dumps(obj, ensure_ascii=False, separators=(",", ":"))


def slug(ecosystem: str) -> str:
    """File name part of an ecosystem: "Rocky Linux:9" => "Rocky-Linux-9", "Ubuntu:22.04:LTS" => "Ubuntu-22.04-LTS"."""
    return re.sub(r"[^A-Za-z0-9.]+", "-", ecosystem).strip("-")


def sha256(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def collect(tmp: str, families: list[str], ecosystems: list[str] | None) -> dict[str, tuple[str, int]]:
    """Reads each feed once; the rows of each ecosystem go to their own file. => {ecosystem: (path, rows)}."""
    files: dict = {}
    counts: dict[str, int] = {}
    try:
        for family in families:
            zip_path = os.path.join(tmp, "feed.zip")
            url = f"{OSV_URL}/{urllib.request.quote(family)}/all.zip"
            print(f"downloading {url}", file=sys.stderr)
            download(url, zip_path)
            pattern = FAMILIES[family]
            with zipfile.ZipFile(zip_path) as z:
                for name in z.namelist():
                    if not name.endswith(".json"):
                        continue
                    try:
                        record = json.loads(z.read(name))
                    except ValueError:
                        continue
                    if not isinstance(record, dict):
                        continue
                    for row in rows(record):
                        e = row["e"]
                        if not ((e in ecosystems) if ecosystems else bool(pattern.match(e))):
                            continue
                        if e not in files:
                            files[e] = open(os.path.join(tmp, "rows-" + slug(e) + ".jsonl"), "w", encoding="utf-8")
                        files[e].write(dumps(row) + "\n")
                        counts[e] = counts.get(e, 0) + 1
            os.remove(zip_path)
    finally:
        for f in files.values():
            f.close()
    out = {e: (os.path.join(tmp, "rows-" + slug(e) + ".jsonl"), n) for e, n in counts.items()}
    for e in ecosystems or []:
        if e not in out:
            empty = os.path.join(tmp, "rows-" + slug(e) + ".jsonl")
            open(empty, "w").close()
            out[e] = (empty, 0)
    return dict(sorted(out.items()))


def write_bundle(path: str, parts: dict[str, tuple[str, int]], kevs: list[dict] | None, generated: str) -> None:
    header = {"format": FORMAT, "generated_at": generated, "ecosystems": {e: n for e, (_, n) in parts.items()}}
    if kevs is not None:
        header["kev"] = len(kevs)
    with gzip.open(path, "wt", encoding="utf-8", compresslevel=6) as gz:
        gz.write(json.dumps(header, separators=(",", ":")) + "\n")
        for rows_path, _ in parts.values():
            with open(rows_path, encoding="utf-8") as body:
                while True:
                    chunk = body.read(1 << 20)
                    if not chunk:
                        break
                    gz.write(chunk)
        for row in kevs or []:
            gz.write(dumps(row) + "\n")


def main() -> int:
    p = argparse.ArgumentParser(description="Build an AtGlance offline vulnerability bundle.")
    p.add_argument("out", help="output file, e.g. atglance-vulndb.jsonl.gz; with --split, a folder")
    p.add_argument("--family", action="append", choices=sorted(FAMILIES), help="a distribution family (default: all)")
    p.add_argument("--ecosystem", action="append", help="only these ecosystems, e.g. Debian:12 (implies their families)")
    p.add_argument("--no-kev", action="store_true", help="leave out the CISA KEV list")
    p.add_argument("--split", action="store_true",
                   help="one bundle per ecosystem in the folder OUT (atglance-vulndb-<ecosystem>.jsonl.gz, each with "
                        "the KEV list), plus index.json and SHA256SUMS")
    a = p.parse_args()

    ecosystems = a.ecosystem or None
    if ecosystems:
        families = []
        for e in ecosystems:
            fam = next((f for f, pat in FAMILIES.items() if pat.match(e)), None)
            if fam is None:
                p.error(f"no feed for {e}; supported: Debian:<n>, Ubuntu:<YY.MM>[:LTS], Alpine:v<X.Y>, Rocky Linux:<n>, AlmaLinux:<n>")
            if fam not in families:
                families.append(fam)
    else:
        families = a.family or list(FAMILIES)

    generated = dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat()
    with tempfile.TemporaryDirectory() as tmp:
        parts = collect(tmp, families, ecosystems)
        kevs = None if a.no_kev else kev_rows()
        if not a.split:
            write_bundle(a.out, parts, kevs, generated)
            print(f"wrote {a.out}: {sum(n for _, n in parts.values())} advisories in {len(parts)} ecosystems, "
                  f"SHA-256 {sha256(a.out)}", file=sys.stderr)
            return 0
        os.makedirs(a.out, exist_ok=True)
        index = {"format": FORMAT, "generated_at": generated, "kev": len(kevs) if kevs is not None else None,
                 "sources": {"osv": OSV_URL, "kev": KEV_URL}, "bundles": []}
        sums = []
        for e, part in parts.items():
            name = f"atglance-vulndb-{slug(e)}.jsonl.gz"
            path = os.path.join(a.out, name)
            write_bundle(path, {e: part}, kevs, generated)
            digest = sha256(path)
            index["bundles"].append({"ecosystem": e, "file": name, "advisories": part[1],
                                     "bytes": os.path.getsize(path), "sha256": digest})
            sums.append(f"{digest}  {name}")
            print(f"wrote {name}: {part[1]} advisories", file=sys.stderr)
        with open(os.path.join(a.out, "index.json"), "w", encoding="utf-8", newline="\n") as f:
            json.dump(index, f, indent=2)
            f.write("\n")
        with open(os.path.join(a.out, "SHA256SUMS"), "w", encoding="utf-8", newline="\n") as f:
            f.write("\n".join(sums) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
