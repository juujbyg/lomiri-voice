#!/bin/sh
# Builds the release archive from the committed source: sh make-release.sh
# Writes release/lomiri-voice-<version>.tar.gz and its SHA-256 (for the release notes).
set -eu
cd "$(dirname "$0")"
V=$(sed -n 's/^VERSION=//p' lomiri-voice.sh)
[ -z "$(git status --porcelain)" ] || { echo "Commit first: the archive is made from git." >&2; exit 1; }
mkdir -p release
git archive --format=tar.gz --prefix="lomiri-voice-$V/" -o "release/lomiri-voice-$V.tar.gz" HEAD
cd release && sha256sum "lomiri-voice-$V.tar.gz" | tee "lomiri-voice-$V.tar.gz.sha256"
