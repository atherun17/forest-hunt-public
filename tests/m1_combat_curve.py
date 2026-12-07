"""Measure M1-C16 combat in an isolated snapshot using the normal P1 pilot."""

import argparse
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
from statistics import median
import subprocess
import tarfile
import tempfile

from p1_first_expeditions import SEEDS
from run_all import isolated_env, run_process


ROOT = Path(__file__).resolve().parents[1]
TRACE_SCRIPT = Path(__file__).with_name("m1_combat_curve_trace.gd")
PROBE_SCRIPT = Path(__file__).with_name("m1_combat_curve_probe.gd")
WINDOWS = {"0-2m": (0, 120), "5-7m": (300, 420), "10m+": (600, float("inf"))}
WEAPONS = ("blade", "ancient_lightning")
CATEGORIES = ("elite", "miniboss", "borg")
DAMAGE_CALLS = {
    "combat.gd": {
        "foe, float(starting_bracelet.damage)": '"starting_bracelet"',
        "enemy, knife.damage": '"dagger"',
        "enemy, swing.damage": '"blade" if swing.manual else "slash"',
        "enemy, float(stats.damage)": '"orb"',
    },
    "wild_magic.gd": {
        "foe, harm": "curve_source",
        "foe, vine.harm": '"thorn_whip"',
        "foe, bleed.pending": '"thorn_whip_bleed"',
    },
    "awaken.gd": {"enemy, damage": '"awaken"'},
    "camp.gd": {"target, NEXUS_DAMAGE": '"wardstone"', "t, WATCHTOWER_DAMAGE": '"watchtower"'},
    "enemies.gd": {"target, damage": '"enemy_blast"', "foe, foe.hp": '"enemy_self_destruct"'},
    "game.gd": {"target, float(effect.damage)": '"hearth_explosion"', "enemy, float(supply.amount)": '"supply"'},
}


def git(repo, *args):
    return subprocess.check_output(["git", "-C", str(repo), *args])


def snapshot(repo, work, ref):
    project = work / "project"
    project.mkdir()
    revision = git(repo, "rev-parse", ref or "HEAD").decode().strip()
    if ref:
        archive = work / "source.tar"
        git(repo, "archive", "--format=tar", f"--output={archive}", revision, "proto", "tests")
        with tarfile.open(archive) as tar:
            tar.extractall(project, filter="data")
        archive.unlink()
    else:
        paths = set(git(repo, "ls-files", "-z", "--cached", "--others", "--exclude-standard",
                        "--", "proto", "tests").decode("utf-8").split("\0"))
        for name in sorted(paths - {""}):
            source = repo / name
            if source.is_file():
                destination = project / name
                destination.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(source, destination)
    hashes = {}
    inputs = [*project.joinpath("proto").rglob("*"),
              *(project / "tests" / name for name in ("progression_run.gd", "progression_pilot.gd", "fixed_input_game.gd"))]
    for path in sorted(inputs):
        if path.is_file():
            hashes[path.relative_to(project).as_posix()] = hashlib.sha256(path.read_bytes()).hexdigest()
    harness = (Path(__file__), TRACE_SCRIPT, PROBE_SCRIPT)
    return project, {"commit": revision, "snapshot": "git tree" if ref else "working tree",
                     "input_sha256": hashes,
                     "harness_sha256": {path.name: hashlib.sha256(path.read_bytes()).hexdigest() for path in harness}}


def instrument(project):
    tests = project / "tests"
    for script in (TRACE_SCRIPT, PROBE_SCRIPT):
        shutil.copyfile(script, tests / script.name)
    proto = project / "proto"
    sources = {path.name: path.read_text(encoding="utf-8-sig") for path in proto.glob("*.gd")}

    def replace(file, before, after):
        count = sources[file].count(before)
        if count != 1:
            raise ValueError(f"{file}: expected one instrumentation anchor {before!r}; found {count}")
        sources[file] = sources[file].replace(before, after)

    for filename, signatures in DAMAGE_CALLS.items():
        for signature, source in signatures.items():
            replace(filename, f"damage_enemy({signature}", f"curve_damage({source}, {signature}")
    for filename, source in sources.items():
        if re.search(r"(?m)^\s*(?!func\b)(?:game\.)?damage_enemy\(", source):
            raise ValueError(f"{filename}: unlabelled combat damage call")

    replace("wild_magic.gd", "mark.harm, mark.struck)", 'mark.harm, mark.struck, "ancient_lightning")')
    replace("wild_magic.gd", "wisp.harm, {})", 'wisp.harm, {}, "sylph_flame")')
    replace("wild_magic.gd", "struck: Dictionary) -> void:", "struck: Dictionary, curve_source: String) -> void:")
    replace("game.gd", "func damage_enemy(", """var combat_curve: RefCounted


func curve_damage(source: String, enemy, damage: float, knock: Vector3, weapon_part_multiplier := 1.0, manual := false, earns_rage := true, blade_stage := 0, basic_hit := false, gear_damage := false, dash_hit := false) -> void:
	var before: float = enemy.hp if is_instance_valid(enemy) else 0.0
	var hit := [enemy, damage, knock, weapon_part_multiplier, manual, earns_rage, blade_stage]
	if basic_hit or gear_damage or dash_hit:
		hit.append_array([basic_hit, gear_damage, dash_hit])
	callv("damage_enemy", hit)
	if combat_curve != null and is_instance_valid(enemy) and enemy.hp < before:
		combat_curve.hit(enemy, source, before, maxf(0.0, enemy.hp))


func damage_enemy(""")
    replace("game.gd", '\tlevel += 1\n', '\tlevel += 1\n\tif combat_curve != null:\n\t\tcombat_curve.level_up()\n')
    replace("enemies.gd", "\tserial += 1\n\treturn foe",
            '\tserial += 1\n\tif game.combat_curve != null:\n\t\tgame.combat_curve.spawn(foe, "ordinary", kind)\n\treturn foe')
    replace("enemies.gd", "\tfoe.elite = true\n",
            '\tfoe.elite = true\n\tif foe.has_meta(&"curve_actor"):\n\t\tfoe.get_meta(&"curve_actor").category = "elite"\n')
    replace("enemies.gd", "\t\tfoe.raid_wave = waves.wave\n",
            '\t\tfoe.raid_wave = waves.wave\n\t\tif foe.has_meta(&"curve_actor"):\n\t\t\tfoe.get_meta(&"curve_actor").wave = foe.raid_wave\n')
    replace("enemies.gd", "\t\tfoe.member = n\n",
            "\t\tfoe.member = n\n\t\tif resuming and game.combat_curve != null:\n"
            "\t\t\tgame.combat_curve.resume_site(foe)\n")
    replace("enemies.gd", "\t\t\t_remove_quietly(game, foe)\n\tsleeping_members[spot] = members",
            "\t\t\tif game.combat_curve != null:\n\t\t\t\tgame.combat_curve.suspend_site(foe)\n"
            "\t\t\t_remove_quietly(game, foe)\n\tsleeping_members[spot] = members")
    replace("bosses.gd", "\tif not restoring:\n\t\tgame.record_event",
            '\tif game.combat_curve != null:\n\t\tgame.combat_curve.spawn(core, "borg" if final else "miniboss", core.id)\n\tif not restoring:\n\t\tgame.record_event')

    for filename in {*DAMAGE_CALLS, "bosses.gd"}:
        (proto / filename).write_text(sources[filename], encoding="utf-8")

    runner = tests / "progression_run.gd"
    sources[runner.name] = runner.read_text(encoding="utf-8-sig")
    replace(runner.name, 'const Pilot := preload("progression_pilot.gd")',
            f'const Pilot := preload("progression_pilot.gd")\nconst CurveTrace := preload("{TRACE_SCRIPT.name}")\n'
            f'const CurveProbe := preload("{PROBE_SCRIPT.name}")')
    replace(runner.name, "\t\tsuper(kind, id)", "\t\tcombat_curve.event(kind, id)\n\t\tsuper(kind, id)")
    replace(runner.name, "\tgame.profile = p", "\tgame.combat_curve = CurveTrace.new(game)\n\tgame.profile = p")
    replace(runner.name, "\tvar cards: Array = []", "\tvar cards: Array = []\n\tvar probe_checkpoints := {}")
    replace(runner.name, "\t\tgame.step_simulation(DELTA)", "\t\tgame.step_simulation(DELTA)\n"
            '\t\tif options.has("curve-probes"):\n\t\t\tCurveProbe.capture(game, probe_checkpoints)')
    replace(runner.name, '\t\t"wallet": p.data,', '\t\t"curve": game.combat_curve.result(), "wallet": p.data,')
    replace(runner.name, "\tvar handle := FileAccess.open(output, FileAccess.WRITE)", """	if options.has("curve-probes"):
		var probe_profile := Profile.new(profile_path + ".probe")
		var probe := MeasuredGame.new()
		probe.profile = probe_profile
		probe.combat_curve = CurveTrace.new(probe)
		Game.launch_next_run = true
		tree.paused = false
		tree.root.add_child(probe)
		row["controlled_weapon_probes"] = CurveProbe.run(probe, probe_checkpoints, encounter_seed)
		probe.free()
	var handle := FileAccess.open(output, FileAccess.WRITE)""")
    runner.write_text(sources[runner.name], encoding="utf-8")


def stage_godot(binary, directory):
    """Keep the local Godot build's self-contained editor data in the experiment."""
    directory.mkdir()
    copied = directory / binary.name
    shutil.copy2(binary, copied)
    if binary.name.endswith("_console.exe"):
        main = binary.with_name(binary.name.removesuffix("_console.exe") + ".exe")
        shutil.copy2(main, directory / main.name)
    if (binary.parent / "_sc_").exists():
        (directory / "_sc_").touch()
    return copied


def save_json(target, value, compact=False):
    encoded = json.dumps(value, ensure_ascii=False, indent=None if compact else 2, allow_nan=False)
    temporary = target.with_name(target.name + ".tmp")
    temporary.write_text(encoded + "\n", encoding="utf-8")
    temporary.replace(target)


def inspect(row):
    if not (row["difficulty"] == "normal" and row["meta"] == "M0"
            and row["banked"] and row["outcome"] in ("hunt", "destroyed")):
        raise ValueError(f"invalid settlement for seed {row['seed']}")
    curve = row["curve"]
    if sorted(item["level"] for item in curve["level_ups"]) != list(range(2, row["level"] + 1)):
        raise ValueError(f"missing level events for seed {row['seed']}")
    ordinary_or_elite = [actor for actor in curve["actors"] if actor["category"] in ("ordinary", "elite")]
    if not ordinary_or_elite or len([actor for actor in ordinary_or_elite if "defeat" in actor]) > row["kills"]:
        raise ValueError(f"invalid foe death accounting for seed {row['seed']}")
    for actor in curve["actors"]:
        if "defeat" in actor and (not actor["hits"] or actor["hits"][-1][5] != 0 or actor["hits"][-1][6]):
            raise ValueError(f"defeat without a lethal body hit for seed {row['seed']}: {actor['id']}")
        if any(hit[4] <= hit[5] for hit in actor["hits"]):
            raise ValueError(f"hit without HP loss for seed {row['seed']}: {actor['id']}")
    traced_kills = sum("defeat" in actor for actor in curve["actors"])
    if traced_kills != row["kills"]:
        raise ValueError(f"seed {row['seed']}: {traced_kills} traced defeats for {row['kills']} in-game kills")


def distribution(values):
    return {"n": len(values), "median": median(values) if values else None,
            "histogram": dict(sorted(Counter(values).items()))}


def encounter_index(rows):
    index = {}
    for row in rows:
        ordinals = Counter()
        for actor in row["curve"]["actors"]:
            if actor["category"] not in CATEGORIES:
                continue
            group = (row["seed"], actor["category"], actor["kind"], actor["wave"])
            ordinals[group] += 1
            hits = actor["hits"]
            finish = actor.get("defeat")
            first = hits[0] if hits else None
            index[(*group, ordinals[group])] = {
                "actor_id": actor["id"], "spawn_s": actor["spawn"][0],
                "first_damage_s": first[0] if first else None,
                "defeat_s": finish[0] if finish else None,
                "spawn_to_defeat_s": round(finish[0] - actor["spawn"][0], 6) if finish else None,
                "first_damage_to_defeat_s": round(finish[0] - first[0], 6) if finish else None,
                "run_end_s": row["curve"]["end"][0],
            }
    return index


def summaries(rows):
    ordinary = {}
    for name, (start, end) in WINDOWS.items():
        groups = {weapon: {"exclusive": [], "finisher_all_hits": [], "finisher_weapon_hits": []}
                  for weapon in WEAPONS}
        seed_counts = {}
        kill_counts = []
        for row in rows:
            seed_counts[row["seed"]] = Counter()
            for actor in row["curve"]["actors"]:
                if actor["category"] != "ordinary" or "defeat" not in actor:
                    continue
                if not start <= actor["defeat"][0] < end:
                    continue
                seed_counts[row["seed"]]["all_defeats"] += 1
                if actor.get("history_partial"):
                    seed_counts[row["seed"]]["prior_hits_not_observed"] += 1
                    continue
                if actor["hits"][0][0] < start:
                    seed_counts[row["seed"]]["started_in_prior_window"] += 1
                    continue
                sources = Counter(hit[3] for hit in actor["hits"])
                kill_counts.append(sum(sources.values()))
                finisher = actor["hits"][-1][3]
                if finisher in groups:
                    metrics = groups[finisher]
                    metrics["finisher_all_hits"].append(sum(sources.values()))
                    metrics["finisher_weapon_hits"].append(sources[finisher])
                    seed_counts[row["seed"]][finisher + "_finishes"] += 1
                    if len(sources) == 1:
                        metrics["exclusive"].append(sources[finisher])
                        seed_counts[row["seed"]][finisher + "_exclusive"] += 1
        ordinary[name] = {
            "pooled_all_sources": distribution(kill_counts),
            "weapons": {weapon: {key: distribution(values) for key, values in metrics.items()}
                        for weapon, metrics in groups.items()},
            "sample_counts_by_seed": seed_counts,
        }
    levels = defaultdict(dict)
    for row in rows:
        for item in row["curve"]["level_ups"]:
            levels[item["level"]][row["seed"]] = item["time"][0]
    encounters = encounter_index(rows)
    probe_rows = [probe for row in rows for probe in row.get("controlled_weapon_probes", [])]
    probes = {}
    if probe_rows:
        for second in (60, 360, 610):
            probes[second] = {}
            for weapon in WEAPONS:
                samples = [p for p in probe_rows if p["fixture_s"] == second and p.get("weapon") == weapon]
                probes[second][weapon] = {
                    "landed_hits_to_defeat": distribution([len(p["enemy"]["hits"]) for p in samples
                                                           if p["result"] == "defeat"]),
                    "results": dict(Counter(p["result"] for p in samples)),
                    "fixture_not_reached": sum(p["fixture_s"] == second and p["result"] == "fixture_not_reached"
                                               for p in probe_rows),
                }
    return {
        "ordinary": ordinary,
        "controlled_weapon_probes": probes,
        "level_timing_s": {level: {"n": len(times), "median": median(times.values()), "by_seed": times}
                           for level, times in sorted(levels.items())},
        "natural_encounters": [
            {"key": key, **value} for key, value in sorted(encounters.items())
        ],
        "wardstone_percent": {
            row["seed"]: 100 * row["hearth_end_hp"] / row["hearth_max_hp"] for row in rows},
        "outcomes": {row["seed"]: row["outcome"] for row in rows},
    }


def paired_values(pairs):
    before = [a for a, _ in pairs]
    after = [b for _, b in pairs]
    pre_median = median(before) if before else None
    post_median = median(after) if after else None
    return {"pairs": len(pairs), "before_median": pre_median, "after_median": post_median,
            "median_difference": median([b - a for a, b in pairs]) if pairs else None,
            "change_of_medians_percent": 100 * (post_median / pre_median - 1) if pre_median else None}


def compare(before, after):
    if before["seeds"] != after["seeds"]:
        raise ValueError("BEFORE and AFTER must use identical seed lists")
    base, feature = before["summary"], after["summary"]
    levels = {}
    for level in sorted(set(base["level_timing_s"]) & set(feature["level_timing_s"]), key=int):
        start = base["level_timing_s"][level]["by_seed"]
        end = feature["level_timing_s"][level]["by_seed"]
        levels[level] = {
            **paired_values([(start[seed], end[seed]) for seed in sorted(set(start) & set(end))]),
            "reached_before": len(start), "reached_after": len(end),
        }
    start = {tuple(e["key"]): e for e in base["natural_encounters"]}
    end = {tuple(e["key"]): e for e in feature["natural_encounters"]}
    encounters = {}
    for category in CATEGORIES:
        # Pair scheduled raid elites; roaming elites can despawn and reappear as
        # the pilot takes another route, so ordinal pairing is invalid for those.
        def eligible(key):
            return key[1] == category and (category != "elite" or key[3] > 0)

        keys_before = {key for key in start if eligible(key)}
        keys_after = {key for key in end if eligible(key)}
        matched = sorted(keys_before & keys_after)
        pairs = [(start[key], end[key]) for key in matched]
        kills = [(a, b) for a, b in pairs if a["defeat_s"] is not None and b["defeat_s"] is not None]
        encounters[category] = {
            "spawned_before": len(keys_before), "spawned_after": len(keys_after),
            "killed_before": sum(start[key]["defeat_s"] is not None for key in keys_before),
            "killed_after": sum(end[key]["defeat_s"] is not None for key in keys_after),
            "spawned_in_both": len(matched), "both_killed": len(kills),
            "matched_killed_before_only": sum(a["defeat_s"] is not None and b["defeat_s"] is None for a, b in pairs),
            "matched_killed_after_only": sum(b["defeat_s"] is not None and a["defeat_s"] is None for a, b in pairs),
            "matched_killed_neither": sum(a["defeat_s"] is None and b["defeat_s"] is None for a, b in pairs),
            "never_spawned_in_one": [key for key in sorted(keys_before ^ keys_after)],
        }
        for metric in ("first_damage_to_defeat_s", "spawn_to_defeat_s"):
            encounters[category][metric] = paired_values([(a[metric], b[metric]) for a, b in kills])
    ward_a, ward_b = base["wardstone_percent"], feature["wardstone_percent"]
    before_hashes = before["provenance"]["input_sha256"]
    after_hashes = after["provenance"]["input_sha256"]
    return {
        "level_timing_s": levels, "natural_encounter_ttk": encounters,
        "wardstone_percent": paired_values([(ward_a[str(seed)], ward_b[str(seed)]) for seed in before["seeds"]]),
        "changed_inputs": sorted(name for name in set(before_hashes) | set(after_hashes)
                                 if before_hashes.get(name) != after_hashes.get(name)),
    }


def report(dataset, comparison=None):
    summary = dataset["summary"]
    provenance = dataset["provenance"]
    lines = [
        f"Normal P1 first expedition, M0, {len(dataset['seeds'])} seeds: {dataset['seeds']}",
        f"Source: {provenance['commit']} ({provenance['snapshot']}), Godot {provenance['godot_version']}",
        "Time: expedition clock. Counts require first damage and lethal damage in the same window.",
        "Streamed-out camp members retain their prior recorded hits when they return.",
        "Exclusive weapon: all actual HP-losing hits on that enemy came from the weapon.",
        "Finisher stats represent mixed combat. 'all hits' includes help from other sources.",
        "", "Ordinary enemies: median hits (sample count)",
    ]
    for window, stats in summary["ordinary"].items():
        for weapon, metrics in stats["weapons"].items():
            counts = [f"{item['median']} (n={item['n']})" for item in metrics.values()]
            lines.append(f"  {window:5} {weapon:17} exclusive {counts[0]}, finisher all hits {counts[1]}, "
                         f"finisher weapon hits {counts[2]}")
    if summary.get("controlled_weapon_probes"):
        lines += ["", "Controlled single-weapon combat in a separate fresh meadow",
                  "  One stationary full-HP horned deer, briar wolf and boar each, 1.2 m in front of the hero.",
                  "  Real pilot build and wave/reinforcement at each checkpoint, unrelated weapons and AI disabled."]
        for second, stats in summary["controlled_weapon_probes"].items():
            for weapon, probe in stats.items():
                hits = probe["landed_hits_to_defeat"]
                lines.append(f"  {second:3}s {weapon:17} {hits['median']} (n={hits['n']}), "
                             f"{probe['results']}, beyond run end {probe['fixture_not_reached']}")
    lines += ["", f"Completed hunts: {list(summary['outcomes'].values()).count('hunt')}/{len(dataset['seeds'])}",
              f"Wardstone remaining by seed (%): {summary['wardstone_percent']}",
              f"Wardstone median: {median(summary['wardstone_percent'].values()):.2f}%",
              "Level timings (expedition seconds):"]
    for level, timing in summary["level_timing_s"].items():
        lines.append(f"  L{level}: {timing['median']:.2f}s (n={timing['n']})")
    lines += ["", "Natural encounters: spawned / engaged / defeated, median engagement TTK"]
    for category in CATEGORIES:
        actors = [actor for actor in summary["natural_encounters"]
                  if actor["key"][1] == category and (category != "elite" or actor["key"][3] > 0)]
        engaged = sum(actor["first_damage_s"] is not None for actor in actors)
        killed = [actor["first_damage_to_defeat_s"] for actor in actors if actor["defeat_s"] is not None]
        lines.append(f"  {category}: {len(actors)} / {engaged} / {len(killed)}, "
                     f"{median(killed) if killed else 'no completed fight'}")
    if comparison:
        lines += ["", "Matched BEFORE / AFTER natural combat",
                  "  Encounter match: seed, class, enemy ID, raid wave, spawn ordinal.",
                  "  TTK: first body or part damage to lethal body hit. Borg retreat remains in the timer.",
                  "  Roaming elite encounters are retained in JSON and excluded from cross-tree pairing."]
        for category, sample in comparison["natural_encounter_ttk"].items():
            stat = sample["first_damage_to_defeat_s"]
            lines.append(f"  {category}: {sample['spawned_before']} / {sample['spawned_after']} spawned, "
                         f"{sample['spawned_in_both']} same encounter, {stat['pairs']} killed in both, "
                         f"median {stat['before_median']}s -> {stat['after_median']}s, "
                         f"change {stat['change_of_medians_percent']}%")
        ward = comparison["wardstone_percent"]
        lines.append(f"  Wardstone median: {ward['before_median']:.2f}% -> {ward['after_median']:.2f}%, "
                     f"paired median {ward['median_difference']:+.2f} pp")
        for level, stat in comparison["level_timing_s"].items():
            if not stat["pairs"]:
                lines.append(f"  L{level}: no seed reached this level in both runs")
                continue
            lines.append(f"  L{level}: n={stat['pairs']}, {stat['before_median']:.2f}s -> "
                         f"{stat['after_median']:.2f}s, change {stat['change_of_medians_percent']:+.2f}%")
        lines.append(f"  Changed input files: {', '.join(comparison['changed_inputs'])}")
    return "\n".join(lines) + "\n"


def measure(args):
    output = args.output.resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    raw = output.with_name(output.stem + "-raw")
    raw.mkdir()
    with tempfile.TemporaryDirectory(prefix="curve-", dir=output.parent) as directory:
        work = Path(directory)
        project, provenance = snapshot(args.repo.resolve(), work, args.ref)
        instrument(project)
        godot = stage_godot(args.godot.resolve(), work / "engine")
        provenance["godot_version"] = subprocess.check_output(
            [godot, "--version"], cwd=project, env=isolated_env(work / "version")
        ).decode().strip()
        problem = run_process([godot, "--headless", "--path", project / "proto", "--import"],
                              project, isolated_env(work / "import"), raw / "import.log", 600)
        if problem:
            raise RuntimeError(f"Godot import: {problem}; {raw / 'import.log'}")

        def run(seed):
            seed_work = work / str(seed)
            seed_work.mkdir()
            result = raw / f"{seed}.json"
            log = raw / f"{seed}.log"
            command = [godot, "--headless", "--fixed-fps", "60", "--path", project / "proto",
                       "--script", project / "tests/progression_run.gd", "--", "--meta=M0",
                       "--auto-select", "--use-awaken", "--defend-hearth", "--difficulty=normal",
                       f"--seed={seed}", f"--output={result.as_posix()}",
                       f"--profile={(seed_work / 'profile.json').as_posix()}"]
            if not args.natural_only:
                command.append("--curve-probes")
            problem = run_process(command, project, isolated_env(seed_work), log, 600)
            if problem:
                raise RuntimeError(f"seed {seed}: {problem}; {log}")
            row = json.loads(result.read_text(encoding="utf-8"))
            if row["seed"] != seed:
                raise ValueError(f"incorrect seed in {result}")
            inspect(row)
            print(f"{seed}: {row['outcome']} at {row['curve']['end'][0]:.2f}s; "
                  f"level {row['level']}; wardstone {100 * row['hearth_end_hp'] / row['hearth_max_hp']:.2f}%", flush=True)
            return row

        with ThreadPoolExecutor(max_workers=args.jobs) as pool:
            rows = list(pool.map(run, args.seeds))
    dataset = {"provenance": provenance, "seeds": args.seeds, "raw_directory": raw.name,
               "summary": summaries(rows)}
    comparison = None
    if args.before:
        # Normalize JSON key types before comparison with the file on disk.
        comparison = compare(json.loads(args.before.read_text(encoding="utf-8")),
                             json.loads(json.dumps(dataset)))
        dataset["comparison"] = comparison
    save_json(output, dataset)
    output.with_suffix(".txt").write_text(report(dataset, comparison), encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", type=Path, default=ROOT)
    parser.add_argument("--ref", help="Use this committed Git tree. Default: snapshot the working tree.")
    parser.add_argument("--godot", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--before", type=Path, help="Compare with a completed BEFORE measurement JSON")
    parser.add_argument("--natural-only", action="store_true", help="Skip separate single-weapon probes")
    parser.add_argument("--seeds", nargs="+", type=int, default=list(SEEDS))
    parser.add_argument("--jobs", type=int, default=3)
    args = parser.parse_args()
    if args.jobs < 1 or len(set(args.seeds)) != len(args.seeds):
        parser.error("use positive --jobs and distinct seeds")
    measure(args)


if __name__ == "__main__":
    main()
