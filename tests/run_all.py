"""Import the project, then run the independent Godot regression suites."""

import argparse
import json
from concurrent.futures import ThreadPoolExecutor, as_completed
import os
from pathlib import Path
import re
import shlex
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time


ROOT = Path(__file__).resolve().parents[1]
TESTS = ROOT / "tests"
PROJECT = ROOT / "proto"
NATIVE_FIRST_RUNS = {"r3_first_runs", "r3_first_runs_easy"}
FIXED_FPS = NATIVE_FIRST_RUNS | {"r3_payout", "r7_tempo_balance"}
EVIDENCE = NATIVE_FIRST_RUNS | {"r3_payout", "r3_world", "town_profile", "town_screen"}
MANUAL_SCRIPTS = {
    "m1_continuous_pilot",  # independently seeded by m1_continuous_trials.py
    "progression_run", "progression_shop",  # require a pilot or campaign driver
    "r4_capture", "r5_field_capture", "r6_town_touch_capture", "r6_yejun_capture",
    "r7_cc0_capture", "r7_feel_capture", "r7_field_compare", "r7_hit_capture",
    "r7_hud_capture", "r7_motion_capture", "r7_tempo_capture",  # rendered footage
}
SCRIPT_ERRORS = re.compile(r"SCRIPT ERROR:|Parse Error:|^ERROR:", re.MULTILINE)
ERROR_CONTEXT_LINES = 12  # keep the GDScript backtrace that follows the first error
ERROR_GRACE_SECONDS = 2
FIRST_RUN_SEEDS = tuple(range(1911, 1921))
LOG_LIMIT = 16 << 20  # passing suites log well under 1 MiB; an error loop once wrote 4.1 GB


def isolated_env(directory):
    env = os.environ.copy()
    for key, name in {
        "APPDATA": "appdata", "LOCALAPPDATA": "localappdata", "USERPROFILE": "home",
        "HOME": "home", "XDG_DATA_HOME": "data", "XDG_CONFIG_HOME": "config",
        "XDG_CACHE_HOME": "cache", "XDG_STATE_HOME": "state",
    }.items():
        path = directory / name
        path.mkdir(parents=True, exist_ok=True)
        env[key] = str(path)
    return env


def kill_tree(process):
    """Stop Godot and its children (the Windows console wrapper spawns the real engine)."""
    if process.poll() is not None:
        return
    if os.name == "nt":
        subprocess.run(["taskkill", "/T", "/F", "/PID", str(process.pid)],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    else:
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
    try:
        process.wait(timeout=30)
    except subprocess.TimeoutExpired:
        process.kill()


def run_process(command, cwd, env, log, timeout):
    """Stream output to log; stop at the first error (plus its backtrace), a full log or the timeout."""
    command = [str(part) for part in command]
    group = {"creationflags": subprocess.CREATE_NEW_PROCESS_GROUP} if os.name == "nt" else {"start_new_session": True}
    state = {"failure": None, "stop": None}
    with log.open("wb") as output:
        output.write((shlex.join(command) + "\n\n").encode("utf-8"))
        output.flush()
        try:
            process = subprocess.Popen(command, cwd=cwd, env=env, stdout=subprocess.PIPE,
                                       stderr=subprocess.STDOUT, **group)
        except OSError as error:
            return f"could not start: {error}"

        def pump():
            written, context = 0, ERROR_CONTEXT_LINES
            for line in process.stdout:
                if written + len(line) > LOG_LIMIT:
                    output.write(f"\n[run_all] log limit {LOG_LIMIT} bytes reached, stopping\n".encode())
                    state["stop"] = f"log exceeded {LOG_LIMIT // (1 << 20)} MiB"
                    return
                output.write(line)
                written += len(line)
                if state["failure"]:
                    context -= 1
                    if context <= 0:
                        return
                else:
                    found = SCRIPT_ERRORS.search(line.decode("utf-8", errors="replace"))
                    if found:
                        state["failure"] = found.group()
                        failed.set()

        failed = threading.Event()
        reader = threading.Thread(target=pump, daemon=True)
        reader.start()
        deadline = time.monotonic() + timeout
        while reader.is_alive() and not failed.is_set() and time.monotonic() < deadline:
            reader.join(0.5)
        if failed.is_set():
            reader.join(ERROR_GRACE_SECONDS)  # let the backtrace arrive, then stop
        timed_out = reader.is_alive() and not failed.is_set()
        if timed_out or state["failure"] or state["stop"]:
            kill_tree(process)
            reader.join(10)
        returncode = process.wait()
        process.stdout.close()

    if timed_out:
        return f"timed out after {timeout}s"
    if state["stop"]:
        return state["stop"]
    if returncode or state["failure"]:
        reason = f"exit code {returncode}"
        return f"{reason}, {state['failure']} in log (stopped at first error)" if state["failure"] else reason
    return None


def discover():
    suites = {}
    for script in sorted(TESTS.glob("*.gd")):
        name = script.stem
        if name in MANUAL_SCRIPTS:
            continue
        source = script.read_text(encoding="utf-8-sig")
        if re.search(r"^extends\s+SceneTree\b", source, re.MULTILINE) or name == "town_screen":
            suites[name] = script
    chapter_script = TESTS / "prologue" / "play_chapter.gd"
    for number in range(1, 10):
        suites[f"m5_c09_chapter_{number}"] = chapter_script
    return suites


def godot_executable(value):
    if value:
        location = Path(value).expanduser()
        if location.is_file():
            return location.resolve()
        found = shutil.which(str(location))
        return Path(found).resolve() if found else None
    folder = ROOT / "tools" / "Godot-4.7.2"
    filename = "Godot_v4.7.2-stable_win64_console.exe" if os.name == "nt" else "Godot_v4.7.2-stable_linux.x86_64"
    location = folder / filename
    return location if location.is_file() else None


def run_suite(name, script, godot, evidence, scratch, shard=None):
    start = time.monotonic()
    folder = evidence / name
    if shard is not None:
        folder = folder / f"shard-{shard[0]:02d}"
    folder.mkdir(parents=True, exist_ok=shard is not None)
    if script.suffix == ".py":
        command = [sys.executable, script, "--godot", godot, "--output", folder / "results.json"]
        timeout = 4200  # 20 seeds in seven batches, at most 600 seconds per seed.
    else:
        command = [godot, "--headless", "--path", PROJECT.as_posix(), "--script", script.as_posix()]
        if script.name == "play_chapter.gd":
            number = int(name.rsplit("_", 1)[1])
            command += ["--", f"--chapter={number}"]
        if name in FIXED_FPS:
            command += ["--fixed-fps", "60"]
        if name in EVIDENCE:
            command += ["--", f"--evidence-dir={folder.as_posix()}"]
        if name == "r3_first_runs_easy":
            command.append("--difficulty=easy")
        if shard is not None:
            _, offset, runs = shard
            command += [f"--seed-offset={offset}", f"--runs={runs}"]
        timeout = 2400 if name in NATIVE_FIRST_RUNS else 480  # 10 runs of the 10-15 minute M1 expedition

    log = folder / "suite.log"
    reason = run_process(command, ROOT, isolated_env(scratch / name / f"shard-{shard[0]:02d}" if shard else scratch / name), log, timeout)
    return name, reason, log, time.monotonic() - start


def shard_plan(count):
    """Contiguous seed ranges, with larger shards submitted first."""
    count = min(count, len(FIRST_RUN_SEEDS))
    sizes = [len(FIRST_RUN_SEEDS) // count + (i < len(FIRST_RUN_SEEDS) % count) for i in range(count)]
    offset = 0
    result = []
    for i, size in enumerate(sizes):
        result.append((i, offset, size))
        offset += size
    return result


def merge_shards(name, evidence, results):
    folder = evidence / name
    rows = []
    problems = []
    log_parts = []
    elapsed = max((r[3] for r in results.values()), default=0)
    for shard, result in sorted(results.items()):
        _, reason, log, _ = result
        log_parts.append(f"=== shard {shard[0]} ===\n" + log.read_text(encoding="utf-8", errors="replace"))
        if reason:
            problems.append(f"shard {shard[0]}: {reason}")
        expected = set(FIRST_RUN_SEEDS[shard[1]:shard[1] + shard[2]])
        found = set()
        for path in log.parent.glob("run-*.json"):
            # The test also keeps its per-seed scratch saves under this prefix.
            if re.fullmatch(r"run-\d+-\d+-\d+\.json", path.name):
                continue
            try:
                row = json.loads(path.read_text(encoding="utf-8"))
                seed = row["seed"]
                if type(seed) is not int or path.name != f"run-{seed}.json" or seed not in expected or seed in found:
                    raise ValueError("unexpected or duplicate seed")
                if row["outcome"] not in ("hunt", "destroyed", "incomplete") or type(row["purchased"]) is not bool:
                    raise ValueError("invalid outcome or purchase")
                float(row["elapsed"])
                found.add(seed)
                rows.append(row)
            except (OSError, ValueError, TypeError, KeyError) as error:
                problems.append(f"{path.name}: {error}")
        if found != expected:
            problems.append(f"shard {shard[0]} missing seeds: {sorted(expected - found)}")
    seeds = [row["seed"] for row in rows]
    if len(seeds) != len(FIRST_RUN_SEEDS) or set(seeds) != set(FIRST_RUN_SEEDS):
        problems.append("expected all 10 distinct seeds")
    hunts = sum(row["outcome"] == "hunt" for row in rows)
    required = 9 if name == "r3_first_runs_easy" else 6
    if hunts < required:
        problems.append(f"requires {required}/10 prey defeats, got {hunts}")
    purchases = sum(row["purchased"] for row in rows)
    mean = sum(float(row["elapsed"]) for row in rows) / max(1, len(rows))
    summary = (f"SUMMARY completed={len(rows)} distinct_seeds={len(set(seeds))} "
               f"hunt_failures={len(rows)-hunts} hunts={hunts} sword_purchased={purchases} "
               f"mean_seconds={mean:.2f} wall_seconds={elapsed:.2f} failures={len(problems)}")
    text = "\n".join(log_parts + [*("FAIL " + p for p in problems), summary]) + "\n"
    (folder / "suite.log").write_text(text, encoding="utf-8")
    (folder / "firsthunt.txt").write_text(text, encoding="utf-8")
    return name, "; ".join(problems) or None, folder / "suite.log", elapsed


def report(result):
    name, reason, log, seconds = result
    if reason:
        print(f"FAIL {name} ({seconds:.1f}s): {reason}\n{log}", flush=True)
        lines = log.read_text(encoding="utf-8", errors="replace").splitlines()
        errors = [line for line in lines if SCRIPT_ERRORS.search(line)]
        print("\n".join(dict.fromkeys(errors[:20] + lines[-40:])), flush=True)
    else:
        print(f"PASS {name} ({seconds:.1f}s)", flush=True)
    return not reason


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("suites", nargs="*", help="suite names to run (default: all)")
    parser.add_argument("--list", action="store_true", help="list discovered suites without running Godot")
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN"), help="Godot executable (or GODOT_BIN)")
    parser.add_argument("--output", type=Path, default=ROOT / "test-results", help="parent directory for run evidence")
    parser.add_argument("--jobs", type=int, default=4, help="maximum concurrent suites")
    parser.add_argument("--shards", type=int, default=2, help="first expedition seed shards (default: 2)")
    parser.add_argument("--skip-first-runs", action="store_true",
                        help="leave out the long first-expedition simulations (pc_check runs them as first_runs)")
    args = parser.parse_args()
    suites = discover()
    if not suites:
        parser.error("no independent GDScript suites discovered")
    if "r3_first_runs" not in suites:
        parser.error("native first expedition suite is missing")
    suites["r3_first_runs_easy"] = suites["r3_first_runs"]
    suites["p1_first_expeditions"] = TESTS / "p1_first_expeditions.py"
    if args.suites:
        unknown = sorted(set(args.suites) - suites.keys())
        if unknown:
            parser.error(f"unknown suites: {', '.join(unknown)}")
        suites = {name: suites[name] for name in dict.fromkeys(args.suites)}
    if args.skip_first_runs:
        for name in NATIVE_FIRST_RUNS | {"p1_first_expeditions"}:
            suites.pop(name, None)
        print("first expedition simulations skipped (run as first_runs)", flush=True)
    if args.list:
        print(*suites, sep="\n")
        print(f"{len(suites)} suites")
        return 0
    if args.shards < 1:
        parser.error("--shards must be positive")
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    godot = godot_executable(args.godot)
    if godot is None:
        parser.error("specify a Godot executable with --godot or GODOT_BIN")

    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    evidence = Path(tempfile.mkdtemp(prefix="run-", dir=output))
    print(f"Evidence: {evidence}", flush=True)
    with tempfile.TemporaryDirectory(prefix="forest-hunt-qa-") as directory:
        scratch = Path(directory)
        log = evidence / "import.log"
        start = time.monotonic()
        reason = run_process([godot, "--headless", "--path", PROJECT.as_posix(), "--import"],
                             ROOT, isolated_env(scratch / "import"), log, 480)
        if not report(("project import", reason, log, time.monotonic() - start)):
            return 1

        print(f"Running {len(suites)} suites", flush=True)
        # Start long-running simulations alongside the shorter suites.
        long_running = NATIVE_FIRST_RUNS | {"p1_first_expeditions"}
        order = sorted(suites, key=lambda name: name not in long_running)
        work = []
        for name in order:
            if name in NATIVE_FIRST_RUNS and args.shards > 1:
                work.extend((name, shard) for shard in shard_plan(args.shards))
            else:
                work.append((name, None))
        # The two native simulations and the other long suite start before short suites.
        work.sort(key=lambda item: (item[0] not in long_running,
                                    -(item[1][2] if item[1] else len(FIRST_RUN_SEEDS))))
        shard_results = {}
        passed = 0
        with ThreadPoolExecutor(max_workers=args.jobs) as pool:
            futures = {pool.submit(run_suite, name, suites[name], godot, evidence, scratch, shard): (name, shard)
                       for name, shard in work}
            for future in as_completed(futures):
                name, shard = futures[future]
                result = future.result()
                if shard is None:
                    passed += report(result)
                else:
                    shard_results.setdefault(name, {})[shard] = result
        for name, results in shard_results.items():
            passed += report(merge_shards(name, evidence, results))

    summary = f"{passed}/{len(suites)} suites passed"
    print(summary, flush=True)
    (evidence / "summary.txt").write_text(summary + "\n", encoding="utf-8")
    return int(passed != len(suites))


if __name__ == "__main__":
    raise SystemExit(main())
