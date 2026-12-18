#!/usr/bin/env bash
# Run Swift normally unless the selected macOS toolchain has the known mismatched
# PackageDescription interfaces. All repairs live in this checkout's .build folder.
# SwiftPM's supported override is documented at:
# https://github.com/swiftlang/swift-package-manager/blob/main/CONTRIBUTING.md#overriding-the-path-to-the-runtime-libraries
set -euo pipefail

COACH_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COACH_SWIFT="$(command -v swift)"

# Non-macOS toolchains do not need either of these macOS-specific workarounds.
if [[ "$(uname -s)" != "Darwin" ]]; then
    exec "$COACH_SWIFT" "$@"
fi

# /usr/bin/swift is Apple's dispatcher; locate the toolchain it currently selects.
if [[ "$COACH_SWIFT" == "/usr/bin/swift" ]]; then
    COACH_SWIFT="$(xcrun --find swift)"
fi
COACH_USR="$(cd "$(dirname "$COACH_SWIFT")/.." && pwd)"
COACH_PM="$COACH_USR/lib/swift/pm"
COACH_MODULE="$COACH_PM/ManifestAPI/PackageDescription.swiftmodule"
COACH_ARCH="$(uname -m)"
COACH_PUBLIC="$COACH_MODULE/$COACH_ARCH-apple-macos.swiftinterface"
COACH_PRIVATE="$COACH_MODULE/$COACH_ARCH-apple-macos.private.swiftinterface"

# The stale private interface declares a nominal SwiftVersion, but the public
# interface (and shipped dylib) use SwiftLanguageMode with a compatibility alias.
# Coherent or unrecognized toolchains are left entirely alone.
COACH_SCRATCH="$COACH_ROOT/.build/coach-toolchain"
COACH_MIRROR="$COACH_SCRATCH/pm"

# Preserve a caller-selected runtime path while still checking the independent
# duplicate-module issue below.
if [[ -z "${SWIFTPM_CUSTOM_LIBS_DIR:-}" && -f "$COACH_PUBLIC" && -f "$COACH_PRIVATE" ]] &&
   /usr/bin/grep -q '^public enum SwiftVersion {' "$COACH_PRIVATE" &&
   /usr/bin/grep -Eq '^public typealias SwiftVersion = PackageDescription(\.|::)SwiftLanguageMode' "$COACH_PUBLIC"; then
mkdir -p "$COACH_SCRATCH"
COACH_FINGERPRINT="$(/usr/bin/shasum -a 256 \
    "$COACH_PM/ManifestAPI/libPackageDescription.dylib" \
    "$COACH_MODULE"/*.swiftinterface | /usr/bin/shasum -a 256)"

if [[ ! -f "$COACH_SCRATCH/source-fingerprint" ]] ||
   [[ "$(cat "$COACH_SCRATCH/source-fingerprint")" != "$COACH_FINGERPRINT" ]] ||
   [[ ! -f "$COACH_MIRROR/ManifestAPI/libPackageDescription.dylib" ]]; then
    COACH_STAGE="$(mktemp -d "$COACH_SCRATCH/stage.XXXXXX")"
    trap 'rm -rf "$COACH_STAGE"' EXIT
    # Copy the manifest module and its matching dylib. Other pm components are
    # read-only symlinks, so this does not duplicate or change system frameworks.
    cp -R "$COACH_PM/ManifestAPI" "$COACH_STAGE/ManifestAPI"
    for COACH_COMPONENT in "$COACH_PM"/*; do
        [[ "$(basename "$COACH_COMPONENT")" == "ManifestAPI" ]] && continue
        ln -s "$COACH_COMPONENT" "$COACH_STAGE/$(basename "$COACH_COMPONENT")"
    done
    for COACH_INTERFACE in "$COACH_STAGE/ManifestAPI/PackageDescription.swiftmodule"/*.swiftinterface; do
        [[ "$COACH_INTERFACE" == *.private.swiftinterface ]] && continue
        cp "$COACH_INTERFACE" "${COACH_INTERFACE%.swiftinterface}.private.swiftinterface"
    done
    # Only this generated checkout-local mirror is replaced.
    rm -rf "$COACH_MIRROR"
    mv "$COACH_STAGE" "$COACH_MIRROR"
    printf '%s\n' "$COACH_FINGERPRINT" > "$COACH_SCRATCH/source-fingerprint"
    trap - EXIT
fi

printf '%s\n' 'Using the checkout-local SwiftPM manifest interface workaround.' >&2
export SWIFTPM_CUSTOM_LIBS_DIR="$COACH_MIRROR"
fi

# macOS 27.2 CLT ships a SwiftUI interface that references SwiftUIMacros.StateMacro
# without bundling libSwiftUIMacros.dylib. Fall back to the newest installed
# pre-27 macOS SDK when SDKROOT is unset so SwiftUI builds succeed on CLT-only Macs.
if [[ -z "${SDKROOT:-}" ]]; then
    COACH_DEFAULT_SDK_VER="$(xcrun --show-sdk-version 2>/dev/null || true)"
    if [[ "$COACH_DEFAULT_SDK_VER" == 27.* && ! -f "$COACH_USR/lib/swift/host/plugins/libSwiftUIMacros.dylib" ]]; then
        for COACH_CANDIDATE_SDK in \
            "/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk" \
            "/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk" \
            "/Library/Developer/CommandLineTools/SDKs/MacOSX15.sdk" \
            "/Library/Developer/CommandLineTools/SDKs/MacOSX14.4.sdk"; do
            if [[ -d "$COACH_CANDIDATE_SDK" ]]; then
                export SDKROOT="$COACH_CANDIDATE_SDK"
                printf '%s\n' "Using CLT-compatible SDK $(basename "$COACH_CANDIDATE_SDK") (SwiftUIMacros plugin unavailable in CLT)." >&2
                break
            fi
        done
    fi
fi

COACH_EXTRA_FLAGS=()
if [[ "${1:-}" == "test" && -f "$COACH_USR/lib/swift/host/plugins/testing/libTestingMacros.dylib" ]]; then
    COACH_EXTRA_FLAGS+=(-Xswiftc -plugin-path -Xswiftc "$COACH_USR/lib/swift/host/plugins/testing")
fi

# Some mixed CLT installations also ship two identical SwiftBridging modules.
# Hide only the obsolete duplicate in a virtual filesystem, never on disk. This
# is needed for source compilation, not for package inspection or Swift REPL use.
case "${1:-}" in
build|test)
    COACH_OLD_MAP="$COACH_USR/include/swift/module.modulemap"
    COACH_NEW_MAP="$COACH_USR/include/swift/bridging.modulemap"
    # Strip only line comments and whitespace, then demand the entire expected
    # definition. Never hide a module map containing other definitions.
    coach_module_definition() {
        /usr/bin/sed 's@//.*@@' "$1" | /usr/bin/tr -d '[:space:]'
    }
    if [[ -f "$COACH_OLD_MAP" && -f "$COACH_NEW_MAP" ]] &&
       [[ "$(coach_module_definition "$COACH_OLD_MAP")" == 'moduleSwiftBridging{header"bridging"export*}' ]] &&
       [[ "$(coach_module_definition "$COACH_NEW_MAP")" == 'moduleSwiftBridging{header"bridging"export*}' ]]; then
        mkdir -p "$COACH_SCRATCH"
        COACH_EMPTY_MAP="$COACH_SCRATCH/empty.modulemap"
        COACH_VFS="$COACH_SCRATCH/swift-bridging-vfs.json"
        : > "$COACH_EMPTY_MAP"
        # Clang accepts JSON as VFS YAML. Escape paths without requiring Python
        # or another dependency beyond the shell supplied with macOS.
        coach_json_string() {
            local coach_value="$1"
            coach_value="${coach_value//\\/\\\\}"
            coach_value="${coach_value//\"/\\\"}"
            coach_value="${coach_value//$'\n'/\\n}"
            coach_value="${coach_value//$'\r'/\\r}"
            coach_value="${coach_value//$'\t'/\\t}"
            printf '"%s"' "$coach_value"
        }
        printf '{"version":0,"roots":[{"type":"file","name":%s,"external-contents":%s}]}\n' \
            "$(coach_json_string "$COACH_OLD_MAP")" "$(coach_json_string "$COACH_EMPTY_MAP")" > "$COACH_VFS"
        printf '%s\n' 'Using the checkout-local SwiftBridging VFS workaround.' >&2
        exec "$COACH_SWIFT" "$@" ${COACH_EXTRA_FLAGS[@]+"${COACH_EXTRA_FLAGS[@]}"} -Xswiftc -vfsoverlay -Xswiftc "$COACH_VFS" \
            -Xcc -ivfsoverlay -Xcc "$COACH_VFS"
    fi
    ;;
esac
exec "$COACH_SWIFT" "$@" ${COACH_EXTRA_FLAGS[@]+"${COACH_EXTRA_FLAGS[@]}"}
