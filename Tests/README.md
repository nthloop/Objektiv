The Homebrew workflow runs the first two on every pull request.

## Parts of the app

```sh
bash Tests/run-tests.sh
```

This needs macOS and the Xcode command-line tools. It compiles the app's own code
with stand-ins for the macOS functions and for Homebrew's folder, so it never touches
your real browsers, login items or Homebrew. It checks that Objektiv never lists
itself as a browser, that it notices an upgrade by Homebrew, and that it then replaces
only a login item for an old or deleted copy of itself.

## The running app

```sh
bash Tests/check-app.sh path/to/Objektiv.app
```

This opens the app, reads its menu, turns Launch on Login on and off, and checks that
an old version hands over to the new one, once, along with its login item. It is meant
for a CI machine: it resets Objektiv's settings, clicks on the screen, and needs
permission to control the computer. The menu bar needs room to show the icon.

## Homebrew workflow

```sh
python3 -m unittest discover -s Tests -p 'test_*.py' -v
```

This runs the workflow's scripts with stand-ins for Homebrew, GitHub and macOS, so
nothing is installed or published. It needs Bash, jq, Perl, Git, curl, shasum, and
Python with PyYAML.
