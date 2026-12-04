from pathlib import Path
import os
import shutil
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).with_name("agentik-sync-upstream.sh").resolve()
LOCK_SCRIPT = Path(__file__).with_name("agentik-writer-lock.sh").resolve()


def run(*args):
    return subprocess.run(["bash", str(SCRIPT), *args], capture_output=True, text=True, check=False)


def git(cwd, *args):
    return subprocess.run(["git", "-C", str(cwd), *args], capture_output=True, text=True, check=True).stdout


class SyncUpstreamDefaultsTests(unittest.TestCase):
    def config(self, *args):
        result = run("--print-config", *args)
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout.strip()

    def test_defaults_merge_nothing_push_nothing_and_install_nothing(self):
        self.assertEqual(self.config(), "merge=0 push=0 install=0 install_now=0 dry_run=0")

    def test_merge_push_and_install_need_explicit_flags(self):
        self.assertEqual(self.config("--merge"), "merge=1 push=0 install=0 install_now=0 dry_run=0")
        self.assertEqual(self.config("--push"), "merge=0 push=1 install=0 install_now=0 dry_run=0")
        self.assertEqual(self.config("--install"), "merge=0 push=0 install=1 install_now=0 dry_run=0")
        self.assertEqual(self.config("--install-now"), "merge=0 push=0 install=1 install_now=1 dry_run=0")

    def test_later_flags_win(self):
        self.assertEqual(self.config("--push", "--no-push"), "merge=0 push=0 install=0 install_now=0 dry_run=0")
        self.assertEqual(
            self.config("--install-now", "--no-install"), "merge=0 push=0 install=0 install_now=0 dry_run=0"
        )

    def test_unknown_option_is_rejected(self):
        result = run("--install-everything")
        self.assertEqual(result.returncode, 2)
        self.assertIn("Unknown option", result.stderr)

    def test_help_names_the_freeze(self):
        result = run("--help")
        self.assertEqual(result.returncode, 0)
        self.assertIn("Frozen until plan item E4", result.stdout)


class SyncUpstreamTempRepoTests(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="kaset-sync-test-"))
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.origin = self.tmp / "origin.git"
        self.upstream = self.tmp / "upstream.git"
        seed = self.tmp / "seed"
        self.repo = self.tmp / "repo"
        git(self.tmp, "init", "-q", "-b", "main", str(seed))
        git(seed, "config", "user.email", "synthetic@example.invalid")
        git(seed, "config", "user.name", "Synthetic")
        (seed / "README").write_text("synthetic fixture\n")
        git(seed, "add", "README")
        git(seed, "commit", "-q", "-m", "synthetic base")
        git(self.tmp, "clone", "-q", "--bare", str(seed), str(self.origin))
        (seed / "UPSTREAM").write_text("synthetic upstream change\n")
        git(seed, "add", "UPSTREAM")
        git(seed, "commit", "-q", "-m", "synthetic upstream commit")
        git(self.tmp, "clone", "-q", "--bare", str(seed), str(self.upstream))
        git(self.tmp, "clone", "-q", str(self.origin), str(self.repo))
        git(self.repo, "checkout", "-q", "-b", "feature")
        (self.repo / "Scripts").mkdir()
        shutil.copy(SCRIPT, self.repo / "Scripts" / SCRIPT.name)
        shutil.copy(LOCK_SCRIPT, self.repo / "Scripts" / LOCK_SCRIPT.name)
        git(self.repo, "config", "user.email", "synthetic@example.invalid")
        git(self.repo, "config", "user.name", "Synthetic")
        git(self.repo, "add", "Scripts")
        git(self.repo, "commit", "-q", "-m", "synthetic script copy")

    def snapshot(self):
        return {
            "head": git(self.repo, "rev-parse", "HEAD"),
            "branch": git(self.repo, "rev-parse", "--abbrev-ref", "HEAD"),
            "refs": git(self.repo, "for-each-ref", "--format=%(refname) %(objectname)"),
            "remotes": git(self.repo, "remote", "-v"),
            "status": git(self.repo, "status", "--porcelain", "--untracked-files=all"),
            "fetch_head": (self.repo / ".git" / "FETCH_HEAD").exists(),
        }

    def run_copy(self, *args, **env):
        environment = {**os.environ, "KASET_SYNC_QUIET": "1", "KASET_UPSTREAM_URL": str(self.upstream)}
        environment.pop("KASET_WRITER_SESSION", None)
        environment["KASET_WRITER_LOCK"] = str(self.tmp / "no-such.lock")
        environment.update(env)
        return subprocess.run(
            ["bash", str(self.repo / "Scripts" / SCRIPT.name), *args],
            capture_output=True,
            text=True,
            check=False,
            env=environment,
        )

    def test_no_arguments_changes_nothing(self):
        before = self.snapshot()
        result = self.run_copy()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("frozen until E4", result.stdout)
        self.assertEqual(before, self.snapshot())

    def test_dry_run_changes_nothing_and_reports_the_count(self):
        before = self.snapshot()
        result = self.run_copy("--dry-run")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("Dry run: 1 official commit(s)", result.stdout)
        self.assertEqual(before, self.snapshot())

    def test_merge_without_the_writer_lock_is_refused(self):
        before = self.snapshot()
        result = self.run_copy("--merge")
        self.assertEqual(result.returncode, 1)
        self.assertIn("No writer lock", result.stdout)
        self.assertEqual(before, self.snapshot())

    def test_merge_with_another_sessions_lock_is_refused(self):
        lock = self.tmp / "writer.lock"
        lock.write_text("synthetic-lead-session\n")
        before = self.snapshot()
        result = self.run_copy("--merge", KASET_WRITER_LOCK=str(lock), KASET_WRITER_SESSION="synthetic-other")
        self.assertEqual(result.returncode, 1)
        self.assertIn("belongs to 'synthetic-lead-session'", result.stdout)
        self.assertEqual(before, self.snapshot())

    def test_merge_without_the_lock_script_is_refused(self):
        (self.repo / "Scripts" / LOCK_SCRIPT.name).unlink()
        lock = self.tmp / "writer.lock"
        lock.write_text("synthetic-lead-session\n")
        result = self.run_copy("--merge", KASET_WRITER_LOCK=str(lock), KASET_WRITER_SESSION="synthetic-lead-session")
        self.assertEqual(result.returncode, 1)
        self.assertIn("agentik-writer-lock.sh is missing", result.stdout)


if __name__ == "__main__":
    unittest.main()
