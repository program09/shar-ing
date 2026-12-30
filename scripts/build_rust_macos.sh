#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUST_DIR="$ROOT_DIR/rust"

export PATH="$HOME/.cargo/bin:$PATH"

echo "==> Building shar_ing_core for macOS (release)..."
(cd "$RUST_DIR" && cargo build --release)

echo "Done! macOS library built at $RUST_DIR/target/release/libshar_ing_core.dylib"
