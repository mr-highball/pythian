# Pythian Luthier Telemetry & 3D Modal Inspector (Optional Companion Tool)

This optional standalone tool lives completely **outside** Pythian's core `src/`
library, preserving 100% pure-Pascal portability and zero Castle Game Engine
dependencies inside Pythian itself.

## Purpose
1. **Headless Mode (Zero CGE Required — Always Builds with Standard FPC):**
   Reads any `TPhysicalTelemetryWriter` JSONL recording (emitted by
   `TPhysicalStringRig.SetTelemetryWriter`) and reports:
   - Peak string displacements (`u`, `v`) across all coupled strings
   - Peak unilateral fret / jawari contact forces (Newtons)
   - Energy passivity envelope (min/max discrete Hamiltonian energy in Joules)
   - Peak magnetic pickup EMF, tube amp B+ supply rail sag, and speaker cone excursion
   - Optional 3D OBJ/STL soundboard eigenmode inspection via `pythian.phys.body.mesh`
2. **Optional Castle Game Engine 3D Viewport Mode (`-dPYTHIAN_USE_CGE`):**
   When compiled against a local Castle Game Engine installation, attaches a
   read-only 3D camera viewport to replay the string deflection profiles and
   3D soundboard modal shapes without ever linking CGE into Pythian's audio engine.

## Build (Headless Inspector)
Run this from `tools/luthier-viewer`:

```powershell
$repo = (Resolve-Path ../..).Path
$output = Join-Path $env:TEMP 'pythian-luthier-viewer'
New-Item -ItemType Directory -Force -Path $output | Out-Null
fpc -Px86_64 -Twin64 -O2 -Sa "-Fu$repo/src" `
  "-FU$output/units" `
  "-FE$output" `
  "$repo/tools/luthier-viewer/pythian.luthier.viewer.lpr"
```
