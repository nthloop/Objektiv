#!/bin/bash
# usage: check-app.sh <Objektiv.app>
# CI only: resets Objektiv's preferences and controls its windows.
set -euo pipefail

app=$(cd "$1" && pwd -P)
id=com.nthloop.Objektiv
prefix=
first=
second=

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
  for path in "$app" "$first" "$second"; do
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

wait_for_handoff() { # optional PID that must survive, rather than a new instance
  local expected=${1:-} retired=${2:-} old
  for _ in $(seq 60); do
    pid=$(pids_for_app "$second")
    old=$(pids_for_app "$first")
    if [ -z "$old" ] && [[ "$pid" =~ ^[0-9]+$ ]] &&
       { [ -z "$retired" ] || ! kill -0 "$retired" 2>/dev/null; } &&
       { [ -z "$expected" ] || [ "$pid" = "$expected" ]; }; then
      wait_for_icon
      return 0
    fi
    sleep 1
  done
  fail "handoff failed: old=$(pids_for_app "$first"), new=$(pids_for_app "$second"), expected=$expected"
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
ui 'click checkbox "Launch on Login" of window 1' >/dev/null
sleep 3
items=$(login_items)
echo "Login items: $items"
case ", $items," in
  *", $app,"*) echo "PASS Launch on Login adds this copy of the app" ;;
  *) fail "Launch on Login did not add $app" ;;
esac
ui 'click checkbox "Launch on Login" of window 1' >/dev/null
sleep 3
items=$(login_items)
case "$items" in
  *Objektiv.app*) fail "Launch on Login did not remove the login item" ;;
  *) echo "PASS Launch on Login removes it again" ;;
esac

# A made-up Homebrew folder with two versions needs no second release.
stop_app "$app"
prefix=$(cd "$(mktemp -d)" && pwd -P)
mkdir "$prefix/opt"
for version in 1 2; do
  mkdir -p "$prefix/Cellar/objektiv/$version/Applications"
  ditto "$app" "$prefix/Cellar/objektiv/$version/Applications/Objektiv.app"
done
first="$prefix/Cellar/objektiv/1/Applications/Objektiv.app"
second="$prefix/Cellar/objektiv/2/Applications/Objektiv.app"
ln -s ../Cellar/objektiv/1 "$prefix/opt/objektiv"

open -n "$prefix/opt/objektiv/Applications/Objektiv.app"
wait_for_app "$first"
old_pid=$pid
wait_for_icon
open_preferences
ui 'click checkbox "Launch on Login" of window 1' >/dev/null
sleep 3
items=$(login_items)
case ", $items," in
  *", $first,"*) echo "PASS the old version starts at login" ;;
  *) fail "the old version did not register its login item" ;;
esac

# A bundle with no executable cannot take over. Select the working version
# after the failed launch, without quitting or reopening the old copy.
broken="$prefix/Cellar/objektiv/broken/Applications/Objektiv.app"
mkdir -p "$broken/Contents"
cp "$app/Contents/Info.plist" "$broken/Contents/"
ui 'click (first button of window 1 whose subrole is "AXCloseButton")' >/dev/null
ln -sfn ../Cellar/objektiv/broken "$prefix/opt/objektiv"
sleep 10
[ "$(pids_for_app "$first")" = "$old_pid" ] || fail "the old copy quit after a failed launch"
items=$(login_items)
case ", $items," in
  *", $first,"*) echo "PASS a failed launch keeps the running copy and its login item" ;;
  *) fail "the failed launch lost the old login item" ;;
esac
open_preferences
ui 'click checkbox "Launch on Login" of window 1' >/dev/null
sleep 3
items=$(login_items)
case "$items" in *Objektiv.app*) fail "could not disable login after the failed launch" ;; esac
ui 'click checkbox "Launch on Login" of window 1' >/dev/null
sleep 3
items=$(login_items)
case ", $items," in *", $first,"*) ;; *) fail "the broken version was selected for login" ;; esac
ln -sfn ../Cellar/objektiv/2 "$prefix/opt/objektiv"
rm -rf "$prefix/Cellar/objektiv/1"
sleep 15
# Check the original PID even if ps can no longer resolve the deleted executable.
kill -0 "$old_pid" && [ -z "$(pids_for_app "$second")" ] ||
  fail "it did not wait for the preferences to close"
echo "PASS an upgrade waits while the preferences are open"
ui 'click (first button of window 1 whose subrole is "AXCloseButton")' >/dev/null
wait_for_handoff "" "$old_pid"
echo "PASS then the new version replaces the old one"
items=$(login_items)
case ", $items," in
  *", $first,"*) fail "the old login item survived the restart" ;;
  *", $second,"*) echo "PASS the restart moves Launch on Login to the new version" ;;
  *) fail "the restart did not register the new login item: $items" ;;
esac
open_preferences
ui 'click checkbox "Launch on Login" of window 1' >/dev/null
sleep 3
items=$(login_items)
case "$items" in *Objektiv.app*) fail "the new version did not remove its login item" ;; esac
stop_app "$second"

# opt already points at version 2. Do not change it after starting version 1:
# this must work without a later filesystem event rescuing the old watcher.
mkdir -p "$(dirname "$first")"
ditto "$app" "$first"
open -n "$first"
wait_for_handoff
echo "PASS an already-upgraded installation switches on startup"
stop_app "$second"

# The user opens version 2 between Homebrew removing and recreating the link.
# Closing the old window must reuse that process without creating a third one.
ln -sfn ../Cellar/objektiv/1 "$prefix/opt/objektiv"
open -n "$first"
wait_for_app "$first"
old_pid=$pid
wait_for_icon
open_preferences
ui 'click checkbox "Launch on Login" of window 1' >/dev/null
sleep 3
items=$(login_items)
case ", $items," in *", $first,"*) ;; *) fail "the old copy did not register its login item" ;; esac
rm "$prefix/opt/objektiv"
open -n "$second"
wait_for_app "$second"
new_pid=$pid
wait_for_icon
[ "$(pids_for_app "$first")" = "$old_pid" ] || fail "the old copy did not defer restart"
items=$(login_items)
case ", $items," in *", $first,"*) ;; *) fail "the unlinked copy took over the login item" ;; esac
ln -s ../Cellar/objektiv/2 "$prefix/opt/objektiv"
for _ in $(seq 30); do
  items=$(login_items)
  case ", $items," in *", $second,"*) break ;; esac
  sleep 1
done
case ", $items," in *", $second,"*) ;; *) fail "the new copy did not migrate the retained login item" ;; esac
pid=$old_pid
ui 'click checkbox "Launch on Login" of window 1' >/dev/null
sleep 3
items=$(login_items)
case "$items" in *Objektiv.app*) fail "the waiting copy did not disable Launch on Login" ;; esac
ui 'click (first button of window 1 whose subrole is "AXCloseButton")' >/dev/null
wait_for_handoff "$new_pid" "$old_pid"
echo "PASS the handoff reuses the manually opened copy without a duplicate"

# Starting the obsolete copy must not leave its startup login repair pointing
# backwards when the current copy is reused rather than launched again.
open_preferences
ui 'click checkbox "Launch on Login" of window 1' >/dev/null
sleep 3
items=$(login_items)
case ", $items," in
  *", $second,"*) ;;
  *) fail "the running new copy did not register its login item" ;;
esac
# Wait for this specific launch to exit, so a fast check cannot pass before
# the old process has even started. Bound the wait if the handoff is broken.
perl -e 'alarm 60; exec @ARGV' /usr/bin/open -n -W "$first"
wait_for_handoff "$new_pid"
items=$(login_items)
case ", $items," in
  *", $first,"*) fail "starting the old copy moved the login item backwards" ;;
  *", $second,"*) echo "PASS starting an old copy preserves the running new copy's login item" ;;
  *) fail "the handoff lost the new copy's login item: $items" ;;
esac
ui 'click checkbox "Launch on Login" of window 1' >/dev/null
sleep 3
items=$(login_items)
case "$items" in *Objektiv.app*) fail "the final login item was not removed" ;; esac
stop_app "$second"
