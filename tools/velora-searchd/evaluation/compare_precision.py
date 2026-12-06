#!/usr/bin/env python3
"""Offline comparison on synthetic queries; never modifies installed models.
Run with the Lens venv + onnx available. Generates a candidate only; promotion
requires the recorded CPU/quality thresholds and all navigation scenarios.
"""

import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import statistics
import shutil
import subprocess


def metrics(rows):
    """Summarize retrieval quality and latency for queries run against a populated index."""
    rows = [row for row in rows if row["phase"] == "indexed"]
    relevant = [row for row in rows if row["expected"] is not None]
    times = sorted(row["ms"] for row in rows)
    return {
        "recall5": sum(row["expected"] in row["found"][:5] for row in relevant)
        / len(relevant),
        "ndcg10": sum(
            1 / math.log2(row["found"].index(row["expected"]) + 2)
            if row["expected"] in row["found"][:10]
            else 0
            for row in relevant
        )
        / len(relevant),
        "p50_ms": statistics.median(times),
        "p95_ms": times[math.ceil(len(times) * 0.95) - 1],
        "scenarios_passed": all(row["pass"] for row in rows),
        "queries": len(rows),
    }


def main():
    """Compare FP32 and INT8 on the same fixtures and save the per-run measurements and acceptance decision."""
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--test-binary", type=Path, required=True)
    parser.add_argument("--repeat", type=int, default=3)
    args = parser.parse_args()
    from onnxruntime.quantization import quantize_dynamic, QuantType

    args.output.mkdir(parents=True, exist_ok=True)
    results = {}
    for precision in ["fp32", "int8"]:
        data = args.output / precision / "velora-lens"
        models = data / "models"
        models.mkdir(parents=True, exist_ok=True)
        manifest = json.loads((args.source / "models/manifest.json").read_text())
        for name in manifest["files"]:
            source = (args.source / "models" / name).resolve()
            target = models / name
            if target.is_symlink():
                target.unlink()
            if target.exists():
                continue
            # Only the two text graphs change between precision trials.
            if precision == "int8" and name in ["e5-text.onnx", "reranker.onnx"]:
                quantize_dynamic(
                    source,
                    target,
                    per_channel=True,
                    weight_type=QuantType.QInt8,
                    op_types_to_quantize=["MatMul"],
                )
            else:
                try:
                    os.link(source, target)
                except OSError:
                    shutil.copy2(source, target)
        for name in manifest["files"]:
            with (models / name).open("rb") as f:
                manifest["files"][name] = hashlib.file_digest(f, "sha256").hexdigest()
        manifest["precision"] = precision
        manifest["embedding_revision"] = (
            str(manifest.get("embedding_revision", "")) + "-eval-" + precision
        )
        (models / "manifest.json").write_text(json.dumps(manifest))
        venv = data / "venv"
        if not venv.exists():
            venv.symlink_to((args.source / "venv").resolve(), target_is_directory=True)
        runs = []
        for run_index in range(args.repeat):
            report = args.output / f"{precision}-{run_index}.json"
            env = {
                **os.environ,
                "XDG_DATA_HOME": str(data.parent.resolve()),
                "VELORA_LENS_EVAL_REPORT": str(report.resolve()),
                "VELORA_LENS_PYTHON": str((args.source / "venv/bin/python").absolute()),
            }
            with (args.output / f"{precision}-{run_index}.log").open("w") as log:
                subprocess.run(
                    [str(args.test_binary.resolve()), "--ignored", "--nocapture"],
                    env=env,
                    stdout=log,
                    stderr=subprocess.STDOUT,
                )
            if not report.exists():
                raise RuntimeError(
                    "Evaluation did not produce a report; inspect the log"
                )
            rows = json.loads(report.read_text())
            if any(r.get("problem") for r in rows):
                raise RuntimeError(
                    "Model was unavailable: timing comparison is invalid; inspect logs"
                )
            runs.append(metrics(rows))
        results[precision] = {
            k: all(r[k] for r in runs)
            if isinstance(runs[0][k], bool)
            else statistics.median(r[k] for r in runs)
            for k in runs[0]
        }
        results[precision]["runs"] = runs
    baseline, candidate = results["fp32"], results["int8"]
    results["accept_int8"] = (
        baseline["scenarios_passed"]
        and candidate["scenarios_passed"]
        and candidate["p95_ms"] <= baseline["p95_ms"] * 0.8
        and candidate["recall5"] >= baseline["recall5"] - 0.01
        and candidate["ndcg10"] >= baseline["ndcg10"] - 0.01
    )
    results["note"] = (
        "CPUExecutionProvider only. New index for every run; cold model startup included. No battery energy claim."
    )
    (args.output / "comparison.json").write_text(json.dumps(results, indent=2) + "\n")
    print(json.dumps(results, indent=2))


if __name__ == "__main__":
    main()
