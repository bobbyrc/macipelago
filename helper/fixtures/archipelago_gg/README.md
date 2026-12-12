Recorded from archipelago.gg for `helper/test_host.py`; tests never contact the site.

- `uploads.html`: a read-only GET of https://archipelago.gg/uploads on 2026-12-12 (the upload form: POST, field `file`).
- `uploads-rejected.html`: the same page with the flash message that `WebHostLib/upload.py` (Archipelago e460ba5)
  shows when it refuses a file, rendered the way `pageWrapper.html` renders flashes (`<div class="user-message">`).
- `room_status-*.json`: the shape `/api/room_status/<room>` returns (`WebHostLib/api/room.py`), before the room has
  started (`last_port` 0) and after.
