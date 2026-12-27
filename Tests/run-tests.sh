#!/bin/bash
set -euo pipefail

if [[ $(uname -s) != Darwin ]]; then
  echo "These tests require macOS and the Xcode command-line tools." >&2
  exit 1
fi

repo_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
build_dir=$(mktemp -d "${TMPDIR:-/tmp}/objektiv-tests.XXXXXX")
trap 'rm -rf "$build_dir"' EXIT

flags=(-Wno-deprecated-declarations -mmacosx-version-min=12.0 -framework Cocoa -framework CoreServices)

echo "Browser list"
xcrun clang -fobjc-arc -include "$repo_dir/Objektiv/Objektiv-Prefix.pch" -I "$repo_dir/Objektiv/mozilla" \
  -Wno-incomplete-implementation "$repo_dir/Tests/BrowserListTests.m" "$repo_dir/Objektiv/Browsers.m" "$repo_dir/Objektiv/BrowserItem.m" \
  "${flags[@]}" -o "$build_dir/browser-list-tests"
cp "$repo_dir/Objektiv/en.lproj/Blacklist.plist" "$build_dir/"
"$build_dir/browser-list-tests"

echo "Homebrew upgrade"
xcrun clang -fobjc-arc -include "$repo_dir/Objektiv/Objektiv-Prefix.pch" -I "$repo_dir/Objektiv/CDEvents" \
  "$repo_dir/Tests/HomebrewUpgradeTests.m" "$repo_dir/Objektiv/HomebrewUpgrade.m" \
  "$repo_dir"/Objektiv/CDEvents/*.m "${flags[@]}" -o "$build_dir/homebrew-upgrade-tests"
"$build_dir/homebrew-upgrade-tests"

echo "Login item"
xcrun clang -fno-objc-arc "$repo_dir/Tests/LoginItemMigrationTests.m" \
  "${flags[@]}" -o "$build_dir/login-item-tests"
"$build_dir/login-item-tests"
