Run the login item migration regression tests on macOS from the repository root:

```sh
bash Tests/run-login-item-tests.sh
```

The harness compiles the production helper with in-memory substitutes for the
Shared File List functions. It creates temporary bundle fixtures and a symlink,
then removes them. It never accesses the user's real login items.

It covers retained and deleted old versions, the current app and symlinks to it,
unrelated items, an empty list after manual removal, API failures, and mixed lists.
The existing app's preference still controls whether a successfully removed stale
item is replaced. Actual login and Homebrew upgrade behavior require a macOS
integration test in addition to this harness.

Run the Homebrew workflow regression tests with:

```sh
python3 -m unittest discover -s Tests -p 'test_*.py' -v
```

These tests require Bash, jq, Perl, Git, curl, shasum, and Python with PyYAML.
They execute the workflow's scripts with mocked Homebrew, GitHub, and macOS
commands, without making real Homebrew or GitHub changes.
