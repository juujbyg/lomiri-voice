#!/bin/sh
# Cross-build the LomiriVoice QML plugin for arm64 in the clickable image.
# On Windows: wsl sh ./build.sh   Output: ../LomiriVoice/libLomiriVoice.so (+ qmldir, VoiceBar.qml)
set -eu
cd "$(dirname "$0")"
mkdir -p out
docker run --rm -v "$PWD":/src clickable/amd64-ut24.04-1.x-arm64 bash -c '
set -e
apt-get update -qq >/dev/null && apt-get install -y -qq maliit-framework-dev:arm64 >/dev/null
cd /src
export PKG_CONFIG_LIBDIR=/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/share/pkgconfig
/usr/lib/qt5/bin/moc voicetyping.cpp -o voicetyping.moc
aarch64-linux-gnu-g++ -O2 -fPIC -shared -std=c++17 -Wall -Wextra voicetyping.cpp -o out/libLomiriVoice.so \
    $(pkg-config --cflags --libs maliit-plugins Qt5Gui Qt5Qml Qt5Core)
aarch64-linux-gnu-strip out/libLomiriVoice.so
rm -f voicetyping.moc
'
mkdir -p ../LomiriVoice && cp out/libLomiriVoice.so qmldir VoiceBar.qml ../LomiriVoice/ && rm -rf out
ls -l ../LomiriVoice
