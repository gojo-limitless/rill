#!/usr/bin/env python3
"""Generate a CycloneDX 1.5 JSON SBOM (and optional pinned requirements.txt)
from backend/uv.lock using only the Python 3.12 standard library.
"""

from __future__ import annotations

import argparse
import datetime
import json
import pathlib
import tomllib
import uuid


def load_lockfile(lock_path: pathlib.Path) -> list[dict]:
    with lock_path.open("rb") as f:
        data = tomllib.load(f)
    return data.get("package", [])


def extract_sha256(pkg: dict) -> str | None:
    sdist = pkg.get("sdist")
    if isinstance(sdist, dict):
        h = sdist.get("hash", "")
        if isinstance(h, str) and h.startswith("sha256:"):
            return h.split(":", 1)[1]
    for wheel in pkg.get("wheels", []) or []:
        if isinstance(wheel, dict):
            h = wheel.get("hash", "")
            if isinstance(h, str) and h.startswith("sha256:"):
                return h.split(":", 1)[1]
    return None


def build_cyclonedx(packages: list[dict], version: str) -> dict:
    components: list[dict] = []
    seen: set[tuple[str, str]] = set()

    for pkg in packages:
        name = pkg.get("name")
        ver = pkg.get("version")
        if not name or not ver:
            continue
        source = pkg.get("source", {})
        if isinstance(source, dict) and source.get("virtual") == ".":
            continue
        key = (name, ver)
        if key in seen:
            continue
        seen.add(key)

        purl = f"pkg:pypi/{name}@{ver}"
        comp: dict = {
            "type": "library",
            "bom-ref": purl,
            "name": name,
            "version": ver,
            "purl": purl,
        }
        sha256 = extract_sha256(pkg)
        if sha256:
            comp["hashes"] = [{"alg": "SHA-256", "content": sha256}]
        components.append(comp)

    components.sort(key=lambda c: (c["name"].lower(), c["version"]))

    return {
        "bomFormat": "CycloneDX",
        "specVersion": "1.5",
        "serialNumber": f"urn:uuid:{uuid.uuid4()}",
        "version": 1,
        "metadata": {
            "timestamp": datetime.datetime.now(datetime.timezone.utc).strftime(
                "%Y-%m-%dT%H:%M:%SZ"
            ),
            "tools": [
                {
                    "vendor": "Rill",
                    "name": "generate_sbom.py",
                    "version": "1.0.0",
                }
            ],
            "component": {
                "type": "application",
                "name": "rill",
                "version": version,
                "licenses": [{"license": {"id": "MIT"}}],
                "purl": f"pkg:github/gojo-limitless/rill@{version}",
            },
        },
        "components": components,
    }


def build_requirements(packages: list[dict]) -> str:
    lines: list[str] = []
    seen: set[tuple[str, str]] = set()
    for pkg in packages:
        name = pkg.get("name")
        ver = pkg.get("version")
        if not name or not ver:
            continue
        source = pkg.get("source", {})
        if isinstance(source, dict) and source.get("virtual") == ".":
            continue
        key = (name.lower(), ver)
        if key in seen:
            continue
        seen.add(key)
        lines.append(f"{name}=={ver}")
    lines.sort(key=str.lower)
    return "\n".join(lines) + "\n"


def main() -> None:
    parser = argparse.ArgumentParser(description="Generate CycloneDX SBOM from uv.lock")
    parser.add_argument(
        "--lockfile",
        type=pathlib.Path,
        default=pathlib.Path("backend/uv.lock"),
        help="Path to uv.lock",
    )
    parser.add_argument("--version", default="0.9.0", help="Release version")
    parser.add_argument(
        "--output",
        type=pathlib.Path,
        default=pathlib.Path("dist/rill-sbom.cdx.json"),
        help="Output CycloneDX JSON path",
    )
    parser.add_argument(
        "--requirements-out",
        type=pathlib.Path,
        default=None,
        help="Optional output path for pinned name==version requirements file",
    )
    args = parser.parse_args()

    packages = load_lockfile(args.lockfile)

    if args.requirements_out:
        args.requirements_out.parent.mkdir(parents=True, exist_ok=True)
        args.requirements_out.write_text(build_requirements(packages), encoding="utf-8")
        print(f"Wrote pinned requirements to {args.requirements_out}")

    sbom = build_cyclonedx(packages, args.version)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(sbom, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote CycloneDX 1.5 SBOM ({len(sbom['components'])} components) to {args.output}")


if __name__ == "__main__":
    main()
