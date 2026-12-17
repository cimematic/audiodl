#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="AudioDL"
ROOT="$(pwd)"
APP="$ROOT/dist/$APP_NAME.app"

if [[ ! -f Resources/AppIcon.icns && -f Tools/make_icon.swift ]]; then
  echo "▶ 아이콘 생성"
  swift Tools/make_icon.swift Resources/AppIcon.icns
fi

echo "▶ 빌드"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

ARCH="$(uname -m)"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
TMP_BUILD="$(mktemp -d)"
trap 'rm -rf "$TMP_BUILD"' EXIT
BIN="$APP/Contents/MacOS/$APP_NAME"

build_slice() {
  local arch="$1"
  local out="$2"
  xcrun swiftc \
    -O -swift-version 5 -parse-as-library \
    -target "${arch}-apple-macos14.0" \
    -sdk "$SDK" \
    -framework SwiftUI -framework AppKit -framework UniformTypeIdentifiers \
    Sources/*.swift \
    -o "$out"
}

if build_slice arm64 "$TMP_BUILD/arm64" && build_slice x86_64 "$TMP_BUILD/x86_64"; then
  echo "  universal (arm64 + x86_64)"
  lipo -create "$TMP_BUILD/arm64" "$TMP_BUILD/x86_64" -output "$BIN"
else
  echo "  universal 빌드 실패 — 현재 아키텍처($ARCH) 단일 빌드로 대체"
  build_slice "$ARCH" "$BIN"
fi

cp Resources/Info.plist "$APP/Contents/Info.plist"
if [[ -f Resources/AppIcon.icns ]]; then
  cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "▶ 서명 (ad-hoc)"
codesign --force --sign - "$APP"

echo "✅ 완료: $APP"
lipo -archs "$BIN" | sed 's/^/   아키텍처: /'
echo "   실행: open \"$APP\""
