#!/bin/sh
#
# Builds the Nzyme container images.
#
#   ./build.sh [node|tap|all] <what to build> [options]
#
# What to build, exactly one of:
#
#   --release <version>  Take the signed packages of this release from releases.nzyme.org. Nothing is compiled.
#   --ref <ref>          Compile this branch or tag of Nzyme.
#   --source <path>      Compile a local checkout of Nzyme, including uncommitted changes.
#
# Options:
#
#   --engine <engine>    docker or podman. Default: docker if installed, else podman.
#   --registry <prefix>  Image name prefix. Default: ghcr.io/nzymeorg
#   --tag <tag>          Image tag. Default: the ref or release, or "dev" for a local checkout.
#   --platform <list>    Target platforms, for example linux/amd64,linux/arm64. Default: this machine.
#
# Everything after "--" is passed to the build command of the engine.

set -e

HERE="$(cd "$(dirname "$0")" && pwd)"

WHAT=all
REF=""
SOURCE=""
RELEASE=""
ENGINE=""
REGISTRY=ghcr.io/nzymeorg
TAG=""
PLATFORM=""

while [ $# -gt 0 ]; do
  case "$1" in
    --ref|--source|--release|--engine|--registry|--tag|--platform)
      if [ $# -lt 2 ]; then
        echo "$1 needs a value." >&2
        exit 1
      fi
      ;;
  esac

  case "$1" in
    node|tap|all) WHAT="$1" ;;
    --ref) REF="$2"; shift ;;
    --source) SOURCE="$2"; shift ;;
    --release) RELEASE="$2"; shift ;;
    --engine) ENGINE="$2"; shift ;;
    --registry) REGISTRY="$2"; shift ;;
    --tag) TAG="$2"; shift ;;
    --platform) PLATFORM="$2"; shift ;;
    --) shift; break ;;
    *) echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
  shift
done

if [ -z "$ENGINE" ]; then
  if command -v docker > /dev/null 2>&1; then
    ENGINE=docker
  elif command -v podman > /dev/null 2>&1; then
    ENGINE=podman
  else
    echo "Neither docker nor podman found." >&2
    exit 1
  fi
fi

case "${RELEASE:+x}${REF:+x}${SOURCE:+x}" in
  x) ;;
  "")
    echo "Say what to build: --release <version>, --ref <branch or tag> or --source <path>." >&2
    exit 1
    ;;
  *)
    echo "--release, --ref and --source cannot be combined." >&2
    exit 1
    ;;
esac

if [ -n "$RELEASE" ]; then
  set -- --build-arg NZYME_ORIGIN=release "$@"
  REF="$RELEASE"
fi

if [ -n "$SOURCE" ]; then
  # The checkout as git sees it: tracked and new files, nothing that is ignored. Build output, node_modules and
  # local configuration files with secrets stay out of the build context. The Nzyme build reads the commit from
  # the repository, so the copy gets a history of one commit.
  EXPORT="$(mktemp -d)"
  trap 'rm -rf "$EXPORT"' EXIT

  (cd "$SOURCE" && git ls-files -z --cached --others --exclude-standard) \
      | (cd "$SOURCE" && tar --null --ignore-failed-read -cf - -T - 2> /dev/null) \
      | tar -xf - -C "$EXPORT"

  git -C "$EXPORT" init --quiet
  git -C "$EXPORT" add --all
  git -C "$EXPORT" -c user.name=nzyme-containers -c user.email=nzyme-containers@localhost -c commit.gpgsign=false \
      commit --quiet --message "Local checkout of $(git -C "$SOURCE" rev-parse --short HEAD)"

  set -- --build-context "source=$EXPORT" "$@"
  REF="$(git -C "$SOURCE" rev-parse --short HEAD)-local"
  TAG="${TAG:-dev}"
fi

TAG="${TAG:-$REF}"

if [ -n "$PLATFORM" ]; then
  set -- --platform "$PLATFORM" "$@"
fi

build() {
  name="$1"
  shift

  echo "Building $REGISTRY/nzyme-$name:$TAG with $ENGINE"
  "$ENGINE" build --build-arg "NZYME_REF=$REF" --tag "$REGISTRY/nzyme-$name:$TAG" "$@" \
      --file "$HERE/$name/Dockerfile" "$HERE"
}

case "$WHAT" in
  all)
    build node "$@"
    build tap "$@"
    ;;
  *)
    build "$WHAT" "$@"
    ;;
esac
