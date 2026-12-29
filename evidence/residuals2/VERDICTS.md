# Residuals R2 + R4 — verdicts

Branch: `residuals2/r2-r4-kitty-mobile` (based on main 189d573). Not pushed.
Parity target: herdr 0.9.5 (`.refs/herdr-src` @ 2ecf19a) +
`~/Desktop/code/config/configs/herdr/client.patch` (the patch carries no
graphics/mobile/IME hunks — grep clean — so 0.9.5 is the baseline for both
items).

Live-server preservation baseline (recorded before any run, re-verified
after each): focused `w9:p12Y`, `zoomed: true`, pane set
{w6:p1, w6:pG, w6:pB, w6:pE, w9:p12Y, w9:p120, w9:p12Z, w9:p131}.
`evidence/residuals2/pane-layout-before.json` + `pane-list-before.json`;
per-proof before/after pairs under `r2-pty/` and `r4-mobile/`.

---

## R2 — kitty graphics: **FIXED**

**Was broken.** The audit (parity-audit-DIVERGENCES.md item R4 in its
numbering, "Kitty graphics pixels are not emitted") was correct at 189d573:
P6j had implemented the DECODE side only — `decode_graphics_scene` decoded
the scene summary and SKIPPED the asset pixels (`client/endpoint.blood`
old lines 1285-1334: `c.i = c.i + dlen // pixel bytes — skipped`), and no
code consumed `graphics_placements` outside the diagnostic probe. DESIGN-p6j
§2.4 explicitly deferred pixel EMISSION. The task's premise ("P6j claims it
was implemented") conflates the wire path with emission.

**herdr baseline** (the client-side emission stack):
- `src/kitty_graphics/surface.rs` `ClientState` + `encode_output` (480-540):
  stale-image deletes, then the diff.
- `src/kitty_graphics.rs` `encode_graphics_output` (219-268) +
  `encode_placement_update` (270-340): per-connection `HostGraphicsCache` —
  stale placements `a=d,d=i` (444-449); image replace `a=d,d=I` + upload
  `a=t,t=d,f=,s=,v=,i=,q=2` (440-442, 454-459); chunked base64
  `write_kitty_data` (699-717, KITTY_CHUNK_BYTES=3072, m-flags); re-place
  CUA + `a=p,...,C=1,q=2` + x/y/w/h/X/Y controls (461-492).
- ID namespaces: `host_image_id` 10_000 + hash%900_000 (surface.rs:556-561);
  `host_placement_id` 1 + hash%900_000 (kitty_graphics.rs:411-426).
- Exit cleanup: `frame_output.rs` `clear_received_kitty_graphics`
  (118-130) — `a=d,d=I` per received image id.
- Wire: `SurfaceGraphicsScene` (wire.rs:1257-1265) — complete desired
  placements + only-not-yet-sent asset bytes (per-connection DeliveryCache,
  surface.rs:30-37); placements are surface CELL coords, already clipped.

**The fix** (commit 88ef23e):
- `client/endpoint.blood`: `GraphicsAsset` struct + source identity/crop
  fields on `GraphicsPlacement`; `decode_graphics_scene` RETAINS the pixel
  bytes; `Session.graphics_assets_new` carry + boot tracking; decode test
  updated (retention asserted, exact consumption kept).
- `client/graphics.blood` (NEW, 11 unit tests): `encode_delta` (the herdr
  diff engine adapted to venule's single-surface model), `encode_hide` /
  `encode_reset`, chunked upload encoder, mode-bar bottom-row occlusion
  crop, FNV-1a host-id namespaces.
- `client/main.blood`: emission hook after each drain — surface origin =
  sidebar column + tab-bar/mobile-header row; per-state mode-bar occlusion;
  full-view frames hide placements (images persist for re-placement — the
  server's DeliveryCache never resends them); boot-change cleanup; exit
  cleanup.

**Evidence:**
- Unit: 247/247 (236 baseline + 11 graphics). The graphics tests assert the
  herdr emit idioms byte-shape: upload-once-then-silent, m-flag chunking,
  re-place-without-upload, stale delete, image replace, crop controls,
  occlusion crop/skip/re-place, no-data bail, hide/reset semantics, pending
  retention.
- Live wire (commit 1da81eb): `evidence/residuals2/r2-wire/probe-output.txt`
  — `client.r2_graphics_probe` drives a real 1x1 RGBA image into a scratch
  pane and feeds every live scene through `encode_delta`:
  `GFX-FIRST-BYTES ESC_G a=t,t=d,f=32,s=1,v=1,i=14478,q=2,m=0;/wAA/w==ESC\
  ESC[2;1H ESC_G a=p,i=14478,p=801231,c=1,r=1,z=0,C=1,q=2,w=1,h=1;ESC\`
  `VERDICT upload=true payload=true place=true geo=true quiet=true cua=true
  chunk=true silent_repeats=1736652` (0 non-silent repeats), rc=0.
- PTY end-to-end: `evidence/residuals2/r2-pty/proof.sh` + outputs — the REAL
  client under the harness emits the upload + placement at the correct
  composed origin (CUA `[3;27H` = sidebar 26 + cell 0, tab row + cell 1) and
  the exit cleanup (`a=d,d=I`); `emission-upload.txt` / `emission-place.txt`
  / `emission-cleanup.txt` carry the raw bytes; 9 frames captured; pane set +
  focus + zoom preserved.

**Residuals (documented, not hidden):**
- Host ids derive from FNV-1a over the asset identity instead of Rust's
  DefaultHasher — numeric ids differ from herdr's; the protocol semantics
  (namespaces, per-connection uniqueness) are identical.
- Occlusion: the mode bar's bottom surface row is cropped with the source
  height scaled in CELL space (herdr scales in pixel space); floating
  overlay panels (confirm/help/settings popups, navigate column) do NOT crop
  placements — herdr's `Occlusion.frame_pieces` does.
- The direct-graphics raw-bytes mode (`ServerMessage::Graphics`, terminal-ANSI
  clients) is not ported — venule's hello declares `direct_graphics:false`.
- Popup graphics: herdr's `Visibility::Popup` shows the popup surface's own
  graphics; venule renders no popup graphics at all (render.blood:1062) and
  hides the main-surface placements behind the full-view popup frame.
- The harness text-frame model cannot prove rendered PIXELS on screen — the
  proofs establish the emitted bytes (APC sequences) + their correctness
  against the live scene (same limitation DESIGN-p6j §2.4 recorded).

---

## R4 — mobile layout + IME/CJK input: **VERIFIED-OK**

**Already at parity for the assigned scope** (threshold switch + IME input
path; the DECSCUSR cursor-shape fix is on the separate residuals branch and
the one-line header / tap-target content items are audit R2/R3 in the audit
document's numbering). No code change was needed.

**Threshold switch** (herdr `config/model.rs:948-950` + `shell/config.rs:393`
`cols <= mobile_width_threshold`, default 64 `config.rs:78`; venule
`client/mobilelayout.blood` `mobile_active` + `client/config.blood`
`ui_mobile_width_threshold`, default 64; Lucas's config sets neither — the
live threshold is 64 on both sides):
- Boundary parity: herdr `cols <= threshold`; venule `cols > 0 &&
  cols <= threshold` (the guard only affects the degenerate cols=0 case,
  where both layouts are empty).
- Unit: `mobile_active follows the threshold boundary` (64/64 mobile,
  50/64 mobile, 65/64 desktop, 0/64 desktop); config parse tests
  (default 64; `mobile_width_threshold = 96` honored).
- PTY (commit — see `evidence/residuals2/proof-r4.sh` + r4-mobile/,
  r4-desktop/, r4-resize/):
  - Run A, cols=64 (== threshold): mobile header (10-column switch button)
    in 8/8 frames; workspace status in 5; desktop chrome ("venule · agents")
    in 0.
  - Run B, cols=65 (threshold+1): desktop tab bar in 7/7 frames; mobile
    header in 0.
  - Run D, resize 120→64→65 under one run: the switch re-evaluates
    dynamically (3 64-wide frames mobile, 0 desktop chrome; 7 65/120-wide
    frames desktop) — herdr re-composes from `last_composed_size`
    (state.rs:1152-1155); venule recomputes `mobile_header_for` every frame.

**IME/CJK input path** (herdr: composition text is server-side VT; the
client-side pieces are the input-source state machine `input_source.rs` and
the surface cursor; venule `client/ime.blood` + the UTF-8 decode path):
- Input-source state machine: `wants_ascii_input` covers herdr's mode/overlay
  set present in venule's vocabulary (Prefix/Navigate/Resize/Copy +
  ConfirmClose/Help/WorktreeRemove/GlobalMenu; ContextMenu does not exist in
  venule); `reconcile` pauses on lost focus and gates on the config switch;
  `complete_switch` applies. Unit-tested; wired in main.blood (the TIS
  Carbon-FFI hook is deferred — DESIGN-p10 §5, config default false).
- CJK text path: host UTF-8 bytes → `decode_keys` UTF-8 branch (keymaps.blood
  936-944) → single-codepoint label → `pane_input_for` `.Text` →
  `pane.send_text` → server → pane PTY. Kitty-protocol CJK codepoints ride
  the same label path (`kitty_code_label` valid_cp fallback, keymaps.blood
  441-445).
- PTY (run C, `evidence/residuals2/r4-cjk/`): 漢字 + enter typed through the
  REAL client into the focused scratch pane — `R4VERDICT cjk_arrived=true`
  (server-side `pane.read` ground truth) and 3 rendered frames carry 漢字
  (full host→venule→server→pane→surface→frame path). CR→enter confirmed
  (base_label 13).
- Preservation: focused `w9:p12Y` + zoomed + pane set identical before/after
  all four runs.

**Residuals (documented, outside the assigned scope):**
- The mobile header is ONE line (herdr: `rows.min(2)` — status + agent
  summary row; audit R3 "mobile header omits/folds agent summary and blocked
  badge"; DESIGN-p10 §5 + mobilelayout.blood header). The mobile surface is
  rows-1 vs herdr's rows-2 ("surface unchanged", DESIGN-p10 §3.7).
- The switcher button is not a tap hit area (keyboard-driven; audit R2 in
  the audit document's numbering; DESIGN-p10 §5).
- The macOS TIS input-source switch is deferred (pending flag = the contract
  surface; `outer_focused` is hardcoded true in the reconcile call — herdr
  pauses on focus loss; DESIGN-p10 §5).
- The CJK cursor SHAPE (DECSCUSR family) landed on the separate residuals
  branch — explicitly out of scope here; the cursor RETAIN+render path
  (endpoint cursor fields + desktop.blood surface_line overlay) is covered by
  existing tests ("P10/UG14: surface_line renders the cursor overlay").

---

## Test counts

- Baseline main (189d573): 236/236.
- After R2: 247/247 (236 + 11 graphics tests). Final re-run: 247/247.
- The two live-API scratch tests are flaky per the task note; one failed on
  first run ("pane input lifecycle") and passed on the single rerun (task
  rule). No other flakes.