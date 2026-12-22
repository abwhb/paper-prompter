#!/bin/sh
set -eu

# Sign in a fresh directory before Finder can attach metadata to the bundle.
stage=$(mktemp -d "${TMPDIR:-/tmp}/prompter-build.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
app="$stage/Paper Prompter.app"
plutil -lint Resources/Info.plist
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp build/.work/PaperPrompter "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/PaperPrompter.icns "$app/Contents/Resources/"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
ditto "$app" "$1"
codesign --verify "$1"
