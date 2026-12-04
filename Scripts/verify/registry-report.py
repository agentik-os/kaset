#!/usr/bin/env python3
"""Render the control registry as a matrix: Markdown, JSON and HTML under .build/control-report/."""

import argparse
import collections
import html
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_REGISTRY = ROOT / "Tests" / "ControlRegistry" / "controls.json"
DEFAULT_OUT = ROOT / ".build" / "control-report"
STATUSES = ["active", "known-gap", "deprecated"]
PRIORITIES = ["P0", "P1", "P2", "P3"]
COLUMNS = ["id", "label", "area", "surface", "priority", "status", "evidence", "target"]


def evidence(control):
    proof = control.get("proof")
    if control["status"] == "known-gap":
        return control.get("gapReason", "")
    if control["status"] == "deprecated":
        return control.get("decision", "")
    if proof:
        return f"{proof['asserts']} ({proof['tier']}): {proof['file']}::{proof['test']}"
    return ""


def target(control):
    if control["status"] == "known-gap":
        return f"{control.get('targetItem', '')} by {control.get('waiverUntil', '')}"
    if control["status"] == "deprecated":
        removed = control.get("removed") or {}
        return removed.get("adr", "")
    return ""


def build(registry):
    controls = registry["controls"]
    rows = [
        {
            "id": c["id"],
            "label": c["label"],
            "area": c["area"],
            "surface": c["surface"],
            "priority": c["priority"],
            "status": c["status"],
            "evidence": evidence(c),
            "target": target(c),
        }
        for c in controls
    ]
    rows.sort(key=lambda r: (PRIORITIES.index(r["priority"]) if r["priority"] in PRIORITIES else 9, r["area"], r["id"]))
    by_status = collections.Counter(c["status"] for c in controls)
    matrix = {
        p: {s: sum(1 for c in controls if c["priority"] == p and c["status"] == s) for s in STATUSES} for p in PRIORITIES
    }
    effect = sum(1 for c in controls if c["status"] == "active" and (c.get("proof") or {}).get("asserts") == "effect")
    areas = collections.Counter(c["area"] for c in controls)
    return {
        "total": len(controls),
        "byStatus": {s: by_status.get(s, 0) for s in STATUSES},
        "activeWithEffectProof": effect,
        "matrix": matrix,
        "areas": dict(sorted(areas.items())),
        "rows": rows,
    }


def markdown_cell(text):
    return str(text).replace("|", "\\|").replace("\n", " ")


def render_markdown(report):
    lines = ["# Control registry report", ""]
    lines.append(
        f"{report['total']} controls: {report['byStatus']['active']} active "
        f"({report['activeWithEffectProof']} with an effect proof), {report['byStatus']['known-gap']} known gaps, "
        f"{report['byStatus']['deprecated']} deprecated."
    )
    lines += ["", "| Priority | " + " | ".join(STATUSES) + " |", "|---" * (len(STATUSES) + 1) + "|"]
    for priority, counts in report["matrix"].items():
        lines.append(f"| {priority} | " + " | ".join(str(counts[s]) for s in STATUSES) + " |")
    lines += ["", "| " + " | ".join(COLUMNS) + " |", "|---" * len(COLUMNS) + "|"]
    for row in report["rows"]:
        lines.append("| " + " | ".join(markdown_cell(row[c]) for c in COLUMNS) + " |")
    return "\n".join(lines) + "\n"


def render_html(report):
    def cell(text, tag="td"):
        return f"<{tag}>{html.escape(str(text))}</{tag}>"

    summary = html.escape(render_markdown(report).splitlines()[2])
    matrix = "".join(
        "<tr>" + cell(p) + "".join(cell(counts[s]) for s in STATUSES) + "</tr>" for p, counts in report["matrix"].items()
    )
    rows = "".join(
        f'<tr class="{html.escape(r["status"])}">' + "".join(cell(r[c]) for c in COLUMNS) + "</tr>" for r in report["rows"]
    )
    return (
        "<!DOCTYPE html>\n<html lang=\"en\"><head><meta charset=\"utf-8\"><title>Control registry report</title>"
        "<style>body{font:13px -apple-system,sans-serif;margin:24px}table{border-collapse:collapse;margin:12px 0}"
        "td,th{border:1px solid #ccc;padding:3px 6px;text-align:left;vertical-align:top}"
        "tr.known-gap{background:#fff6e0}tr.deprecated{color:#888}</style></head><body>"
        f"<h1>Control registry report</h1><p>{summary}</p>"
        "<table><tr>" + cell("Priority", "th") + "".join(cell(s, "th") for s in STATUSES) + f"</tr>{matrix}</table>"
        "<table><tr>" + "".join(cell(c, "th") for c in COLUMNS) + f"</tr>{rows}</table></body></html>\n"
    )


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--registry", type=Path, default=DEFAULT_REGISTRY)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT)
    args = parser.parse_args(argv)
    report = build(json.loads(args.registry.read_text(encoding="utf-8")))
    args.out.mkdir(parents=True, exist_ok=True)
    (args.out / "registry.json").write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    (args.out / "registry.md").write_text(render_markdown(report), encoding="utf-8")
    (args.out / "registry.html").write_text(render_html(report), encoding="utf-8")
    print(f"Wrote {args.out}/registry.md, registry.json and registry.html ({report['total']} controls).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
