"""Los presets del Strategy Tester están al día con los inputs del EA y no cambian la estrategia."""
import json
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "Python" / "backtesting"))
import make_tester_presets as mp  # noqa: E402


class TesterPresets(unittest.TestCase):
    def test_files_up_to_date(self):
        for name, ov in mp.PRESETS.items():
            raw = (mp.OUT / name).read_bytes()
            self.assertEqual(raw.decode("utf-16"), mp.preset_text(ov), name)
            self.assertNotIn("\r\r", raw.decode("utf-16"))

    def test_strategy_values_are_baseline(self):
        base = json.loads((ROOT / "research" / "configs" / "baseline.json").read_text(encoding="utf-8"))["inputs"]
        for name, ov in mp.PRESETS.items():
            vals = dict(ln.split("=", 1) for ln in mp.preset_text(ov).splitlines() if not ln.startswith(";"))
            self.assertEqual(set(vals), {n for _, n, _ in mp.ea_inputs()})
            for k, b in base.items():
                if k.startswith(("InpExport", "InpLog")):
                    continue
                v = vals[k].split("||")[0]
                ok = v == b if isinstance(b, str) else (v == str(b).lower() if isinstance(b, bool) else float(v) == float(b))
                self.assertTrue(ok, f"{name}: {k}={v}, baseline {b}")


if __name__ == "__main__":
    unittest.main()
