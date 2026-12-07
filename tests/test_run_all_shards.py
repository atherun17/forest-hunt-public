import importlib.util
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("run_all", Path(__file__).with_name("run_all.py"))
runner = importlib.util.module_from_spec(spec)
spec.loader.exec_module(runner)


class ShardTests(unittest.TestCase):
    def test_plan_covers_seeds_in_order(self):
        for n in (1, 2, 3, 10, 20):
            plan = runner.shard_plan(n)
            self.assertEqual([s for _, start, size in plan for s in runner.FIRST_RUN_SEEDS[start:start + size]], list(runner.FIRST_RUN_SEEDS))
            self.assertEqual([p[2] for p in plan], sorted((p[2] for p in plan), reverse=True))

    def test_command_and_legacy_folder(self):
        with tempfile.TemporaryDirectory(dir=Path(__file__).parents[1]) as tmp:
            base = Path(tmp)
            calls = []
            def fake(cmd, cwd, env, log, timeout):
                calls.append((cmd, log, timeout))
                log.write_text('ok', encoding='utf8')
            with patch.object(runner, 'run_process', fake):
                runner.run_suite('r3_first_runs', Path('test.gd'), 'godot', base, base / 'scratch')
                runner.run_suite('r3_first_runs_easy', Path('test.gd'), 'godot', base, base / 'scratch', (0, 0, 5))
            self.assertEqual(calls[0][1], base / 'r3_first_runs' / 'suite.log')
            self.assertNotIn('--runs=10', calls[0][0])
            self.assertEqual(calls[1][0][-3:], ['--difficulty=easy', '--seed-offset=0', '--runs=5'])
            self.assertEqual(calls[1][2], 2400)

    def make_results(self, base, hunts=10, fail=False, missing=False, name='r3_first_runs_easy'):
        results = {}
        for shard in runner.shard_plan(2):
            folder = base / name / f'shard-{shard[0]:02d}'
            folder.mkdir(parents=True)
            log = folder / 'suite.log'
            log.write_text('shard log\n', encoding='utf8')
            (folder / 'run-1911-123-456.json').write_text('{}', encoding='utf8')
            for seed in runner.FIRST_RUN_SEEDS[shard[1]:shard[1]+shard[2]]:
                if missing and seed == 1911:
                    continue
                row = {'seed': seed, 'outcome': 'hunt' if seed < 1911 + hunts else 'destroyed', 'purchased': True, 'elapsed': 100}
                (folder / f'run-{seed}.json').write_text(json.dumps(row), encoding='utf8')
            results[shard] = ('r3_first_runs_easy', 'exit code 1' if fail and shard[0] == 0 else None, log, 10)
        return results

    def test_merge_thresholds_and_failure_propagation(self):
        for hunts, fail, missing, expected in [(9, False, False, True), (8, False, False, False), (10, True, False, False), (10, False, True, False)]:
            with self.subTest(hunts=hunts, fail=fail, missing=missing), tempfile.TemporaryDirectory(dir=Path(__file__).parents[1]) as tmp:
                base = Path(tmp)
                results = self.make_results(base, hunts, fail, missing)
                result = runner.merge_shards('r3_first_runs_easy', base, results)
                self.assertEqual(result[1] is None, expected)
                self.assertIn('SUMMARY completed=', result[2].read_text(encoding='utf8'))
                self.assertTrue((result[2].parent / 'firsthunt.txt').is_file())

    def test_normal_threshold(self):
        for hunts in (5, 6):
            with tempfile.TemporaryDirectory(dir=Path(__file__).parents[1]) as tmp:
                base = Path(tmp)
                results = self.make_results(base, hunts, name='r3_first_runs')
                result = runner.merge_shards('r3_first_runs', base, results)
                self.assertEqual(result[1] is None, hunts == 6)


if __name__ == '__main__':
    unittest.main()
