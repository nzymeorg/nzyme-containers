#!/bin/sh
#
# Runs inside of the image builds. Downloads the package of a Nzyme release, verifies its signature against the
# Nzyme release key and unpacks it. The package is not installed: none of its maintainer scripts run.
#
#   fetch-release-package.sh <node|tap> <version> <architecture> <target directory>

set -eu

NAME="$1"
VERSION="$2"
ARCH="$3"
TARGET="$4"

RELEASES=https://releases.nzyme.org

# SHA256 of the ALPHA release key. Nzyme publishes it on the download page of nzyme.org, in the README of the Nzyme
# repository and in the TXT record of alpha.keys.nzyme.org.
KEY_SHA256=19165ba3a5c92ee306cafcca41e79044cbdafb9daae2dce38838ba0915dead4c

# The distribution whose package is taken on each architecture. Both run on the Debian release of the images.
case "$ARCH" in
  amd64) DISTRIBUTION=ubuntu-2404noble ;;
  arm64) DISTRIBUTION=rpios-13trixie ;;
  *)
    echo "There are no Nzyme packages for the architecture [$ARCH]." >&2
    exit 1
    ;;
esac

PACKAGE="nzyme-$NAME-$VERSION-$DISTRIBUTION-$ARCH.deb"

download() {
  if ! curl --fail --silent --show-error --proto '=https' --output "$2" "$RELEASES/$1"; then
    echo "Could not download [$RELEASES/$1]." >&2
    exit 1
  fi
}

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

download nzyme-alpha.pub "$WORK/key"
download "$VERSION/$PACKAGE" "$WORK/$PACKAGE"
download "$VERSION/$PACKAGE.sig" "$WORK/$PACKAGE.sig"

if [ "$(sha256sum < "$WORK/key" | cut -d ' ' -f 1)" != "$KEY_SHA256" ]; then
  echo "The key at [$RELEASES/nzyme-alpha.pub] is not the Nzyme release key." >&2
  exit 1
fi

# The key file is the bare Ed25519 key. OpenSSL reads it with the fixed header of an Ed25519 public key in front.
# Built here and not downloaded as PEM: this way the verified bytes can only ever be used as an Ed25519 key.
{ printf '\060\052\060\005\006\003\053\145\160\003\041\000'; cat "$WORK/key"; } > "$WORK/key.der"

if ! openssl pkeyutl -verify -pubin -keyform DER -inkey "$WORK/key.der" -rawin \
    -in "$WORK/$PACKAGE" -sigfile "$WORK/$PACKAGE.sig" > /dev/null; then
  echo "The signature of [$PACKAGE] is not valid." >&2
  exit 1
fi

echo "Signature of [$PACKAGE] verified."

mkdir -p "$TARGET"
dpkg-deb --extract "$WORK/$PACKAGE" "$TARGET"
