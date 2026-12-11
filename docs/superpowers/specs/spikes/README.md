# Availability spikes (throwaway, kept as evidence)

These back the "Availability" section of `../2026-12-09-client-tracker-ui-design.md`.

- `spike_adapter_lib.py`: rebuilds a Pokémon Emerald world from the server's `slot_data` alone and
  compares reachable checks against the real generation.
- `spike_ut.py`: runs Universal Tracker's `TrackerCore` with no GUI on the adapter's output.

To run: check out Archipelago 0.6.9 (commit e460ba5), copy `worlds/tracker` from
FarisTheAncient/Archipelago v0.3.9 into it, create an empty `Players/` folder, install its
requirements into a Python 3.13 venv, put the vanilla Emerald ROM where `host.yaml` expects it,
then from the Archipelago folder run `python /path/to/spike_ut.py` with these files on `PYTHONPATH`.
