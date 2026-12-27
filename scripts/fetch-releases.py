#!/usr/bin/env python3
"""Fetches .deb and .rpm assets from the latest published releases of tessera-tiling/tessera-tiling."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request
from pathlib import Path

DEFAULT_REPO = "tessera-tiling/tessera-tiling"
HEX64_RE = re.compile(r"^[0-9a-f]{64}$")


def classify_asset(name: str) -> str | None:
    if name.endswith(".deb"):
        return "deb"
    if name.endswith(".x86_64.rpm"):
        return "rpm/x86_64"
    if name.endswith(".aarch64.rpm"):
        return "rpm/aarch64"
    return None


def parse_sha256sums(text: str) -> dict[str, str]:
    sums: dict[str, str] = {}
    for raw_line in text.splitlines():
        line = raw_line.strip()
        if not line:
            continue
        parts = line.split(maxsplit=1)
        if len(parts) != 2:
            continue
        digest, name = parts[0].lower(), parts[1].lstrip("*").strip()
        if HEX64_RE.match(digest):
            sums[name] = digest
    return sums


def select_releases(releases: list[dict], keep: int) -> list[dict]:
    published = [
        r for r in releases if not r.get("draft") and r.get("tag_name")
    ]
    return published[:keep]


def verify_sha256(path: Path, expected: str) -> None:
    digest = hashlib.sha256()
    with path.open("rb") as fh:
        while True:
            chunk = fh.read(1024 * 1024)
            if not chunk:
                break
            digest.update(chunk)
    actual = digest.hexdigest()
    if actual != expected:
        raise ValueError(f"SHA-256 mismatch for {path.name}: expected {expected}, got {actual}")


def request_bytes(url: str, accept: str) -> bytes | None:
    headers = {
        "Accept": accept,
        "User-Agent": "tessera-packages-fetch",
    }
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(url, headers=headers)
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            return resp.read()
    except urllib.error.HTTPError as exc:
        if exc.code == 404:
            return None
        raise


def download_file(url: str, dest: Path) -> None:
    headers = {"User-Agent": "tessera-packages-fetch"}
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(url, headers=headers)
    dest.parent.mkdir(parents=True, exist_ok=True)
    with urllib.request.urlopen(req, timeout=180) as resp, dest.open("wb") as out:
        while True:
            chunk = resp.read(1024 * 1024)
            if not chunk:
                break
            out.write(chunk)


def verify_license(path: Path) -> None:
    root = Path(__file__).resolve().parents[1]
    build = (root / "scripts/build-repo.sh").read_text()
    site = (root / "web/index.html").read_text()
    label = "Tessera Packages (LicenseRef-Tessera-EULA)"
    if (f'Release::Description="{label}"' not in build
            or f"name={label}" not in build.splitlines()
            or '<a href="https://tesseratiling.app/license/">Tessera End User License Agreement</a> (LicenseRef-Tessera-EULA)' not in site):
        raise ValueError("Unexpected package license declaration")

    if path.suffix == ".deb":
        package = path.name.split("_", 1)[0]
        with tempfile.TemporaryFile() as payload:
            subprocess.run(["bsdtar", "-xOf", path, "data.tar.*"], stdout=payload, check=True)

            def member(name: str) -> bytes:
                payload.seek(0)
                return subprocess.check_output(["bsdtar", "-xOf", "-", name], stdin=payload)

            if b"License: LicenseRef-Tessera-EULA" not in member(f"./usr/share/doc/{package}/copyright").splitlines():
                raise ValueError(f"{path.name}: License field disagrees with repository metadata")
            if package != "tessera":
                return  # It requires the tessera package of its version, which carries the file.
            data = member("./usr/share/licenses/tessera/LICENSE")
    else:
        header = subprocess.check_output(["rpm", "-qp", "--qf", "%{LICENSE}", path], text=True)
        if header != "LicenseRef-Tessera-EULA":
            raise ValueError(f"{path.name}: License field disagrees with repository metadata")
        if path.name.startswith("tessera-ui-"):
            return  # It requires the tessera package of its version, which carries the file.
        data = subprocess.check_output(["bsdtar", "-xOf", path, "./usr/share/licenses/tessera/LICENSE"])
    if data.splitlines()[:1] != [b"TESSERA END USER LICENSE AGREEMENT (LicenseRef-Tessera-EULA)"]:
        raise ValueError(f"{path.name}: license file disagrees with repository metadata")


def run_selftest() -> None:
    import tempfile

    releases = [
        {"tag_name": "v0.4.0-rc.1", "draft": False, "prerelease": True, "assets": []},
        {"tag_name": "v0.4.0-rc.0", "draft": True, "prerelease": True, "assets": []},
        {"tag_name": "v0.4.0", "draft": True, "prerelease": False, "assets": []},
        {
            "tag_name": "v0.3.0",
            "draft": False,
            "prerelease": False,
            "assets": [
                {"name": "tessera_0.3.0-1_amd64.deb"},
                {"name": "tessera-0.3.0-1.fc43.x86_64.rpm"},
                {"name": "tessera-0.3.0-1.fc43.aarch64.rpm"},
                {"name": "tessera-0.3.0-macos-universal.dmg"},
            ],
        },
        {"tag_name": "v0.2.0", "draft": False, "prerelease": False, "assets": []},
        {"tag_name": "v0.1.0", "draft": False, "prerelease": False, "assets": []},
    ]
    kept = select_releases(releases, keep=2)
    assert [r["tag_name"] for r in kept] == ["v0.4.0-rc.1", "v0.3.0"]

    assert classify_asset("tessera_0.3.0-1_amd64.deb") == "deb"
    assert classify_asset("tessera-ui-gtk_0.3.0-1_arm64.deb") == "deb"
    assert classify_asset("tessera-0.3.0-1.fc43.x86_64.rpm") == "rpm/x86_64"
    assert classify_asset("tessera-0.3.0-1.fc43.aarch64.rpm") == "rpm/aarch64"
    assert classify_asset("tessera-0.3.0-macos-universal.dmg") is None

    with tempfile.TemporaryDirectory() as tmp:
        sample = Path(tmp) / "tessera_0.3.0-1_amd64.deb"
        sample.write_bytes(b"tessera-deb-payload")
        good_digest = hashlib.sha256(b"tessera-deb-payload").hexdigest()
        sums = parse_sha256sums(f"{good_digest}  tessera_0.3.0-1_amd64.deb\n")
        verify_sha256(sample, sums["tessera_0.3.0-1_amd64.deb"])

        bad_raised = False
        try:
            verify_sha256(sample, "0" * 64)
        except ValueError:
            bad_raised = True
        assert bad_raised

    print("fetch-releases selftest: ok")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", default=DEFAULT_REPO, help="GitHub owner/repo")
    parser.add_argument("--keep-releases", type=int, default=3, help="Number of published releases to retain")
    parser.add_argument("--out-dir", type=Path, default=Path("incoming"), help="Output directory")
    parser.add_argument("--dry-run", action="store_true", help="List assets without downloading")
    parser.add_argument("--selftest", action="store_true", help="Run built-in self-tests")
    args = parser.parse_args()

    if args.selftest:
        run_selftest()
        return 0

    raw = request_bytes(
        f"https://api.github.com/repos/{args.repo}/releases?per_page=20",
        "application/vnd.github+json",
    )
    releases = json.loads(raw.decode("utf-8")) if raw else []
    selected = select_releases(releases, keep=args.keep_releases)

    if not selected:
        print("fetch-releases: no published releases yet")
        return 0

    manifest = [
        {
            "tag": rel["tag_name"],
            "url": rel.get("html_url"),
            "prerelease": bool(rel.get("prerelease")),
            "published_at": rel.get("published_at"),
            "assets": [
                {"name": a.get("name"), "size": a.get("size"), "digest": a.get("digest"), "url": a.get("browser_download_url")}
                for a in rel.get("assets") or []
                if a.get("name") and a.get("browser_download_url")
            ],
        }
        for rel in selected
    ]
    if not args.dry_run:
        args.out_dir.mkdir(parents=True, exist_ok=True)
        (args.out_dir / "releases.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")

    count = 0
    for rel in selected:
        assets = rel.get("assets") or []
        by_name = {str(a.get("name") or ""): a for a in assets}
        sums: dict[str, str] = {}
        sums_asset = by_name.get("SHA256SUMS")
        if sums_asset and sums_asset.get("browser_download_url"):
            sums_bytes = request_bytes(sums_asset["browser_download_url"], "application/octet-stream")
            if sums_bytes:
                sums = parse_sha256sums(sums_bytes.decode("utf-8", "replace"))

        for asset in assets:
            name = str(asset.get("name") or "")
            bucket = classify_asset(name)
            url = asset.get("browser_download_url")
            if not bucket or not url:
                continue
            dest = args.out_dir / bucket / name
            if args.dry_run:
                print(f"[dry-run] {rel['tag_name']}: {name} -> {dest}")
                count += 1
                continue
            download_file(url, dest)
            if name in sums:
                verify_sha256(dest, sums[name])
            verify_license(dest)
            count += 1

    print(f"fetch-releases: processed {count} package asset(s) from {len(selected)} release(s)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
