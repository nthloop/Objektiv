"""Exercise the workflow's shell with local Git repos and fake package/network tools.

Run on macOS/Linux with Bash, jq, Perl, shasum, Git and PyYAML installed.
These tests do not build the app or replace a macOS/Homebrew integration run.
"""

import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

import yaml


ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = yaml.safe_load((ROOT / ".github/workflows/homebrew.yml").read_text())

# Only external services and macOS tools are substituted. The workflow's actual
# Bash, Perl, jq, hashes, formula edits, and Git commit/rebase/push commands run.
FAKE_TOOL = r'''#!/usr/bin/env python3
import hashlib, json, os, pathlib, re, shutil, sys
name, args = pathlib.Path(sys.argv[0]).name, sys.argv[1:]
root = pathlib.Path(os.environ['FAKE_ROOT'])
with (root / 'calls').open('a') as log:
    log.write(json.dumps([name, *args]) + '\n')
formula = pathlib.Path('HomebrewFormula/objektiv.rb')
def version():
    match = re.search(r'^  url ".*/(?:v|objektiv-)?([0-9.]+)\.tar\.gz"', formula.read_text(), re.M)
    return match[1] if match else None
if name == 'curl':
    print('source archive fixture')
elif name == 'brew':
    if args[0] == '--repository':
        print(root / 'taps/nthloop/homebrew-objektiv')
    elif args == ['trust', '--formula', 'nthloop/objektiv/objektiv']:
        (root / 'trusted').touch()
    elif args[0] == 'info':
        assert (root / 'trusted').exists()
        print(json.dumps({'formulae': [{'versions': {'stable': version()}}]}))
    elif args[0] == 'ruby':
        # Model Homebrew's Version comparison; Ruby syntax is checked separately.
        # brew hides other variables from the code it runs.
        visible = {k: v for k, v in os.environ.items() if k.startswith('HOMEBREW_')}
        current = tuple(map(int, visible['HOMEBREW_CURRENT_VERSION'].split('.')))
        release = tuple(map(int, visible['HOMEBREW_RELEASE_VERSION'].split('.')))
        print(str(release >= current).lower())
    elif args[0] == 'bottle' and '--json' in args:
        v = version()
        archive = pathlib.Path(f'objektiv--{v}.arm64_test.bottle.tar.gz')
        archive.write_bytes(b'new build fixture')
        bottle = {'formula': {'pkg_version': v, 'path': str(formula)}, 'bottle': {
            'rebuild': 0, 'cellar': 'any_skip_relocation',
            'root_url': next(a.split('=', 1)[1] for a in args if a.startswith('--root-url=')),
            'tags': {'arm64_test': {'cellar': 'any_skip_relocation',
                'sha256': hashlib.sha256(archive.read_bytes()).hexdigest()}}}}
        pathlib.Path(f'objektiv--{v}.arm64_test.bottle.json').write_text(json.dumps({'objektiv': bottle}))
    elif args[0] == 'bottle' and '--merge' in args:
        bottle = next(iter(json.loads(pathlib.Path(args[-1]).read_text()).values()))['bottle']
        content = re.sub(r'\n  bottle do\n.*?\n  end\n', '', formula.read_text(), flags=re.S)
        block = ('\n  bottle do\n    root_url "' + bottle['root_url'] + '"\n'
                 '    sha256 cellar: :any_skip_relocation, all: "' + bottle['tags']['all']['sha256'] + '"\n  end\n')
        content = content.replace('  license "MIT"', block + '\n  license "MIT"')
        formula.write_text(re.sub(r'\n{3,}', '\n\n', content))
    elif args[0] == '--prefix':
        print(root / 'prefix')
    elif args[0] == 'install' and '--build-bottle' not in args:
        # Pouring must use the archive whose digest the generated formula records.
        bottle_root = re.search(r'root_url "([^"]+)"', formula.read_text())[1]
        assert bottle_root == 'file://' + str(pathlib.Path.cwd())
        expected = re.search(r'all: "([a-f0-9]+)"', formula.read_text())[1]
        archive = pathlib.Path(f'objektiv-{version()}.all.bottle.tar.gz')
        assert hashlib.sha256(archive.read_bytes()).hexdigest() == expected
        prefix = root / 'prefix'
        prefix.mkdir(exist_ok=True)
        (prefix / 'INSTALL_RECEIPT.json').write_text('{"poured_from_bottle": true}')
    elif args[0] == 'test' and os.environ.get('FAIL_TEST') == '1':
        sys.exit(1)
elif name == 'gh':
    asset = root / 'published-asset'
    bottle = os.environ.get('BOTTLE')
    if args == ['auth', 'setup-git']:
        pass
    elif args[:2] == ['release', 'view']:
        print(json.dumps({'assets': [{'name': bottle}] if asset.exists() else []}))
    elif args[:2] == ['release', 'download']:
        dest = pathlib.Path(args[args.index('--dir') + 1])
        dest.mkdir(parents=True)
        shutil.copyfile(asset, dest / bottle)
    elif args[:2] == ['release', 'upload']:
        assert '--clobber' not in args and not asset.exists()
        shutil.copyfile(args[3], asset)
    else:
        raise AssertionError(args)
elif name == 'plutil':
    assert args == ['-extract', 'CFBundleShortVersionString', 'raw',
                    str(root / 'prefix/Applications/Objektiv.app/Contents/Info.plist')]
    print(os.environ.get('APP_VERSION', '0.7.0'))
elif name == 'pgrep':
    print('1234')
elif name not in ('open', 'sleep'):
    raise AssertionError((name, args))
'''


class HomebrewWorkflowTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="objektiv-workflow-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.repo = self.root / "checkout"
        self.repo.mkdir()
        self.remote = self.root / "remote.git"
        self.git("init", "--bare", "-b", "master", str(self.remote))
        self.git("init", "-b", "master")
        self.git("config", "user.email", "test@example.invalid")
        self.git("config", "user.name", "Workflow test")
        self.git("remote", "add", "origin", str(self.remote))
        (self.repo / "HomebrewFormula").mkdir()
        self.formula = self.repo / "HomebrewFormula/objektiv.rb"
        # Start with the head-only formula even after the workflow has published releases.
        formula = (ROOT / "HomebrewFormula/objektiv.rb").read_text()
        formula = re.sub(r'^  (url|sha256) ".*"\n', '', formula, flags=re.M)
        self.formula.write_text(re.sub(r'\n  bottle do\n.*?\n  end\n', '', formula, flags=re.S))
        self.bin = self.root / "bin"
        self.bin.mkdir()
        for name in ("brew", "gh", "curl", "plutil", "open", "sleep", "pgrep"):
            path = self.bin / name
            path.write_text(FAKE_TOOL)
            path.chmod(0o755)
        self.env_file = self.root / "github-env"
        self.env_file.touch()
        self.env = dict(os.environ, GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1",
                        PATH=f"{self.bin}{os.pathsep}{os.environ['PATH']}",
                        FAKE_ROOT=str(self.root), GITHUB_ENV=str(self.env_file),
                        RUNNER_TEMP=str(self.root), GITHUB_SERVER_URL="https://github.example",
                        GITHUB_REPOSITORY="owner/Objektiv", TAG="v0.7.0")

    def git(self, *args, cwd=None):
        return subprocess.check_output(["git", *args], cwd=cwd or self.repo,
                                       env=dict(os.environ, GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1"),
                                       stderr=subprocess.STDOUT, text=True).strip()

    def initial_commit(self, version=None):
        if version:
            text = self.formula.read_text().replace(
                '  license "MIT"', f'  url "https://github.example/owner/Objektiv/archive/refs/tags/v{version}.tar.gz"\n'
                '  sha256 "old-source"\n  license "MIT"')
            self.formula.write_text(text)
        self.git("add", ".")
        self.git("commit", "-m", "Initial formula")
        self.git("push", "-u", "origin", "master")
        self.initial_head = self.git("rev-parse", "HEAD")

    def calls(self):
        path = self.root / "calls"
        return [json.loads(line) for line in path.read_text().splitlines()] if path.exists() else []

    def run_steps(self, release=True, before_update=None):
        job = WORKFLOW["jobs"]["release" if release else "bottle"]
        event = "release" if release else "pull_request"
        self.assertEqual(job["if"], f"github.event_name == '{event}'")
        self.assertEqual(job["permissions"], {"contents": "write" if release else "read"})
        self.env["GITHUB_EVENT_NAME"] = event
        if not release:
            self.env["TAG"] = ""
        for step in job["steps"]:
            if "run" not in step:
                self.assertIs(step["with"]["persist-credentials"], False)
                continue
            # These test the app itself and only run on macOS.
            if "Tests/" in step["run"]:
                continue
            condition = step.get("if", "")
            if condition:
                enabled = {
                    "github.event_name == 'release'": release,
                    "github.event_name == 'release' && env.BOTTLE_EXISTS != 'true'":
                        release and self.env.get("BOTTLE_EXISTS") != "true",
                    "github.event_name == 'release' && env.UPDATE_FORMULA != 'false'":
                        release and self.env.get("UPDATE_FORMULA") != "false",
                }
                if not enabled[condition]:
                    continue
            if step["name"] == "Update the formula" and before_update:
                before_update()
            result = subprocess.run(["bash", "--noprofile", "--norc", "-eo", "pipefail", "-c", step["run"]],
                                    cwd=self.repo, env=self.env, text=True, capture_output=True)
            if result.returncode:
                return step["name"], result.stdout + result.stderr
            for line in self.env_file.read_text().splitlines():
                key, value = line.split("=", 1)
                self.env[key] = value
        return None

    def test_first_release_is_tested_before_upload(self):
        self.initial_commit()
        self.assertIsNone(self.run_steps())
        calls = self.calls()
        test = next(i for i, c in enumerate(calls) if c[:2] == ["brew", "test"])
        upload = next(i for i, c in enumerate(calls) if c[:3] == ["gh", "release", "upload"])
        self.assertLess(test, upload)
        self.assertEqual((self.root / "published-asset").read_bytes(), b"new build fixture")
        self.assertIn("https://github.example/owner/Objektiv/releases/download/v0.7.0", self.formula.read_text())
        self.assertNotIn('root_url "file:', self.formula.read_text())
        self.assertEqual(self.git("rev-parse", "HEAD"), self.git("rev-parse", "master", cwd=self.remote))

    def test_invalid_tag_is_not_inserted_in_the_formula(self):
        self.initial_commit()
        self.env["TAG"] = 'v0.7.0#{1+1}'
        failed, _ = self.run_steps()
        self.assertEqual(failed, "Point the formula at the code to build")
        self.assertFalse(any(c[0] in ("curl", "gh") for c in self.calls()))
        self.assertEqual(self.git("diff"), "")

    def test_wrong_app_version_does_not_publish(self):
        self.initial_commit()
        self.env["APP_VERSION"] = "0.6.3"
        failed, _ = self.run_steps()
        self.assertEqual(failed, "Install the bottle and open the app")
        self.assertFalse((self.root / "published-asset").exists())
        self.assertEqual(self.git("rev-parse", "master", cwd=self.remote), self.initial_head)

    def test_failed_test_does_not_publish(self):
        self.initial_commit()
        self.env["FAIL_TEST"] = "1"
        failed, _ = self.run_steps()
        self.assertEqual(failed, "Install the bottle and open the app")
        self.assertFalse((self.root / "published-asset").exists())
        self.assertEqual(self.git("rev-parse", "master", cwd=self.remote), self.initial_head)

    def test_rerun_reuses_published_bytes_and_succeeds_without_commit(self):
        self.initial_commit()
        asset = self.root / "published-asset"
        asset.write_bytes(b"previous successful build")
        self.assertIsNone(self.run_steps())
        self.assertIn(hashlib.sha256(asset.read_bytes()).hexdigest(), self.formula.read_text())
        first_head = self.git("rev-parse", "HEAD")
        # Each Actions attempt gets a fresh checkout and runner temp directory.
        for path in self.repo.glob("*.json"):
            path.unlink()
        shutil.rmtree(self.root / "released-bottle")
        (self.root / "taps/nthloop/homebrew-objektiv").unlink()
        self.env_file.write_text("")
        self.assertIsNone(self.run_steps())
        self.assertEqual(first_head, self.git("rev-parse", "HEAD"))
        self.assertEqual(asset.read_bytes(), b"previous successful build")
        self.assertFalse(any(c[:3] == ["gh", "release", "upload"] for c in self.calls()))

    def test_failed_test_preserves_published_asset(self):
        self.initial_commit("0.7.0")
        asset = self.root / "published-asset"
        asset.write_bytes(b"previous successful build")
        self.env["FAIL_TEST"] = "1"
        failed, _ = self.run_steps()
        self.assertEqual(failed, "Install the bottle and open the app")
        self.assertEqual(asset.read_bytes(), b"previous successful build")
        self.assertEqual(self.git("rev-parse", "master", cwd=self.remote), self.initial_head)

    def test_older_release_does_not_downgrade_formula(self):
        self.initial_commit("0.8.0")
        self.assertIsNone(self.run_steps())
        self.assertEqual(self.env["UPDATE_FORMULA"], "false")
        self.assertEqual(self.git("rev-parse", "master", cwd=self.remote), self.initial_head)
        self.assertTrue((self.root / "published-asset").exists())

    def test_newer_release_updates_formula(self):
        self.initial_commit("0.6.3")
        self.assertIsNone(self.run_steps())
        self.assertEqual(self.env["UPDATE_FORMULA"], "true")
        self.assertNotEqual(self.git("rev-parse", "master", cwd=self.remote), self.initial_head)

    def test_pull_request_does_not_publish(self):
        self.initial_commit()
        self.assertIsNone(self.run_steps(release=False))
        self.assertIn(["brew", "test", "nthloop/objektiv/objektiv"], self.calls())
        self.assertFalse(any(c[0] == "gh" for c in self.calls()))
        self.assertEqual(self.git("rev-parse", "master", cwd=self.remote), self.initial_head)

    def test_unrelated_branch_advance_is_preserved(self):
        self.initial_commit()
        def advance():
            other = self.root / "other"
            self.git("clone", str(self.remote), str(other))
            self.git("config", "user.email", "test@example.invalid", cwd=other)
            self.git("config", "user.name", "Concurrent change", cwd=other)
            (other / "README.md").write_text("Concurrent documentation change\n")
            self.git("add", ".", cwd=other)
            self.git("commit", "-m", "Documentation", cwd=other)
            self.git("push", cwd=other)
        self.assertIsNone(self.run_steps(before_update=advance))
        self.assertEqual((self.repo / "README.md").read_text(), "Concurrent documentation change\n")
        self.assertEqual(self.git("rev-list", "--count", "master", cwd=self.remote), "3")

    def test_concurrent_formula_update_is_not_overwritten(self):
        self.initial_commit("0.6.3")
        def advance():
            other = self.root / "other"
            self.git("clone", str(self.remote), str(other))
            self.git("config", "user.email", "test@example.invalid", cwd=other)
            self.git("config", "user.name", "Concurrent release", cwd=other)
            formula = other / "HomebrewFormula/objektiv.rb"
            formula.write_text(formula.read_text().replace("v0.6.3.tar.gz", "v0.9.0.tar.gz"))
            self.git("add", ".", cwd=other)
            self.git("commit", "-m", "Newer release", cwd=other)
            self.git("push", cwd=other)
        failed, _ = self.run_steps(before_update=advance)
        self.assertEqual(failed, "Update the formula")
        published_formula = self.git("show", "master:HomebrewFormula/objektiv.rb", cwd=self.remote)
        self.assertIn("v0.9.0.tar.gz", published_formula)
        self.assertEqual(self.git("rev-list", "--count", "master", cwd=self.remote), "2")


if __name__ == "__main__":
    unittest.main()
