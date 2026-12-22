#!/bin/sh
set -eu
name=$(/usr/libexec/PlistBuddy -c 'Print CFBundleName' Resources/Info.plist)
bin=$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' Resources/Info.plist)
identifier=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' Resources/Info.plist)
source="build/$name.app"
dest="${INSTALL_DIR:-$HOME/Applications}"
if [ -z "${INSTALL_DIR:-}" ] && [ -d "/Applications/$name.app" ]; then dest=/Applications; fi
mkdir -p "$dest"
target="$dest/$name.app"
if pgrep -x "$bin" >/dev/null; then
    echo "Quit $name first. The installed copy is unchanged." >&2
    exit 1
fi
staging=$(mktemp -d "$dest/.install.XXXXXXXX")
trap 'rm -rf "$staging"' EXIT
ditto --norsrc --noextattr "$source" "$staging/$name.app"
codesign --verify --deep --strict "$staging/$name.app"
if [ -e "$target" ] || [ -L "$target" ]; then
    [ ! -L "$target" ] && [ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$target/Contents/Info.plist")" = "$identifier" ] || {
        echo "Refusing to replace a different app or link at $target" >&2
        exit 1
    }
    mkdir -p build/previous
    ditto -c -k --keepParent "$target" "build/previous/$bin-$(date +%Y%m%d-%H%M%S).zip"
    mv "$target" "$staging/previous.app"
fi
if ! mv "$staging/$name.app" "$target"; then
    if [ -e "$staging/previous.app" ]; then mv "$staging/previous.app" "$target"; fi
    exit 1
fi
echo "Installed $target"
