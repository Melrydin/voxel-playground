"""Plans of benchmark.sh --pair and routes.sh --compare, run with the Godot runs stubbed out."""

from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest

HERE = Path(__file__).resolve().parent

# run_sample logs one line instead of starting Godot; the Python tool just logs its arguments.
STUB = r"""
set -uo pipefail
source "{script}"
PERF_TOOL="$STUB_TOOL"
run_sample() {{
    local variant="$1" size="$2" spot="$3" pair="$4"
    shift 5
    echo "run $variant $size $spot $pair $*" >> "$STUB_LOG"
}}
{main} {arguments}
echo "exit $?" >> "$STUB_LOG"
"""


class PairScriptsTest(unittest.TestCase):
    def setUp(self):
        self.directory = Path(self.enterContext(TemporaryDirectory()))
        self.log = self.directory / "log"
        tool = self.directory / "tool.py"
        tool.write_text(
            "import os, sys\nopen(os.environ['STUB_LOG'], 'a').write('tool ' + ' '.join(sys.argv[1:]) + '\\n')\n"
        )
        self.env = {
            "PATH": "/usr/bin:/bin", "STUB_LOG": str(self.log), "STUB_TOOL": str(tool),
            "PERF_RESULTS_DIR": str(self.directory / "results"), "TMPDIR": str(self.directory),
        }

    def run_script(self, script, main, arguments, **env):
        code = STUB.format(script=HERE / script, main=main, arguments=arguments)
        subprocess.run(["bash", "-c", code], env=self.env | env, check=True, capture_output=True)
        return self.log.read_text().splitlines()

    def runs(self, lines):
        return [line.split()[1:5] for line in lines if line.startswith("run ")]

    def test_benchmark_pair_alternates_the_order_and_starts_with_a_warm_up(self):
        lines = self.run_script(
            "benchmark.sh", "benchmark_pair_main", "--spots=cabin,far --pairs=3 8 -- --chunk-padding=script"
        )
        self.assertEqual(self.runs(lines), [
            ["baseline", "2000", "cabin", "0"], ["candidate", "2000", "cabin", "0"],
            ["baseline", "2000", "cabin", "1"], ["candidate", "2000", "cabin", "1"],
            ["baseline", "2000", "far", "1"], ["candidate", "2000", "far", "1"],
            ["candidate", "2000", "cabin", "2"], ["baseline", "2000", "cabin", "2"],
            ["candidate", "2000", "far", "2"], ["baseline", "2000", "far", "2"],
            ["baseline", "2000", "cabin", "3"], ["candidate", "2000", "cabin", "3"],
            ["baseline", "2000", "far", "3"], ["candidate", "2000", "far", "3"],
        ])
        candidate = next(line for line in lines if line.startswith("run candidate"))
        baseline = next(line for line in lines if line.startswith("run baseline"))
        self.assertIn("--chunk-padding=script", candidate)
        self.assertNotIn("chunk-padding", baseline)
        self.assertTrue(any(line.endswith("--experiment chunk-padding") for line in lines if line.startswith("tool report")))
        self.assertEqual(lines[-1], "exit 0")

    def test_benchmark_pair_expects_the_warm_up_only_for_the_first_spot(self):
        self.run_script("benchmark.sh", "benchmark_pair_main", "--spots=river,far --pairs=1 8 -- --season=3")
        expected = (next((self.directory / "results").glob("voxel-perf.*")) / "candidate" / "expected.tsv")
        self.assertEqual(expected.read_text().split("\n")[:-1], ["2000\triver\t0", "2000\triver\t1", "2000\tfar\t1"])

    def test_benchmark_pair_rejects_scripted_flags_and_bad_usage(self):
        for arguments in ("8 -- --spot=far", "8 -- --map-size=5000", "8 -- --time", "8 --", "x -- --a=b",
                          "--spots=nowhere 8 -- --a=b", "--pairs=0 8 -- --a=b"):
            with self.subTest(arguments=arguments):
                lines = self.run_script("benchmark.sh", "benchmark_pair_main", arguments)
                self.assertEqual(self.runs(lines), [])
                self.assertEqual(lines[-1], "exit 2")
                self.log.unlink()

    def test_routes_compare_pairs_the_flag_on_the_bounded_route(self):
        lines = self.run_script(
            "routes.sh", "routes_main", "--compare --chunk-padding=script", PERF_MAP_SIZES="2000", PERF_PAIRS="2"
        )
        self.assertEqual(self.runs(lines), [
            ["baseline", "2000", "bounded", "0"], ["candidate", "2000", "bounded", "0"],
            ["baseline", "2000", "bounded", "1"], ["candidate", "2000", "bounded", "1"],
            ["candidate", "2000", "bounded", "2"], ["baseline", "2000", "bounded", "2"],
        ])
        baseline = next(line for line in lines if line.startswith("run baseline"))
        candidate = next(line for line in lines if line.startswith("run candidate"))
        self.assertTrue(baseline.endswith("--route=bounded --fps-report=30 --time=10"), baseline)
        self.assertTrue(candidate.endswith("--route=bounded --fps-report=30 --time=10 --chunk-padding=script"), candidate)
        self.assertTrue(any(line.endswith("--experiment chunk-padding") for line in lines if line.startswith("tool report")))

    def test_routes_compare_time_replaces_the_baseline_time(self):
        lines = self.run_script("routes.sh", "routes_main", "--compare --time=12", PERF_MAP_SIZES="2000", PERF_PAIRS="1")
        candidate = next(line for line in lines if line.startswith("run candidate"))
        self.assertTrue(candidate.endswith("--route=bounded --fps-report=30 --time=12"), candidate)
        self.assertTrue(any(line.endswith("--experiment time") for line in lines if line.startswith("tool report")))

    def test_routes_reject_a_bad_hour_and_other_modes(self):
        for arguments in ("--compare --time=24", "--compare", "--compare --route=stream", "--bogus", "--baseline x"):
            with self.subTest(arguments=arguments):
                lines = self.run_script("routes.sh", "routes_main", arguments)
                self.assertEqual(lines, ["exit 2"])
                self.log.unlink()


if __name__ == "__main__":
    unittest.main()
