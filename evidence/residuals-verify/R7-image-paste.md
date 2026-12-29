# R7 (audit R1 / image paste) — clipboard-image bridge: FIXED

**Verdict: FIXED.** The audit's R1 divergence ("Remote endpoint selection and
image paste remain incomplete") is resolved for the image-paste path: the
clipboard read, the wire encode, the key binding, and the dispatch bridge were
ALL missing in venule; each is now ported from herdr 0.9.5 and unit-tested,
and the live binary handles ctrl+v without crashing (focus preserved).

## What was broken (source-grounded)

herdr's image-paste path (all verified against `.refs/herdr-src`):

- **Read** — `platform/macos.rs:698-737` `read_clipboard_image()`: spawns
  **osascript** with a script that coerces the clipboard to `«class PNGf»`
  into a temp file, reads it back through a limited reader
  (`MAX_CLIPBOARD_IMAGE_PAYLOAD` = 16 MB, `protocol/wire.rs:32`), deletes the
  file, returns `ClipboardImage { bytes, extension: "png" }`. A nonzero exit
  means the clipboard holds no image (verified live: exit 1 on a text
  clipboard). This is process-based, so venule CAN port it.
- **Encode** — `ClientMessage::ClipboardImage` = bincode **tag 2**
  (`wire.rs:1991` test; variant `wire.rs:482-490`). Fields: `target:
  ClientClipboardImageTarget`, `extension: String`, `data: Vec<u8>`.
  `ClientClipboardImageTarget` enum (`wire.rs:669-673`):
  `DirectTerminal=0 | Pane(String)=1 | Popup(String)=2`.
- **Target decision** — `client/shell/input.rs:1094-1124`
  `clipboard_image_target()`: `Popup(terminal_id)` if the popup is the input
  target; else `Pane(focused_pane_id)`; else `DirectTerminal`. Suppressed
  (None) during Onboarding/ProductAnnouncement/ReleaseNotes overlays and when
  the copy-mode search prompt is active.
- **Bridge gate** — `client/clipboard_images.rs:55-60`
  `endpoint_accepts_local_images(remote_client_process, endpoint_id,
  active_surface_available) = active_surface_available &&
  (remote_client_process || !endpoint_id.is_local())`.
  `should_bridge_clipboard_image_paste` (clipboard_images.rs:63-66) also fires
  on the empty bracketed paste `"\x1b[200~\x1b[201~"` (a terminal image-paste
  gesture) regardless of the key.
- **Binding** — `config/model.rs:389` `pub remote_image_paste: String`
  (default `"ctrl+v"`, model.rs:1148; parsed by `config.rs:157
  remote_image_paste_key()`). `main.rs:165`: *"only active in herdr --remote;
  empty disables raw-key image paste"* — i.e. the bridge is REMOTE-only.
- **Fire** — `client/mod.rs:830-880/960-1010`: on stdin input matching the
  paste key when `endpoint_accepts_local_images(...)`, the bridge sends
  `ClientMessage::ClipboardImage`; with no image in the clipboard herdr logs
  and processes the trigger as a normal key.

venule's state before this branch (all gaps confirmed by grep):

- `client/remotes.blood:148/155` already had `image_too_large` +
  `endpoint_accepts_local_images` ported (with a passing test) — but the
  actual **read** hook and the **ClipboardImage encode/send** were missing.
- `client/keymaps.blood` `VenuleAction` had **no** `RemoteImagePaste` variant;
  `client/config.blood` `default_keybinds()` had **no** `remote_image_paste`.
- No `\x1b_G` image emission, no tag-2 message anywhere in `client/*.blood`.

## The fix (this branch)

- `client/clipboard.blood:110` `read_clipboard_image_png()` — faithful port of
  herdr's osascript path: spawn `osascript`, write the `«class PNGf»` script
  (the pbcopy/osascript_notify linear-handle idiom: a failed write aborts the
  child), a nonzero exit -> `None`, read the fixed temp file back, reject
  empty and >16 MB. **Documented divergence:** Blood std has no unlink, so
  herdr's per-paste temp file becomes a FIXED reused path
  (`/tmp/venule-clipboard-image.png`); concurrent pastes race on the same file
  (herdr unlinks each). PNG-only, matching herdr's `«class PNGf»` coercion.
- `client/endpoint.blood:701` `clipboard_image_frame()` + `:712`
  `send_clipboard_image()` — the tag-2 `ClientMessage::ClipboardImage`
  encoder (varint target kind, optional id for Pane/Popup, extension str,
  length-prefixed data) using the existing `wc_push`/`wc_str`/`framed`
  helpers, mirroring `terminal_input_frame`.
- `client/keymaps.blood:138` `.RemoteImagePaste` action variant + `:1205`
  `action_for_field` mapping (`remote_image_paste` -> `.RemoteImagePaste`).
  `ctrl+v` is a direct, non-printable binding: `unsafe_direct` keeps it
  (is_printable false), so `find_direct_action` returns it.
- `client/config.blood:705` `default_keybinds()` += `("remote_image_paste",
  "ctrl+v")` — herdr's default (model.rs:1148). The default table is now
  total at 44 client-parsed fields (was 43; remote_image_paste was the
  omitted herdr [keys] field).
- `client/main.blood:3749` `clipboard_image_bridge()` — the target decision
  (herdr `clipboard_image_target`: popup wins, overlays/copy-search
  suppress, else the focused pane), the endpoint gate
  (`endpoint_accepts_local_images(false, ep_local, ep_tiled)`), the osascript
  read, and the tag-2 send. Returns a status note (`""` when the bridge did
  not fire — the caller falls through exactly as herdr does).
- `client/main.blood:3261` `.RemoteImagePaste` dispatch arm — fires the
  bridge; on no-bridge/no-image it passes the key through via `forward_label`
  (herdr's local fall-through). `client/main.blood:1092` the empty
  bracketed-paste image trigger in the paste loop (herdr
  clipboard_images.rs:63-66).

## Live evidence (evidence/residuals-verify/)

`r7-image-paste-proof.sh` — PTY harness at 100x30 against the live server
(herdr-patched pid 54807): three bare ctrl+v chords (the remote_image_paste
default) plus a ctrl+v+v and a ctrl+c. Focus preserved
(w9:p12Y before == after), panes preserved, 24 frames rendered, harness exit
124 (timeout, expected). The raw session shows NO error note for ctrl+v —
i.e. the `.RemoteImagePaste` arm executed, the bridge gate was correctly
INACTIVE on the local socket, and the key passed through to the pane exactly
like herdr's local path (`main.rs:165`: the bridge is only active under
`--remote`).

Unit evidence (the bridge's send path is remote-only, so each component is
proven directly):

- `client/clipboard.blood:187` "read_clipboard_image_png round trips a
  clipboard image" — LIVE: a text clipboard reads back `None`; a 69-byte 1x1
  PNG round trips byte-exact (PNG magic + IEND verified); the clipboard is
  restored afterwards.
- `client/endpoint.blood:3003` "R7: clipboard_image_frame encodes the
  ClipboardImage wire shape" — tag 2, Pane kind 1 + id + 2 data bytes; a
  DirectTerminal kind 0 carries no id and empty data.
- `client/keymaps.blood:2227` "R7: ctrl+v maps to RemoteImagePaste in the
  default table" — `find_action(table, false, "ctrl+v")` == `.RemoteImagePaste`,
  `find_direct_action` finds it, and it is not a prefix key.
- `client/config.blood:870` "herdr default keybinds match herdr-src model.rs"
  updated: `remote_image_paste == "ctrl+v"`, table total at 44.
- `client/remotes.blood` (pre-existing) `endpoint_accepts_local_images` +
  `image_too_large` tests — the bridge gate.

## Residual (documented)

- The bridge **send** path is remote-only (needs `--remote`); the local
  socket exercises the gate-inactive fall-through (proven live) and the
  components (read/encode/keymap/gate) are unit-proven. A remote-endpoint
  end-to-end paste is not exercised against the local live server.
- Temp-file cleanup: herdr unlinks each per-paste temp file; Blood std has no
  unlink, so venule reuses a fixed path (documented divergence above).
- PNG-only (herdr's osascript path also produces only `«class PNGf»`).

## Tests

- 3 new tests (clipboard round trip, ClipboardImage encoder, ctrl+v
  keybinding) + 1 updated (default-keybinds parity 43 -> 44). Full suite:
  **215/215 green** (baseline 206 + 6 R6 + 3 R7).