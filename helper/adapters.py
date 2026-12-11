"""Per-game adapters: server slot_data -> the game's options section of a settings file."""
from typing import Callable

_SERVER_ONLY = ("free_fly_location_id", "hm_requirements", "world_version")


def emerald_options(slot_data: dict) -> dict:
    # Imported here so importing this module loads no world.
    from worlds.pokemon_emerald.locations import BLACKLIST_OPTION_TO_VISITED_EVENT, VISITED_EVENT_NAME_TO_ID

    opts = {k: v for k, v in slot_data.items() if k not in _SERVER_ONLY}
    opts["hm_requirements"] = "fly_without_badge" if slot_data["hm_requirements"]["HM02 Fly"] == 0 else "vanilla"
    if opts["free_fly_location"]:
        # The destination is random; pin it by blacklisting every other city.
        target = {v: k for k, v in VISITED_EVENT_NAME_TO_ID.items()}[slot_data["free_fly_location_id"]]
        opts["free_fly_blacklist"] = [c for c, ev in BLACKLIST_OPTION_TO_VISITED_EVENT.items() if ev != target]
    return opts


ADAPTERS: dict[str, Callable[[dict], dict]] = {"Pokemon Emerald": emerald_options}
