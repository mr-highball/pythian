# Long-operation observability

[Home](../README.md) · [Context archives](CONTEXT-ARCHIVE.md) · [Context profiles](CONTEXT-PROFILES.md)

## Shared callback contract

[`pythian.progress`](../src/pythian.progress.pas) defines `TWorkProgress`:
`Stage`, `Done`, `Total`, `Units` (items/bytes/frames/observations), and `Pass`.
Bulk APIs accept an optional `TWorkProgressCallback` as a trailing argument.
`nil` preserves the same computation without an observer. Labels belong to the
presentation adapter; stage identifiers belong to the operation.

- Calls are synchronous and borrowed. The callback must not re-enter the
  operation or mutate its inputs. Keep it cheap.
- Raise an exception to abort. Instrumented operations propagate it and release
  local resources; a borrowed input stream may already have advanced. An aborted
  journal reader is poisoned and must be reopened. Retrying is a caller decision.
- Counts describe the **current stage/pass**, not overall completion. A new
  pass or input may restart counts. `Total = 0` means unknown or empty and must
  never become a percentage. During discovery `Done` may increase while total
  remains unknown. Studio normalizes that case to its indeterminate job state.
- A full stage bar does not mean durable publication succeeded. Only the host's
  terminal completed state establishes success. Failed/cancelled states remove
  the running bar; reused learning explicitly skips analysis and learning.
- The core owns no clock, thread, UI, device or browser API. Hosts schedule work,
  choose publication frequency and maintain their own cancellation flag. Studio
  checks deadlines at every checkpoint and polls disk-backed cancellation at most
  once per 100 ms, with an unconditional check before completion. Repeated
  same-stage/pass publication is throttled to 500 ms; boundaries publish immediately.

For example, a caller-owned observer can forward measurements and stop a scan:

```pascal
procedure TMyHost.OnWork(const AWork: TWorkProgress);
begin
  if FStopRequested then
    raise EMyCancelled.Create('Cancelled');
  PublishProgress(AWork); // caller-owned status/UI adapter
end;

Digest := Sha256Stream(Input, BytesToRead, Host.OnWork);
Features := AnalyzeAudio(Clip, Options, Host.OnWork);
```

Long pas2js work needs a worker or cooperative scheduling adapter. The host
adapter can yield between analysis batches. A callback alone cannot yield
the browser event loop.

## Duration edits and scheduled rendering

`TDurationStream.TryEdit` accepts an optional synchronous borrowed work callback.
It reuses primary sequence generation/copy/join, generic graph preparation,
solve/capture/proof and atomic scheduled replacement. Pythian-owned
`duration_plan_visits`, `duration_mask_visits` and `duration_note_visits` count
actual planning, mask, note-ledger and stable-sort visits through the existing
shared work bridge. Intermediate totals remain unknown; no overall percentage
is invented. Individual token, clock, instrument/factory, allocation and
destruction calls remain synchronous without a hard latency guarantee.

Editing/processing reentry rejects. A callback exception before scheduler
admission preserves the accepted plan, revision, clock and original future
stereo/bus history. The same stream remains retryable. No callback follows
scheduler admission or the accepted plan swap; no observer is retained.

The core-only `RenderScheduledFrames` accepts the same optional callback and
reports `schedule_render_frames` in actual relative frames, at most 256 apart.
The existing scheduler guard rejects callback reentry. Render cancellation
retains the original terminal failure policy: consumed frames are not rolled
back; explicitly Reset/reseed or create a fresh playback epoch. The caller
receives no partial clip. Empty clips still report start and completion.
Individual Process calls and clip allocation/construction remain synchronous.

## Native catalog imports

`ImportLabelInbox` accepts the shared optional callback. `import_hash_bytes`,
`import_copy_bytes` and `import_verify_bytes` report actual bytes of the current
file and phase; verification restarts for each source/staged/existing read.
The primary SHA implementation retains its 8-KiB checkpoints; staged copying
reports every 64 KiB. `import_items` reports entries already processed before
starting the next entry. A phase reaching its byte total is not an import result.

Callback exceptions propagate unchanged through ordinary per-file failure
handling. An interrupted uncommitted entry leaves no importer `.partial` file;
previously accepted records and originals remain intact. Earlier complete entries
may remain accepted after a later cancellation, so retry reconciles them as
duplicates. There is deliberately no callback after the final record commit that
could report cancellation after successful publication.

## Context archive and profile observation

The context bundle and profile APIs forward the shared callback through
evidence, hashing, learning, ancestry and extraction.

| Stage | Units and boundary |
| --- | --- |
| `context_evidence_rows` | Validated excerpt rows, with original field/error order |
| `context_evidence_validate_cells` | Primary paired key/tempo cell validation, pass = one-based excerpt |
| `context_evidence_copy_cells` | Actually detached/copied cells across admitted excerpts |
| `context_archive_encode_bytes`, `context_archive_decode_bytes` | Actual cursor payload offset, endpoints and field-boundary checkpoints after roughly 8192 bytes |
| `verify_audio_bytes` | Existing primary SHA byte work over the named archive/profile payload, despite this inherited generic stage ID |
| `context_copy_model_visits` | Actual shared immutable-model construction visits, pass 1 key/pass 2 tempo |
| `context_profile_encode_bytes` | Written profile-body header/child bytes; shared child copies report completed 65,536-byte blocks |
| `context_profile_nodes` | Completed validated nodes; unknown total until the ancestry walk finishes |
| `context_profile_copy_bytes` | Detached byte copy endpoints |
| `context_bundle_ready`, `context_archive_encode_ready`, `context_archive_decode_ready`, `context_profile_ready` | Final publication checkpoint, 0/1 then 1/1, with candidate cleanup on abort |

Existing context-learning phases remain separate. Hashes and learning repeat
within complete ancestry validation; each invocation starts at zero, without
inventing a global percentage. No callback is retained. All observable CLI
provider identity/encoding work precedes its existing non-atomic file write.
