#!/usr/bin/env bash
# Builds cardarang-ffi for iOS, the iOS simulator and macOS into
# apple/build/core/CardarangCore.xcframework, and its Swift bindings into apple/build/core/swift.
# Xcode runs it before compiling the app; CONFIGURATION=Release builds with --release.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
out=$root/apple/build/core
profile=debug
release=""
if [[ ${CONFIGURATION:-Debug} == Release ]]; then
    profile=release
    release=--release
fi
targets=(aarch64-apple-ios aarch64-apple-ios-sim aarch64-apple-darwin)

# A clean environment: Xcode's SDKROOT and deployment targets would point the C compiler of the
# bundled SQLite at the SDK of the app being built instead of each Rust target's own.
cargo() {
    env -i HOME="$HOME" PATH="$HOME/.cargo/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
        IPHONEOS_DEPLOYMENT_TARGET=18.0 MACOSX_DEPLOYMENT_TARGET=14.0 \
        "$HOME/.cargo/bin/cargo" "$@"
}

cd "$root"
for target in "${targets[@]}"; do
    cargo build --quiet -p cardarang-ffi --lib $release --target "$target"
done

lib() { echo "$root/target/$1/$profile/libcardarang_ffi.a"; }
framework=$out/CardarangCore.xcframework
fresh=true
for target in "${targets[@]}"; do
    [[ -d $framework && $framework -nt $(lib "$target") ]] || fresh=false
done
[[ $(cat "$out/profile" 2>/dev/null) == "$profile" ]] || fresh=false
if $fresh; then
    exit 0
fi

rm -rf "$out"
mkdir -p "$out/swift" "$out/headers"
cargo run --quiet -p uniffi-bindgen -- generate --language swift --out-dir "$out/swift" \
    --library "$root/target/aarch64-apple-darwin/$profile/libcardarang_ffi.dylib"
mv "$out/swift/CardarangCoreFFI.h" "$out/headers/"
# The name Xcode looks for inside an XCFramework's headers.
mv "$out/swift/CardarangCoreFFI.modulemap" "$out/headers/module.modulemap"

args=()
for target in "${targets[@]}"; do
    args+=(-library "$(lib "$target")" -headers "$out/headers")
done
xcodebuild -quiet -create-xcframework "${args[@]}" -output "$framework"
echo "$profile" >"$out/profile"
