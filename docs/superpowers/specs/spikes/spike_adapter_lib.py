"""Spike: can Pokemon Emerald's rules be rebuilt from slot_data alone?

Truth: a real generation from a YAML with randomised options. Candidate: a second generation
from a YAML synthesised only from the truth world's slot_data. Compare reachable locations for
many random item sets. Run from the Archipelago source dir with its venv.
"""
import random
import sys
import tempfile

import yaml

sys.argv = ["x"]
import Generate  # noqa: E402
import Main  # noqa: E402
from BaseClasses import CollectionState  # noqa: E402
from worlds.pokemon_emerald.locations import BLACKLIST_OPTION_TO_VISITED_EVENT, VISITED_EVENT_NAME_TO_ID  # noqa: E402

GAME = "Pokemon Emerald"
EXTRA = ("free_fly_location_id", "hm_requirements", "world_version")


def generate(options: dict, seed: int):
    d = tempfile.mkdtemp()
    with open(d + "/p.yaml", "w") as f:
        yaml.dump({"name": "P", "game": GAME, GAME: options}, f)
    sys.argv = ["x", "--player_files_path", d, "--skip_output", "--seed", str(seed)]
    args, seed = Generate.main()
    return Main.main(args, seed)


def slot_data_to_options(sd: dict) -> dict:
    """The adapter under test: server slot_data -> a settings file's options."""
    opts = {k: v for k, v in sd.items() if k not in EXTRA}
    opts["hm_requirements"] = "fly_without_badge" if sd["hm_requirements"]["HM02 Fly"] == 0 else "vanilla"
    if opts["free_fly_location"]:
        # The destination is random; pin it by blacklisting every other city.
        target = {v: k for k, v in VISITED_EVENT_NAME_TO_ID.items()}[sd["free_fly_location_id"]]
        opts["free_fly_blacklist"] = [c for c, ev in BLACKLIST_OPTION_TO_VISITED_EVENT.items() if ev != target]
    return opts


def reachable(mw, item_names):
    state = CollectionState(mw)
    for n in item_names:
        state.collect(mw.worlds[1].create_item(n), True)
    events = [loc for loc in mw.get_locations(1) if loc.address is None]
    state.sweep_for_advancements(locations=events)  # events only: ignore whatever fill placed
    return {loc.name for loc in mw.get_reachable_locations(state, 1) if loc.address is not None}


def main():
    rng = random.Random(7)
    seeds, ok, bad = int(sys.argv[1]) if len(sys.argv) > 1 else 6, 0, 0
    default_keys = None
    for seed in range(100, 100 + seeds):
        # Randomise every option the server reports, except set-valued ones ("random" is not valid there).
        opts = {} if default_keys is None else {k: "random" for k in default_keys}
        opts["hm_requirements"] = "random" if default_keys else "vanilla"
        try:
            truth = generate(opts, seed)
        except Exception as exc:
            print(f"seed {seed}: truth generation failed: {type(exc).__name__}: {str(exc)[:90]}")
            continue
        sd = truth.worlds[1].fill_slot_data()
        if default_keys is None:
            default_keys = [k for k, v in sd.items() if k not in EXTRA and not isinstance(v, (list, set, dict))]
        cand = generate(slot_data_to_options(sd), seed + 5000)
        sd2 = cand.worlds[1].fill_slot_data()
        same_sd = {k: sd[k] for k in sd} == {k: sd2[k] for k in sd}
        locs_t = {l.name for l in truth.get_locations(1) if l.address is not None}
        locs_c = {l.name for l in cand.get_locations(1) if l.address is not None}
        pool = sorted({i.name for i in truth.itempool if i.advancement} |
                      {l.item.name for l in truth.get_locations(1) if l.item and l.item.advancement and l.item.code})
        mism = 0
        for _ in range(40):
            items = rng.sample(pool, rng.randint(0, len(pool)))
            if reachable(truth, items) != reachable(cand, items):
                mism += 1
        good = same_sd and locs_t == locs_c and mism == 0
        ok, bad = ok + good, bad + (not good)
        print(f"seed {seed}: slot_data match={same_sd} locations {len(locs_t)} vs {len(locs_c)} "
              f"same={locs_t == locs_c} reachability mismatches={mism}/40 progression items={len(pool)}")
        if not same_sd:
            print("   differing keys:", [k for k in sd if sd[k] != sd2.get(k)])
    print(f"RESULT: {ok} seeds identical, {bad} differ")



