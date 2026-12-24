#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Load optional machine-local overrides (gitignored) without clobbering caller env vars.
LOCAL_ENV="${AEGIS_LOCAL_ENV:-$ROOT_DIR/config/local.env}"
if [[ -f "$LOCAL_ENV" && ! -L "$LOCAL_ENV" ]]; then
    while IFS= read -r raw_line || [[ -n "$raw_line" ]]; do
        line="${raw_line#"${raw_line%%[![:space:]]*}"}"
        [[ -z "$line" || "$line" == \#* || "$line" != *=* ]] && continue
        key="${line%%=*}"
        key="${key%"${key##*[![:space:]]}"}"
        value="${line#*=}"
        [[ "$key" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || continue
        if [[ -z "${!key+x}" ]]; then
            if [[ "$value" == \"*\" && "$value" == *\" ]]; then
                value="${value:1:${#value}-2}"
            elif [[ "$value" == \'*\' && "$value" == *\' ]]; then
                value="${value:1:${#value}-2}"
            fi
            value="${value/#\~/$HOME}"
            export "$key=$value"
        fi
    done < "$LOCAL_ENV"
fi

INSTALL_OVERRIDE=""
POSITIONAL_OUTPUT=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --install)
            INSTALL_OVERRIDE="1"
            shift
            ;;
        --no-install)
            INSTALL_OVERRIDE="0"
            shift
            ;;
        -h|--help)
            echo "Usage: package_aegis.sh [--install|--no-install] [OUTPUT_DIRECTORY]"
            exit 0
            ;;
        *)
            if [[ -z "$POSITIONAL_OUTPUT" ]]; then
                POSITIONAL_OUTPUT="$1"
                shift
            else
                echo "Unexpected argument: $1" >&2
                exit 2
            fi
            ;;
    esac
done

OUTPUT_DIR="${POSITIONAL_OUTPUT:-${AEGIS_OUTPUT_DIR:-$ROOT_DIR/dist}}"
OUTPUT_DIR="${OUTPUT_DIR/#\~/$HOME}"
INSTALL_APPS="${INSTALL_OVERRIDE:-${INSTALL_TO_APPLICATIONS:-0}}"
BUNDLE_ID="${AEGIS_BUNDLE_ID:-local.aegis.app}"
SIGNING_IDENTITY="${AEGIS_SIGNING_IDENTITY:--}"
INSTALL_DIR="${AEGIS_INSTALL_DIR:-/Applications}"
INSTALL_DIR="${INSTALL_DIR/#\~/$HOME}"
INSTALLED_APP="$INSTALL_DIR/Aegis.app"
HOST_ARCH="$(uname -m)"

mkdir -p "$OUTPUT_DIR"
OUTPUT_DIR="$(cd "$OUTPUT_DIR" && pwd)"
cd "$ROOT_DIR"

STAGE_DIR="$(mktemp -d)"
trap 'rm -rf "$STAGE_DIR"' EXIT

BUNDLE="$STAGE_DIR/Aegis.app"
ARCHIVE="$OUTPUT_DIR/Aegis-macOS-${HOST_ARCH}.zip"

./script/swift_coach.sh build -c release --product Aegis -j 4
BIN_DIR="$(./script/swift_coach.sh build -c release --show-bin-path)"
RES_DIR="$BIN_DIR/Aegis_Aegis.bundle"
if [[ -d "$RES_DIR/Contents/Resources" ]]; then
    RES_DIR="$RES_DIR/Contents/Resources"
fi
DOMAIN_DIR="$BIN_DIR/Aegis_MayhemDomainCore.bundle"
if [[ -d "$DOMAIN_DIR/Contents/Resources" ]]; then
    DOMAIN_DIR="$DOMAIN_DIR/Contents/Resources"
fi
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
cp "$BIN_DIR/Aegis" "$BUNDLE/Contents/MacOS/Aegis"
cp "$RES_DIR/riotgames.pem" \
   "$RES_DIR/xxHash-LICENSE.txt" \
   "$DOMAIN_DIR/augment-item-guide.json" \
   "$DOMAIN_DIR/mayhem-meta-priors.json" \
   "$DOMAIN_DIR/mayhem-augment-calibration.json" \
   "$RES_DIR/Aegis.icns" \
   "$RES_DIR/Aegis-symbol-gold.png" \
   "$RES_DIR/Aegis-symbol-transparent.png" \
   "$RES_DIR/Aegis-MenuBar-template.png" \
   "$RES_DIR/Aegis-MenuBar-template@2x.png" \
   "$RES_DIR/Aegis-MenuBar-template@3x.png" \
   "$BUNDLE/Contents/Resources/"
ORIGIN_DIR="$BIN_DIR/Aegis_RiftCore.bundle"
if [[ -d "$ORIGIN_DIR/Contents/Resources" ]]; then
    ORIGIN_DIR="$ORIGIN_DIR/Contents/Resources"
fi
cp "$ORIGIN_DIR/PublicOrigins.plist" "$BUNDLE/Contents/Resources/"
cp LICENSE "$BUNDLE/Contents/Resources/LICENSE.txt"
cp docs/MAYHEM-README.txt "$BUNDLE/Contents/Resources/README.txt"
cat > "$BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Aegis</string>
<key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
<key>CFBundleName</key><string>Aegis</string>
<key>CFBundleDisplayName</key><string>Aegis</string>
<key>CFBundleIconFile</key><string>Aegis.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>2.8.6</string>
<key>CFBundleVersion</key><string>43</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSScreenCaptureUsageDescription</key><string>Read offered augment cards and selected augment icons from your League of Legends HUD. Images are processed locally and never saved or uploaded.</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
PLIST

if [[ "$SIGNING_IDENTITY" == "-" ]]; then
    codesign --force --deep --sign - --options runtime --requirements "=designated => identifier \"$BUNDLE_ID\"" "$BUNDLE"
else
    codesign --force --deep --sign "$SIGNING_IDENTITY" --options runtime "$BUNDLE"
fi
codesign --verify --deep --strict --verbose=2 "$BUNDLE"

# Store only the zipped release archive in OUTPUT_DIR (never a second unpacked .app that Spotlight/LaunchServices would duplicate).
rm -rf "$OUTPUT_DIR/Aegis.app" "$ARCHIVE"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$BUNDLE" "$ARCHIVE"
cat > "$OUTPUT_DIR/Preview Aegis.command" <<PREVIEW
#!/bin/sh
set -eu
exec /usr/bin/open -n "$INSTALLED_APP" --args --preview
PREVIEW
chmod 755 "$OUTPUT_DIR/Preview Aegis.command"

if [[ "$INSTALL_APPS" == "1" ]]; then
    pkill -x "Aegis" 2>/dev/null || true
    mkdir -p "$INSTALL_DIR"
    rm -rf "$INSTALLED_APP"
    /usr/bin/ditto "$BUNDLE" "$INSTALLED_APP"
    codesign --verify --deep --strict --verbose=2 "$INSTALLED_APP"
    echo "Installed single canonical bundle: $INSTALLED_APP"
fi
echo "Archived: $ARCHIVE"
