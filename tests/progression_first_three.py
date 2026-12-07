"""Measure three consecutive expeditions with one forge upgrade after each of the first two."""

import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import json
from pathlib import Path
import tempfile

from run_all import PROJECT, ROOT, TESTS, isolated_env, run_process


SEEDS = range(1911, 1921)
DIFFICULTIES = ("easy", "normal")


def invoke(godot, script, args, log, scratch):
    command = [godot, "--headless", "--fixed-fps", "60", "--path", PROJECT.as_posix(),
               "--script", (TESTS / script).as_posix(), "--", *args]
    failure = run_process(command, ROOT, isolated_env(scratch), log, 600)
    if failure:
        raise RuntimeError(f"{failure}: {log}")


def measure(godot, output, scratch, difficulty, seed, defend_hearth):
    directory = output / difficulty / str(seed)
    directory.mkdir(parents=True)
    sandbox = scratch / difficulty / str(seed)
    profile = directory / "wallet.json"
    profile_arg = f"--profile={profile.as_posix()}"
    pilot_args = ["--auto-select", "--use-awaken"]
    if defend_hearth:
        pilot_args.append("--defend-hearth")
    rows = []
    for turn in range(1, 4):
        evidence = directory / f"run-{turn}.json"
        invoke(godot, "progression_run.gd", [profile_arg, f"--output={evidence.as_posix()}",
               f"--difficulty={difficulty}", f"--seed={seed}", *pilot_args],
               directory / f"run-{turn}.log", sandbox / f"run-{turn}")
        result = json.loads(evidence.read_text(encoding="utf-8"))
        growth = result["wallet"]["port_growth"]
        if (not result["banked"] or result["outcome"] not in ("hunt", "destroyed")
                or result["seed"] != seed or result["difficulty"] != difficulty
                or growth != {"sword": int(turn > 1), "bracelet": int(turn > 2)}):
            raise ValueError(f"Unexpected run or wallet: {evidence}")
        if turn < 3:
            log = directory / f"forge-{turn}.log"
            invoke(godot, "progression_shop.gd", [profile_arg, f"--after={turn}", "--opening-trial"],
                   log, sandbox / f"forge-{turn}")
            shop = next(line for line in log.read_text(encoding="utf-8").splitlines() if line.startswith("SHOP "))
            expected = "growth:sword:1" if turn == 1 else "growth:bracelet:1"
            if json.loads(shop[5:])["purchases"] != [expected]:
                raise ValueError(f"Failed to purchase {expected}: {log}")
        rows.append({"difficulty": difficulty, "seed": seed, "run": turn,
                     "outcome": result["outcome"], "cause": result["cause"],
                     "elapsed_s": result["death_or_clear_t"], "damage_received": result["damage_received"]})
        print(f"{difficulty} {seed} run {turn}: {result['outcome']} ({result['cause']})", flush=True)
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path, help="new evidence directory")
    parser.add_argument("--jobs", type=int, default=4, help="concurrent profiles")
    parser.add_argument("--defend-hearth", action="store_true", help="respond to large raids and attacks on the hearth")
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    output = args.output.resolve()
    output.mkdir(parents=True)
    godot = args.godot.resolve()
    with tempfile.TemporaryDirectory(prefix="forest-hunt-opening-") as tmp:
        with ThreadPoolExecutor(max_workers=args.jobs) as pool:
            futures = [pool.submit(measure, godot, output, Path(tmp), difficulty, seed, args.defend_hearth)
                       for seed in SEEDS for difficulty in DIFFICULTIES]
            rows = [row for future in as_completed(futures) for row in future.result()]
    rows.sort(key=lambda row: (row["difficulty"], row["seed"], row["run"]))
    (output / "runs.json").write_text(json.dumps(rows, indent=2) + "\n", encoding="utf-8")
    for difficulty in DIFFICULTIES:
        clears = [sum(row["difficulty"] == difficulty and row["run"] == turn and row["outcome"] == "hunt"
                      for row in rows) for turn in range(1, 4)]
        print(f"{difficulty}: " + ", ".join(f"{count}/{len(SEEDS)}" for count in clears))


if __name__ == "__main__":
    main()
