"""Measure M1-C15 in production Godot simulations, one fresh profile per case.

The no-call pilot stays away. The missed-raid pilot calls one major formation
and stands away for sixty seconds before returning and delivering fixture hits.
The fixture uses production damage and revival paths. A settled run's last
state is held in the timeline through 720 seconds.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import json
from pathlib import Path
from statistics import median
from tempfile import TemporaryDirectory

from p1_first_expeditions import SEEDS
from run_all import ROOT, isolated_env, run_process


PROBE = Path(__file__).resolve().parent / "m1_raid_backlog" / "m1_raid_backlog_probe.gd"
MAJORS = (5, 9, 11)
EPSILON_HP = 1e-6


def source_hashes(project):
    """Identify the scripts and rules being measured in a live worktree."""
    sources = [
        PROBE, Path(__file__), PROBE.parents[1] / "fixed_input_game.gd",
        PROBE.parents[1] / "progression_pilot.gd", PROBE.parents[1] / "progression_run.gd",
    ]
    proto = project / "proto"
    sources.extend(proto.glob("*.gd"))
    sources.extend((proto / "data").glob("*.json"))
    return {path.as_posix(): sha256(path.read_bytes()).hexdigest() for path in sorted(sources)}


def run_case(case, options, scratch):
    strike, seed, wave = case
    mode = "default" if strike is None else f"mult-{strike!r}"
    tag = f"{mode}-seed-{seed}-missed-{wave}"
    work = scratch / tag
    work.mkdir()
    result = work / "result.json"
    command = [
        options.godot.resolve(), "--headless", "--fixed-fps", "60",
        "--path", options.project.resolve() / "proto", "--script", PROBE,
        "--", f"--seed={seed}", f"--missed-wave={wave}",
        f"--output={result.as_posix()}", f"--profile={(work / 'profile.json').as_posix()}",
    ]
    if strike is not None:
        command.append(f"--strike-mult={strike:.17g}")
    reason = run_process(command, options.project, isolated_env(work),
                         options.output / f"{tag}.log", 600)
    if reason:
        raise RuntimeError(f"{tag}: {reason}. See {options.output / (tag + '.log')}")
    row = json.loads(result.read_text(encoding="utf-8"))
    if (row["seed"], row["missed_wave"], row["difficulty"]) != (seed, wave, "normal"):
        raise ValueError(f"{tag}: invalid scenario metadata")
    if strike is not None and abs(row["strike_mult"] - strike) > 1e-9:
        raise ValueError(f"{tag}: probe override did not take effect")
    if [point["t"] for point in row["trajectory"]] != list(range(0, 721, 15)):
        raise ValueError(f"{tag}: incomplete trajectory")
    if row["terminal"] and (row["terminal"]["cause"] == "interrupted" or not row["terminal"]["banked"]):
        raise ValueError(f"{tag}: interrupted or unbanked simulation: {row['terminal']}")
    if row["min_park_gap"] is not None and row["min_park_gap"] < 10:
        raise ValueError(f"{tag}: parked hero came within attack reach")
    if row["terminal"] is None and abs(row["simulated_until"] - 720.0) > 1e-4:
        raise ValueError(f"{tag}: active simulation did not reach 720 s")
    print(f"{tag}: simulated {row['simulated_until']:.2f}s, "
          f"last HP {row['trajectory'][-1]['hp']:.2f}, return kills {row['return_kills']}", flush=True)
    return row


def percent(hp, row):
    return 100.0 * hp / row["max_hp"]


def window(row, wave):
    start = row["t0"].get(str(wave))
    end = row["t60"].get(str(wave))
    if start is None or end is None:
        return None
    source_damage = sum(hit[2] for hit in row["camp_hits"]
                        if hit[1] == wave and start["t"] < hit[0] <= end["t"])
    return {
        "loss_pp": percent(start["hp"] - end["hp"], row),
        "source_damage_pp": percent(source_damage, row),
        "completed_alive": not end["settled"],
    }


def summarize(rows):
    away = [row for row in rows if row["missed_wave"] == 0]
    away_deaths = {row["seed"]: row["terminal"]["t"]
                   if row["terminal"] and row["terminal"]["cause"] == "hearth" else None
                   for row in away}
    death_times = [time for time in away_deaths.values() if time is not None]
    missed = []
    for row in rows:
        wave = row["missed_wave"]
        if not wave:
            continue
        returned = row["hp_after_clear"]
        post = row["hp_before_next_raid"]
        post_hits = row["post_clear_hits"]
        missed.append({
            "seed": row["seed"], "wave": wave,
            "window": window(row, wave),
            "return_kills": row["return_kills"],
            "target_alive_at_return": row["hp_at_return"]["alive_by_raid"].get(str(wave), 0) if returned else None,
            "terminal": row["terminal"],
            "hp_before_clear": row["hp_at_return"].get("hp"),
            "hp_after_clear": returned.get("hp"),
            "hp_before_next_raid": post.get("hp"),
            "post_clear_seconds": post["t"] - returned["t"] if returned and post else None,
            "post_clear_strikes": len(post_hits),
            "post_clear_damage_pp": percent(sum(hit[2] for hit in post_hits), row),
            "all_cleared_and_flat": bool(
                returned and post and not post["settled"] and not returned["alive_by_raid"]
                and row["return_kills"] > 0 and not post["alive_by_raid"] and not post_hits
                and abs(returned["hp"] - post["hp"]) < EPSILON_HP
            ),
        })
    return {
        "away_death_seconds": away_deaths,
        "away_without_spawn_or_damage": sum(
            row["terminal"] is None and all(
                point["wave"] == 0 and not point["alive_by_raid"]
                and abs(point["hp"] - row["max_hp"]) < EPSILON_HP
                for point in row["trajectory"]
            ) for row in away
        ),
        "away_death_median_seconds": median(death_times) if death_times else None,
        "away_max_60s_loss_pp": {
            str(wave): max((sample["loss_pp"] for row in away
                            if (sample := window(row, wave)) is not None), default=None)
            for wave in MAJORS
        },
        "missed_max_60s_loss_pp": {
            str(wave): max((case["window"]["loss_pp"] for case in missed
                            if case["wave"] == wave and case["window"] is not None), default=None)
            for wave in MAJORS
        },
        "missed_alive_and_at_most_25pp": sum(case["window"] is not None
                                           and case["window"]["completed_alive"]
                                           and case["window"]["loss_pp"] <= 25
                                           for case in missed),
        "missed_flat_after_clear": sum(case["all_cleared_and_flat"] for case in missed),
        "missed_cases": missed,
    }


def meets_targets(summary, seeds, waves):
    unattended = len(seeds) if 0 in waves else 0
    missed = len(seeds) * sum(wave != 0 for wave in waves)
    return (
        summary["away_without_spawn_or_damage"] == unattended
        and summary["missed_alive_and_at_most_25pp"] == missed
        and summary["missed_flat_after_clear"] == missed
    )


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True, type=Path)
    parser.add_argument("--project", default=ROOT, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--jobs", default=4, type=int)
    parser.add_argument("--seed", type=int, choices=SEEDS, action="append",
                        help="Use the full standard seed set when omitted.")
    parser.add_argument("--missed-wave", type=int, choices=(0, *MAJORS), action="append",
                        help="0 is unattended. Defaults to unattended and each missed major.")
    parser.add_argument("--strike-mult", type=float, action="append",
                        help="Repeat for a sweep. Omit to use the authored game rule.")
    options = parser.parse_args()
    if options.jobs < 1:
        parser.error("--jobs must be positive")
    if options.strike_mult and any(not 0 <= mult < float("inf") for mult in options.strike_mult):
        parser.error("--strike-mult must be finite and nonnegative")
    candidates = list(dict.fromkeys(options.strike_mult or [None]))
    seeds = list(dict.fromkeys(options.seed or SEEDS))
    waves = list(dict.fromkeys(options.missed_wave or (0, *MAJORS)))
    options.project = options.project.resolve()
    options.output = options.output.resolve()
    options.output.mkdir(parents=True, exist_ok=True)
    groups = []
    with TemporaryDirectory(prefix="profiles-", dir=options.output) as directory:
        with ThreadPoolExecutor(max_workers=options.jobs) as pool:
            for candidate in candidates:
                before = source_hashes(options.project)
                cases = [(candidate, seed, wave) for seed in seeds for wave in waves]
                rows = list(pool.map(lambda case: run_case(case, options, Path(directory)), cases))
                after = source_hashes(options.project)
                changed = sorted(path for path in before.keys() | after.keys()
                                 if before.get(path) != after.get(path))
                if changed:
                    print("Sources changed during measurement: " + ", ".join(changed), flush=True)
                groups.append({"override": candidate, "effective_multiplier": rows[0]["strike_mult"],
                               "source_sha256": before, "changed_sources": changed,
                               "summary": summarize(rows), "runs": rows})
                temporary = options.output / "results.json.tmp"
                temporary.write_text(json.dumps(groups, indent=2) + "\n", encoding="utf-8")
                temporary.replace(options.output / "results.json")
    if not options.strike_mult and not meets_targets(groups[0]["summary"], seeds, waves):
        print("Authored rules missed one or more no-call, major-raid loss, or post-clear targets.")
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
