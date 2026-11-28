# Tessera Linux Package Repository (`APT` & `RPM`)

Static GPG-signed APT (`.deb`) and RPM (`.rpm`) repositories hosted on GitHub Pages, synchronized automatically from published releases of [`tessera-tiling/tessera-tilling`](https://github.com/tessera-tiling/tessera-tilling).

> **Note:** No packages are published until the first release of `tessera-tiling/tessera-tilling` is published and GitHub Pages publishing is authorized.

## End-user usage

### Debian / Ubuntu (`apt`)

```sh
curl -fsSL https://pkg.tesseratilling.app/tessera.gpg \
  | sudo tee /usr/share/keyrings/tessera.gpg >/dev/null
echo "deb [signed-by=/usr/share/keyrings/tessera.gpg] https://pkg.tesseratilling.app/apt stable main" \
  | sudo tee /etc/apt/sources.list.d/tessera.list
sudo apt update
sudo apt install tessera tessera-ui-gtk   # or tessera-ui-qt on KDE Plasma
```

### Fedora (`dnf`)

```sh
sudo curl -fsSL https://pkg.tesseratilling.app/tessera.repo \
  -o /etc/yum.repos.d/tessera.repo
sudo dnf install tessera tessera-ui-gtk   # or tessera-ui-qt on KDE Plasma
```

## How automatic updates work

- **[`.github/workflows/build-and-deploy.yml`](.github/workflows/build-and-deploy.yml)** is triggered by `tessera-tiling/tessera-tilling` via `repository_dispatch` (`tessera-release`), on `push` to `main`, or manually via `workflow_dispatch`.
- [`scripts/fetch-releases.py`](scripts/fetch-releases.py) downloads `.deb` and `.rpm` assets from the latest 3 published releases and verifies them against `SHA256SUMS`.
- [`scripts/build-repo.sh`](scripts/build-repo.sh) signs `.rpm` packages, generates `apt/` (`apt-ftparchive`) and `rpm/` (`createrepo_c`) metadata, signs `InRelease`/`Release.gpg` and `repomd.xml.asc`, and deploys to GitHub Pages.

## One-time setup

1. Generate a dedicated GPG signing key and add **`GPG_PRIVATE_KEY`** (and **`GPG_PASSPHRASE`**, if any) to repository Secrets.
2. Enable GitHub Pages (Source: **GitHub Actions**) and set repository variables:
   - `PACKAGES_PUBLISH_AUTHORIZED=true`
   - `GPG_KEY_ID` (key fingerprint or email)
   - `PACKAGES_CNAME=pkg.tesseratilling.app` (and `PACKAGES_BASE_URL=https://pkg.tesseratilling.app`)

## Local validation

```sh
python3 scripts/fetch-releases.py --selftest
bash -n scripts/build-repo.sh
```
