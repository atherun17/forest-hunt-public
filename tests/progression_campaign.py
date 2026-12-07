"""Measure first-clear timing using the same full-game pilot as the fixed presets."""
import argparse
import csv
import json
import os
import subprocess
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
TESTS = ROOT / "tests"
FIELDS = [
    "campaign", "run", "seed", "outcome", "elapsed_s", "gold_entering", "gold_banked",
    "rare_banked", "boss_seconds", "level_at_480", "swings_after_first_card",
    "gold_after_shop", "purchases", "deferred", "market",
]


def invoke(editor, script, args):
    command = [
        str(editor), "--headless", "--fixed-fps", "60", "--path", str(ROOT / "proto"),
        "--script", str(TESTS / script), "--", *args,
    ]
    result = subprocess.run(command, capture_output=True, text=True, encoding="utf8",
                            errors="replace", timeout=600)
    if result.returncode or "SCRIPT ERROR" in result.stderr or "ERROR:" in result.stderr:
        raise RuntimeError(f"{script} {args}\n{result.stdout}\n{result.stderr}")
    return result.stdout


def read_json(path):
    return json.loads(path.read_text(encoding="utf-8-sig"))


def series(index, scratch, editor):
    directory = scratch / str(index)
    directory.mkdir()
    profile = directory / "wallet.json"
    rows = []
    for turn in range(1, 6):
        # Balanced rotation gives every round the same seed pool if all series continue.
        seed = 1911 + (index + 7 * (turn - 1)) % 20
        entering = read_json(profile)["gold"] if profile.exists() else 0
        output = directory / f"run-{turn}.json"
        invoke(editor, "progression_run.gd", [
            f"--seed={seed}", "--auto-select", f"--profile={profile.as_posix()}",
            f"--output={output.as_posix()}",
        ])
        event = read_json(output)
        if event["cards"] and not event["swings_after_first_card"] and event["death_or_clear_t"] > 30:
            raise ValueError(f"Attack did not resume after a card in campaign {index + 1}, run {turn}")
        banked = int(event["gold_banked"])
        settled = int(read_json(profile)["gold"])
        if settled != entering + banked:
            raise ValueError(f"Wallet settlement differs from receipt: {entering}, {banked}, {settled}")
        outcome = event["outcome"]
        if outcome not in ("destroyed", "hunt"):
            raise ValueError(f"Unresolved expedition: {event}")
        shop = {"gold_after": settled, "purchases": [], "deferred": [], "market": {}}
        if outcome == "destroyed":
            log = invoke(editor, "progression_shop.gd",
                         [f"--profile={profile.as_posix()}", f"--after={turn}"])
            shop = json.loads(next(line[5:] for line in log.splitlines() if line.startswith("SHOP ")))
            if int(shop["gold_before"]) != settled or read_json(profile)["gold"] != shop["gold_after"]:
                raise ValueError("Purchased wallet did not persist")
        rows.append(dict(campaign=index+1, run=turn, seed=seed, outcome=outcome,
                         elapsed_s=event["death_or_clear_t"], gold_entering=entering,
                         gold_banked=banked, rare_banked=event["rare_banked"],
                         boss_seconds=event["boss_seconds"], level_at_480=event["level_at_480"],
                         swings_after_first_card=event["swings_after_first_card"], gold_after_shop=shop["gold_after"],
                         purchases="|".join(shop["purchases"]), deferred="|".join(shop["deferred"]),
                         market="|".join(f"{k}:{v}" for k,v in sorted(shop["market"].items()))))
        if outcome == "hunt":
            break
    print(f"Profile {index + 1:02} ended on run {len(rows)} ({outcome})", flush=True)
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", type=Path, default=next((ROOT / "tools/Godot-4.7.2").glob("*console.exe"), None))
    parser.add_argument("--workers", type=int, default=3)
    parser.add_argument("--output", type=Path, default=ROOT / "qa/balance/first_clear.csv")
    args = parser.parse_args()
    args.output.parent.mkdir(exist_ok=True, parents=True)
    if not args.godot or not args.godot.is_file():
        parser.error("Specify the Godot console executable with --godot.")
    with tempfile.TemporaryDirectory(prefix="act1-first-clear-") as temp, ThreadPoolExecutor(args.workers) as pool:
        futures = [pool.submit(series, i, Path(temp), args.godot) for i in range(20)]
        rows = [row for future in futures for row in future.result()]
        with tempfile.NamedTemporaryFile("w", newline="", encoding="utf8",
                                         dir=args.output.parent, delete=False) as file:
            writer = csv.DictWriter(file, fieldnames=FIELDS)
            writer.writeheader()
            writer.writerows(rows)
        os.replace(file.name, args.output)


if __name__ == "__main__":
    main()
