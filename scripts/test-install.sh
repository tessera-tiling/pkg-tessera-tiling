#!/bin/sh
# Mocks are called from the sourced installer. Expand fixture in that script.
# shellcheck disable=SC2329,SC2016
# Test the distribution matrix in isolation. Never call a real package manager.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sh -n web/install
sed -e 's|/etc/os-release|"$fixture"|' -e 's|exec </dev/tty|:|' web/install > "$tmp/install"
export fixture="$tmp/os-release"
export XDG_CURRENT_DESKTOP XDG_SESSION_TYPE
run() (
    uname() { case "$1" in -s) echo "$os" ;; -m) echo "$arch" ;; esac; }
    id() { echo 1000; }
    brew() { echo "brew $*"; }
    paru() { echo "paru $*"; }
    sudo() { echo "sudo $*"; }
    curl() { echo 'untrusted key' > "$tmp/key"; }
    sha256sum() { return 1; }
    # shellcheck disable=SC1091
    . "$tmp/install"
)
check() {
    output=$(run --dry-run)
    case "$output" in *"$1"*) ;; *) echo "Unexpected plan: $output"; exit 1 ;; esac
}
os=Darwin arch=arm64
check Homebrew
echo y | run | grep -q 'brew install --cask tessera-tiling/tessera-tiling/tessera'
os=Linux arch=x86_64
echo 'ID="ubuntu"' > "$fixture"
XDG_CURRENT_DESKTOP=ubuntu:GNOME XDG_SESSION_TYPE=wayland
check 'apt-get: tessera tessera-ui-gtk'
check 'gnome-extension install'
echo 'ID=fedora' > "$fixture"
XDG_CURRENT_DESKTOP=KDE
check 'dnf: tessera tessera-ui-qt'
check 'kwin-script install'
echo 'ID=arch' > "$fixture"
XDG_CURRENT_DESKTOP=XFCE XDG_SESSION_TYPE=x11
check 'paru: tessera-tiling-bin tessera-tiling-ui-gtk-bin'
echo n | run | grep -q Cancelled
echo y | run | grep -q 'paru -S --needed tessera-tiling-bin tessera-tiling-ui-gtk-bin'
echo 'ID=debian' > "$fixture"
# Exercise key verification before privileged writes.
mkdir "$tmp/bin"
ln -s /usr/bin/false "$tmp/bin/apt-get"
if echo y | PATH="$tmp/bin:$PATH" run > "$tmp/log" 2>&1; then exit 1; fi
grep -q 'Unexpected signing key' "$tmp/log"
if grep -q '^sudo ' "$tmp/log"; then exit 1; fi
XDG_SESSION_TYPE=wayland
if run --dry-run 2>/dev/null; then exit 1; fi
arch=i686
if run --dry-run 2>/dev/null; then exit 1; fi
echo 'Installer checks passed'
