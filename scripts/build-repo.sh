#!/usr/bin/env bash
set -euo pipefail

IN_DIR="incoming"
OUT_DIR="dist"
BASE_URL="https://pkg.tesseratilling.app"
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
name=Tessera Packages
baseurl=${BASE_URL}/rpm/\$basearch/
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=${BASE_URL}/tessera.asc
EOF

cat > "$OUT_DIR/index.html" <<EOF
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>Tessera Linux Package Repository</title>
  <style>
    body { font-family: system-ui, -apple-system, sans-serif; max-width: 760px; margin: 3rem auto; padding: 0 1.25rem; line-height: 1.6; }
    pre { background: #f4f4f5; padding: 1rem; border-radius: 8px; overflow-x: auto; }
    @media (prefers-color-scheme: dark) { body { background: #111315; color: #eceef0; } pre { background: #1c1f24; } }
  </style>
</head>
<body>
  <h1>Tessera Linux Package Repository</h1>
  <p>Static APT and RPM repositories built from official releases of <a href="https://github.com/fabioluciano/tessera">fabioluciano/tessera</a>.</p>

  <h2>Debian / Ubuntu (APT)</h2>
  <pre><code>curl -fsSL ${BASE_URL}/tessera.gpg | sudo tee /usr/share/keyrings/tessera.gpg &gt;/dev/null
echo "deb [signed-by=/usr/share/keyrings/tessera.gpg] ${BASE_URL}/apt stable main" | sudo tee /etc/apt/sources.list.d/tessera.list
sudo apt update
sudo apt install tessera tessera-ui-gtk   # or tessera-ui-qt on KDE Plasma</code></pre>

  <h2>Fedora (DNF)</h2>
  <pre><code>sudo curl -fsSL ${BASE_URL}/tessera.repo -o /etc/yum.repos.d/tessera.repo
sudo dnf install tessera tessera-ui-gtk   # or tessera-ui-qt on KDE Plasma</code></pre>

  <p><a href="https://tesseratilling.app/en/docs/install/">Full installation guide</a></p>
</body>
</html>
EOF

echo "build-repo: generated static repository in $OUT_DIR"
