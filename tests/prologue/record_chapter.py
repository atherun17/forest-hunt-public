"""Record one playable chapter at 1280×720, 30 fps, using the shared Godot slot."""
import argparse
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/ci"))
from pc_check import godot_path, godot_slot


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("chapter", type=int, choices=range(1, 10))
    parser.add_argument("movie", type=Path, help="destination .avi file")
    parser.add_argument("--miss-first-charge", action="store_true", help="hold still through one real charge for QA")
    args = parser.parse_args()
    movie = args.movie.resolve()
    if movie.suffix.lower() != ".avi":
        parser.error("use an .avi destination")
    engine = godot_path()
    if not engine:
        parser.error("set GODOT_BIN to the Godot 4.7.2 executable")
    movie.parent.mkdir(parents=True, exist_ok=True)
    command = [engine, "--path", str(ROOT / "proto"), "--resolution", "1280x720",
               "--fixed-fps", "30", "--write-movie", str(movie),
               "--script", str(Path(__file__).with_name("play_chapter.gd")),
               "--", f"--chapter={args.chapter}"]
    if args.miss_first_charge:
        command.append("--miss-first-charge")
    with godot_slot():
        imported = subprocess.run([engine, "--headless", "--path", str(ROOT / "proto"), "--import"], cwd=ROOT)
        if imported.returncode:
            return imported.returncode
        return subprocess.run(command, cwd=ROOT).returncode


if __name__ == "__main__":
    sys.exit(main())
