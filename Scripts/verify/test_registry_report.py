import importlib.util
import json
import shutil
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("registry-report.py").resolve()
SPEC = importlib.util.spec_from_file_location("registry_report", SCRIPT)
registry_report = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(registry_report)

SYNTHETIC = {
    "schemaVersion": 1,
    "controls": [
        {
            "id": "synthetic.play",
            "label": "Synthetic | play",
            "area": "synthetic",
            "surface": "menu",
            "priority": "P0",
            "status": "active",
            "proof": {"file": "Tests/Synthetic.swift", "test": "plays", "asserts": "effect", "tier": "U"},
        },
        {
            "id": "synthetic.gap",
            "label": "Synthetic <gap>",
            "area": "synthetic",
            "surface": "page",
            "priority": "P2",
            "status": "known-gap",
            "gapReason": "synthetic reason",
            "targetItem": "T7",
            "waiverUntil": "2027-03-31",
        },
        {
            "id": "synthetic.gone",
            "label": "Synthetic gone",
            "area": "other",
            "surface": "page",
            "priority": "P3",
            "status": "deprecated",
            "decision": "synthetic decision",
            "removed": {"text": "x", "adr": "docs/adr/synthetic.md"},
        },
    ],
}


class RegistryReportTests(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="kaset-registry-report-"))
        self.addCleanup(shutil.rmtree, self.tmp, True)

    def test_build_counts_statuses_and_the_priority_matrix(self):
        report = registry_report.build(SYNTHETIC)
        self.assertEqual(report["total"], 3)
        self.assertEqual(report["byStatus"], {"active": 1, "known-gap": 1, "deprecated": 1})
        self.assertEqual(report["activeWithEffectProof"], 1)
        self.assertEqual(report["matrix"]["P0"]["active"], 1)
        self.assertEqual(report["matrix"]["P2"]["known-gap"], 1)
        self.assertEqual([r["id"] for r in report["rows"]], ["synthetic.play", "synthetic.gap", "synthetic.gone"])
        self.assertEqual(report["rows"][0]["evidence"], "effect (U): Tests/Synthetic.swift::plays")
        self.assertEqual(report["rows"][1]["target"], "T7 by 2027-03-31")
        self.assertEqual(report["rows"][2]["target"], "docs/adr/synthetic.md")

    def test_main_writes_markdown_json_and_escaped_html(self):
        registry = self.tmp / "controls.json"
        registry.write_text(json.dumps(SYNTHETIC))
        out = self.tmp / "report"
        self.assertEqual(registry_report.main(["--registry", str(registry), "--out", str(out)]), 0)
        markdown = (out / "registry.md").read_text()
        self.assertIn("Synthetic \\| play", markdown)
        self.assertIn("| P0 | 1 | 0 | 0 |", markdown)
        page = (out / "registry.html").read_text()
        self.assertTrue(page.startswith("<!DOCTYPE html>"))
        self.assertIn("Synthetic &lt;gap&gt;", page)
        self.assertEqual(json.loads((out / "registry.json").read_text())["total"], 3)

    def test_the_real_registry_renders(self):
        out = self.tmp / "real"
        self.assertEqual(registry_report.main(["--out", str(out)]), 0)
        report = json.loads((out / "registry.json").read_text())
        self.assertGreater(report["total"], 1000)
        self.assertGreater(report["matrix"]["P0"]["active"] + report["matrix"]["P1"]["active"], 0)


if __name__ == "__main__":
    unittest.main()
