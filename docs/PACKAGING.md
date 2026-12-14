# Building Pythian from source

[Home](../README.md) · [Examples](../examples/) · [Provenance](PROVENANCE.md)

## Build and package

For the smallest experiment, use the [README example](../README.md#render-a-phrase)
with Free Pascal and its RTL/FCL packages. To exercise the full checkout,
initialize the submodules and run the build from the project root in PowerShell.

```powershell
git submodule update --init --recursive
./tools/build.ps1
```

Browser targets also use pas2js and its matching runtime. To build and test
a self-contained native source archive, choose one of these commands.

```powershell
./tools/package.ps1
./tools/package.ps1 -WithWfc
```

Both scripts accept `-Compiler` for an installed compiler executable and
`-OutputRoot` or `PYTHIAN_BUILD_ROOT` for build output. The default root is
`build/`. Packaging creates a fresh directory in `packages/` below the root.
An explicit `-OutputDirectory` must be new and inside that root. When the
installed toolchain supports it, `-TargetCpu x86_64 -TargetOs win64` selects
the Windows x64 target for packaging and the extracted consumer builds.

## Current source packages

| Archive | Contents |
| --- | --- |
| Core | Pascal audio library, examples, selected reference material and native checks |
| With WFC | Core plus WFC adapters, the pinned WFC source and license, selected tools, examples and checks |

Both packages include [LICENSE](../LICENSE), [NOTICE.md](../NOTICE.md),
[source provenance](../packaging/PROVENANCE.md) and a
[standalone guide](../packaging/README.md). They exclude the private music
library and service state. The browser Studio runs from the checkout.

The packager checks the extracted inventory and compiles consumers against
the extracted source. It requires an unmodified WFC checkout for the WFC
variant. See the [packager](../tools/package.ps1) for the exact file list.

## Current API delivery

Try the [synthesizer](../examples/pythian.example.synth.lpr) or
[percussion](../examples/pythian.example.percussion.lpr) example for offline
rendering. The [instrumental example](../examples/pythian.example.instrumental.lpr)
adds WFC. For a custom sound source, see
[caller providers](CALLER-PROVIDERS.md).

## Clean source snapshot

For a reproducible study, retain the archive hash, `SHA256SUMS`,
`PACKAGE-INFO.txt`, input identifiers, seed and settings together. The
manifest records the distributed bytes. The metadata records the compiler,
target, revision and source state. A revision alone cannot identify an
archive built with local changes. Keep the original input files separately
where their permissions allow it.

## Historical coverage

The following reference points describe earlier experiments. For current
file counts and compiler results use the manifest and logs of your own build.

### Accepted caller-provider artifact — 2026-09-30

Revision `bdd55eb04a89d0271241da6111f42e47039055d6` exercised caller-supplied
provider descriptions, persistence, selective blending and an external
harmonic-balance consumer. The [native checkpoint](NATIVE-CHECKPOINT.md)
records the platform coverage of the earlier delivery work.

### Earlier fifty-two-unit package checkpoint

The 52-unit core covered shared chord frames and bounded chord-frame MIDI.
The WFC build added 12 adapters. See [chord MIDI](CHORD-MIDI.md) and
[independent voices](INDEPENDENT-VOICES.md).

<a id="current-fifty-unit-package-checkpoint"></a>

### Earlier fifty-unit package checkpoint

The earlier 50-unit build covered local beat grids, pulse-event admission,
MIDI byte streaming and native note export. See [MIDI streams](MIDI-STREAMS.md).

### Earlier onset/event package checkpoint

The onset experiments exercised localization, event planning, the joint
event adapter and ensemble capacity. See [event learning](EVENT-LEARNING.md).
