#!/bin/bash
# usage: check-app.sh <Objektiv.app>
# CI only: resets Objektiv's preferences and controls its windows.
set -euo pipefail

app=$(cd "$1" && pwd -P)
id=com.nthloop.Objektiv
prefix=
first=
second=
third=
other=

pids_for_app() {
  ps -axo pid=,comm= | awk -v executable="$1/Contents/MacOS/Objektiv" '
    { pid=$1; sub(/^[[:space:]]*[0-9]+[[:space:]]+/, ""); if ($0 == executable) print pid }
  '
}

fail() { echo "FAIL $*" >&2; exit 1; }

stop_app() {
  local process
  for process in $(pids_for_app "$1"); do kill "$process" 2>/dev/null || true; done
  for _ in $(seq 20); do
    [ -n "$(pids_for_app "$1")" ] || return 0
    sleep 0.2
  done
  fail "the test app did not stop: $1"
}

cleanup() {
  local path process
  for path in "$app" "$first" "$second" "$third" "$other"; do
    [ -n "$path" ] || continue
    for process in $(pids_for_app "$path"); do kill "$process" 2>/dev/null || true; done
  done
  [ -z "$prefix" ] || rm -rf "$prefix"
}
trap cleanup EXIT

ui() {
  osascript -e "tell application \"System Events\" to tell (first application process whose unix id is $pid)" \
    -e "$1" -e 'end tell'
}

login_items() {
  osascript -e 'tell application "System Events" to get the path of every login item'
}

wait_for_app() { # sets pid to the single process at this exact path
  for _ in $(seq 60); do
    pid=$(pids_for_app "$1")
    if [[ "$pid" =~ ^[0-9]+$ ]]; then return 0; fi
    sleep 1
  done
  fail "expected one process for $1, found: $pid"
}

wait_for_icon() { # status items are in the last menu bar of this process
  for _ in $(seq 90); do
    bars=$(ui 'return count of menu bars' 2>/dev/null) || bars=0
    [ "$bars" -lt 2 ] || return 0
    sleep 1
  done
  fail "no visible menu bar icon for process $pid (is it hidden for lack of space?)"
}

toggle_login() {
  ui 'click checkbox "Launch on Login" of window 1' >/dev/null
  sleep 3
  items=$(login_items)
}

start_copy() {
  open -n "$1"
  wait_for_app "$1"
  wait_for_icon
  sleep 3 # System Events lists a changed login item a little later
  items=$(login_items)
  echo "Login items: $items"
}

open_preferences() {
  local icon="menu bar item 1 of menu bar $bars"
  ui "click $icon" >/dev/null
  sleep 2
  ui "click menu item \"Preferences\" of menu 1 of $icon" >/dev/null
  sleep 3
}

stop_app "$app"
defaults delete "$id" 2>/dev/null || true
# Skip the question about the default browser, which holds up the start.
defaults write "$id" AreWeDefaultAlertSuppress -bool YES
open -n "$app"
wait_for_app "$app"
wait_for_icon

icon="menu bar item 1 of menu bar $bars"
ui "click $icon" >/dev/null
sleep 2
menu=$(ui "return name of menu items of menu 1 of $icon")
echo "Menu: $menu"
case ", $menu," in
  *", Objektiv,"*) fail "Objektiv lists itself as a browser" ;;
  *", Safari,"*) echo "PASS the menu lists Safari and not Objektiv" ;;
  *) fail "the menu does not list Safari" ;;
esac

ui 'key code 53' >/dev/null
sleep 1
open_preferences
# A deleted app is listed as "missing value", so compare with the list at the start.
initial=$(login_items)
toggle_login
echo "Login items: $items"
case ", $items," in
  *", $app,"*) echo "PASS Launch on Login adds this copy of the app" ;;
  *) fail "Launch on Login did not add $app" ;;
esac
toggle_login
[ "$items" = "$initial" ] || fail "Launch on Login did not remove the login item: $items"
echo "PASS Launch on Login removes it again"

# Homebrew gives every version its own folder and normally deletes the old one.
stop_app "$app"
prefix=$(cd "$(mktemp -d)" && pwd -P)
first="$prefix/Cellar/objektiv/1/Applications/Objektiv.app"
second="$prefix/Cellar/objektiv/2/Applications/Objektiv.app"
third="$prefix/Cellar/objektiv/3/Applications/Objektiv.app"
other="$prefix/Xcode/Applications/Objektiv.app"
for path in "$first" "$second" "$third" "$other"; do
  mkdir -p "$(dirname "$path")"
  ditto "$app" "$path"
done

start_copy "$first"
open_preferences
toggle_login
case ", $items," in *", $first,"*) ;; *) fail "the old version did not add its login item: $items" ;; esac
stop_app "$first"

start_copy "$other"
case ", $items," in *", $first,"*) ;; *) fail "a copy from elsewhere changed the login item: $items" ;; esac
stop_app "$other"
rm -rf "$prefix/Cellar/objektiv/1"
start_copy "$other"
case ", $items," in *", $other,"*) fail "a copy from elsewhere took over the login item" ;; esac
stop_app "$other"
echo "PASS a copy from elsewhere leaves the login item alone"

start_copy "$second"
case ", $items," in
  *", $second,"*) echo "PASS opening the new version repairs Launch on Login" ;;
  *) fail "the new version did not replace the login item: $items" ;;
esac
stop_app "$second"

# Homebrew can be told to keep old versions.
start_copy "$third"
case ", $items," in *", $second,"*) ;; *) fail "the login item of a kept version changed: $items" ;; esac
open_preferences
toggle_login
[ "$items" = "$initial" ] || fail "a kept old version still starts at login: $items"
echo "PASS turning it off also removes the login item of a kept old version"
stop_app "$third"
