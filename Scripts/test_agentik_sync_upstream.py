from pathlib import Path
import subprocess
import unittest


SCRIPT = Path(__file__).with_name("agentik-sync-upstream.sh").resolve()


def run(*args):
    return subprocess.run(["bash", str(SCRIPT), *args], capture_output=True, text=True, check=False)


class SyncUpstreamDefaultsTests(unittest.TestCase):
    def config(self, *args):
        result = run("--print-config", *args)
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout.strip()

    def test_defaults_push_nothing_and_install_nothing(self):
        self.assertEqual(self.config(), "push=0 install=0 install_now=0 dry_run=0")

    def test_push_and_install_need_explicit_flags(self):
        self.assertEqual(self.config("--push"), "push=1 install=0 install_now=0 dry_run=0")
        self.assertEqual(self.config("--install"), "push=0 install=1 install_now=0 dry_run=0")
        self.assertEqual(self.config("--install-now"), "push=0 install=1 install_now=1 dry_run=0")

    def test_later_flags_win(self):
        self.assertEqual(self.config("--push", "--no-push"), "push=0 install=0 install_now=0 dry_run=0")
        self.assertEqual(self.config("--install-now", "--no-install"), "push=0 install=0 install_now=0 dry_run=0")

    def test_dry_run_flag(self):
        self.assertEqual(self.config("--dry-run"), "push=0 install=0 install_now=0 dry_run=1")

    def test_unknown_option_is_rejected(self):
        result = run("--install-everything")
        self.assertEqual(result.returncode, 2)
        self.assertIn("Unknown option", result.stderr)

    def test_help_names_the_safe_defaults(self):
        result = run("--help")
        self.assertEqual(result.returncode, 0)
        self.assertIn("By default it pushes nothing and installs nothing", result.stdout)


if __name__ == "__main__":
    unittest.main()
