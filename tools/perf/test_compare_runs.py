from argparse import Namespace
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import compare_runs


class CompareRunsTest(unittest.TestCase):
    # Null als Referenz
    def test_perf_27_4(self):
        self.assertIsNone(compare_runs.ratio(2, 0))

    # Zeitverhältnis und fehlende Metadaten
    def test_perf_27_5(self):
        self.assertAlmostEqual(compare_runs.ratio(9, 10), 0.9)
        self.assertFalse(compare_runs.compatible({}, {}))

    def setUp(self):
        self.baseline = {
            "schema": 1, "seed": 1, "scene": "res://scenes/overworld/overworld.tscn",
            "backend": "native-3", "device": "Vulkan Forward+", "machine": "workstation",
            "resolution": [1920, 1080], "map_size": 2000, "route": "stream",
            "route_seconds": 30, "route_stress": False, "weather": "clear",
            "agents": {"sheep": 12, "villagers": 2, "smoothed_tick_ms": {"simulation": 0.1}},
            "session_id": "session", "revision": "abc", "spot": "stream",
            "target": [50, 50], "distance": 36, "pitch": -60, "yaw": 360,
            "settings": {"time": "10", "fps-report": "30"},
        }

    def test_accepts_declared_time_and_variable_agent_timings(self):
        candidate = self.baseline | {
            "settings": {"time": "12", "fps-report": "30"},
            "agents": {"sheep": 12, "villagers": 2, "smoothed_tick_ms": {"simulation": 0.2}},
        }
        self.assertTrue(compare_runs.compatible(self.baseline, candidate, "time"))
        self.assertFalse(compare_runs.compatible(self.baseline, candidate))

    def test_rejects_other_session_even_when_time_is_declared(self):
        candidate = self.baseline | {
            "session_id": "other", "settings": {"time": "12", "fps-report": "30"},
        }
        self.assertFalse(compare_runs.compatible(self.baseline, candidate, "time"))

    def test_rejects_missing_field_on_both_sides(self):
        del self.baseline["resolution"]
        self.assertFalse(compare_runs.compatible(self.baseline, self.baseline))

    def test_classifies_unusable_runs(self):
        absent = (2000, "stream", 1)
        repeated = (2000, "stream", 2)
        crashed = (2000, "stream", 3)
        skipped = (2000, "stream", 4)
        present = (2000, "stream", 5)
        rows = {
            repeated: [{"status": "ok"}, {"status": "ok"}],
            crashed: [{"status": "crashed"}],
            skipped: [{"status": "skipped"}],
            present: [{"status": "ok"}],
        }
        self.assertEqual(
            [compare_runs.run_status(rows.get(key, [])) for key in (absent, repeated, crashed, skipped, present)],
            ["missing", "duplicate", "crashed", "skipped", "ok"],
        )

    def test_median_of_paired_ratios_excludes_unavailable_values(self):
        baseline = (2, 4, 8, 16, 32)
        candidate = (1, 4, 12, 32, 96)
        self.assertEqual(compare_runs.paired_summary(zip(candidate, baseline)), (1.5, 0.5, 3.0, 5))
        self.assertEqual(compare_runs.paired_summary([(2, 0), (3, None)]), (None, None, None, 0))

    def test_accepts_static_metadata_without_route_timing(self):
        static = self.baseline | {"route": "static", "route_seconds": None, "route_stress": None}
        self.assertTrue(compare_runs.compatible(static, static))

    def test_excludes_pair_with_resolution_drift(self):
        first = (2000, "stream", 1)
        second = (2000, "stream", 2)
        baseline = self.baseline | {"status": "ok"}
        candidate = baseline | {"settings": {"time": "12", "fps-report": "30"}}
        groups, problems = compare_runs.compare(
            {first, second},
            {first: [baseline], second: [baseline | {"resolution": [1280, 720]}]},
            {first: [candidate], second: [candidate | {"resolution": [1280, 720]}]},
            "time",
        )
        self.assertEqual(groups[2000, "stream"], [(baseline, candidate)])
        self.assertEqual(len(problems), 1)

    def test_nonzero_process_exit_overrides_a_perf_report(self):
        with TemporaryDirectory() as directory:
            prefix = Path(directory) / "run"
            prefix.with_suffix(".log").write_text('[INFO] [PerfJSON] {"spot":"stream","map_size":2000}\n')
            row = compare_runs.capture(Namespace(prefix=prefix, pair=1, spot="stream", size=2000, exit_code=137))
        self.assertEqual(row["status"], "crashed")
        self.assertEqual(row["reason"], "exit 137")

    def test_two_perf_json_lines_are_duplicate_even_if_the_process_succeeds(self):
        with TemporaryDirectory() as directory:
            prefix = Path(directory) / "run"
            prefix.with_suffix(".log").write_text('[INFO] [PerfJSON] {}\n' * 2)
            row = compare_runs.capture(Namespace(prefix=prefix, pair=1, spot="stream", size=2000, exit_code=0))
        self.assertEqual(row["status"], "duplicate")

    def test_skip_remaining_preserves_a_failed_attempt(self):
        with TemporaryDirectory() as directory:
            baseline = Path(directory) / "baseline"
            baseline.mkdir()
            (baseline / "expected.tsv").write_text("2000\tstream\t1\n5000\tstream\t1\n")
            runs = baseline / "runs.jsonl"
            crash = {"spot": "stream", "map_size": 2000, "pair": 1, "status": "crashed"}
            runs.write_text(json.dumps(crash) + "\n")
            compare_runs.skip_remaining(Namespace(directory=baseline.parent, reason="memory guard"))
            first, second = map(json.loads, runs.read_text().splitlines())
        self.assertEqual(first, crash)
        self.assertEqual(second, {
            "spot": "stream", "map_size": 5000, "pair": 1, "status": "skipped", "reason": "memory guard",
        })
