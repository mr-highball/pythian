<#
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
#>
param(
  [string]$Compiler = 'fpc',
  [switch]$CoreOnly,
  [switch]$StudioOnly,
  [string]$OutputRoot = $env:PYTHIAN_BUILD_ROOT,
  [ValidateSet('All', 'Core', 'Graph', 'Instruments', 'Styles', 'Learning', 'Composition', 'Editing', 'Studio')]
  [string]$Suite = 'All'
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
  if ($env:GITHUB_ACTIONS -eq 'true') { [Console]::WriteLine("Testing $desc") }
  Invoke-PythianNativeCompile $compilerPath $nativeUnitContext @CompilerArgs $Source
  if ($LASTEXITCODE -ne 0) { throw "Compilation failed: $desc" }
  $exeName = [IO.Path]::GetFileNameWithoutExtension($Source) + $exeSuffix
  & (Join-Path $buildRoot $exeName) @RunArgs
  if ($LASTEXITCODE -ne 0) { throw "Execution failed: $desc" }
}

Push-Location $projectRoot
try {
  if ($StudioOnly -and $CoreOnly) { throw 'Choose either StudioOnly or CoreOnly.' }
  if (($CoreOnly -or $StudioOnly) -and ($Suite -ne 'All')) { throw 'Use -Suite on its own.' }
  if ($CoreOnly) { $Suite = 'Core' }
  $adapterArgs = @('-Sa', '-Cr', '-Co', '-Ci', '-gl', '-O2', '-Fusrc',
    '-Fuadapters/wfc', '-Fuvendor/wfc/src', '-Futools', "-FE$buildRoot")
  function Build-StudioPrograms {
    # Production Studio service & worker binaries
    Invoke-PythianNativeCompile $compilerPath $nativeUnitContext @adapterArgs 'tools/pythian.label.catalog.lpr'
    if ($LASTEXITCODE -ne 0) { throw 'Studio server compilation failed' }
    Invoke-PythianNativeCompile $compilerPath $nativeUnitContext @adapterArgs 'tools/pythian.studio.worker.lpr'
    if ($LASTEXITCODE -ne 0) { throw 'Studio worker compilation failed' }
  }
  if ($StudioOnly) {
    # Use the same native inputs as a full build. One invocation owns one
    # fresh catalog. Never run a service or write into either deployment slot.
    $buildRoot = Join-Path $buildRoot ('studio-check-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $buildRoot -ErrorAction Stop | Out-Null
    $adapterArgs[-1] = "-FE$buildRoot"
    Build-StudioPrograms
    Build-And-Run 'tests/pythian.tests.studio.instrumental.lpr' $adapterArgs @((Join-Path $buildRoot 'catalog'))
    & (Join-Path $PSScriptRoot 'build-label-workbench.ps1') -OutputRoot $buildRoot -VerifyCodec
    if ($LASTEXITCODE -ne 0) { throw 'Studio browser verification failed' }
    Write-Output "PYTHIAN_STUDIO_CHECK_COMPLETED: $buildRoot"
    return
  }

  $deliveryRoot = Join-Path $buildRoot ('delivery-' + [Guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Path $deliveryRoot | Out-Null
  $adapterHeapArgs = $adapterArgs + @('-gh')
  if ($Suite -in @('All', 'Core')) {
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
      'tests/pythian.tests.articulation.lpr',
      'tests/pythian.tests.articulation.parity.lpr',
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

    # These Studio consumers do not import the instrumental graph.
    foreach ($studioCore in @('library', 'progress')) {
      $freshRoot = Join-Path $buildRoot ("studio-$studioCore-" + [Guid]::NewGuid().ToString('N'))
      Build-And-Run "tests/pythian.tests.studio.$studioCore.lpr" $coreToolArgs @($freshRoot)
    }
  }

  if ($Suite -in @('All', 'Studio')) { Build-StudioPrograms }

  if ($Suite -in @('All', 'Graph')) {
    # 3D Multi-Dimensional WFC Music Lattice + core WFC instrumental suites
    foreach ($wt in @(
      'tests/pythian.tests.wfc.lattice.music.lpr',
      'tests/pythian.tests.shared.riff.lpr',
      'tests/pythian.tests.motif.backing.codec.lpr',
      'tests/pythian.tests.wfc.phrase.lpr',
      'tests/pythian.tests.wfc.music.lpr',
      'tests/pythian.tests.percussion.wfc.lpr',
      'tests/pythian.tests.cell.preferences.lpr',
      'tests/pythian.tests.composable.behaviors.lpr',
      'tests/pythian.tests.relationship.trace.lpr',
      'tests/pythian.tests.relationship.live.lpr'
    )) {
      Build-And-Run $wt $adapterHeapArgs
    }
  }

  if ($Suite -in @('All', 'Instruments')) {
    foreach ($wt in @(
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
  }

  if ($Suite -in @('All', 'Styles')) {
    Build-And-Run 'tests/pythian.tests.instrumental.style.lpr' $adapterHeapArgs
    Build-And-Run 'tests/pythian.tests.musical.corpus.lpr' $adapterHeapArgs @((Join-Path $buildRoot ('musical-corpus-' + [Guid]::NewGuid().ToString('N'))))
    Build-And-Run 'tests/pythian.tests.semantic.style.lpr' $adapterArgs @((Join-Path $buildRoot ('semantic-style-' + [Guid]::NewGuid().ToString('N'))))
    Build-And-Run 'tests/pythian.tests.semantic.blend.lpr' $adapterArgs @((Join-Path $buildRoot ('semantic-blend-' + [Guid]::NewGuid().ToString('N'))))
  }

  if ($Suite -in @('All', 'Learning')) {
    Build-And-Run 'tests/pythian.tests.style.pair.lpr' $adapterHeapArgs
    Build-And-Run 'tests/pythian.tests.source.activity.lpr' $adapterArgs
    Build-And-Run 'tests/pythian.tests.universal.learner.lpr' $adapterArgs
    Build-And-Run 'tests/pythian.tests.joint.pocket.lpr' $adapterHeapArgs
    Build-And-Run 'tests/pythian.tests.evolution.parity.lpr' $adapterArgs
    Build-And-Run 'tests/pythian.tests.hook.kinship.lpr' $adapterHeapArgs @((Join-Path $buildRoot ('hook-kinship-' + [Guid]::NewGuid().ToString('N'))))
  }

  if ($Suite -in @('All', 'Composition')) {
    Build-And-Run 'tests/pythian.tests.milestone4.composition.lpr' $adapterArgs @((Join-Path $buildRoot ('m4-comp-' + [Guid]::NewGuid().ToString('N'))))
    Build-And-Run 'tests/pythian.tests.milestone5.childstyle.lpr' $adapterArgs @((Join-Path $buildRoot ('m5-child-' + [Guid]::NewGuid().ToString('N'))))
  }

  if ($Suite -in @('All', 'Editing')) {
    Build-And-Run 'tests/pythian.tests.milestone5.wfcedit.lpr' $adapterArgs @((Join-Path $buildRoot ('m5-wfcedit-' + [Guid]::NewGuid().ToString('N'))))
    Build-And-Run 'tests/pythian.tests.performance.parity.lpr' $adapterArgs @((Join-Path $buildRoot ('perf-parity-' + [Guid]::NewGuid().ToString('N'))))
    Build-And-Run 'tests/pythian.tests.studio.workspace.w2.lpr' $adapterHeapArgs @((Join-Path $buildRoot ('studio-w2-' + [Guid]::NewGuid().ToString('N'))))
  }

  if ($Suite -in @('All', 'Studio')) {
    # Project and path checks inspect jobs, including WFC output estimates.
    foreach ($st in @('projects', 'paths', 'instrumental', 'sounds', 'playlist', 'clips', 'form', 'recycle')) {
      $freshRoot = Join-Path $buildRoot ("studio-$st-" + [Guid]::NewGuid().ToString('N'))
      Build-And-Run "tests/pythian.tests.studio.$st.lpr" $adapterHeapArgs @($freshRoot)
    }
    Build-And-Run 'tests/pythian.tests.studio.collab.lpr' $adapterArgs
    Build-And-Run 'tests/pythian.tests.studio.mcp.lpr' $adapterHeapArgs
    Invoke-PythianNativeCompile $compilerPath $nativeUnitContext @adapterArgs 'tools/pythian.studio.mcp.lpr'
    if ($LASTEXITCODE -ne 0) { throw 'Studio MCP compilation failed' }
    Invoke-PythianNativeCompile $compilerPath $nativeUnitContext @adapterArgs 'tools/pythian.style.experiment.lpr'
    if ($LASTEXITCODE -ne 0) { throw 'Style experiment runner compilation failed' }
    Invoke-PythianNativeCompile $compilerPath $nativeUnitContext @adapterArgs 'tools/pythian.style.inspect.lpr'
    if ($LASTEXITCODE -ne 0) { throw 'Style diagnostic inspector compilation failed' }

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
