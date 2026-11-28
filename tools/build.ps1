<#
MIT License

Copyright (c) 2026 mr-highball

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
#>
param(
  [string]$Compiler = 'fpc',
  [switch]$CoreOnly,
  [string]$OutputRoot = $env:PYTHIAN_BUILD_ROOT
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$compilerPath = (Get-Command $Compiler -ErrorAction Stop).Source
$compilerVersion = (& $compilerPath '-iV' | Out-String).Trim()
if ($LASTEXITCODE -ne 0) { throw 'Compiler version probe failed' }
$compilerCpu = (& $compilerPath '-iTP' | Out-String).Trim()
if ($LASTEXITCODE -ne 0) { throw 'Compiler CPU probe failed' }
$compilerOs = (& $compilerPath '-iTO' | Out-String).Trim()
if ($LASTEXITCODE -ne 0) { throw 'Compiler OS probe failed' }
if ([string]::IsNullOrWhiteSpace($OutputRoot)) { $OutputRoot = Join-Path $projectRoot 'build' }
$buildRoot = Join-Path ([IO.Path]::GetFullPath($OutputRoot)) "$compilerVersion-$compilerCpu-$compilerOs"
. (Join-Path $PSScriptRoot 'native-compiler.ps1')
New-Item -ItemType Directory -Force $buildRoot | Out-Null
$nativeUnitContext = New-PythianNativeUnitContext $buildRoot
$exeSuffix = if ($compilerOs -in @('win32', 'win64')) { '.exe' } else { '' }
Write-Output "Compiler: $compilerPath ($compilerVersion $compilerCpu-$compilerOs)"

function Build-And-Run([string]$Source, [string[]]$CompilerArgs, [string[]]$RunArgs = @(), [string]$Label = '') {
  $desc = if ($Label) { $Label } else { $Source }
  Invoke-PythianNativeCompile $compilerPath $nativeUnitContext @CompilerArgs $Source
  if ($LASTEXITCODE -ne 0) { throw "Compilation failed: $desc" }
  $exeName = [IO.Path]::GetFileNameWithoutExtension($Source) + $exeSuffix
  & (Join-Path $buildRoot $exeName) @RunArgs
  if ($LASTEXITCODE -ne 0) { throw "Execution failed: $desc" }
}

Push-Location $projectRoot
try {
  $coreArgs = @('-Sa', '-Cr', '-Co', '-Ci', '-gl', '-Fusrc', "-FE$buildRoot")
  $coreHeapArgs = $coreArgs + @('-gh')
  $coreToolArgs = $coreHeapArgs + @('-Futools')

  # ---- 1. Core Foundation (WFC-free, device-free Pascal synthesis & DSP) ----
  foreach ($t in @(
    'tests/pythian.tests.synth.foundation.lpr',
    'tests/pythian.tests.core.lpr',
    'tests/pythian.tests.instrument.lpr',
    'tests/pythian.tests.instrument.recipe.lpr',
    'tests/pythian.tests.mix.recipe.lpr',
    'tests/pythian.tests.percussion.core.lpr',
    'tests/pythian.tests.effects.lpr',
    'tests/pythian.tests.bus.lpr',
    'tests/pythian.tests.schedule.lpr',
    'tests/pythian.tests.resample.lpr',
    'tests/pythian.tests.modulation.lpr',
    'tests/pythian.tests.delay.modulated.lpr',
    'tests/pythian.tests.reverb.lpr',
    'tests/pythian.tests.granular.lpr',
    'tests/pythian.tests.chord.stream.lpr',
    'tests/pythian.tests.music.stream.lpr',
    'tests/pythian.tests.music.form.lpr',
    'tests/pythian.tests.music.decisions.lpr',
    'tests/pythian.tests.music.controls.lpr',
    'tests/pythian.tests.music.pattern.lpr',
    'tests/pythian.tests.music.observations.lpr',
    'tests/pythian.tests.music.selection.lpr',
    'tests/pythian.tests.wave.portable.lpr',
    'tests/pythian.tests.wave.stream.lpr',
    'tests/pythian.tests.midi.stream.lpr',
    'tests/pythian.tests.midi.chord.lpr',
    'tests/pythian.tests.midi.export.lpr',
    'tests/pythian.tests.clock.lpr',
    'tests/pythian.tests.tonal.lpr',
    'tests/pythian.tests.onset.lpr',
    'tests/pythian.tests.beat.lpr',
    'tests/pythian.tests.hash.lpr',
    'tests/pythian.tests.progress.lpr',
    'tests/pythian.tests.text.utf8.lpr'
  )) {
    Build-And-Run $t $coreHeapArgs
  }

  Build-And-Run 'tests/pythian.tests.separation.lpr' $coreArgs @((Join-Path $buildRoot 'separation-control'))
  Build-And-Run 'tests/pythian.tests.music.lpr' $coreArgs @((Join-Path $buildRoot 'timing.mid'))
  Build-And-Run 'tests/pythian.tests.json.text.lpr' $coreToolArgs
  Build-And-Run 'tests/pythian.tests.json.write.lpr' $coreToolArgs
  Build-And-Run 'tests/pythian.tests.net.transport.lpr' $coreToolArgs

  # Core examples & delivery verification
  $deliveryRoot = Join-Path $buildRoot ('delivery-' + [Guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Path $deliveryRoot | Out-Null
  Build-And-Run 'examples/pythian.example.synth.lpr' $coreHeapArgs @((Join-Path $deliveryRoot 'synth-demo.wav'))
  Invoke-PythianNativeCompile $compilerPath $nativeUnitContext @coreArgs 'examples/pythian.example.core.lpr'
  if ($LASTEXITCODE -ne 0) { throw 'Core example compilation failed' }
  Invoke-PythianNativeCompile $compilerPath $nativeUnitContext @coreArgs 'tests/pythian.tests.delivery.native.lpr'
  if ($LASTEXITCODE -ne 0) { throw 'Delivery verifier compilation failed' }
  $coreConsumer = Join-Path $buildRoot "pythian.example.core$exeSuffix"
  & $coreConsumer (Join-Path $deliveryRoot 'core-base.wav') '1' '731'; if ($LASTEXITCODE -ne 0) { throw 'Core base failed' }
  & $coreConsumer (Join-Path $deliveryRoot 'core-changed.wav') '0.5' '731'; if ($LASTEXITCODE -ne 0) { throw 'Core changed failed' }
  & $coreConsumer (Join-Path $deliveryRoot 'core-replay.wav') '1' '731'; if ($LASTEXITCODE -ne 0) { throw 'Core replay failed' }
  & (Join-Path $buildRoot "pythian.tests.delivery.native$exeSuffix") `
    (Join-Path $deliveryRoot 'core-base.wav') (Join-Path $deliveryRoot 'core-changed.wav') `
    (Join-Path $deliveryRoot 'core-replay.wav') '44100' '2' '67032' '0.5'
  if ($LASTEXITCODE -ne 0) { throw 'Core delivery replay proof failed' }

  $extArgs = $coreHeapArgs + @('-Fuexamples')
  Build-And-Run 'examples/pythian.example.extensions.lpr' $extArgs @((Join-Path $deliveryRoot 'extensions.wav'))
  Build-And-Run 'tests/pythian.tests.extension.conformance.lpr' $extArgs @((Join-Path $deliveryRoot 'extensions'), (Join-Path $deliveryRoot 'extensions.wav'))
  Build-And-Run 'examples/pythian.example.percussion.lpr' $coreArgs @((Join-Path $deliveryRoot 'percussion'))
  Build-And-Run 'examples/pythian.example.instrument.lpr' $coreArgs @((Join-Path $deliveryRoot 'instrument-envelope.wav'))
  Build-And-Run 'examples/pythian.example.notes.lpr' $coreArgs @((Join-Path $deliveryRoot 'notes-example'))
  Build-And-Run 'examples/pythian.example.midi.stream.lpr' $coreArgs @((Join-Path $deliveryRoot 'streamed.mid'))

  # Studio core storage/project/job/effect/capture tests (WFC-free)
  foreach ($studioCore in @('projects', 'paths', 'material', 'library', 'jobs', 'progress', 'effects', 'capture', 'preparation')) {
    $freshRoot = Join-Path $buildRoot ("studio-$studioCore-" + [Guid]::NewGuid().ToString('N'))
    Build-And-Run "tests/pythian.tests.studio.$studioCore.lpr" $coreToolArgs @($freshRoot)
  }

  # ---- 2. WFC Musical Adapters, 3D Lattice & Full Studio Service/Worker ----
  if (-not $CoreOnly) {
    $adapterArgs = @('-Sa', '-Cr', '-Co', '-Ci', '-gl', '-O2', '-Fusrc',
      '-Fuadapters/wfc', '-Fuvendor/wfc/src', '-Futools', "-FE$buildRoot")
    $adapterHeapArgs = $adapterArgs + @('-gh')

    # Production Studio service & worker binaries
    Invoke-PythianNativeCompile $compilerPath $nativeUnitContext @adapterArgs 'tools/pythian.label.catalog.lpr'
    if ($LASTEXITCODE -ne 0) { throw 'Studio server compilation failed' }
    Invoke-PythianNativeCompile $compilerPath $nativeUnitContext @adapterArgs 'tools/pythian.studio.worker.lpr'
    if ($LASTEXITCODE -ne 0) { throw 'Studio worker compilation failed' }

    # 3D Multi-Dimensional WFC Music Lattice + core WFC instrumental suites
    foreach ($wt in @(
      'tests/pythian.tests.wfc.lattice.music.lpr',
      'tests/pythian.tests.wfc.music.lpr',
      'tests/pythian.tests.percussion.wfc.lpr',
      'tests/pythian.tests.cell.preferences.lpr',
      'tests/pythian.tests.instrumental.lpr',
      'tests/pythian.tests.instrumental.stream.lpr',
      'tests/pythian.tests.instrumental.decisions.lpr',
      'tests/pythian.tests.instrumental.controls.lpr',
      'tests/pythian.tests.instrumental.form.lpr',
      'tests/pythian.tests.instrumental.unguided.lpr',
      'tests/pythian.tests.instrumental.density.lpr',
      'tests/pythian.tests.instrumental.passage.lpr',
      'tests/pythian.tests.instrumental.edit.stream.lpr',
      'tests/pythian.tests.instrumental.reperform.lpr',
      'tests/pythian.tests.musical.composition.lpr'
    )) {
      Build-And-Run $wt $adapterHeapArgs
    }

    Build-And-Run 'tests/pythian.tests.instrumental.style.lpr' $adapterArgs
    Build-And-Run 'tests/pythian.tests.musical.corpus.lpr' $adapterHeapArgs @((Join-Path $buildRoot ('musical-corpus-' + [Guid]::NewGuid().ToString('N'))))
    Build-And-Run 'tests/pythian.tests.semantic.style.lpr' $adapterArgs @((Join-Path $buildRoot ('semantic-style-' + [Guid]::NewGuid().ToString('N'))))
    Build-And-Run 'tests/pythian.tests.semantic.blend.lpr' $adapterArgs @((Join-Path $buildRoot ('semantic-blend-' + [Guid]::NewGuid().ToString('N'))))

    # Full Studio end-to-end tests
    foreach ($st in @('instrumental', 'material.generation', 'sounds', 'playlist', 'clips', 'form', 'reviews')) {
      $freshRoot = Join-Path $buildRoot ("studio-$st-" + [Guid]::NewGuid().ToString('N'))
      Build-And-Run "tests/pythian.tests.studio.$st.lpr" $adapterHeapArgs @($freshRoot)
    }

    # WFC examples
    Build-And-Run 'examples/pythian.example.instrumental.lpr' $adapterArgs @((Join-Path $deliveryRoot 'instrumental.wav'), '16', '731', '120', '0', '--drums')
    Build-And-Run 'examples/pythian.example.instrumental.stream.lpr' $adapterArgs @((Join-Path $deliveryRoot 'instrumental-stream.wav'), '4')
    $callerProvArgs = $adapterHeapArgs + @('-Fuexamples')
    Build-And-Run 'examples/pythian.example.provider.extensions.lpr' $callerProvArgs @((Join-Path $deliveryRoot 'caller-trait.wav'), '731')
    Build-And-Run 'tests/pythian.tests.provider.extension.lpr' $callerProvArgs @((Join-Path $deliveryRoot 'caller-codec'))
  }

  Write-Output 'PYTHIAN_NATIVE_BUILD_COMPLETED: all selected consumers passed'
} finally {
  Pop-Location
}
