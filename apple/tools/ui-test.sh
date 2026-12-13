#!/bin/zsh
# Runs the UI tests (apple/UITests) on this Mac. They drive a copy of the app with its own bundle
# id, so the Cardarang in use is never quit, and take the mouse and keyboard while they run; the
# first run asks for Accessibility access for the test runner. From apple/, after
# `xcodegen generate`.
set -euo pipefail
cd "${0:A:h}/.."
build=build/ui-tests
xcodebuild build-for-testing -project Cardarang.xcodeproj -scheme CardarangMac \
    -derivedDataPath $build -destination 'platform=macOS'
copy=$build/CardarangUnderTest.app
rm -rf $copy
cp -R $build/Build/Products/Debug/Cardarang.app $copy
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier my.w84.Cardarang.uitest" \
    -c "Set :CFBundleName CardarangUnderTest" $copy/Contents/Info.plist
codesign --force --deep -s - $copy
TEST_RUNNER_CARDARANG_TEST_APP=$PWD/$copy xcodebuild test-without-building \
    -project Cardarang.xcodeproj -scheme CardarangMac -derivedDataPath $build -destination 'platform=macOS' "$@"
