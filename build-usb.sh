#!/usr/bin/env bash
set -euo pipefail
: "${ANDROID_NDK_HOME:?Set ANDROID_NDK_HOME to Android NDK r16b}"
ndk=$(cd "$ANDROID_NDK_HOME" && pwd)
cd "$(dirname "$0")"
mkdir -p build

stage=$(mktemp -d build/usb.XXXXXX)
trap 'rm -r -- "$stage"' EXIT
cp usb/NEMESIS.data usb/NEMESIS.sh usb/사용법.txt "$stage/"
mkdir -p "$stage/source"
cp src/registry-write.c "$stage/source/"

while read -r abi arch toolchain triplet api; do
    cc="$ndk/toolchains/$toolchain/prebuilt/linux-x86_64/bin/$triplet-gcc"
    flags=()
    if [ "$abi" = armeabi-v7a ]; then
        flags+=(-march=armv7-a)
    fi
    mkdir -p "$stage/bin/$abi"
    "$cc" --sysroot="$ndk/platforms/android-$api/arch-$arch" \
        -isystem "$ndk/sysroot/usr/include" -isystem "$ndk/sysroot/usr/include/$triplet" \
        -D__ANDROID_API__="$api" "${flags[@]}" -std=gnu99 -Wall -Wextra -Werror -O2 \
        -static -s src/registry-write.c -o "$stage/bin/$abi/registry-write"
done <<'ABIS'
armeabi-v7a arm arm-linux-androideabi-4.9 arm-linux-androideabi 19
arm64-v8a arm64 aarch64-linux-android-4.9 aarch64-linux-android 21
x86 x86 x86-4.9 i686-linux-android 19
x86_64 x86_64 x86_64-4.9 x86_64-linux-android 21
ABIS

python3 - "$stage" <<'PY'
import sys
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

stage = Path(sys.argv[1])
output = stage.parent / "NEMESIS-Package-Recovery-USB.zip"
archive_path = stage / "usb.zip"
with ZipFile(archive_path, "w", ZIP_DEFLATED) as archive:
    for file in sorted(stage.rglob("*")):
        if file.is_file() and file != archive_path:
            archive.write(file, file.relative_to(stage))
with ZipFile(archive_path) as archive:
    corrupt = archive.testzip()
    if corrupt is not None:
        raise SystemExit(f"Invalid member: {corrupt}")
archive_path.replace(output)
print(output)
PY
