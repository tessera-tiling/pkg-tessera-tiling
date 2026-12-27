#!/usr/bin/env bash
set -euo pipefail

IN_DIR="incoming"
OUT_DIR="dist"
BASE_URL="https://pkg.tesseratiling.app"
CNAME_HOST=""
GPG_KEY_ID="${GPG_KEY_ID:-}"
GPG_PASSPHRASE="${GPG_PASSPHRASE:-}"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --in) IN_DIR="$2"; shift 2 ;;
    --out) OUT_DIR="$2"; shift 2 ;;
    --base-url) BASE_URL="${2%/}"; shift 2 ;;
    --cname) CNAME_HOST="$2"; shift 2 ;;
    --gpg-key-id) GPG_KEY_ID="$2"; shift 2 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

rm -rf "$OUT_DIR"
mkdir -p "$OUT_DIR/apt/pool/main" \
  "$OUT_DIR/apt/dists/stable/main/binary-amd64" \
  "$OUT_DIR/apt/dists/stable/main/binary-arm64" \
  "$OUT_DIR/rpm/x86_64" \
  "$OUT_DIR/rpm/aarch64"

if [[ -n "$CNAME_HOST" ]]; then
  printf '%s\n' "$CNAME_HOST" > "$OUT_DIR/CNAME"
fi

gpg_sign() {
  local -a args=(--batch --yes --pinentry-mode loopback)
  if [[ -n "$GPG_PASSPHRASE" ]]; then
    args+=(--passphrase "$GPG_PASSPHRASE")
  fi
  if [[ -n "$GPG_KEY_ID" ]]; then
    args+=(--local-user "$GPG_KEY_ID")
  fi
  gpg "${args[@]}" "$@"
}

if [[ -n "$GPG_KEY_ID" ]] || gpg --list-secret-keys --with-colons 2>/dev/null | grep -q '^sec:'; then
  HAS_GPG=1
  if [[ -n "$GPG_KEY_ID" ]]; then
    gpg --batch --yes --export "$GPG_KEY_ID" > "$OUT_DIR/tessera.gpg"
    gpg --batch --yes --armor --export "$GPG_KEY_ID" > "$OUT_DIR/tessera.asc"
  else
    gpg --batch --yes --export > "$OUT_DIR/tessera.gpg"
    gpg --batch --yes --armor --export > "$OUT_DIR/tessera.asc"
  fi
else
  HAS_GPG=0
fi

# --- APT repository ----------------------------------------------------------
if compgen -G "$IN_DIR/deb/*.deb" >/dev/null; then
  cp "$IN_DIR/deb/"*.deb "$OUT_DIR/apt/pool/main/"
fi

(
  cd "$OUT_DIR/apt"
  for arch in amd64 arm64; do
    apt-ftparchive --arch "$arch" packages pool/main > "dists/stable/main/binary-${arch}/Packages"
    gzip -9c "dists/stable/main/binary-${arch}/Packages" > "dists/stable/main/binary-${arch}/Packages.gz"
  done

  apt-ftparchive \
    -o APT::FTPArchive::Release::Origin="Tessera" \
    -o APT::FTPArchive::Release::Label="Tessera" \
    -o APT::FTPArchive::Release::Description="Tessera Packages (LicenseRef-Tessera-EULA)" \
    -o APT::FTPArchive::Release::Suite="stable" \
    -o APT::FTPArchive::Release::Codename="stable" \
    -o APT::FTPArchive::Release::Architectures="amd64 arm64" \
    -o APT::FTPArchive::Release::Components="main" \
    release dists/stable > dists/stable/Release

  if [[ "$HAS_GPG" -eq 1 ]]; then
    gpg_sign --armor --detach-sign -o dists/stable/Release.gpg dists/stable/Release
    gpg_sign --clearsign -o dists/stable/InRelease dists/stable/Release
  fi
)

# --- RPM repository ----------------------------------------------------------
for arch in x86_64 aarch64; do
  if compgen -G "$IN_DIR/rpm/${arch}/*.rpm" >/dev/null; then
    cp "$IN_DIR/rpm/${arch}/"*.rpm "$OUT_DIR/rpm/${arch}/"
    if [[ "$HAS_GPG" -eq 1 ]]; then
      GPG_SIGN_CMD="%{__gpg} gpg --batch --yes --no-verbose --no-armor --pinentry-mode loopback"
      if [[ -n "$GPG_PASSPHRASE" ]]; then
        GPG_SIGN_CMD+=" --passphrase-fd 3"
      fi
      GPG_SIGN_CMD+=" -u %{_gpg_name} -sbo %{__signature_filename} %{__plaintext_filename}"
      RPM_SIGN_NAME="${GPG_KEY_ID:-$(gpg --list-secret-keys --with-colons | awk -F: '/^fpr:/ {print $10; exit}')}"
      if [[ -n "$GPG_PASSPHRASE" ]]; then
        rpmsign \
          --define "_gpg_name ${RPM_SIGN_NAME}" \
          --define "__gpg_sign_cmd ${GPG_SIGN_CMD}" \
          --addsign "$OUT_DIR/rpm/${arch}/"*.rpm 3<<<"$GPG_PASSPHRASE"
      else
        rpmsign \
          --define "_gpg_name ${RPM_SIGN_NAME}" \
          --define "__gpg_sign_cmd ${GPG_SIGN_CMD}" \
          --addsign "$OUT_DIR/rpm/${arch}/"*.rpm
      fi
    fi
  fi
  createrepo_c "$OUT_DIR/rpm/${arch}"
  if [[ "$HAS_GPG" -eq 1 ]]; then
    gpg_sign --armor --detach-sign -o "$OUT_DIR/rpm/${arch}/repodata/repomd.xml.asc" "$OUT_DIR/rpm/${arch}/repodata/repomd.xml"
  fi
done

cat > "$OUT_DIR/tessera.repo" <<EOF
[tessera]
name=Tessera Packages (LicenseRef-Tessera-EULA)
baseurl=${BASE_URL}/rpm/\$basearch/
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=${BASE_URL}/tessera.asc
EOF

if [[ -d "web/assets" ]]; then
  mkdir -p "$OUT_DIR/assets"
  cp -R web/assets/. "$OUT_DIR/assets/"
fi
cp web/install web/install.ps1 web/og-card.png web/robots.txt web/sitemap.xml "$OUT_DIR/"

python3 - "$OUT_DIR" "$BASE_URL" "$IN_DIR" <<'PY'
import html
import sys
from pathlib import Path

out_dir = Path(sys.argv[1])
base_url = sys.argv[2]

rows: list[tuple[str, str, str, str]] = []
for deb in sorted((out_dir / "apt" / "pool" / "main").glob("*.deb")):
    arch = "arm64" if "_arm64.deb" in deb.name else "amd64"
    rows.append(("APT (.deb)", arch, deb.name, f"./apt/pool/main/{deb.name}"))

for arch in ("x86_64", "aarch64"):
    for rpm in sorted((out_dir / "rpm" / arch).glob("*.rpm")):
        rows.append(("RPM (.rpm)", arch, rpm.name, f"./rpm/{arch}/{rpm.name}"))

if rows:
    badge = f'<span class="eyebrow ok">Indexed packages · {len(rows)}</span>'
    body_rows = "\n".join(
        f'          <tr><td>{html.escape(kind)}</td><td><code>{html.escape(arch)}</code></td>'
        f'<td><a href="{html.escape(href)}"><code>{html.escape(name)}</code></a></td></tr>'
        for kind, arch, name, href in rows
    )
    indexed_html = (
        '<div class="table-wrap"><table>'
        '<thead><tr><th>Format</th><th>Arch</th><th>Package file</th></tr></thead>'
        f'<tbody>\n{body_rows}\n        </tbody></table></div>'
    )
else:
    badge = '<span class="eyebrow mid">Pre-release · awaiting first public release</span>'
    indexed_html = (
        '<div class="card-note">'
        'No <code>.deb</code> or <code>.rpm</code> release artifacts are indexed yet. '
        'Once the first release of <a href="https://github.com/tessera-tiling/tessera-tiling">tessera-tiling/tessera-tiling</a> '
        'is published, this table populates automatically.'
        '</div>'
    )

def platform_of(name: str) -> str:
    n = name.lower()
    if n.endswith((".deb", ".rpm")):
        return "Linux packages (.deb / .rpm)"
    if n.endswith((".appimage", ".flatpak", ".tar.gz")) and "windows" not in n and "macos" not in n:
        return "Linux portable (AppImage / Flatpak / tarball)"
    if n.endswith((".dmg", ".pkg")) or "macos" in n:
        return "macOS"
    if n.endswith((".msi", ".exe")) or "windows" in n:
        return "Windows"
    return "Checksums, signatures and other files"


def human_size(size) -> str:
    if not isinstance(size, int):
        return ""
    value = float(size)
    for unit in ("B", "KiB", "MiB", "GiB"):
        if value < 1024 or unit == "GiB":
            return f"{value:.0f} {unit}" if unit == "B" else f"{value:.1f} {unit}"
        value /= 1024
    return ""


manifest_path = Path(sys.argv[3]) / "releases.json"
release_files_html = (
    '<div class="card-note">The release file list appears here once the first release of '
    '<a href="https://github.com/tessera-tiling/tessera-tiling/releases">tessera-tiling/tessera-tiling</a> is published.</div>'
)
if manifest_path.is_file():
    import json

    releases = json.loads(manifest_path.read_text(encoding="utf-8"))
    if releases:
        latest = releases[0]
        windows = {a["name"]: a.get("digest") for a in latest["assets"] if a["name"].endswith(".msi")}
        (out_dir / "windows.json").write_text(json.dumps({"tag": latest["tag"], "assets": windows}))
        groups: dict[str, list[dict]] = {}
        for asset in latest["assets"]:
            groups.setdefault(platform_of(asset["name"]), []).append(asset)
        order = [
            "Linux packages (.deb / .rpm)",
            "Linux portable (AppImage / Flatpak / tarball)",
            "Windows",
            "macOS",
            "Checksums, signatures and other files",
        ]
        parts = [
            f'<p class="section-intro">Release <a href="{html.escape(latest["url"] or "#", quote=True)}"><code>{html.escape(latest["tag"])}</code></a>'
            f'{" (pre-release)" if latest.get("prerelease") else ""}, {len(latest["assets"])} files. '
            'Verify downloads against <code>SHA256SUMS</code> before installing.</p>'
        ]
        for group in order:
            items = sorted(groups.get(group, []), key=lambda a: a["name"])
            if not items:
                continue
            body = "\n".join(
                f'          <tr><td><a href="{html.escape(a["url"], quote=True)}"><code>{html.escape(a["name"])}</code></a></td>'
                f'<td>{html.escape(human_size(a.get("size")))}</td></tr>'
                for a in items
            )
            count = "1 file" if len(items) == 1 else f"{len(items)} files"
            anchor = f' id="files-{group.lower()}"' if group in ("Windows", "macOS") else ""
            parts.append(
                f'<details class="file-group"{anchor}><summary><h3>{html.escape(group)}</h3>'
                f'<span class="badge">{count}</span></summary><div class="table-wrap"><table>'
                '<thead><tr><th>File</th><th>Size</th></tr></thead>'
                f'<tbody>\n{body}\n        </tbody></table></div></details>'
            )
        release_files_html = "\n".join(parts)

template = Path("web/index.html").read_text(encoding="utf-8")
rendered = (
    template.replace("@BASE_URL@", html.escape(base_url, quote=True))
    .replace("@STATUS_BADGE@", badge)
    .replace("@INDEXED_PACKAGES@", indexed_html)
    .replace("@RELEASE_FILES@", release_files_html)
)
(out_dir / "index.html").write_text(rendered, encoding="utf-8")
PY

echo "build-repo: generated static repository in $OUT_DIR"
