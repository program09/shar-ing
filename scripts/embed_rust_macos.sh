#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RUST_DIR="$ROOT_DIR/rust"
DYLIB="$RUST_DIR/target/release/libshar_ing_core.dylib"

export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

if [[ ! -f "$DYLIB" ]]; then
  echo "==> Building shar_ing_core for macOS..."
  (cd "$RUST_DIR" && cargo build --release)
fi

if [[ -z "${BUILT_PRODUCTS_DIR:-}" || -z "${FRAMEWORKS_FOLDER_PATH:-}" ]]; then
  echo "Error: BUILT_PRODUCTS_DIR and FRAMEWORKS_FOLDER_PATH must be set (run from Xcode)." >&2
  exit 1
fi

FRAMEWORK_DIR="${BUILT_PRODUCTS_DIR}/${FRAMEWORKS_FOLDER_PATH}/shar_ing_core.framework"
VERSION_DIR="${FRAMEWORK_DIR}/Versions/A"
RESOURCES_DIR="${VERSION_DIR}/Resources"
DEST_BIN="${VERSION_DIR}/shar_ing_core"

rm -rf "$FRAMEWORK_DIR"
mkdir -p "$RESOURCES_DIR"
cp -f "$DYLIB" "$DEST_BIN"
chmod 755 "$DEST_BIN"

cat > "${RESOURCES_DIR}/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>shar_ing_core</string>
  <key>CFBundleIdentifier</key>
  <string>dev.sharing.sharIngCore</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>shar_ing_core</string>
  <key>CFBundlePackageType</key>
  <string>FMWK</string>
  <key>CFBundleShortVersionString</key>
  <string>0.1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
</dict>
</plist>
EOF

ln -sfn A "${FRAMEWORK_DIR}/Versions/Current"
ln -sfn Versions/Current/shar_ing_core "${FRAMEWORK_DIR}/shar_ing_core"
ln -sfn Versions/Current/Resources "${FRAMEWORK_DIR}/Resources"

install_name_tool -id "@rpath/shar_ing_core.framework/Versions/A/shar_ing_core" "$DEST_BIN"

SIGN_ID="${EXPANDED_CODE_SIGN_IDENTITY:-}"
if [[ -z "$SIGN_ID" ]]; then
  SIGN_ID="-"
fi
codesign --force --sign "$SIGN_ID" --timestamp=none "$FRAMEWORK_DIR"

echo "==> Embedded shar_ing_core.framework into ${FRAMEWORK_DIR}"
