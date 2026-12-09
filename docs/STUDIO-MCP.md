# Pythian Studio MCP Server (`v52`)

`pythian.studio.mcp.exe` is a pure-Pascal, zero-NodeJS, token-conserving **Model Context Protocol (`2025-03-26`)** server giving AI agents comprehensive control over every feature a human operator can use in Pythian Studio, plus durable **Multi-Collaborator Mode** review gates with arbitrary timeout auto-release.

## 1. Architecture & Transports

- **Pure Pascal Win64 (`-O2`) binary:** `tools/pythian.studio.mcp.lpr` compiled into `D:\Docs\GitHub\pythian\build\label-service\stable\bin\pythian.studio.mcp.exe`.
- **Two transports supported out of the box:**
  1. **STDIO (default):** Auto-detects both newline-delimited JSON-RPC (`NDJSON`, MCP `2025-03-26`) and `Content-Length:` framed JSON-RPC. Logs strictly to `stderr`.
  2. **Streamable HTTP (`--http-port <port>`):** Serves `POST /mcp` (JSON-RPC 2.0) and `GET /health` without blocking or deadlocking `pythian.label.catalog.exe`.
- **Automatic Studio Session Auth:** Transparently obtains and refreshes `X-Pythian-Token` via `/api/session` (supporting both open LAN and keyed LAN via `--access-key` / `PYTHIAN_STUDIO_ACCESS_KEY`).

### Quick Launch Examples

```powershell
# Standard STDIO Producer Agent
D:\Docs\GitHub\pythian\build\label-service\stable\bin\pythian.studio.mcp.exe `
  --url http://192.168.12.108:18097 --agent-id producer-1 --role producer

# Second STDIO Collaborator Reviewer Agent
D:\Docs\GitHub\pythian\build\label-service\stable\bin\pythian.studio.mcp.exe `
  --url http://192.168.12.108:18097 --agent-id collaborator-1 --role collaborator

# Optional Streamable HTTP MCP Endpoint (POST http://127.0.0.1:18098/mcp)
D:\Docs\GitHub\pythian\build\label-service\stable\bin\pythian.studio.mcp.exe `
  --url http://192.168.12.108:18097 --http-port 18098 --bind 127.0.0.1
```

See [mcp-config.example.json](../tools/mcp-config.example.json) for a ready-to-paste dual-agent MCP client configuration.

---

## 2. Token-Conservation Design

Large autonomous workflows (e.g. creating an album, ingesting recordings, bulk-learning a style, generating 100 long-form tracks, sweeping 19 pedalboard rigs, inpainting weak bars, and mastering the catalog) are engineered to consume **minimal LLM tokens**:

1. **Single-Call Orientation (`studio_overview`):** Summarizes workers, library, clips, styles, albums, active jobs, and Collaborator Mode in ~250 tokens.
2. **Compact Default Projections:** List & X-Ray tools (`studio_jobs_list`, `studio_job_xray`, `studio_clip_xray`, `studio_inpaint_history`) default to `detail: "compact"` with server-side filtering and pagination (`limit`/`offset`).
3. **Zero-Token Audio Ingestion:** `studio_library_import_file` and `studio_library_import_url` download/transcode/upload audio directly on the host — zero PCM bytes ever touch the model context.
4. **Native Blocking Waiters:** `studio_wait_jobs` and `collab_await_release` block natively inside the Pascal binary instead of wasting LLM turns polling.
5. **High-Leverage Batch Orchestrators:**
   - `studio_batch_generate`: Queue up to 200 tracks of arbitrary length (up to 24h) from a saved Style in **one** tool call and auto-add them to an album (albums support up to 4,096 tracks).
   - `studio_batch_reperform`: Sweep up to 32 hardware Pedalboard / Amp / Custom Tone Rig / Engine / Part-Isolation variations across multiple parent tracks in **one** tool call.
   - `studio_batch_master`: Non-destructively 2-pass master a list of tracks or an entire Stage album in **one** tool call.
6. **Pure-Pascal DSP Ear (`studio_audio_metrics`):** Computes peak/RMS dBFS, crest factor, dynamic range (P95−P20), clipping samples, silence %, DC offset, stereo correlation/width, 5-band FFT energy, spectral centroid, spectral flatness, onset rate, and automated diagnostic flags in ~150 tokens.

---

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
