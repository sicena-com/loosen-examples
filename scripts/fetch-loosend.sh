#!/usr/bin/env bash
# Installs the released loosend binary and refuses to keep it unless its SHA-256 matches the published SHA256SUMS.
#   scripts/fetch-loosend.sh VERSION OS ARCH DEST [FROM]     e.g.  scripts/fetch-loosend.sh 1.0.0 linux amd64 .bin/loosend-1.0.0
# The archive and SHA256SUMS are downloaded from loosen.sicena.com, or, given FROM, taken from that directory (the build
# of a deployment has no network: «deploy» downloads them before it).
# Used by scripts/run-loosend.sh (your machine) and deploy/build.sh (the hosted demo). OS: linux|darwin. ARCH: amd64|arm64 (x86_64, aarch64 also accepted).
set -euo pipefail
VERSION="${1:?version}"; os="${2:?os}"; arch="${3:?arch}"; DEST="${4:?destination file}"; FROM="${5:-}"
SITE=https://loosen.sicena.com/downloads/loosend/v1
case "$arch" in x86_64|amd64) arch=amd64;; aarch64|arm64) arch=arm64;; *) echo "no loosend build for $arch" >&2; exit 1;; esac
case "$os" in linux|darwin) ;; *) echo "on $os download the archive by hand: https://loosen.sicena.com/downloads" >&2; exit 1;; esac
archive="loosend-$VERSION-$os-$arch.tar.gz"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
if [ -n "$FROM" ]; then cp "$FROM/$archive" "$FROM/SHA256SUMS" "$tmp/"
else curl -fsSL "$SITE/$archive" -o "$tmp/$archive"; curl -fsSL "$SITE/SHA256SUMS" -o "$tmp/SHA256SUMS"
fi
# verify the archive against the published SHA256SUMS before running anything from it
expected="$(awk -v f="$archive" '$2 == f {print $1}' "$tmp/SHA256SUMS")"
[ -n "$expected" ] || { echo "$archive is not listed in SHA256SUMS" >&2; exit 1; }
if command -v sha256sum >/dev/null; then actual="$(sha256sum "$tmp/$archive" | cut -d' ' -f1)"; else actual="$(shasum -a 256 "$tmp/$archive" | cut -d' ' -f1)"; fi
[ "$expected" = "$actual" ] || { echo "SHA-256 mismatch for $archive (expected $expected, got $actual)" >&2; exit 1; }
echo "SHA-256 verified: $actual  $archive"
mkdir "$tmp/x"; tar -xzf "$tmp/$archive" -C "$tmp/x"
mkdir -p "$(dirname "$DEST")"
install -m 0755 "$(find "$tmp/x" -type f -name loosend | head -1)" "$DEST"
