#!/bin/bash
set -euo pipefail

if [[ $(uname -s) != Darwin ]]; then
  echo "The login item tests require macOS and the Xcode command-line tools." >&2
  exit 1
fi

repo_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
build_dir=$(mktemp -d "${TMPDIR:-/tmp}/objektiv-login-tests.XXXXXX")
trap 'rm -rf "$build_dir"' EXIT

xcrun clang -fno-objc-arc -Wno-deprecated-declarations -mmacosx-version-min=12.0 \
  "$repo_dir/Tests/LoginItemMigrationTests.m" -framework Cocoa -framework CoreServices \
  -o "$build_dir/login-item-tests"
"$build_dir/login-item-tests"
