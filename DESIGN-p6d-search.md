# DESIGN — P6d: SEARCH parity (copy-mode `/ ? n N` in scrollback)

Status: designed + implemented on top of main @ 6337b92 (P6c). Grounding read
from the pinned herdr source `.refs/herdr-src` (rev 2ecf19a9, v0.9.5) —
read-only. Closes the gap the P6b worker deferred ("`/ ? n N` search",
DESIGN-p6b-copy-mode.md "Deferred" list).

## 1. herdr's search model (grounding)

### 1.1 Scope: COPY MODE ONLY — there is no live/in-pane search

Evidence (all from the pinned source):

- Search entry points live exclusively in `route_copy_mode_key`
  (src/client/shell/copy_mode.rs:104-263): `/` → `open_copy_search(Forward)`
  (line 229), `?` → `open_copy_search(Backward)` (line 230), `n` →
  `repeat_copy_search(false)` (line 231), `N` → `repeat_copy_search(true)`
  (line 232).
- The Terminal arm of `route_key_press` (src/client/shell/input.rs:671-685)
  has no search branch: direct bindings → prefix key → pane pass-through.
- `insert_copy_search_text` (copy_mode.rs:307-324) is gated on
  `mode == ClientShellMode::Copy` plus no overlay/popup — bracketed-paste
  text only lands in an open search prompt inside copy mode.
- The config model has NO search field (grep of src/config/model.rs: zero
  `search` hits) and there is no `KeybindAction::Search` — the bindings are
  hardcoded copy-mode commands, not configurable keybinds.
- The mode-bar help shows `/ ? search` and `n/N repeat` only in the
  `ClientShellMode::Copy` segment (src/client/shell/render.rs:124-190).
- `src/protocol/wire.rs` contains ZERO search content (grep count 0): the
  client-shell wire protocol carries no search messages. Search is an
  API-schema method instead — `Method::PaneCopySearch("pane.copy_search")`
  (src/api/schema.rs:178-179), handled server-side at
  src/app/api/panes.rs:407-486.

**Venule scope decision: copy mode only.** A live search would be an
invention; herdr has none.

### 1.2 The search prompt (copy_mode.rs:265-334 + render.rs:124-145)

- `/` or `?` sets `search_prompt = Some(ClientCopySearchPrompt { direction,
  query: TextEditor::default() })` — an empty editor, cursor at end.
- While the prompt is open, `route_copy_search_prompt_key` consumes EVERY
  key first (copy_mode.rs:109-111): printable text appends to the editor
  (TextEditor::handle_key, text_editor.rs:163+ — chars, ctrl-u/ctrl-k/
  ctrl-w/ctrl-a/ctrl-e/alt-b/alt-f editing, arrows); `Enter` submits
  (query, direction) and closes the prompt; `Esc` closes ONLY the prompt —
  any existing search state (query, direction, matches) is retained.
- The prompt renders in the mode bar: ` COPY ` + the direction marker (`/`
  or `?`) + the editor field + footer `  enter search  esc cancel`
  (render.rs:126-145).
- Submitting an EMPTY query is a no-op: `request_copy_search` early-returns
  on `query.is_empty()` (copy_mode.rs:395-397) — the prompt is already
  closed by then.

### 1.3 Search semantics (server-side, src/pane/terminal.rs:825-928)

`search_window(query, case_sensitive, direction, cursor, previous, limit)`:

- **Literal substring, not regex**: the query is `regex::escape`d
  (panes.rs:452). **Case sensitivity**: `case_sensitive =
  query.chars().any(char::is_uppercase)` (panes.rs:455) — a query with any
  uppercase char matches case-sensitively; otherwise case-insensitive.
- **Scope**: the retained text buffer = viewport + scrollback, as logical
  lines (`retained_text_buffer`, terminal.rs:278-300).
- **Origin**: forward search starts from `cursor` (or, for a repeat, the
  END point of the current match); backward from `cursor` (or the START of
  the current match). A match is a target when its start is STRICTLY after
  the origin (forward, `text_match.start > origin`) or its end STRICTLY
  before (backward, `text_match.end < origin`) — point-wise (row, col)
  comparison.
- **Wrap**: no match past the origin → forward wraps to match 0, backward
  wraps to the last match (`target.unwrap_or(...)`, terminal.rs:906-910).
- **Window**: at most `limit` (1024, panes.rs:421) matches are returned,
  CENTERED on the target: `retained = min(limit, total)`,
  `start = target - retained/2` clamped to `[0, total - retained]`,
  `end = start + retained`. `current` = target's index inside the window,
  `current_global` = target's global index, `total` = the EXACT total match
  count over the whole buffer (tests: panes.rs:2663-2780 —
  `api_copy_search_uses_endpoint_terminal_matches_and_wraps`,
  `api_copy_search_bounds_returned_matches_but_keeps_exact_total`).
- **Staleness**: the call carries `content_revision`; a changed pane content
  fails with `stale_content` (panes.rs:427-429, 458-461).

### 1.4 Repeat keys n/N (copy_mode.rs:336-359, 740-779)

- `n` repeats the search in the LAST search direction; `N` repeats in the
  OPPOSITE direction. Both require a non-empty `search_query` and a set
  `search_direction` (else no-op).
- On a repeat, `previous` (the current match's range) is sent ONLY when the
  cursor still sits on the current match (`start == copy_mode.cursor`,
  copy_mode.rs:750-757); otherwise the search origin is the cursor again.

### 1.5 Result application (copy_mode.rs:407-457)

Guards: pane id, cursor == origin, content revision, search generation —
stale results are dropped. On success: `search_query` = the query;
`search_direction` = direction (fresh searches only, NOT on repeats);
`search_matches` / `search_total` / `search_current` /
`search_current_global` = the window result; the CURSOR jumps to the match
start; `reveal_copy_cursor(reserve_mode_bar_row=true)` scrolls the view so
the match is visible; `sync_copy_selection` re-derives the selection from
the new cursor (herdr's selection is anchor→cursor, so an active selection
extends to the match).

### 1.6 Esc chain (copy_mode.rs:113-138)

- Prompt open → Esc closes the prompt only (1.2).
- No prompt: if a selection is active OR the search query is non-empty OR
  matches exist OR a direction is set → CLEAR all of it (selection, query,
  direction, matches, total, current; generation bumped) and STAY in copy
  mode. Otherwise → exit copy mode.

### 1.7 Highlighting + status (composition.rs:740-805, render.rs:160-190)

- Two-tier highlight over the visible window only: NON-current matches get
  `fg(palette.text).bg(palette.surface1)`; the CURRENT match gets
  `fg(panel_contrast_fg).bg(palette.accent) + BOLD`, drawn last (occlusion
  ordering: non-current search → selection → current search).
- Mode bar: `n/N repeat {current_global+1}/{total}`; when a query is set but
  nothing matched: ` 0/0`. The exit hint switches from `q/esc exit` to
  `esc clear  q exit` whenever search or selection state exists.

### 1.8 Copy-after-search (copy_mode.rs:139-144, 361-386, 813-831)

`y`/`Enter` with no explicit selection but a current search match COPIES THE
MATCH: `exit_copy_mode(true)` falls back to selecting the current match
range when no live selection exists (lines 818-831). While a server search
round-trip is in flight, the copy is deferred (`copy_after_search`) and runs
when the result lands.

## 2. Venule design

### 2.1 Client-side search over the P6b snapshot (documented divergence)

Venule's copy mode is snapshot-based: `pane.read source=recent` (server cap
1000 lines) → `copy_lines: Vec<str>`, client-side navigation (P6b).
Herdr's search is server-side over the FULL retained history with absolute
row coordinates + `content_revision`. Venule tracks neither absolute
offsets nor revisions, so P6d implements the search CLIENT-SIDE over the
same snapshot, reproducing herdr's observable semantics exactly:

| herdr (server `pane.copy_search`) | venule (client `client.search`) |
| --- | --- |
| literal substring over retained text buffer | literal substring over the ≤1000-line snapshot |
| case-insensitive unless query has an uppercase char | same rule; uppercase detection is ASCII-only (herdr is Unicode-aware — documented divergence, same ASCII-fold pattern as the picker) |
| point-wise origin, strict inequalities, wrap | identical |
| 1024-match window centered on target, exact total | identical |
| cursor jumps to match, view reveals, selection syncs | identical (snapshot rows; reveal clamps to the snapshot) |
| n/N repeat with previous-match origin when the cursor sits on the current match | identical |
| `stale_content` revision guard | N/A — the snapshot is fixed for the copy-mode session (P6b model); a re-entry re-snapshots |
| deferred copy while the round-trip is in flight | N/A — client-side search is synchronous |
| scope: full retained history | scope: the most recent ≤1000 lines (server cap; documented) |
| logical soft-wrapped lines | physical snapshot lines (P6b snapshot model) |

No new API calls: search never touches the server (the socket is used only
for the snapshot fetch that copy mode already does).

### 2.2 New module: client/search.blood

- `pub struct Match { row, sc, ec }` — snapshot row + codepoint column
  range, `ec` INCLUSIVE (venule's selection convention; herdr's match end
  is inclusive too — composition.rs:797 `start_col..=end_col`).
- `pub fn has_uppercase(s) -> bool` — any ASCII A-Z (documented
  approximation of herdr's `char::is_uppercase`).
- `pub fn search_window(lines, query, forward, cursor_row, cursor_col,
  prev: Option<Match>, limit) -> SearchResult` — the §1.3 algorithm over
  the snapshot: all matches in document order (exact `total`), origin +
  strict-inequality target selection, wrap, centered window, `current`
  (window index) + `current_global`. `prev` is passed by the caller only
  when the cursor sits on the current match (herdr's filter).
- Matching folds ASCII case only (same byte-safe fold as
  client.main.lower_ascii); codepoint-indexed columns.

### 2.3 Copy-mode state (client/main.blood)

New state next to the P6b copy fields, reset on EVERY copy-mode entry
(herdr's `enter_copy_mode` builds fresh state) and dropped on exit:

```
search_prompt: bool          // prompt open
search_prompt_fwd: bool      // prompt direction (true = "/")
search_marker: str           // "/" or "?" (prompt chrome)
search_typed: str            // PROMPT buffer — fresh on every open
                             // (herdr: TextEditor::default() per prompt;
                             // distinct from the committed query)
search_query: str            // committed query ("" = no search state;
                             // set when a search result is applied)
search_fwd: bool             // last FRESH search direction (repeats
                             // never update it — herdr §1.4)
search_active: bool          // query non-empty (herdr: !search_query.is_empty())
search_matches: Vec<client.search.Match>  // the windowed matches
search_total: u64
search_current: u64          // index within search_matches
search_has_current: bool
```

### 2.4 Key routing (copy-mode branch, herdr order)

1. **Prompt open** (herdr `route_copy_search_prompt_key` first): `enter`
   submits (empty query → close prompt, no search); `esc` closes the prompt
   only; `bs` deletes the last codepoint; printable labels append (this
   includes `/`, `?`, `n`, `N` typed INTO the prompt); everything else is
   ignored (herdr's TextEditor also offers arrow/ctrl-u/ctrl-k editing —
   venule's label space delivers bs/printable/enter/esc; documented).
2. **`/` / `?`** → open the prompt (forward/backward), marker recorded.
3. **`n` / `N`** → repeat: `n` in `search_fwd`, `N` flipped; no-op without
   query+direction. `prev` = the current match iff the cursor sits on it.
4. **`esc`** (herdr's chain, §1.6): prompt → handled above; else selection
   or search state → clear ALL of it, stay; else exit copy mode.
5. **`y` / `enter`**: copy selection (unchanged); with NO selection but a
   current match → copy the current match (herdr's fallback, §1.8), note
   `yanked search match`; then exit.
6. All other copy-mode keys unchanged (P6b router intact).

Search execution on submit/repeat: run `client.search.search_window` over
`copy_lines`; on a hit set the state, jump the cursor to the match start
and reveal it (clamp `copy_top` so the cursor row is within the visible
content rows, herdr's `reveal_copy_cursor`); on a miss keep query+direction,
empty matches, total 0. The selection needs no explicit sync — venule
derives it from anchor→cursor at render/copy time (P6b model).

### 2.5 Rendering (client/render.blood)

- `CopyFrameInput` gains the search fields (prompt state + marker, query,
  matches window, total, current).
- **Highlight**: non-current matches `\x1b[43m … \x1b[49m` (yellow bg);
  the current match `\x1b[1;43m … \x1b[22;49m` (bold + yellow). Venule
  approximates herdr's surface1/accent palette with basic SGR (documented —
  venule's render vocabulary is basic SGR only). Per-cell priority mirrors
  herdr's occlusion order: current match > selection (reverse video,
  unchanged) > non-current match. The cursor cell keeps its reverse-video
  treatment (P6b). Rows are emitted as style runs; the rows × cols
  invariant holds because the escapes are invisible (the test helper strips
  all CSI…m sequences).
- **Status line**: appends ` · /<query> <i>/<N>` (herdr's `i/N` match
  count) or ` · /<query> not found` when a query is set with zero matches
  (herdr shows ` 0/0`; venule's wording follows the P6d task requirement —
  documented). The exit hint becomes herdr's dynamic form: search/selection
  state → `esc:clear q:exit`, else `q:exit esc:back`.
- **Prompt**: while open, the status line renders
  `[COPY] <marker><query>_  enter search · esc cancel` (herdr's footer
  text); the content area keeps rendering the scrollback view (herdr's
  prompt lives in the mode bar, the copy view stays behind it).
- The harness vt model is codepoint-only (skips SGR), so highlight evidence
  comes from the raw capture + the status line + the cursor gutter position
  (the P6b proof pattern).

### 2.6 Preserved behavior

P6a pass-through, P6c dispatch order, P6b copy-mode router/snapshot/
selection/copy, sidebar, tabs, picker, config — all unchanged; search adds
labels (`/ ? n N` + prompt keys) inside the copy branch only, and the
copy-mode entry/exit paths gain state resets. Exit codes unchanged.

## 3. Proof plan (evidence/search/)

Under the Blood PTY harness against scripted scratch (server never
restarted; live focus w9:p1Q untouched — every API call carries an explicit
pane_id):

1. Scratch tab `herdr tab create --no-focus --label venule-p6d-search`;
   before/after `herdr pane list` inventories (8 panes, focus, zero leaks).
2. Seed scrollback over the NDJSON socket (the P6b/P6c delivery pattern):
   a block containing a known unique term repeated at known positions
   (`SNIPER-ALPHA`), filler lines, and an absent term (`ZZZNOPE`).
3. Harness run: enter copy mode (`prefix+[`), navigate, `/SNIPER<enter>`
   → frame shows the cursor gutter on a SNIPER-ALPHA row + status `i/N`;
   `n`/`n` cycle to the other matches and wrap; `?SNIPER<enter>` backward;
   `N` flips direction; `/ZZZNOPE<enter>` → `not found`; `esc` clears
   (stays in copy mode), `q` exits; run ends via the config detach key.
4. Frames via harness/render_capture; raw capture carries the `\x1b[43m`
   highlight escapes; logs + raw under evidence/search/.