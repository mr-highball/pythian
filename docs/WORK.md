# Current work record

[Home](../README.md) · [Project](../PROJECT.md) · [Assessment](ASSESSMENT-2026-10-29.md) ·
[Tasks](TODO/README.md) · [Milestones](MILESTONES.md)

## Foundation, WFC Reconciliation & Re-Imagined Studio — 2026-11-28

Following operator direction to reconcile WFC proper, build a solid traditional
Pascal synthesis foundation first, prune retired grain-remix bloat, and
re-imagine Pythian Studio:

1. **WFC Proper Reconciled & Enhanced (`d:\Docs\GitHub\wfc`, `master` @ `f82b07d`):**
   - Fast-forwarded `master` to reconcile all 20 prior `codex/pythian-*` commits.
   - Added generic per-axis wrapping (`WrapX`/`WrapY`/`WrapZ`, `SetWrapAxes`),
     semantic axis labels (`AxisNameX`/`AxisNameY`/`AxisNameZ`, `SetAxisNames`),
     `PassLabelAt`, and portable read-only introspection (`src/wfc_inspect.pas`).
   - Verified across Win64 FPC (`-gh`, 0 leaks), Win32 FPC (`-gh`, 0 leaks),
     `pas2js` Node, and upstream GitHub CI. Synced `vendor/wfc` gitlink.
2. **WIP Stream Consolidation Repaired:**
   - Added `InstrumentalStreamTotalCells` in `adapters/wfc/pythian.wfc.instrumental.stream.pas`.
   - Fixed `tools/pythian.tools.studio.instrumental.stream.pas` so scoped controls
     and tonic bias compile cleanly into `TInstrumentalMusicStream.Create`.
   - All core/stream/studio instrumental suites pass with 0 unfreed blocks.
3. **Traditional Pascal Synthesis Core (`src/`, WFC-free):**
   - Added `src/pythian.svf.pas` (Zero-Delay Feedback TPT SVF + 2× oversampled
     4-pole nonlinear Ladder filter), `src/pythian.source.karplus.pas`
     (Karplus-Strong plucked string), `src/pythian.source.unison.pas` (1–7 voice
     native stereo PolyBLEP detuned unison), `TDriveEffect` & `ceDrive`/`ceChorus`,
     8-piece `TPercussionKind` kit, 14 built-in patches, backward-compatible v2
     sound recipe codec, portable `pythian.midi.export.pas` (`FPC` + `pas2js`),
     and `src/pythian.engine.pas` (`TPythianSynthEngine`) + `examples/pythian.example.synth.lpr`.
   - Verified across Win64, Win32, and `pas2js` Node (`pythian.tests.synth.foundation`: 147,541 checks, 0 leaks).
4. **Recording Extraction & True 3D WFC Music Lattice:**
   - Upgraded `pythian.music.observations.pas` & `pythian.music.proposal.pas` with
     HPSS harmonic/percussive separation, 260 Hz bass tracking, and dynamic drum velocities.
   - Created `adapters/wfc/pythian.wfc.lattice.music.pas`: true 2-pass 3D WFC
     lattice (`Pass 0: harmony`, `Pass 1: Steps × 4 roles × 3 effect/space layers`),
     using `SetWrapAxes`, `SetAxisNames`, `wfc_inspect`, and `TPythianSynthEngine`
     (`pythian.tests.wfc.lattice.music`: 126,250 checks across Win64/Win32/`pas2js`).
5. **Retired Grain-Remix Bloat Pruned & Build Streamlined:**
   - Removed 25 retired grain-remix/microclip-benchmark CLIs, 7 retired grain-only
     tests, and the 1.06 MB `WORK-HISTORY.md` dump. Rewrote `tools/build.ps1`
     cleanly (~194 lines) and expanded `tools/package.ps1` to verify both
     `pythian.example.synth.lpr` and `pythian.tests.wfc.lattice.music.lpr`.
6. **Re-Imagined Pythian Studio (`tools/label-workbench/` + `tools/pythian.tools.studio.lattice.pas`):**
   - Added native endpoints `POST /api/studio/lattice/solve`, `/render`, and `/midi`,
     and routed `/` directly to `studio.html`.
   - Replaced legacy modal-heavy Studio shell with a responsive, dark hardware-studio
     4-tab Pascal (`pas2js`) workbench: Compose & Canvas Piano Roll, 3D WFC Graph Lab
     (live `wfc_inspect` topology + cell lock pinning), Synth & FX Rack (live
     keyboard, 8-pad drums, ADSR & oscilloscope), and Library & Native Jobs.

## Prior History

Earlier chronological logs (2026-09 through 2026-11-27) are preserved in git
history (`git log docs/WORK.md`) and accepted task records under
[docs/TODO/DONE/](TODO/DONE/README.md).
- Active effort accounting stays conservative (`188 / 217`, 5 open tasks,
  consecutive nonclosing count `0`) until full CI, isolated browser QA, and
  operator musical listening review complete.
- Preserved untouched: `LICENSE`, `docs/PROVENANCE.md` (including removed Phanes
  notices), `local-audio/`, `D:\Docs\GitHub\pythian-operator-phone-20260930`, and
  fixed service slots (`build/label-service/{stable,qa}`).
