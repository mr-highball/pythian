(*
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
*)
program pythian_tests_synth_foundation;

{$mode delphi}
{$H+}

uses
  SysUtils,
  Math,
  pythian.audio,
  pythian.oscillator,
  pythian.svf,
  pythian.source,
  pythian.source.karplus,
  pythian.source.unison,
  pythian.effects,
  pythian.effects.catalog,
  pythian.effects.rack,
  pythian.synth,
  pythian.percussion,
  pythian.instrument.recipe,
  pythian.instrument.catalog,
  pythian.sound.recipe.codec,
  pythian.engine;

var
  GChecks: Integer = 0;

procedure Check(const ACondition: Boolean; const AMessage: String);
begin
  Inc(GChecks);
  if not ACondition then
    raise Exception.Create('FAIL: ' + AMessage);
end;

procedure TestSvfAndLadder;
var
  LSvf: TSvfFilter;
  LLadder: TLadderFilter;
  LSvfSet: TSvfSettings;
  LLadSet: TLadderSettings;
  I: Integer;
  LX, LY, LL, LR, LLowSum, LHighSum, LCut: Double;
begin
  // SVF audio-rate modulation stability + LP attenuation of high freq vs low freq
  LSvfSet := DefaultSvfSettings;
  LSvfSet.Kind := svfLowPass;
  LSvfSet.CutoffHz := 500;
  LSvfSet.ResonanceQ := 2.0;
  LSvf := TSvfFilter.Create(48000, LSvfSet, 2);
  try
    LLowSum := 0;
    LHighSum := 0;
    for I := 0 to 4799 do
    begin
      LX := Sin(2 * Pi * 150 * I / 48000);
      LSvf.ProcessStereo(LX, LX, LL, LR);
      Check((not IsNan(LL)) and (not IsInfinite(LL)) and (Abs(LL) < 10), 'SVF low-freq finite');
      if I >= 1000 then LLowSum := LLowSum + Abs(LL);
    end;
    LSvf.Reset;
    for I := 0 to 4799 do
    begin
      LX := Sin(2 * Pi * 8000 * I / 48000);
      LSvf.ProcessStereo(LX, LX, LL, LR);
      if I >= 1000 then LHighSum := LHighSum + Abs(LL);
    end;
    Check(LLowSum > LHighSum * 10, 'SVF LP strongly attenuates 8kHz relative to 150Hz');

    // Extreme audio-rate cutoff modulation sweep stability
    LSvf.Reset;
    for I := 0 to 9599 do
    begin
      LCut := 80 + 7000 * (0.5 + 0.5 * Sin(2 * Pi * 40 * I / 48000));
      LSvf.SetCutoff(LCut);
      LSvf.SetResonanceQ(8.0);
      LX := Sin(2 * Pi * 440 * I / 48000);
      LSvf.ProcessStereo(LX, -LX, LL, LR);
      Check((not IsNan(LL)) and (not IsInfinite(LL)) and (Abs(LL) < 25), 'SVF audio-rate mod stable');
    end;
  finally
    LSvf.Free;
  end;

  // 4-pole resonant ladder filter stability + steep rolloff + soft saturation
  LLadSet := DefaultLadderSettings;
  LLadSet.CutoffHz := 450;
  LLadSet.Resonance := 0.72;
  LLadSet.Drive := 2.2;
  LLadder := TLadderFilter.Create(48000, LLadSet, 1);
  try
    LLowSum := 0;
    LHighSum := 0;
    for I := 0 to 4799 do
    begin
      LY := LLadder.Process(Sin(2 * Pi * 120 * I / 48000));
      Check((not IsNan(LY)) and (not IsInfinite(LY)) and (Abs(LY) < 10), 'Ladder low-freq finite');
      if I >= 1000 then LLowSum := LLowSum + Abs(LY);
    end;
    LLadder.Reset;
    for I := 0 to 4799 do
    begin
      LY := LLadder.Process(Sin(2 * Pi * 6000 * I / 48000));
      if I >= 1000 then LHighSum := LHighSum + Abs(LY);
    end;
    Check(LLowSum > LHighSum * 25, '4-pole ladder LP strongly attenuates 6kHz');

    // Rapid sweep stability near self-oscillation
    LLadder.Reset;
    for I := 0 to 4799 do
    begin
      LLadder.SetCutoff(100 + 5000 * (I / 4800.0));
      LLadder.SetResonance(0.92);
      LY := LLadder.Process(Sin(2 * Pi * 220 * I / 48000));
      Check((not IsNan(LY)) and (not IsInfinite(LY)) and (Abs(LY) < 10), 'Ladder sweep stable');
    end;
  finally
    LLadder.Free;
  end;
end;

procedure TestKarplusAndUnison;
var
  LKFactory: TKarplusSourceFactory;
  LK1, LK2: TAudioSource;
  LUFactory: TUnisonSourceFactory;
  LU: TAudioSource;
  I: Integer;
  L1, R1, L2, R2, LEarly, LLate, LStereoDiff: Double;
begin
  // Karplus-Strong determinism + natural decay + NoteOff damping
  LKFactory := TKarplusSourceFactory.Create(DefaultKarplusSettings);
  try
    LK1 := LKFactory.CreateSource(44100, 12345);
    LK2 := LKFactory.CreateSource(44100, 12345);
    try
      LEarly := 0;
      LLate := 0;
      for I := 0 to 22049 do
      begin
        Check(LK1.ReadFrame(220.0, L1, R1), 'Karplus reads frame');
        Check(LK2.ReadFrame(220.0, L2, R2), 'Karplus replay reads frame');
        Check(Abs(L1 - L2) < 1e-12, 'Karplus deterministic for identical seed');
        if (I >= 200) and (I < 2200) then LEarly := LEarly + Abs(L1);
        if I = 10000 then
        begin
          LK1.NoteOff;
          LK2.NoteOff;
        end;
        if I >= 20000 then LLate := LLate + Abs(L1);
      end;
      Check(LEarly > 10.0, 'Karplus produces strong plucked signal');
      Check(LLate < LEarly * 0.15, 'Karplus decays cleanly after NoteOff');
    finally
      LK2.Free;
      LK1.Free;
    end;
  finally
    LKFactory.Free;
  end;

  // Multi-voice stereo PolyBLEP unison oscillator
  LUFactory := TUnisonSourceFactory.Create(DefaultUnisonSettings);
  try
    Check(LUFactory.Channels = 2, 'Unison factory is native stereo');
    LU := LUFactory.CreateSource(44100, 999);
    try
      LStereoDiff := 0;
      LEarly := 0;
      for I := 0 to 4409 do
      begin
        Check(LU.ReadFrame(261.63, L1, R1), 'Unison reads stereo frame');
        Check((not IsNan(L1)) and (not IsNan(R1)) and (Abs(L1) < 3) and (Abs(R1) < 3),
          'Unison output bounded');
        LEarly := LEarly + Abs(L1) + Abs(R1);
        LStereoDiff := LStereoDiff + Abs(L1 - R1);
      end;
      Check(LEarly > 100.0, 'Unison produces strong signal');
      Check(LStereoDiff > 10.0, 'Unison spread creates genuine L/R stereo width');
    finally
      LU.Free;
    end;
  finally
    LUFactory.Free;
  end;
end;

procedure TestPercussionEffectsAndCatalog;
var
  LKind: TPercussionKind;
  LDrum: TPercussionInstrument;
  LTones: TFrameTones;
  LClip: TAudioClip;
  LChain: TEffectChain;
  LDrive, LChorus: TCatalogEffectSettings;
  LL, LR, LEnergy: Double;
  I, F: Integer;
  LCatalog: TInstrumentRecipes;
  LEncoded: TAudioBytes;
  LDecoded: TInstrumentRecipe;
  LInst: TRecipeInstrument;
  LEngine: TPythianSynthEngine;
  LBlock: TAudioSamples;
begin
  // All 8 percussion kinds render finite energetic hits
  for LKind := Low(TPercussionKind) to High(TPercussionKind) do
  begin
    LDrum := TPercussionInstrument.Create(44100, DefaultPercussionSettings(LKind, 44100));
    try
      LTones := LDrum.PlanHit(0, 108, 77 + Ord(LKind));
      Check(Length(LTones) >= 1, 'Percussion kind plans tones');
      LClip := RenderFrameTones(LTones, 44100, 2205);
      try
        LEnergy := 0;
        for I := 0 to LClip.FrameCount - 1 do
          LEnergy := LEnergy + Abs(LClip.SampleAt(I, 0)) + Abs(LClip.SampleAt(I, 1));
        Check(LEnergy > 1.0, 'Percussion kind renders audible energy');
      finally
        LClip.Free;
      end;
    finally
      LDrum.Free;
    end;
  end;

  // Drive & Chorus catalog effects
  LDrive := DefaultCatalogEffect(ceDrive);
  LChorus := DefaultCatalogEffect(ceChorus);
  LChain := CreateCatalogEffectChain(44100, [
    DefaultEffectRecipe(ceDrive),
    DefaultEffectRecipe(ceChorus)
  ]);
  try
    LEnergy := 0;
    for I := 0 to 4409 do
    begin
      LChain.Process(Sin(2 * Pi * 330 * I / 44100) * 0.5,
        Sin(2 * Pi * 330 * I / 44100) * 0.5, LL, LR);
      Check((not IsNan(LL)) and (not IsNan(LR)) and (Abs(LL) <= 2.0) and (Abs(LR) <= 2.0),
        'Drive+Chorus chain bounded');
      LEnergy := LEnergy + Abs(LL - LR);
    end;
    Check(LEnergy > 1.0, 'Chorus introduces stereo modulation width');
    Check((LDrive.Kind = ceDrive) and (LChorus.Kind = ceChorus), 'Effect kinds valid');
  finally
    LChain.Free;
  end;

  // Expanded BuiltInInstrumentRecipes: realize + binary codec round-trip for ALL patches
  LCatalog := BuiltInInstrumentRecipes;
  Check(Length(LCatalog) >= 14, 'Expanded built-in instrument catalog has 14+ patches');
  for I := 0 to High(LCatalog) do
  begin
    LEncoded := EncodeInstrumentRecipe(LCatalog[I]);
    LDecoded := DecodeInstrumentRecipe(LEncoded);
    Check(LDecoded.Id = LCatalog[I].Id, 'Codec round-trips patch ID: ' + LCatalog[I].Id);
    LInst := TRecipeInstrument.Create(LDecoded, 44100);
    try
      LTones := LInst.Instrument.PlanNote(60, 100, 44100, 0, 8820, 42 + I);
      LClip := RenderFrameTones(LTones, 44100, 4410);
      try
        LEnergy := 0;
        for F := 0 to LClip.FrameCount - 1 do
          LEnergy := LEnergy + Abs(LClip.SampleAt(F, 0)) + Abs(LClip.SampleAt(F, 1));
        Check(LEnergy > 0.5, 'Built-in patch renders audible audio: ' + LCatalog[I].Id);
      finally
        LClip.Free;
      end;
    finally
      LInst.Free;
    end;
  end;

  // High-level zero-WFC TPythianSynthEngine smoke test
  LEngine := TPythianSynthEngine.Create(44100, 4, 2026);
  try
    LEngine.LoadBuiltInPatch(0, 'analog-bass');
    LEngine.LoadBuiltInPatch(1, 'unison-pad');
    LEngine.LoadBuiltInPatch(2, 'plucked-string');
    LEngine.LoadBuiltInPatch(3, 'acid-lead');
    LEngine.AddMasterEffect(DefaultCatalogEffect(ceReverb));
    Check(LEngine.NoteOn(0, 36, 110, 0.35), 'Engine bass note-on');
    Check(LEngine.NoteOn(1, 60, 90, 0.50), 'Engine pad note-on');
    Check(LEngine.ScheduleNote(2, 67, 96, 0.1, 0.35), 'Engine pluck schedule');
    Check(LEngine.TriggerDrum(pkKick, 115), 'Engine kick trigger');
    Check(LEngine.ScheduleDrum(pkClap, 95, 0.2), 'Engine clap schedule');
    LBlock := LEngine.ProcessBlock(22050);
    Check(Length(LBlock) = 44100, 'ProcessBlock returns interleaved stereo samples');
    LEnergy := 0;
    for I := 0 to High(LBlock) do
    begin
      Check((not IsNan(LBlock[I])) and (not IsInfinite(LBlock[I])) and (Abs(LBlock[I]) <= 2.0),
        'Engine output sample bounded');
      LEnergy := LEnergy + Abs(LBlock[I]);
    end;
    Check(LEnergy > 50.0, 'Engine mix produces rich audible signal');
  finally
    LEngine.Free;
  end;
end;

begin
  TestSvfAndLadder;
  TestKarplusAndUnison;
  TestPercussionEffectsAndCatalog;
  WriteLn('PASS synth foundation: ', GChecks, ' checks');
end.
