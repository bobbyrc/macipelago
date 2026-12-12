"""Spike 2: does Universal Tracker's core run with no GUI, fed only settings rebuilt from slot_data?"""
import logging, random, sys, tempfile, time
import yaml
sys.argv = ["x"]
import spike_adapter_lib as A  # generate / slot_data_to_options / reachable
from NetUtils import NetworkItem
from worlds.tracker.TrackerCore import TrackerCore

assert "kivy" not in sys.modules, "GUI toolkit got imported"
rng = random.Random(3)
for seed, opts in ((100, {}), (102, None)):
    if opts is None:  # randomised scalar options, same recipe as spike 1
        sd0 = A.generate({}, 1).worlds[1].fill_slot_data()
        opts = {k: "random" for k, v in sd0.items() if k not in A.EXTRA and not isinstance(v, (list, set, dict))}
        opts["hm_requirements"] = "random"
    truth = A.generate(opts, seed)
    w = truth.worlds[1]
    sd = w.fill_slot_data()
    d = tempfile.mkdtemp()
    with open(d + "/p.yaml", "w") as f:
        yaml.dump({"name": "P", "game": A.GAME, A.GAME: A.slot_data_to_options(sd)}, f)
    core = TrackerCore(logging.getLogger("ut"), False, False)
    core.game, core.slot_name, core.slot, core.team = A.GAME, "P", 1, 0
    core.player_folder_override = d
    t = time.perf_counter(); core.run_generator(); core.initalize_tracker_core(type(w), sd); build = time.perf_counter() - t
    assert core.multiworld is not None, core.gen_error
    core.set_missing_locations({l.address for l in truth.get_locations(1) if l.address is not None})
    pool = sorted({l.item.name for l in truth.get_locations(1) if l.item and l.item.advancement and l.item.code})
    mism, upd = 0, 0.0
    for _ in range(20):
        items = rng.sample(pool, rng.randint(0, len(pool)))
        core.set_items_received([NetworkItem(w.item_name_to_id[n], -1, 1, 1) for n in items])
        t = time.time(); st = core.updateTracker(); upd += time.time() - t
        got = {l.name for l in core.multiworld.get_reachable_locations(st.state, core.player_id) if l.address is not None}
        mism += got != A.reachable(truth, items)
    print("   sanity: own world object", core.multiworld is not truth, "locations", len([l for l in core.multiworld.get_locations(core.player_id) if l.address]), "nonempty sample", len(got))
    print(f"seed {seed}: build {build:.2f}s, update avg {upd/20*1000:.0f} ms, mismatches {mism}/20, "
          f"last in-logic count {len(st.in_logic_locations)}, kivy loaded={'kivy' in sys.modules}")
