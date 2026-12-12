import unittest

from worlds.pokemon_emerald.locations import VISITED_EVENT_NAME_TO_ID, BLACKLIST_OPTION_TO_VISITED_EVENT
from adapters import ADAPTERS, emerald_options

BASE = {"goal": 0, "free_fly_location": 0, "free_fly_location_id": 0, "world_version": "2.4.1",
        "remove_roadblocks": ["Route 110 Aqua Grunts"], "hm_requirements": {"HM02 Fly": ["Feather Badge"]}}

class EmeraldAdapter(unittest.TestCase):
    def test_registered(self): self.assertIs(ADAPTERS["Pokemon Emerald"], emerald_options)
    def test_copies_options_and_drops_server_only_keys(self):
        o = emerald_options(BASE)
        self.assertEqual(o["goal"], 0); self.assertEqual(o["remove_roadblocks"], ["Route 110 Aqua Grunts"])
        for k in ("free_fly_location_id", "world_version"): self.assertNotIn(k, o)
        self.assertEqual(o["hm_requirements"], "vanilla"); self.assertNotIn("free_fly_blacklist", o)
    def test_fly_without_badge(self):
        self.assertEqual(emerald_options({**BASE, "hm_requirements": {"HM02 Fly": 0}})["hm_requirements"], "fly_without_badge")
    def test_free_fly_city_is_pinned(self):
        fortree = VISITED_EVENT_NAME_TO_ID["EVENT_VISITED_FORTREE_CITY"]
        o = emerald_options({**BASE, "free_fly_location": 1, "free_fly_location_id": fortree})
        self.assertEqual(set(BLACKLIST_OPTION_TO_VISITED_EVENT) - set(o["free_fly_blacklist"]), {"Fortree City"})

if __name__ == "__main__":
    unittest.main()
