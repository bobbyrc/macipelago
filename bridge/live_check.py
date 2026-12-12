"""Live check: Archipelago's BizHawk client functions -> bridge -> real RetroArch + mGBA.

Start RetroArch with network commands on and a GBA ROM whose bytes at 0x108 read
"pokemon emerald version" and a counter at 0x02000000 (make_test_rom.py), start ra_bizhawk_bridge.py, then:
AP_SRC=/path/to/Archipelago python3 live_check.py
"""

import asyncio
import time

from test_bridge import load_ap_bizhawk


async def main() -> None:
    bh = load_ap_bizhawk()
    ctx = bh.BizHawkContext()
    assert await bh.connect(ctx), "bridge not listening on 43055-43059"
    assert await bh.get_script_version(ctx) == 1
    print("system:", await bh.get_system(ctx), "hash:", await bh.get_hash(ctx))

    # The exact read Pokemon Emerald's validate_rom makes.
    (name,) = await bh.read(ctx, [(0x108, 32, "ROM")])
    print("ROM name at 0x108:", bytes(b for b in name if b).decode("ascii"))
    assert name.startswith(b"pokemon emerald version")

    # Guarded write into EWRAM, the pattern Emerald uses to hand over received items.
    await bh.write(ctx, [(0x0200_0100, [0xAA], "System Bus")])
    assert await bh.guarded_write(ctx, [(0x0200_0104, [1, 2, 3, 4], "System Bus")], [(0x0200_0100, [0xAA], "System Bus")])
    assert not await bh.guarded_write(ctx, [(0x0200_0104, [9, 9, 9, 9], "System Bus")], [(0x0200_0100, [0xBB], "System Bus")])
    (got,) = await bh.read(ctx, [(0x0200_0104, 4, "System Bus")])
    assert got == b"\x01\x02\x03\x04", got
    print("guarded write: ok (passing guard wrote, failing guard did not)")

    # A guarded write pauses the game for a couple of frames; it must resume afterwards.
    t0 = time.perf_counter()
    await bh.guarded_write(ctx, [(0x0200_0108, [7], "System Bus")], [(0x108, b"poke", "ROM")])
    print(f"guarded write while playing: {(time.perf_counter() - t0) * 1000:.0f} ms")
    (c1,) = await bh.read(ctx, [(0x0200_0000, 4, "System Bus")])
    (c2,) = await bh.read(ctx, [(0x0200_0000, 4, "System Bus")])
    assert c1 != c2, "game did not resume after the guarded write"
    print("game resumed: counter still moving")

    # Emerald's per-tick shape: 2 reads + 3 guarded reads of up to 0x96 bytes.
    n, t0 = 50, time.perf_counter()
    for _ in range(n):
        await bh.read(ctx, [(0x0300_0000, 4, "System Bus"), (0x0300_0004, 4, "System Bus")])
        for _ in range(3):
            await bh.guarded_read(ctx, [(0x0200_1450, 0x96, "System Bus")], [(0x0200_0100, [0xAA], "System Bus")])
    per_tick = (time.perf_counter() - t0) / n * 1000
    print(f"Emerald-shaped tick: {per_tick:.1f} ms (client polls every 125 ms)")
    bh.disconnect(ctx)


if __name__ == "__main__":
    asyncio.run(main())
