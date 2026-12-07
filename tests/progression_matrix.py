"""Run the progression-v1 paired seed matrix using the production combat loop."""
import argparse
import csv
import json
import os
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import subprocess
import tempfile

GAME = Path(__file__).resolve().parents[1]
FIELDS = [
    "seed", "meta", "death_or_clear_t", "mini_kill_dt", "part1_t", "part2_t",
    "phase2_t", "boss_kill_t", "kills", "level_at_480", "gold_banked", "rare_banked",
    "damage_received", "outcome", "boss_damage", "boss_seconds", "boss_dps", "swings_after_first_card",
]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", type=Path, required=True)
    parser.add_argument("--jobs", type=int, default=3)
    parser.add_argument("--output", type=Path, default=GAME / "qa/balance/meta_runs.csv")
    args = parser.parse_args()
    executable = str(args.godot.resolve())
    presets = ("M0", "M1", "M3", "M5", "M10")
    pairs = [(name, seed) for name in presets for seed in range(1911, 1931)]
    with tempfile.TemporaryDirectory(prefix="godot-progression-profiles-") as scratch:
        def run(pair):
            name, seed = pair
            result = Path(scratch) / f"{name}-{seed}.json"
            command = [executable, "--headless", "--path", "proto", "--fixed-fps", "60",
                       "--script", "../tests/encounter_r2.gd", "--", f"--seed={seed}",
                       f"--meta={name}", "--auto-select", f"--output={result}"]
            process = subprocess.run(command, cwd=GAME, capture_output=True, text=True,
                                     encoding="utf8", errors="replace", timeout=600)
            if process.returncode or "SCRIPT ERROR" in process.stdout + process.stderr:
                raise RuntimeError(f"{pair}: {process.stdout}\n{process.stderr}")
            row = json.loads(result.read_text(encoding="utf8"))
            if not row["banked"] or row["pilot_version"] != 2 or row["outcome"] not in ("hunt", "destroyed"):
                raise ValueError(f"Unsettled encounter {pair}")
            if row["swings_after_first_card"] < 1:
                raise ValueError(f"Manual attack did not resume after upgrading: {pair}")
            print(f'{name} {seed}: {row["outcome"]} at {row["death_or_clear_t"]:.2f}', flush=True)
            return {key: row[key] for key in FIELDS}

        with ThreadPoolExecutor(max_workers=args.jobs) as workers:
            rows = list(workers.map(run, pairs))
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile("w", newline="", encoding="utf8",
                                     dir=args.output.parent, delete=False) as out:
        writer = csv.DictWriter(out, FIELDS, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
    os.replace(out.name, args.output)


if __name__ == "__main__":
    main()
