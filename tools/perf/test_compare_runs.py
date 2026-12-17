from argparse import Namespace
from contextlib import redirect_stderr, redirect_stdout
from io import StringIO
import json
from pathlib import Path
from shutil import copyfile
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
            "target": [50, 50], "distance": 36, "pitch": -60, "yaw": 360, "padding": "native",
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

    def test_rejects_each_metadata_change_in_isolation(self):
        changes = {
            "schema": 2,
            "seed": 2,
            "scene": "res://scenes/asset_preview/asset_preview.tscn",
            "backend": "gdscript",
            "device": "Vulkan Mobile",
            "machine": "laptop",
            "resolution": [1280, 720],
            "map_size": 5000,
            "route": "bounded",
            "route_seconds": 60,
            "route_stress": True,
            "weather": "storm",
            "session_id": "other",
            "revision": "def",
            "spot": "river",
            "target": [22, 45],
            "distance": 30,
            "pitch": -55,
            "yaw": 20,
            "padding": "script",
        }
        for field, value in changes.items():
            with self.subTest(field=field):
                self.assertFalse(compare_runs.compatible(self.baseline, self.baseline | {field: value}))

        for field, value in {"sheep": 13, "villagers": 3}.items():
            with self.subTest(field=f"agents.{field}"):
                agents = self.baseline["agents"] | {field: value}
                self.assertFalse(compare_runs.compatible(self.baseline, self.baseline | {"agents": agents}))

    def test_only_declared_setting_can_change(self):
        cases = (
            ({"time": "12"}, "time", True),
            ({"fps-report": "60"}, None, False),
            ({"time": "12", "fps-report": "60"}, "time", False),
        )
        for changes, experiment, expected in cases:
            with self.subTest(changes=changes, experiment=experiment):
                candidate = self.baseline | {"settings": self.baseline["settings"] | changes}
                self.assertEqual(compare_runs.compatible(self.baseline, candidate, experiment), expected)

    def test_chunk_padding_experiment_needs_differing_effective_paddings(self):
        def side(padding, mode=None):
            settings = self.baseline["settings"] | ({"chunk-padding": mode} if mode else {})
            return self.baseline | {"padding": padding, "settings": settings}

        compatible = compare_runs.compatible
        self.assertTrue(compatible(side("native"), side("script", "script"), "chunk-padding"))
        self.assertFalse(compatible(side("native"), side("script", "script")))
        self.assertFalse(compatible(side("script"), side("script", "script"), "chunk-padding"))
        self.assertFalse(compatible(side("native"), side("script", "native"), "chunk-padding"))
        self.assertFalse(compatible(side("native"), side("script"), "time"))
        self.assertFalse(compatible(side("native"), side("script", "script"), "time"))

    def test_missing_padding_only_passes_when_unrelated_and_on_both_sides(self):
        legacy = {k: v for k, v in self.baseline.items() if k != "padding"}
        later = legacy | {"settings": {"time": "12", "fps-report": "30"}}
        self.assertTrue(compare_runs.compatible(legacy, later, "time"))
        self.assertFalse(compare_runs.compatible(legacy, self.baseline | {"settings": later["settings"]}, "time"))
        self.assertFalse(compare_runs.compatible(self.baseline | {"settings": later["settings"]}, later, "time"))
        script = self.baseline | {"padding": "script", "settings": {**self.baseline["settings"], "chunk-padding": "script"}}
        self.assertFalse(compare_runs.compatible(legacy, script, "chunk-padding"))
        self.assertFalse(compare_runs.compatible(script, legacy, "chunk-padding"))
        self.assertFalse(compare_runs.valid_metadata(self.baseline | {"padding": ""}))

    def test_each_experiment_may_change_only_its_own_reported_fields(self):
        clear = self.baseline["settings"]
        storm = self.baseline | {"weather": "storm", "settings": clear | {"weather": "storm"}}
        crowd = self.baseline | {"agents": {"sheep": 500, "villagers": 1000}, "settings": clear | {"agents": "500,1000"}}
        self.assertTrue(compare_runs.compatible(self.baseline, storm, "weather"))
        self.assertFalse(compare_runs.compatible(self.baseline, storm, "time"))
        self.assertFalse(compare_runs.compatible(self.baseline, storm | {"agents": crowd["agents"]}, "weather"))
        self.assertTrue(compare_runs.compatible(self.baseline, crowd, "agents"))
        self.assertFalse(compare_runs.compatible(self.baseline, crowd | {"weather": "storm"}, "agents"))
        self.assertFalse(compare_runs.compatible(self.baseline, crowd, "weather"))

    def test_meshing_percentiles_are_reported_and_tolerate_static_runs(self):
        by_name = {name: (path, scale) for name, path, scale in compare_runs.METRICS}
        row = self.baseline | {"region_stats": {"meshing_ms": {"p50": 3.5, "p95": 7.0}}}
        for name, expected in (("Meshing p50 (ms)", 3.5), ("Meshing p95 (ms)", 7.0)):
            self.assertEqual(compare_runs.metric(row, *by_name[name]), expected)
            self.assertIsNone(compare_runs.metric(self.baseline | {"region_stats": None}, *by_name[name]))
            self.assertIsNone(compare_runs.metric(self.baseline, *by_name[name]))
        groups = {(2000, "cabin"): [(row, row | {"region_stats": {"meshing_ms": {"p50": 1.75, "p95": 3.5}}})]}
        table = "\n".join(compare_runs.comparison_table(groups))
        self.assertIn("| Meshing p50 (ms) | 3.5 | 1.75 | 0.5 | 0.5–0.5 | 1 |", table)

    def test_warm_up_pair_is_left_out_of_the_comparison(self):
        warm = self.baseline | {"pair": 0, "spot": "cabin"}
        measured = self.baseline | {"pair": 1, "spot": "cabin"}
        expected = {(2000, "cabin", 0), (2000, "cabin", 1)}
        rows = {key: [{"status": "ok"} | (warm if key[2] == 0 else measured)] for key in expected}
        groups, problems = compare_runs.compare(expected, rows, rows, None)
        self.assertEqual(problems, [])
        self.assertEqual(len(groups[2000, "cabin"]), 1)
        self.assertIs(groups[2000, "cabin"][0][0], rows[2000, "cabin", 1][0])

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

    def test_capture_reads_emitted_route_log(self):
        fixture = Path(__file__).with_name("fixtures") / "stream-route"
        with TemporaryDirectory() as directory:
            prefix = Path(directory) / fixture.name
            for suffix in (".log", ".csv"):
                copyfile(fixture.with_suffix(suffix), prefix.with_suffix(suffix))
            prefix.with_suffix(".rss").write_text("1295940\n")
            row = compare_runs.capture(Namespace(
                prefix=prefix, pair=1, spot="stream", size=20000, exit_code=0,
                scene="res://scenes/overworld/overworld.tscn", settings=["--route=stream"],
            ))
        self.assertEqual(row["status"], "ok", row)
        self.assertEqual((row["route"], row["route_seconds"], row["route_stress"]), ("stream", 30, True))
        self.assertEqual(row["reload_ms"], 0)
        self.assertEqual(row["missing_visible_max"], 1)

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


class LadderTest(unittest.TestCase):
    def setUp(self):
        self.directory = Path(self.enterContext(TemporaryDirectory()))
        self.variant = self.directory / "baseline"
        self.variant.mkdir()
        self.enterContext(redirect_stdout(StringIO()))
        self.enterContext(redirect_stderr(StringIO()))

    def write_runs(self, *samples):
        rows = [
            {"spot": "stream", "pair": 1, "status": "ok"} | sample
            for sample in samples
        ]
        (self.variant / "expected.tsv").write_text("".join(f"{row['map_size']}\tstream\t1\n" for row in rows))
        (self.variant / "runs.jsonl").write_text("".join(json.dumps(row) + "\n" for row in rows))

    def run_ladder(self, previous, size, next_size):
        return compare_runs.ladder(Namespace(
            directory=self.directory, previous=previous, size=size, next_size=next_size,
        ))

    def test_stops_when_extrapolated_peak_exceeds_five_gib(self):
        self.write_runs(
            {"map_size": 2000, "peak_rss_kib": 2048 * 1024, "first_visible_ms": 1000},
            {"map_size": 5000, "peak_rss_kib": 2048 * 1024, "scope_peak_kib": 3328 * 1024,
             "first_visible_ms": 2000},
        )
        # A 3,000-voxel step forecasts 4.5 GiB. A 5,000-voxel step forecasts about 5.33 GiB.
        self.assertTrue(self.run_ladder(2000, 5000, 8000))
        self.assertFalse(self.run_ladder(2000, 5000, 10000))

    def test_stops_when_first_view_reaches_120_seconds(self):
        self.write_runs({"map_size": 2000, "peak_rss_kib": 1024**2, "first_visible_ms": 120_000})
        self.assertFalse(self.run_ladder(0, 2000, 5000))

    def test_first_rung_can_advance_without_a_previous_measurement(self):
        self.write_runs({"map_size": 2000, "peak_rss_kib": 1024**2, "first_visible_ms": 119_999})
        self.assertTrue(self.run_ladder(0, 2000, 5000))

    def test_rejects_missing_first_view(self):
        self.write_runs({"map_size": 2000, "peak_rss_kib": 1024**2})
        with self.assertRaisesRegex(ValueError, "no complete first-view measurement"):
            self.run_ladder(0, 2000, 5000)
