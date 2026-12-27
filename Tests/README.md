The Homebrew workflow runs the first two on every pull request.

## Browser list and login item

```sh
bash Tests/run-tests.sh
```

This needs macOS and the Xcode command-line tools. It compiles the app's own code
with stand-ins for the macOS functions, so it never touches your real browsers or
login items. It checks that Objektiv never lists itself as a browser, and that after
an upgrade it replaces only a login item for an old or deleted copy of itself.

## The running app

```sh
bash Tests/check-app.sh path/to/Objektiv.app
```

This opens the app, reads its menu and turns Launch on Login on and off. It is meant
for a CI machine: it resets Objektiv's settings, clicks on the screen, and needs
permission to control the computer.

## Homebrew workflow

```sh
python3 -m unittest discover -s Tests -p 'test_*.py' -v
```

This runs the workflow's scripts with stand-ins for Homebrew, GitHub and macOS, so
nothing is installed or published. It needs Bash, jq, Perl, Git, curl, shasum, and
Python with PyYAML.
