# Pythian

**Reusable Pascal audio synthesis library & experimental multi-dimensional WFC music workbench.**

Pythian owns its complete audio stack in portable Delphi-mode Pascal (`{$mode delphi}{$H+}`): zero third-party inference engines, zero audio-device lock-in, and identical execution across **native FPC (Win32 / Win64 / Linux)** and **`pas2js` (Browser / Node.js / Web Audio)**.

- **Portable Core (`src/`):** A standalone, WFC-free traditional Pascal synthesis & DSP library (`TPythianSynthEngine`, oscillators, physical modeling, filters, percussion, effects, bus mixer, sample-accurate scheduler, WAV/RF64 & MIDI codecs, spectral analysis & HPSS separation).
- **Multi-Dimensional WFC Music Adapters (`adapters/wfc/`):** Companion integration with [WFC proper](https://github.com/mr-highball/wfc) (`vendor/wfc`), including true 3D musical lattices (`step × role × effect`, per-axis wrapping, `wfc_inspect` topology/cell introspection) and bounded long-form instrumental streaming.
- **Pythian Studio (`tools/label-workbench/` + `tools/pythian.label.catalog.lpr`):** Re-imagined browser DAW & WFC Graph Workbench written in pure Pascal (`pas2js` + native FPC) featuring an interactive Canvas Piano Roll, 3D WFC Graph Lab with cell-constraint pinning, live Synth & FX Rack with playable keyboard, 8-pad drum kit, and real-time oscilloscope, plus native library & worker integration.

---

## 1. Traditional Pascal Synthesis Core (Zero WFC Required)

Compile and render pro-grade polyphonic stereo audio directly from `src/` with only Free Pascal's standard RTL:

```pascal
program MySynth;
{$mode delphi}{$H+}
uses
  Classes, pythian.audio, pythian.engine, pythian.percussion,
  pythian.effects.catalog, pythian.wave.stream;
var
  Engine: TPythianSynthEngine;
  Clip: TAudioClip;
  OutFile: TFileStream;
begin
  Engine := TPythianSynthEngine.Create(44100, 3, 2026);
  try
    Engine.LoadBuiltInPatch(0, 'analog-bass');
    Engine.LoadBuiltInPatch(1, 'unison-pad');
    Engine.LoadBuiltInPatch(2, 'plucked-string');
    Engine.AddMasterEffect(DefaultCatalogEffect(ceChorus));
    Engine.AddMasterEffect(DefaultCatalogEffect(ceReverb));

    Engine.ScheduleNote(0, 36, 112, 0.00, 0.90);
    Engine.ScheduleNote(1, 60, 88,  0.00, 1.80);
    Engine.ScheduleNote(2, 72, 100, 0.25, 0.45);
    Engine.ScheduleDrum(pkKick,  118, 0.00);
    Engine.ScheduleDrum(pkSnare, 108, 0.50);

    Clip := Engine.RenderClip(2.2);
    try
      OutFile := TFileStream.Create('demo.wav', fmCreate);
      try WriteWavePcm16(OutFile, Clip); finally OutFile.Free; end;
    finally Clip.Free; end;
  finally Engine.Free; end;
end.
```

### Core Capabilities (`src/`)

| Subsystem | Units | Highlights |
| --- | --- | --- |
| **High-Level Engine** | `pythian.engine` | `TPythianSynthEngine`: 1–16 channels, 8-piece drum bus, master limiter, block/clip rendering (`FPC` + `pas2js`) |
| **Oscillators & Sources** | `pythian.oscillator`, `pythian.source.*`, `pythian.additive` | PolyBLEP anti-aliased saw/square/triangle/sine/noise, **1–7 voice native stereo detuned Unison**, **Karplus-Strong plucked string physical model**, FM, PM, additive partials, morphing wavetables, pitch-shifted stereo sample zones |
| **Filters** | `pythian.svf`, `pythian.biquad`, `pythian.filter` | **Zero-Delay Feedback TPT State-Variable Filter** (`LP/HP/BP/Notch/Peak/AllPass`), **2× oversampled 4-pole nonlinear Ladder filter** (`tanh` drive), resonant biquads, one-pole filters |
| **Percussion** | `pythian.percussion` | 8-piece synthesized drum kit: `pkKick`, `pkSnare`, `pkClosedHat`, `pkOpenHat`, `pkClap`, `pkTom`, `pkRim`, `pkRide` |
| **Built-In Patches** | `pythian.instrument.catalog`, `pythian.instrument.recipe` | 14 ready-to-play patches (`analog-bass`, `unison-pad`, `plucked-string`, `electric-piano`, `acid-lead`, `lofi-keys`, `fm-bell`, `pm-tine`, `sub-bass`, `soft-lead`, `noise-hat`, `additive-keys`, `moving-pad`, `layered-pad`) + binary/JSON recipe codecs |
| **Effects & Routing** | `pythian.effects.*`, `pythian.reverb`, `pythian.delay.modulated`, `pythian.bus`, `pythian.dynamics` | 16 catalog effects including **Tube Drive** (`ceDrive`), **Stereo Chorus** (`ceChorus`), ping-pong/modulated delay, stereo reverb, EQ, compressor, limiter, multi-bus send/return graph |
| **Timing, MIDI & Codecs** | `pythian.schedule`, `pythian.wave.*`, `pythian.midi.*`, `pythian.time` | Sample-accurate scheduler, portable PCM16 & RF64 WAV codecs, Standard MIDI File parser & exporter (`FPC` + `pas2js`) |
| **Audio Analysis** | `pythian.separation`, `pythian.music.observations`, `pythian.onset`, `pythian.beat`, `pythian.tonal` | Harmonic-Percussive Source Separation (HPSS), bass/harmonic/percussive stem feature extraction, onset/beat tracking, tonal pitch-class profiles |

---

## 2. Multi-Dimensional 3D WFC Music Lattice (`adapters/wfc/`)

Pythian collaborates directly with [WFC proper](https://github.com/mr-highball/wfc) (`vendor/wfc` synced to `master`), using generic multi-axis wrapping (`SetWrapAxes`), semantic axis naming (`SetAxisNames`), and read-only topology/cell introspection (`wfc_inspect.pas`):

- **Pass 0 (`harmony`):** Functional chord progression rail (`Steps × 1 × 1`, `WrapX` toggled for seamless cyclic bar loops vs open cadences).
- **Pass 1 (`lattice`):** True 3D `Steps × 4 × 3` constraint lattice (`X = step`, `Y = role [Bass, Harmony, Lead, Drums]`, `Z = layer [Gesture, Dynamics/Filter Expression, Space/FX Send]`), linked to Pass 0 via `RequireFromPassAt`, supporting user cell locks, deterministic replay, and direct audio synthesis through `TPythianSynthEngine`.
- **Bounded Long-Form Streaming:** `pythian.wfc.instrumental.stream.pas` provides constant-memory bounded lookahead planning, explicit shortened-gate articulation, selective role/passage edits, and reusable style blending.

---

## 3. Re-Imagined Pythian Studio

Build and stage the browser Studio (`pas2js` + native FPC service):

```powershell
# 1. Compile browser Studio (requires matched pas2js + RTL paths)
./tools/build-label-workbench.ps1 -Compiler $PAS2JS -RtlSource $RTL_SRC -RtlJavascript $RTL_JS -VerifyCodec

# 2. Build native service & worker
./tools/build.ps1

# 3. Stage into a fixed service slot (stable or qa)
./tools/build-label-lan-service.ps1 -Slot stable -CheckedExecutable <catalog.exe> -ExpectedSha256 <hash> `
  -CheckedWorker <worker.exe> -ExpectedWorkerSha256 <hash> -WebRoot <www>

# 4. Run on your local Private LAN (binds BOTH <LAN_IP>:18097 and 127.0.0.1:18097;
#    supports HTTP + Schannel HTTPS on the same port when PYTHIAN_TLS_* is loaded)
& .\build\label-service\stable\bin\pythian.label.catalog.exe serve-app-open <inbox> <catalog> `
  .\build\label-service\stable\www <LAN_IPV4> 18097
```

Studio connects seamlessly over both local LAN (`http://<LAN_IPV4>:18097/` and `https://<LAN_IPV4>:18097/`, with inline access-key unlock if run in keyed LAN mode) and host loopback (`http://127.0.0.1:18097/`). See [LAN review service setup](docs/LAN-REVIEW-SERVICE.md) for Windows Firewall and optional local TLS certificate setup.

**Studio Workspace Views:**
1. **Compose & Piano Roll:** Interactive Canvas Piano Roll with chord rail, Bass/Harmony/Lead/Drums lanes, live Web Audio playback + playhead, per-part Mute/Solo/Volume/Patch mixer, and instant **Original / Before / After** A/B snapshot comparison.
2. **3D WFC Graph Lab:** Live `wfc_inspect` pass dependency DAG (`harmony ──▶ lattice`), Z-plane slice switcher (`Z=0 Gesture`, `Z=1 Expression`, `Z=2 Space/FX`, `Pass 0 Harmony`), click-to-lock cell constraint editor, and instant re-solve.
3. **Synth & FX Rack:** Live sound designer for all 14 built-in patches, Source/Filter/ADSR/Master FX controls, playable 2-octave keyboard + chord audition + 8-pad drum kit, and real-time Canvas oscilloscope.
4. **Library & Native Jobs:** Connects to the native FPC HTTP service (`/api/studio/lattice/solve`, `/api/studio/lattice/render`, `/api/studio/lattice/midi`, `/api/studio/library`, `/api/studio/styles`, `/api/studio/jobs`) for private library exploration, saved styles, and durable multi-pass worker jobs.

---

## 4. Build, Test & Packaging

```powershell
# Full native test suite + Studio server/worker + examples (uses FPC on PATH or -Compiler)
./tools/build.ps1

# Standalone WFC-free core verification only
./tools/build.ps1 -CoreOnly

# Build & verify standalone extracted source packages (Core-Only and Core+WFC)
./tools/package.ps1
./tools/package.ps1 -WithWfc
```

Use `-OutputRoot <dir>` on `build.ps1` / `build-label-workbench.ps1` or `-OutputDirectory <dir>` on `package.ps1` to place outputs outside the repo.

---

## Documentation & Provenance

- [Project profile](PROJECT.md) · [Architecture](docs/ARCHITECTURE.md) · [Goal](docs/GOAL.md) · [Milestones](docs/MILESTONES.md) · [Active tasks](docs/TODO/README.md) · [Work record](docs/WORK.md)
- [Packaging & compiler evidence](docs/PACKAGING.md) · [LAN review service](docs/LAN-REVIEW-SERVICE.md) · [Operator Studio](docs/OPERATOR-STUDIO.md)
- [License (MIT)](LICENSE) · [Provenance & precursor notices (including WFC & Phanes)](docs/PROVENANCE.md)
- [Contributor instructions](AGENTS.md) · [Athena standards](vendor/athena/README.md)
