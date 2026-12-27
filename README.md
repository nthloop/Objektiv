Objektiv
========================================

![Objektiv Logo][logo] Objektiv is a utility that lets you switch your
default browser easily. You might find it useful if you're a web
designer or use multiple browsers in your workflow.

Install
----------------------------------------

The app works with macOS 12 (Monterey) onwards.

Install it with [Homebrew][]:

    $ brew tap nthloop/objektiv https://github.com/nthloop/Objektiv
    $ brew install nthloop/objektiv/objektiv

If you still have the old `objektiv` cask, remove it first with
`brew uninstall --cask objektiv`.

Objektiv is not notarized by Apple, so macOS blocks copies downloaded in a
browser. The copy that Homebrew installs opens normally. The
[older downloads][download], up to 0.6.3, are also Intel only.

Features
----------------------------------------

 - A status-bar icon for quick access
 - An optional global hotkey triggers an overlay window for even quicker
   switching
 - Pressing Option (⌥) in the status menu lets you hide browsers that
   are incorrectly detected

![Screenshot of the Objektiv overlay window](Objektiv/en.lproj/objektiv-overlay.png)

Usage
----------------------------------------
Due to the recent changes in MacOS 10.10+, applications are now incapable of switching the user's default browser silently without a confirmation message. Please set Objektiv as your default browser in your System Prefences > General and everything will work as normal.

Building & Running
----------------------------------------

Open `Objektiv.xcodeproj` in Xcode and run it, or build it from the
command line:

    $ xcodebuild -target Objektiv
    $ open build/Release/Objektiv.app

Releasing
----------------------------------------

Set the new version in `Objektiv/Objektiv-Info.plist`, then publish a GitHub
release with a matching tag, such as `v0.7.0`. The Homebrew workflow builds the
app, attaches it to the release and updates the formula, so `brew upgrade` finds
the new version a few minutes later.

Copyright & About
----------------------------------------

Objektiv was built by the former web development company *nth loop* to solve
a problem they were facing and to learn all about developing Mac Apps.
It might be ridiculously over-engineered for such a simple utility.

Copyright 2012, [nth loop][]. Objektiv is available under the MIT
License.

Contributors
----------------------------------------

* [Anks](https://github.com/Anks), original developer
* [xrivatsan](https://github.com/xrivatsan), original developer
* [Vorror](https://github.com/Vorror), major bugfixes and making the tool work with present-day macOS


Credits
----------------------------------------

  - [ZeroKit][] by eczarny (MIT Licensed, portions of source used)
  - [MASShortcut][] by Vadim Shpakovski (BSD Licensed)
  - [CDEvents][] by Aron Cedercrantz (MIT Licensed)
  - [NSWorkspace+Utils][1] from Mozilla's Camino project (MPL)

  [logo]:        Objektiv/Objektiv.iconset/icon_128x128.png
  [Homebrew]:    https://brew.sh
  [download]:    https://github.com/nthloop/Objektiv/releases
  [nth loop]:    http://nthloop.com
  [ZeroKit]:     https://github.com/eczarny/zerokit
  [MASShortcut]: https://github.com/shpakovski/MASShortcut
  [CDEvents]:    http://aron.cedercrantz.com/CDEvents/
  [1]:           http://hg.mozilla.org/camino/file/6d654a6d1cf4/src/extensions/NSWorkspace%2BUtils.h
