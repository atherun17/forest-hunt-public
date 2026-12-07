"""Measure wardstone destruction on ten independent normal playthroughs."""

import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
from statistics import median

from run_all import PROJECT, ROOT, TESTS, isolated_env, run_process

SEEDS = (1911, 2539, 3209, 4001, 4861, 5743, 6361, 7213, 8089, 8923)


def clock(seconds):
    minutes, seconds = divmod(seconds, 60)
    return f"{int(minutes)}:{seconds:06.3f}"


def measure(godot, output, seed):
    trial = output / str(seed)
    trial.mkdir()
    log = trial / "run.log"
    command = [
        godot, "--headless", "--path", PROJECT,
        "--script", TESTS / "m1_continuous_pilot.gd", "--", f"--seed={seed}",
    ]
    reason = run_process(command, ROOT, isolated_env(trial / "save"), log, 2400)
    rows = [
        json.loads(line.removeprefix("TRIAL "))
        for line in log.read_text(encoding="utf-8", errors="replace").splitlines()
        if line.startswith("TRIAL ")
    ]
    result = rows[-1] if rows else {"seed": seed, "status": "incomplete"}
    if reason:
        result["error"] = reason
    print(f"{seed}: {result}", flush=True)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--jobs", type=int, default=4)
    args = parser.parse_args()
    output = args.output.resolve()
    output.mkdir(parents=True)
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        results = list(pool.map(lambda seed: measure(args.godot.resolve(), output, seed), SEEDS))
    destroyed = [
        row for row in results
        if row["status"] == "destroyed" and row["wardstone_hp"] == 0 and "error" not in row
    ]
    summary = {"trials": results, "destroyed_count": len(destroyed)}
    if len(destroyed) == len(SEEDS):
        summary["medians"] = {
            key: median(row[key] for row in destroyed)
            for key in ("day", "elapsed", "local_seconds")
        }
    (output / "results.json").write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    table = [
        "| 시드 | 결과 | 며칠째 | 구간 | 그날 시각 | 누적 시간 |",
        "|---:|---|---:|---|---:|---:|",
    ]
    phases = {"day": "낮", "night": "밤", "dawn": "새벽"}
    for row in results:
        if row in destroyed:
            table.append(f"| {row['seed']} | 결계석 파괴 | {row['day']} | {phases[row['phase']]} | "
                         f"{clock(row['local_seconds'])} | {clock(row['elapsed'])} |")
        else:
            table.append(f"| {row['seed']} | 미완료 | — | — | — | — |")
    if "medians" in summary:
        medians = summary["medians"]
        table.append(f"| **중앙값** | | **{medians['day']:g}** | | **{clock(medians['local_seconds'])}** | "
                     f"**{clock(medians['elapsed'])}** |")
    (output / "table.md").write_text("\n".join(table) + "\n", encoding="utf-8")
    return int(len(destroyed) != len(SEEDS))


if __name__ == "__main__":
    raise SystemExit(main())
