"""Measure ten fresh saves per difficulty with raid recall and hearth defense."""
import argparse
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
from statistics import mean, median
import tempfile

from run_all import isolated_env, run_process

SEEDS = range(1911, 1921)
MINIMUM_HEARTH_PERCENT = {"easy": 50, "normal": 20}


def check_first_runs(rows, difficulty):
    runs = [row for row in rows if row["difficulty"] == difficulty]
    wins = sum(row["outcome"] == "hunt" for row in runs)
    remaining = []
    ordinary_losses = defaultdict(list)
    for row in runs:
        waves = row["waves"]
        remaining.append(waves[max(waves, key=int)]["nexus_end"])
        for wave, sample in waves.items():
            if sample["kind"] == "normal":
                # Charge late hits to the raid that spawned the attacker.
                damage = row["raid_hearth_damage"].get(wave, 0.0)
                ordinary_losses[int(wave)].append(100 * damage / row["hearth_max_hp"])
    worst_wave, worst_loss = max(
        ((wave, mean(losses)) for wave, losses in ordinary_losses.items()),
        key=lambda pair: pair[1],
    )
    print(f"{difficulty}: {wins}/{len(SEEDS)} prey defeats, hearth median {median(remaining):.2f}%, "
          f"minimum {min(remaining):.2f}%, highest ordinary raid mean {worst_loss:.2f}% (wave {worst_wave})")
    return (wins == len(SEEDS) and min(remaining) >= MINIMUM_HEARTH_PERCENT[difficulty]
            and (difficulty != "normal" or median(remaining) >= 40) and worst_loss <= 3.0)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True, type=Path)
    parser.add_argument("--project", type=Path, default=Path(__file__).resolve().parents[1])
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--jobs", type=int, default=3)
    parser.add_argument("--auto-blade-only", action="store_true", help="Leave the manual sword button released throughout the run")
    parser.add_argument("--difficulty", choices=MINIMUM_HEARTH_PERCENT, help="Measure only this difficulty")
    options = parser.parse_args()
    difficulties = [options.difficulty] if options.difficulty else list(MINIMUM_HEARTH_PERCENT)
    project = options.project.resolve()
    options.output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="p1-first-runs-", dir=options.output.parent) as scratch:
        def measure(pair):
            difficulty, seed = pair
            work = Path(scratch) / f"{difficulty}-{seed}"
            work.mkdir()
            path = work / "settlement.json"
            cmd = [str(options.godot.resolve()), "--headless", "--fixed-fps", "60",
                   "--path", str(project / "proto"), "--script", str(project / "tests/progression_run.gd"),
                   "--", "--meta=M0", "--auto-select", "--use-awaken", "--defend-hearth", f"--seed={seed}",
                   f"--difficulty={difficulty}", f"--output={path.as_posix()}"]
            if options.auto_blade_only:
                cmd.append("--auto-blade-only")
            log = options.output.with_name(f"{options.output.stem}-{difficulty}-{seed}.log")
            reason = run_process(cmd, project, isolated_env(work), log, 600)
            if reason:
                tail = log.read_text(encoding="utf8", errors="replace")[-4000:]
                raise RuntimeError(f"{difficulty} seed {seed}: {reason}\n{tail}")
            row = json.loads(path.read_text(encoding="utf8"))
            if (not row["banked"] or row["seed"] != seed or row["difficulty"] != difficulty
                    or row["outcome"] not in ("hunt", "destroyed")
                    or (options.auto_blade_only and not (row["auto_blade_enabled"] and row["auto_blade_only"] and row["swings_after_first_card"] > 0))):
                raise ValueError(f"Invalid hunt result for {pair}")
            print(f'{difficulty} {seed}: {row["outcome"]} {row["death_or_clear_t"]:.1f}s {row["cause"]}', flush=True)
            return row

        with ThreadPoolExecutor(max_workers=options.jobs) as pool:
            rows = list(pool.map(measure, [(d, s) for s in SEEDS for d in difficulties]))
    options.output.write_text(json.dumps(rows, ensure_ascii=False, indent=2), encoding="utf8")
    passed = True
    for difficulty in difficulties:
        passed &= check_first_runs(rows, difficulty)
    return 0 if passed else 1


if __name__ == "__main__":
    raise SystemExit(main())
