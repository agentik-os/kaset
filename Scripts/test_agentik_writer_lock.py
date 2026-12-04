from pathlib import Path
import os
import shutil
import subprocess
import tempfile
import time
import unittest


SCRIPT = Path(__file__).with_name("agentik-writer-lock.sh").resolve()


class WriterLockTests(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="kaset-writer-lock-test-"))
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.lock = self.tmp / "nested" / "kaset-writer.lock"

    def run_lock(self, *args, session=None, **env):
        environment = {**os.environ, "KASET_WRITER_LOCK": str(self.lock)}
        environment.pop("KASET_WRITER_SESSION", None)
        environment.pop("KASET_WRITER_LOCK_STALE_HOURS", None)
        if session is not None:
            environment["KASET_WRITER_SESSION"] = session
        environment.update(env)
        return subprocess.run(["bash", str(SCRIPT), *args], capture_output=True, text=True, check=False, env=environment)

    def write_lock(self, owner, age_hours):
        self.lock.parent.mkdir(parents=True, exist_ok=True)
        acquired = int(time.time() - age_hours * 3600)
        self.lock.write_text(f"{owner}\nacquired={acquired}\nhost=synthetic\npid=1\n")

    def test_acquire_writes_the_session_id_on_the_first_line(self):
        result = self.run_lock("acquire", session="synthetic-lead")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        lines = self.lock.read_text().splitlines()
        self.assertEqual(lines[0], "synthetic-lead")
        self.assertTrue(lines[1].startswith("acquired="))

    def test_session_flag_overrides_the_environment(self):
        result = self.run_lock("acquire", "--session", "synthetic-flag", session="synthetic-env")
        self.assertEqual(result.returncode, 0)
        self.assertEqual(self.lock.read_text().splitlines()[0], "synthetic-flag")

    def test_second_session_is_refused_and_told_the_owner(self):
        self.run_lock("acquire", session="synthetic-lead")
        result = self.run_lock("acquire", session="synthetic-other")
        self.assertEqual(result.returncode, 3)
        self.assertIn("held by 'synthetic-lead'", result.stdout)
        self.assertEqual(self.lock.read_text().splitlines()[0], "synthetic-lead")

    def test_force_does_not_override_a_fresh_lock(self):
        self.write_lock("synthetic-lead", age_hours=1)
        result = self.run_lock("acquire", "--force", session="synthetic-other")
        self.assertEqual(result.returncode, 3)
        self.assertIn("only overrides a lock older than 12h", result.stdout)
        self.assertEqual(self.lock.read_text().splitlines()[0], "synthetic-lead")

    def test_stale_lock_needs_force(self):
        self.write_lock("synthetic-lead", age_hours=13)
        result = self.run_lock("acquire", session="synthetic-other")
        self.assertEqual(result.returncode, 3)
        self.assertIn("is stale; rerun with --force", result.stdout)
        self.assertEqual(self.lock.read_text().splitlines()[0], "synthetic-lead")

    def test_stale_lock_is_taken_over_with_force(self):
        self.write_lock("synthetic-lead", age_hours=13)
        result = self.run_lock("acquire", "--force", session="synthetic-other")
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn("Stale writer lock held by 'synthetic-lead'", result.stdout)
        self.assertEqual(self.lock.read_text().splitlines()[0], "synthetic-other")

    def test_stale_threshold_is_configurable(self):
        self.write_lock("synthetic-lead", age_hours=2)
        result = self.run_lock("acquire", "--force", session="synthetic-other", KASET_WRITER_LOCK_STALE_HOURS="1")
        self.assertEqual(result.returncode, 0, result.stdout)

    def test_holder_refreshes_its_own_lock(self):
        self.write_lock("synthetic-lead", age_hours=13)
        result = self.run_lock("acquire", session="synthetic-lead")
        self.assertEqual(result.returncode, 0)
        status = self.run_lock("status")
        self.assertNotIn("stale", status.stdout)

    def test_only_the_holder_releases(self):
        self.run_lock("acquire", session="synthetic-lead")
        refused = self.run_lock("release", session="synthetic-other")
        self.assertEqual(refused.returncode, 3)
        self.assertTrue(self.lock.exists())
        released = self.run_lock("release", session="synthetic-lead")
        self.assertEqual(released.returncode, 0)
        self.assertFalse(self.lock.exists())

    def test_force_release_only_removes_a_stale_lock(self):
        self.write_lock("synthetic-lead", age_hours=1)
        self.assertEqual(self.run_lock("release", "--force", session="synthetic-other").returncode, 3)
        self.write_lock("synthetic-lead", age_hours=20)
        self.assertEqual(self.run_lock("release", "--force", session="synthetic-other").returncode, 0)
        self.assertFalse(self.lock.exists())

    def test_status_reports_free_held_and_stale(self):
        self.assertIn("free", self.run_lock("status").stdout)
        self.write_lock("synthetic-lead", age_hours=1)
        held = self.run_lock("status")
        self.assertIn("held by 'synthetic-lead'", held.stdout)
        self.assertNotIn("stale", held.stdout)
        self.write_lock("synthetic-lead", age_hours=30)
        self.assertIn("stale", self.run_lock("status").stdout)

    def test_check_exit_codes(self):
        self.assertEqual(self.run_lock("check", session="synthetic-lead").returncode, 4)
        self.write_lock("synthetic-lead", age_hours=1)
        self.assertEqual(self.run_lock("check", session="synthetic-lead").returncode, 0)
        other = self.run_lock("check", session="synthetic-other")
        self.assertEqual(other.returncode, 3)
        self.assertIn("belongs to 'synthetic-lead', not this session ('synthetic-other')", other.stdout)

    def test_usage_errors(self):
        self.assertEqual(self.run_lock().returncode, 2)
        self.assertEqual(self.run_lock("acquire").returncode, 2)
        self.assertEqual(self.run_lock("acquire", session="bad id").returncode, 2)
        self.assertEqual(self.run_lock("acquire", "release", session="synthetic-lead").returncode, 2)
        self.assertEqual(self.run_lock("unlock", session="synthetic-lead").returncode, 2)

    def test_concurrent_acquires_have_one_winner(self):
        procs = [
            subprocess.Popen(
                ["bash", str(SCRIPT), "acquire"],
                env={**os.environ, "KASET_WRITER_LOCK": str(self.lock), "KASET_WRITER_SESSION": f"synthetic-{n}"},
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
            )
            for n in range(6)
        ]
        codes = [p.wait() for p in procs]
        for p in procs:
            p.stdout.close()
            p.stderr.close()
        self.assertEqual(codes.count(0), 1, codes)
        self.assertEqual(sorted(set(codes)), [0, 3])


if __name__ == "__main__":
    unittest.main()
