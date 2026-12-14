# Pythian Studio MCP Server (`v52`)

`pythian.studio.mcp.exe` is a pure-Pascal, zero-NodeJS, token-conserving **Model Context Protocol (`2025-03-26`)** server giving AI agents comprehensive control over every feature a human operator can use in Pythian Studio, plus durable **Multi-Collaborator Mode** review gates with arbitrary timeout auto-release.

## 1. Architecture & Transports

- **Pure Pascal Win64 (`-O2`) binary:** `tools/pythian.studio.mcp.lpr`, compiled into the selected build output directory.
- **Two transports supported out of the box:**
  1. **STDIO (default):** Auto-detects both newline-delimited JSON-RPC (`NDJSON`, MCP `2025-03-26`) and `Content-Length:` framed JSON-RPC. Logs strictly to `stderr`.
  2. **Streamable HTTP (`--http-port <port>`):** Serves `POST /mcp` (JSON-RPC 2.0) and `GET /health` without blocking or deadlocking `pythian.label.catalog.exe`.
- **Automatic Studio Session Auth:** Transparently obtains and refreshes `X-Pythian-Token` via `/api/session` (supporting both open LAN and keyed LAN via `--access-key` / `PYTHIAN_STUDIO_ACCESS_KEY`).

### Quick Launch Examples

```powershell
# Standard STDIO Producer Agent
.\build\label-service\stable\bin\pythian.studio.mcp.exe `
  --url http://studio-host:18097 --agent-id producer-1 --role producer

# Second STDIO Collaborator Reviewer Agent
.\build\label-service\stable\bin\pythian.studio.mcp.exe `
  --url http://studio-host:18097 --agent-id collaborator-1 --role collaborator

# Optional Streamable HTTP MCP Endpoint (POST http://127.0.0.1:18098/mcp)
.\build\label-service\stable\bin\pythian.studio.mcp.exe `
  --url http://studio-host:18097 --http-port 18098 --bind 127.0.0.1
```

See [mcp-config.example.json](../tools/mcp-config.example.json) for a ready-to-paste dual-agent MCP client configuration.

---

For `studio_resolve_multigraph`, see the [bar and phrase pin example](COMPOSITION-DIRECTIONS.md#stage-a-change-through-mcp).
Use arrays of rows for bar, role and density edits.

## 2. Token-Conservation Design

Large autonomous workflows (e.g. creating an album, ingesting recordings, bulk-learning a style, generating 100 long-form tracks, sweeping 19 pedalboard rigs, inpainting weak bars, and mastering the catalog) are engineered to consume **minimal LLM tokens**:

1. **Single-Call Orientation (`studio_overview`):** Summarizes workers, library, clips, styles, albums, active jobs, and Collaborator Mode in ~250 tokens.
2. **Compact Default Projections:** List & X-Ray tools (`studio_jobs_list`, `studio_job_xray`, `studio_clip_xray`, `studio_inpaint_history`) default to `detail: "compact"` with server-side filtering and pagination (`limit`/`offset`).
   With a zero-based `phrase` argument, `studio_job_xray` returns only
   that phrase and its bars. Compare the selected pattern's `bass_steps`
   and optional `bass_carry_mask` with `bass_step_masks` for played
   attacks and holds. The [bar view](COMPOSITION-DIRECTIONS.md#arrange-by-bar)
   shows the same distinction alongside chords and drums.
   The optional per-bar `pitch_masks` array holds unreadable pitch first
   and measured silence second. An optional third value marks bass
   proposals with weak low-frequency support (`bass_optional_mask` in
   full X-Ray). Bit zero marks the first step in each. A missing third
   value offers no additional rests.
   The job's compact `extraction.source_activity` reports proposals from
   full provider windows before weighting, including eligible drum
   candidates and bass/chord overlap. The [source activity panel](INSTRUMENTAL-STREAMS.md#what-the-source-activity-panel-counts)
   explains how to compare them with the performance. Older jobs can
   omit these fields.
   If `production_graph.entry_plan` is present, its `bass`, `lead` and
   `kit` values are zero-based bars from which each part may play.
   `opening_level` is a pitched velocity percentage during the quieter
   opening. It is independent of the mixer faders. Compare the
   [entrance choices](INSTRUMENTAL-STREAMS.md#follow-recorded-entrances)
   with performed attacks on the score clock.
3. **Zero-Token Audio Ingestion:** `studio_library_import_file` and `studio_library_import_url` download/transcode/upload audio directly on the host — zero PCM bytes ever touch the model context.
4. **Native Blocking Waiters:** `studio_wait_jobs` and `collab_await_release` block natively inside the Pascal binary instead of wasting LLM turns polling.
5. **High-Leverage Batch Orchestrators:**
   - `studio_batch_generate`: Queue up to 200 tracks of arbitrary length (up to 24h) from a saved Style in **one** tool call and auto-add them to an album (albums support up to 4,096 tracks).
   - `studio_batch_reperform`: Sweep up to 32 hardware Pedalboard / Amp / Custom Tone Rig / Engine / Part-Isolation variations across multiple parent tracks in **one** tool call.
   - `studio_batch_master`: Non-destructively 2-pass master a list of tracks or an entire Stage album in **one** tool call.
6. **Pure-Pascal DSP Ear (`studio_audio_metrics`):** Computes peak/RMS dBFS, crest factor, dynamic range (P95−P20), clipping samples, silence %, DC offset, stereo correlation/width, 5-band FFT energy, spectral centroid, spectral flatness, onset rate, and automated diagnostic flags in ~150 tokens.

---

### Compare note lengths

Call `studio_reperform` on a completed take with a saved performed score.
For example, to cap the chords at 55% of each played note's full span
while retaining the other players, supply these arguments.

```json
{"parent_job_id":"<completed take ID>","note_length_pct":[100,55,100],"wait":false}
```

The three whole percentages, in bass, harmony and lead order, range
from 25 to 100. Omit the field to inherit the performance. A value of
100 keeps that part's current gate. A shorter gate never lengthens an
existing release. The same argument works per `studio_batch_reperform`
variant. The completed result's `note_length_edit` reports `limits_pct`,
`shortened` (attacks), `parent_sha256` (performed score) and `peak_cells`.
Compare the parent and child at the same cue. The [performed release rules](INSTRUMENTAL-STREAMS.md#shorten-a-performed-part)
explain why short strums can reject an edit.

### Preview a second guitar

For a saved physical electric guitar lead, call `studio_tone_preview`
with the job ID and a wet rig. Compare the same cue at 0 and 0.65.
The example without a job ID plays the built-in riff.

```json
{"role":2,"instrument_id":"fuzz-guitar","physical_strings":true,"tone_rig":{"double_track":0.65}}
```

For `studio_reperform`, put the same rig in the appropriate slot,
for example `"tone_rigs":[null,null,{"double_track":0.65}]` for
lead with stock bass and chords. Keep any other overrides you
want in that array. Omitting the whole array can inherit the
parent's rig. A stock array explicitly clears it.

The [second physical guitar](INSTRUMENTAL-STREAMS.md#a-second-guitar-on-the-same-score)
is experimental. The level runs from 0 (solo) to 1 (equal weight).
The setting is independent of the stereo width effect and does
not switch on a pedal. Check the resulting physical rig count and
instrument summary to see what played.

### Preview pick dynamics

Use `studio_tone_preview` with the saved song's `job_id` and
an optional exact attack frame in `start_frame`. For a physical
fuzz lead, compare the following settings with `pick_dynamics`
set to 0, 0.5 and 1 on the same passage.

```json
{"role":2,"instrument_id":"fuzz-guitar","physical_strings":true,"tone_rig":{"pick_dynamics":0.5}}
```

Without a job ID the example plays the test riff. For a saved score
re-render with a `tone_rigs` array, the lead is the third entry.
A zero value leaves the amp's compression alone. An omitted field
uses the new stock response of 1, including on regeneration of older
scores. Existing WAVs stay intact. Use a wet preview for both settings.
Dry bypass selects the stock rig. The
[physical response](INSTRUMENTAL-STREAMS.md#pick-dynamics-on-a-fuzz-guitar)
needs active fuzz. The setting alone never switches on a drive
pedal or changes amp EQ.

### Separate two picks on the same string

Use [Pick separation](COMPOSITION-DIRECTIONS.md#hear-two-picks-on-one-pitch)
on physical clean, crunch or fuzz guitar or picked electric bass. In
`studio_tone_preview`, supply the job and the **first** attack's
`start_frame`. Compare `"tone_rig":{"pick_separation":1}` with 0 on
the same passage. A test riff without two contiguous same-string picks
at the same pitch will sound unchanged.

For `studio_reperform` with an otherwise stock band, this example
sets the lead. Preserve the other fields if the take already has pedals.

```json
{"tone_rigs":[null,null,{"enabled":true,"pick_separation":1}]}
```

The amount must be a number from 0 through 1. Missing or zero leaves
stock timing and contact intact. This control does not select a new
instrument, change the WFC score or switch on amp EQ.

### Hear the same lead without its accents

For `studio_tone_preview`, select the same job and onset frame in both
requests. Use lead role 2. Set `attack_dynamics` to 1 for the performed
accents and 0 for even attacks at velocity 80. Keep any other fields
unchanged, including `pick_dynamics`, which affects the fuzz amp. The
[lead comparison](COMPOSITION-DIRECTIONS.md#compare-the-leads-touch)
also works on a synth. See [played lead dynamics](INSTRUMENTAL-STREAMS.md#played-lead-dynamics)
for what the setting preserves.

### Keep a repeated rhythm in the opening

On `studio_learn_clip`, `studio_learn_bulk_style`,
`studio_generate_from_style`, `studio_blend_styles` or
`studio_batch_generate`, add these arguments to an existing request
to [keep a focused rhythm](COMPOSITION-DIRECTIONS.md#repeated-rhythms-inside-an-opening).
Keep the learned groove and motif layers enabled.

```json
{
  "match_phrase_backing": true,
  "directions": {
    "version": 1,
    "focus_end_ms": 12000,
    "require_figure": true,
    "return_bar": -1
  }
}
```

`match_phrase_backing` is a preference. Leave it out to require only
the opening rhythm. Omit `require_figure` to let WFC play through the
accent if it chooses. A required figure with no legal answer fails.

Request `studio_job_xray` with `phrase` set to zero. When the solver
found compatible answers, `opening` shows the candidate count, split,
answer offset and selection. For a selected figure, `head` identifies
the source span. `figure_steps` lists the planned lead attacks and
`source_band_accents` marks their shared bass and drum accents in the
recording. Both use zero-based steps within the two bars. Check the
performed journal and listen to the take to hear which players join in.

### Let the recording suggest an opening

Set `match_phrase_backing` to true in `multi_graph`, omit `directions`
and leave the instrumental phrase and production plans unpinned.
With both learned layers active, [WFC can choose a repeating figure](COMPOSITION-DIRECTIONS.md#let-wfc-find-a-figure).
In `studio_job_xray`, `opening.automatic_figure` records that choice.
No figure is also valid. `automatic_answers` and `backed_answers`
describe available endings. Check `plays_hook` and `hook_answer` on
the actual return before reporting that one played.

A backed `hook_answer` reports its original `prior_weight`, its final
WFC `weight` and `motion`. Each consecutive pair of measured attacks,
including subdivisions, contributes the smaller of the candidate's
absolute pitch change and its absolute difference from the opening
interval. The sum uses semitones. When the sums differ, the solver
adds the original weight times the candidate sum divided by the largest
sum, rounded down. A unison stays eligible. The maximum is twice
the original weight. These are relative selection weights, not
probabilities of hearing a difference in the mix.

### Compare a returning hook

Add `"develop_answer": true` inside `directions` and set `return_bar`
to 9 to [try a different ending at bar nine](COMPOSITION-DIRECTIONS.md#varying-a-hook-return).
The bar is required. The new ending depends on compatible measurements.
Leave contour following enabled. Use zero for automatic placement or
omit both fields for the usual behavior.

Request `studio_job_xray` with `phrase` zero for the opening and four
for bars nine and ten. Compare `plays_hook`, `return_pinned`,
`hook_answer` and `hook_comparison`. A backed answer includes a source
window. The performance comparison separates the head and ending and
counts successive signed intervals between common pitched first attacks.
Each fragment reports `matching_intervals` out of `compared_intervals`.
Missing, extra and ambiguous first attacks interrupt the comparison.
For steps with additional strikes, inspect `strike_groups`. Each entry
gives the phrase-relative `step` and the full `reference` and `performed`
pitch lists for that step, including the first attack. The two lists
can differ in length. A pitch of -1 means unavailable or ambiguous.
Step and phrase indices start at zero in JSON. Studio displays them
starting at one.

### Review a scoped lead edit

For a phrase with a hook comparison, the compact `studio_job_xray`
response also carries the available take seed, `directions`, recipe
instruments and `lead_pick_clock`. A saved `passage_edit` contains the
note edit's parent job and plan hash, the original `note_edit` request
and its `edit_report`. Check the range before attributing an edit to
the selected phrase. The end frame is exclusive. The take seed and
the edit seed have different jobs. A new note edit leaves the original
opening plan available for comparison with the performed journal.

For a lead-only pitch request with a performed parent, check
`passage_edit.edit_report.lead_mapping`. With `played_attacks`,
`repitched_cells` counts changed performance cells including holds.
Zero means the original performance survived, even if the score
changed. With `score_overlay`, the edit uses the replacement score
inside the selected interval. An ambiguous match or a change in
rhythm or expression can cause this fallback. Older reports may
omit the mapping. A guarded parent keeps the original backing
correction. The saved `inpaint_op.performed_lead_guard` marker
records that the new lead was checked against that harmony.

New Studio plans record `lead-stroke-frame-v1`. The physical lead's
upstrokes and downstrokes use the rig seed, absolute attack frame,
string, note and direction for pick noise. A cropped render adds its
original start frame. The string and amplifier still carry physical
state. A plan without this field keeps the older sequential noise
stream. Unknown clocks stop replay. The clock is part of the saved
plan and cannot be supplied as a sound override.

### Choosing a pulse for two saved styles

In `studio_blend_styles`, supply `left_style_id` (A) and `right_style_id` (B).
`mix_percent` is B's musical share from 0 to 100, default 50. All nine
providers use the nearest ratio with whole weights up to 64 per parent.
Endpoints and every five percent step are exact. `sound_parent` (0 for A,
1 for B) supplies the base, form, provider controls, expression, instruments
and effects in this tool. It defaults to A.

| `tempo_mode` | Quarter-note duration |
|---|---|
| `weighted` (default) | Average the saved periods with the provider weights, rounding to the nearest microsecond. |
| `a` or `b` | Keep the named parent's period regardless of musical share. |
| `base` | Retain the earlier base-parent timing policy. |

An older direct Studio blend request without `tempo_mode` retains the base
policy. Older archives still open. Explicit tempo modes other than `base`
write an extended blend recipe and require an updated reader. Fixed sections
retain their cell counts under a tempo change, so the performance may cover a
different number of seconds.

### Learned references in Open Mic

Call `openmic_inspect_references` with the session ID. Each attached
style reports the same counts and adaptive timbre settings as the
library. Optional `learned_ratios` summarize the saved bank's offbeat
entries, subdivided steps and shared motion. Missing fields mean
the reference supplies no estimate.

`estimated_phrase` shows the first saved example with a supported
lead and bass match. Use `motif_index` and `example_index` to locate
it. This is one observation, including when the style blends several
sources. Each number in `lead_attacks` is an eighth-note position
from 0 through 15 across two bars. The subset `lead_bass_steps`
marks attacks that match the sounding bass pitch class. An absent
match does not establish a clash. An absent attack does not establish
silence.

For example, an agent could keep the shared accents and invent a
different answer between them. These cues are advisory. Submitting
a part plays the agent's score. Attaching a style does not run WFC
over that score, change its instrument or retrain the style.

## 3. Complete Tool Catalog (56 Tools)

| Category | Tools |
|---|---|
| **1. Orientation & Catalog (4)** | `studio_overview`, `studio_catalog_instruments`, `studio_tone_rig_presets`, `studio_preflight` |
| **2. Source Library & Zero-Token Ingestion (7)** | `studio_library_list`, `studio_library_scan`, `studio_library_import_file`, `studio_library_import_url`, `studio_library_waveform`, `studio_library_delete`, `studio_clip_xray` |
| **3. Saved Clips (3)** | `studio_clips_list`, `studio_clip_save`, `studio_clip_delete` |
| **4. Saved Styles & Bulk Learning (6)** | `studio_styles_list`, `studio_style_save`, `studio_style_rename`, `studio_style_delete`, `studio_learn_clip`, `studio_learn_bulk_style` |
| **5. Generation, Batch, Pedalboards & Multi-Graph (7)** | `studio_generate_from_style`, `studio_blend_styles`, `studio_batch_generate`, `studio_reperform`, `studio_batch_reperform`, `studio_tone_preview`, `studio_resolve_multigraph` |
| **6. Guided Inpaint, Git-Blame & Surgical Revert (4)** | `studio_inpaint_history`, `studio_inpaint`, `studio_revert`, `studio_inpaint_compare` |
| **7. Mastering & DSP Audio Critique (5)** | `studio_masters_list`, `studio_master_create`, `studio_batch_master`, `studio_master_manage`, `studio_audio_metrics` |
| **8. Jobs, Blocking Waiter, X-Ray, Ratings & Albums (9)** | `studio_jobs_list`, `studio_job_get`, `studio_wait_jobs`, `studio_job_cancel`, `studio_job_xray`, `studio_job_rate`, `studio_job_delete`, `studio_albums_list`, `studio_album_manage` |
| **9. Projects & Listening Queue (3)** | `studio_project_get`, `studio_project_save`, `studio_listen_queue` |
| **10. Multi-Collaborator Mode & Review Gates (8)** | `collab_status`, `collab_configure`, `collab_list_reviews`, `collab_pull_pending`, `collab_comment`, `collab_close_review`, `collab_await_release`, `collab_release_lock` |

### MCP Resources (4) & Prompts (3)
- **Resources:** `pythian://studio/overview`, `pythian://studio/instruments`, `pythian://studio/tone-presets`, `pythian://studio/collab/status`
- **Prompts:** `studio_album_production_workflow`, `studio_collaborator_producer`, `studio_collaborator_reviewer`

---

## 4. Multi-Collaborator Mode Protocol

Multi-Collaborator Mode is **OFF by default** and requires explicit human operator authorization:
- **Via Studio Web UI:** Click the **Collab** pill in the top header bar, enable **Work in Collaborator Mode**, set any arbitrary **Auto-Release Timeout (minutes)** (`0.01` to `10080`), select gated operations, and click **Save Policy**.
- **Via MCP (after operator instructs "work in collaborator mode"):** Call `collab_configure(enabled=true, operator_confirmed=true, timeout_minutes=<N>)`.

### Review Gate Lifecycle
1. **Producer Produces Artifact:** When a Producer Agent runs a gated operation (`learn_clip`, `bulk_style`, `generate`, `reperform`, `inpaint`, `revert`, `master`, `multigraph`, `batch`), Pythian Studio atomically creates a durable Review Gate (`state = "pending_review"`, `lock_released = false`) under `<CatalogRoot>/studio/collab/reviews/<review_id>.json`. The produced `output` is held behind the lock and NOT returned to the Producer yet.
2. **Collaborator Pulls & Audits:** A second agent (`agent_id != producer_agent_id`, enforced unless `allow_self_review=true`) calls `collab_pull_pending(claim=true, wait_sec=30)` -> atomically claims `state = "in_review"`, inspects the artifact using `studio_audio_metrics`, `studio_job_xray`, or `studio_inpaint_history`.
3. **Collaborator Comments:** Calls `collab_comment(review_id, body, severity, part, bar_start, bar_end, suggested_changes)` to attach bar/part-anchored critiques.
4. **Collaborator Closes Review:** Calls `collab_close_review(review_id, verdict="approved"|"changes_requested"|"rejected", summary, suggested_actions)` -> immediately transitions `state = "closed"`, `lock_released = true`.
5. **Producer Collects `{output, review}`:** Calls `collab_await_release(review_id)` (or passed `wait_for_review=true`) -> receives **both** the unlocked `output` and the complete collaborator review (`verdict`, `close_summary`, `comments[]`, `suggested_actions[]`) to act upon as it sees fit.
6. **Arbitrary Timeout Auto-Release:** If no collaborator responds before `timeout_minutes` elapses, the server's expiration watchdog automatically transitions the gate to `state = "timed_out"`, `lock_released = true`, releasing the lock and returning `output` to the Producer with `timed_out: true`. The human operator can also comment, approve, request changes, or **Force-Release Lock** live in the Studio Web UI Review Center.
