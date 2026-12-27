#!/bin/bash
# usage: check-app.sh <Objektiv.app>
# Opens the real app and looks at its menu and its login item. Meant for a CI
# machine: it resets Objektiv's settings and controls the screen.
set -euo pipefail

app=$(cd "$1" && pwd -P)
id=com.nthloop.Objektiv

ui() {
  osascript -e 'tell application "System Events" to tell process "Objektiv"' -e "$1" -e 'end tell'
}

login_items() {
  osascript -e 'tell application "System Events" to get the path of every login item'
}

fail() {
  echo "FAIL $*" >&2
  exit 1
}

pkill -x Objektiv || true
sleep 2
defaults delete "$id" 2>/dev/null || true
# Skip the question about the default browser, which holds up the start.
defaults write "$id" AreWeDefaultAlertSuppress -bool YES
open "$app"

# The status items are in the second menu bar, which appears when the app is ready.
for _ in $(seq 90); do
  bars=$(ui 'return count of menu bars' 2>/dev/null) || bars=0
  [ "$bars" -lt 2 ] || break
  sleep 1
done
[ "$bars" -ge 2 ] || fail "the menu bar icon did not appear"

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

ui "click menu item \"Preferences\" of menu 1 of $icon" >/dev/null
sleep 3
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
case "$(login_items)" in
  *Objektiv.app*) fail "Launch on Login did not remove the login item" ;;
  *) echo "PASS Launch on Login removes it again" ;;
esac
