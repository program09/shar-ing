#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUST_DIR="$ROOT_DIR/rust"
JNILIBS_DIR="$ROOT_DIR/apps/shar-ing/android/app/src/main/jniLibs"

ANDROID_SDK="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
if [[ -z "${ANDROID_NDK_HOME:-}" ]]; then
  NDK_DIR="$(ls -d "$ANDROID_SDK"/ndk/* 2>/dev/null | sort -V | tail -n 1 || true)"
else
  NDK_DIR="$ANDROID_NDK_HOME"
fi

if [[ -z "$NDK_DIR" || ! -d "$NDK_DIR" ]]; then
  echo "Error: Android NDK not found under $ANDROID_SDK/ndk" >&2
  exit 1
fi

HOST_TAG="darwin-x86_64"
if [[ ! -d "$NDK_DIR/toolchains/llvm/prebuilt/$HOST_TAG" ]]; then
  HOST_TAG="darwin-arm64"
fi

TOOLCHAIN="$NDK_DIR/toolchains/llvm/prebuilt/$HOST_TAG/bin"
API_LEVEL=24

export PATH="$HOME/.cargo/bin:$TOOLCHAIN:$PATH"

build_target() {
  local rust_target="$1"
  local abi="$2"
  local clang_prefix="$3"

  echo "==> Building shar_ing_core for $rust_target ($abi)..."
  local upper_target
  upper_target="$(echo "$rust_target" | tr '[:lower:]-' '[:upper:]_')"

  export "CARGO_TARGET_${upper_target}_LINKER=$TOOLCHAIN/${clang_prefix}${API_LEVEL}-clang"
  export "CC_${rust_target//-/_}=$TOOLCHAIN/${clang_prefix}${API_LEVEL}-clang"
  export "AR_${rust_target//-/_}=$TOOLCHAIN/llvm-ar"

  (cd "$RUST_DIR" && cargo build --release --target "$rust_target")

  mkdir -p "$JNILIBS_DIR/$abi"
  cp "$RUST_DIR/target/$rust_target/release/libshar_ing_core.so" "$JNILIBS_DIR/$abi/libshar_ing_core.so"
}

build_target "aarch64-linux-android" "arm64-v8a" "aarch64-linux-android"
build_target "x86_64-linux-android" "x86_64" "x86_64-linux-android"

echo "Done! Native libraries copied to $JNILIBS_DIR"
