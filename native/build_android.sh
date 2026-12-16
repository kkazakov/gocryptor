#!/usr/bin/env bash
# Builds libgocryptfs.so (Go core, pure-Go crypto) and libgocryptor_jni.so for Android,
# then copies them into the app's jniLibs directory.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NDK="${ANDROID_NDK_HOME:-/opt/android-sdk/ndk/28.2.13676358}"
TOOLCHAIN="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin"
API=26
OUT="$ROOT/native/build/android"
JNILIBS="$ROOT/android/app/src/main/jniLibs"

build_abi() {
  local abi="$1" goarch="$2" ccname="$3"
  local dir="$OUT/$abi"
  mkdir -p "$dir"
  echo "==> $abi (core)"
  (cd "$ROOT/native/gocryptfs" && \
    CGO_ENABLED=1 GOOS=android GOARCH="$goarch" CC="$TOOLCHAIN/$ccname" \
    go build -tags without_openssl -buildmode=c-shared -trimpath -ldflags="-s -w" \
      -o "$dir/libgocryptfs.so" .)
  echo "==> $abi (jni)"
  $TOOLCHAIN/${ccname%clang}clang -shared -fPIC -O2 -Wall -Wextra \
    -I"$dir" -I"$ROOT/native/gocryptfs_jni" \
    -Wl,-soname,libgocryptor_jni.so -Wl,-z,max-page-size=16384 \
    "$ROOT/native/gocryptfs_jni/gocryptor_jni.c" \
    -L"$dir" -lgocryptfs -o "$dir/libgocryptor_jni.so"
  # 16 KB page alignment check (Android 15+ requirement for 64-bit devices)
  local align
  align=$($TOOLCHAIN/llvm-readelf -l "$dir/libgocryptfs.so" | awk '/LOAD/{print $NF; exit}')
  echo "    core LOAD align: $align"
  mkdir -p "$JNILIBS/$abi"
  cp "$dir/libgocryptfs.so" "$dir/libgocryptor_jni.so" "$JNILIBS/$abi/"
}

build_abi arm64-v8a arm64 aarch64-linux-android${API}-clang
build_abi x86_64 amd64 x86_64-linux-android${API}-clang
echo "Done: $JNILIBS"
