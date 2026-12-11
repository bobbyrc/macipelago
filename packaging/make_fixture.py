"""Writes packaging/fixtures/emerald-seed100.jsonl: the helper's start line plus two items lines.

Run from helper/.dev/Archipelago, as helper/test.sh does:
  SKIP_REQUIREMENTS_UPDATE=1 PYTHONPATH="<repo>/helper:." ../venv/bin/python <repo>/packaging/make_fixture.py
"""
import json
from pathlib import Path

from test_availability import GAME, generate, slot_data_of

truth = generate({}, 100)
w = truth.worlds[1]
locs = [l.address for l in truth.get_locations(1) if l.address is not None]
start = {"cmd": "start", "game": GAME, "slot": 1, "slot_data": slot_data_of(truth), "slot_name": "P",
         "team": 0, "locations": locs}
cut, badge = w.item_name_to_id["HM01 Cut"], w.item_name_to_id["Stone Badge"]
lines = [start, {"cmd": "items", "items": []}, {"cmd": "items", "items": [[i, -1, 1, 1] for i in (cut, badge)]}]
out = Path(__file__).resolve().parent / "fixtures" / "emerald-seed100.jsonl"
out.write_text("".join(json.dumps(l) + "\n" for l in lines))
print(f"wrote {out}")
