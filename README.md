# Tessera Package Portal & Repositories (`pkg.tesseratiling.app`)

> **Repositories.** Release assets are read from the public repository `tessera-tiling/tessera-tiling`, which also holds the open-core source; the Pro source is private (`tessera-tiling-pro`), and nothing here needs access to it.

Download portal and GPG-signed static **APT** (`.deb`) and **RPM** (`.rpm`) repositories for [**Tessera**](https://tesseratiling.app/), synchronized automatically from published releases of [`tessera-tiling/tessera-tiling`](https://github.com/tessera-tiling/tessera-tiling).

The portal at [`https://pkg.tesseratiling.app`](https://pkg.tesseratiling.app) lists the current release assets and APT/RPM repository contents.

## End-user installation

### Debian / Ubuntu (`apt`)

```sh
curl -fsSL https://pkg.tesseratiling.app/tessera.gpg \
  | sudo tee /usr/share/keyrings/tessera.gpg >/dev/null
echo "deb [signed-by=/usr/share/keyrings/tessera.gpg] https://pkg.tesseratiling.app/apt stable main" \
  | sudo tee /etc/apt/sources.list.d/tessera.list
sudo apt update
sudo apt install tessera tessera-ui-gtk
```

Replace `tessera-ui-gtk` with `tessera-ui-qt` (KDE Plasma) if needed. On KDE Plasma (Wayland), also run `tessera kwin-script install` once as your own user, then log out and back in. The package does not install the per-user KWin script. On GNOME (Wayland), run `tessera gnome-extension install` the same way.

### Fedora (`dnf`)

```sh
sudo curl -fsSL https://pkg.tesseratiling.app/tessera.repo \
  -o /etc/yum.repos.d/tessera.repo
sudo dnf install tessera tessera-ui-gtk
```

Replace `tessera-ui-gtk` with `tessera-ui-qt` (KDE Plasma) if needed. On KDE Plasma (Wayland), also run `tessera kwin-script install` once as your own user, then log out and back in. The package does not install the per-user KWin script. On GNOME (Wayland), run `tessera gnome-extension install` the same way.

### Other official distribution channels

- **Arch Linux (AUR):** Publication is pending. Use the portable Linux tarball.
- **macOS (Homebrew):** Publication is pending. Use the macOS DMG.
- **Windows / Direct artifacts:** [GitHub Releases](https://github.com/tessera-tiling/tessera-tiling/releases)

## Signing key

APT (`InRelease`, `Release.gpg`) and RPM (`repomd.xml.asc`, `.rpm`) metadata are signed with the dedicated release signing key:

- **Identity:** `Tessera Tiling <hi@tesseratiling.app>` (4096-bit RSA, expires `2036-11-25`)
- **Fingerprint:** `77803815A01A47E2812A920D9AF97664B04FA2E3`
- **Public key:** [`tessera.gpg`](https://pkg.tesseratiling.app/tessera.gpg) (binary) · [`tessera.asc`](https://pkg.tesseratiling.app/tessera.asc) (ASCII-armored)

## How publishing works

[`.github/workflows/build-and-deploy.yml`](.github/workflows/build-and-deploy.yml) builds and publishes automatically to GitHub Pages on every `push` to `main`, `repository_dispatch` (`tessera-release`), or manual `workflow_dispatch`:

1. [`scripts/fetch-releases.py`](scripts/fetch-releases.py) downloads `.deb` and `.rpm` assets from the latest 3 published releases of `tessera-tiling/tessera-tiling` and verifies them against `SHA256SUMS`.
2. [`scripts/build-repo.sh`](scripts/build-repo.sh) signs `.rpm` packages (when present), generates `apt/` (`apt-ftparchive`) and `rpm/` (`createrepo_c`) metadata, signs `InRelease`/`Release.gpg` and `repomd.xml.asc`, exports `tessera.gpg`/`tessera.asc`, writes `tessera.repo` and `CNAME`, and renders `index.html` from `web/index.html`.
3. `deploy` publishes `dist/` to GitHub Pages (`Source: GitHub Actions`).

### Organization / repository settings

- **Secrets:**
  - `GPG_PRIVATE_KEY` (required whenever `.deb`/`.rpm` release packages exist)
  - `GPG_PASSPHRASE` (when the signing key is passphrase-protected)
- **Variables (optional):**
  - `GPG_KEY_ID` (defaults to the first secret key in the keyring)
  - `PACKAGES_CNAME` (defaults to `pkg.tesseratiling.app`)
  - `PACKAGES_BASE_URL` (defaults to `https://pkg.tesseratiling.app`)

## Local validation

```sh
python3 scripts/fetch-releases.py --selftest
bash -n scripts/build-repo.sh
```
