#!/usr/bin/env python3
"""Stage-3 calibration scaffold: collect real-image metrics into metrics.csv.

Default mode analyzes `fixtures/raw/*.jpg` with the real Dart pipeline via
`tools/metrics/analyze_batch.dart` (pure Dart, no Python runtime in the APK),
then reads the DATA JSON artifacts. `--from-batch DIR` reads an existing batch
tree instead (highest revision per RAW is used). The script never uses the
network and only writes under tools/metrics/out/.
"""
from __future__ import annotations

import argparse
import csv
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
OUT_DIR = REPO_ROOT / "tools" / "metrics" / "out"
METRICS_CSV = OUT_DIR / "metrics.csv"
BATCH_DIR = OUT_DIR / "batch"
COLUMNS = [
    "file",
    "lane_count",
    "band_count",
    "marker_lane",
    "anchors_matched",
    "r2",
    "curve_a",
    "curve_b",
    "overall_status",
    "front_source",
    "gate_status",
    "score",
]


def find_dart() -> str:
    candidates: list[str] = []
    flutter_root = os.environ.get("FLUTTER_ROOT")
    if flutter_root:
        exe = "dart.exe" if os.name == "nt" else "dart"
        candidates.append(
            str(Path(flutter_root) / "bin" / "cache" / "dart-sdk" / "bin" / exe)
        )
    for name in ("dart", "dart.bat"):
        found = shutil.which(name)
        if found:
            candidates.append(found)
    for candidate in candidates:
        if Path(candidate).exists():
            return candidate
    raise SystemExit("dart executable not found (set FLUTTER_ROOT or PATH)")


def run_dart_batch(raw_dir: Path, batch_dir: Path) -> None:
    dart = find_dart()
    cmd = [
        dart,
        "run",
        str(REPO_ROOT / "tools" / "metrics" / "analyze_batch.dart"),
        "--raw-dir",
        str(raw_dir),
        "--out",
        str(batch_dir),
    ]
    env = os.environ.copy()
    subprocess.run(cmd, cwd=str(REPO_ROOT), check=True, env=env)


def _empty(value: object) -> str:
    return "" if value is None else str(value)


def read_rows(batch_root: Path) -> list[dict[str, str]]:
    latest: dict[str, tuple[int, Path, dict]] = {}
    for path in sorted(batch_root.rglob("DATA_*.json")):
        if path.parent.name != "data":
            continue
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            continue
        raw = data.get("raw_image") or {}
        file_name = raw.get("file_name") or data.get("raw_file") or path.name
        revision = int(data.get("revision") or 0)
        if file_name not in latest or revision > latest[file_name][0]:
            latest[file_name] = (revision, path, data)

    rows: list[dict[str, str]] = []
    for file_name in sorted(latest):
        _, _, data = latest[file_name]
        cal = data.get("calibration") or {}
        quality = data.get("quality") or {}
        lanes = data.get("lanes") or []
        bands = data.get("bands") or []
        markers = [
            str(lane.get("index"))
            for lane in lanes
            if lane.get("role") == "marker"
        ]
        fronts = sorted(
            {
                lane.get("front_source")
                for lane in lanes
                if lane.get("front_source") is not None
            }
        )
        anchors = cal.get("n_points")
        if anchors is None:
            anchors = sum(
                1
                for band in bands
                if band.get("marker_known_size") is not None
                or band.get("marker_value_bp") is not None
                or band.get("marker_value_kda") is not None
            )
        rows.append(
            {
                "file": _empty(file_name),
                "lane_count": _empty(data.get("lane_count") or len(lanes)),
                "band_count": _empty(len(bands)),
                "marker_lane": ";".join(markers),
                "anchors_matched": _empty(anchors),
                "r2": _empty(cal.get("r2")),
                "curve_a": _empty(cal.get("a")),
                "curve_b": _empty(cal.get("b")),
                "overall_status": _empty(data.get("overall_status")),
                "front_source": ";".join(fronts),
                "gate_status": _empty(quality.get("gate_status")),
                "score": _empty(quality.get("score")),
            }
        )
    return rows


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--from-batch",
        type=Path,
        default=None,
        help="read existing DATA JSON artifacts instead of running the Dart batch",
    )
    parser.add_argument(
        "--raw-dir",
        type=Path,
        default=REPO_ROOT / "fixtures" / "raw",
        help="raw fixture directory for the default batch analysis",
    )
    args = parser.parse_args()
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    if args.from_batch is not None:
        batch_root = args.from_batch.resolve()
        if not batch_root.exists():
            raise SystemExit(f"batch directory not found: {batch_root}")
    else:
        batch_root = BATCH_DIR
        run_dart_batch(args.raw_dir.resolve(), BATCH_DIR)
    rows = read_rows(batch_root)
    if not rows:
        raise SystemExit(f"no DATA JSON artifacts found under {batch_root}")
    with METRICS_CSV.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(
            handle, fieldnames=COLUMNS, lineterminator="\n", extrasaction="raise"
        )
        writer.writeheader()
        writer.writerows(rows)
    print(f"wrote {METRICS_CSV} ({len(rows)} rows)")
    for row in rows:
        print(",".join(row[column] for column in COLUMNS))
    return 0


if __name__ == "__main__":
    sys.exit(main())
