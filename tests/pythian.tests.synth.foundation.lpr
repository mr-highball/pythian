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
  pythian.biquad,
  pythian.filter,
  pythian.automation,
  pythian.additive,
  pythian.source,
  pythian.source.oscillator,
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

function GoertzelPower(const AClip: TAudioClip; const AStart, ACount: Integer;
  const AFreqHz: Double): Double;
var
  I: Integer;
  LSin, LCos, LPhase, LStep, LS: Double;
begin
  LSin := 0;
  LCos := 0;
  LStep := 2.0 * Pi * AFreqHz / AClip.SampleRate;
  LPhase := 0;
  for I := AStart to Min(AClip.FrameCount - 1, AStart + ACount - 1) do
  begin
    LS := 0.5 * (AClip.SampleAt(I, 0) + AClip.SampleAt(I, AClip.Channels - 1));
    LSin := LSin + LS * Sin(LPhase);
    LCos := LCos + LS * Cos(LPhase);
    LPhase := LPhase + LStep;
  end;
  Result := (LSin * LSin + LCos * LCos) / Max(1.0, Double(ACount) * Double(ACount));
end;

function ClipRmsWindow(const AClip: TAudioClip; const AStart, ACount: Integer): Double;
var
  I, N: Integer;
  LSum, LL, LR: Double;
begin
  LSum := 0;
  N := 0;
  for I := AStart to Min(AClip.FrameCount - 1, AStart + ACount - 1) do
  begin
    LL := AClip.SampleAt(I, 0);
    LR := AClip.SampleAt(I, AClip.Channels - 1);
    LSum := LSum + 0.5 * (LL * LL + LR * LR);
    Inc(N);
  end;
  if N = 0 then Exit(0);
  Result := Sqrt(LSum / N);
end;

function BandEnergyRatio(const AClip: TAudioClip; const AStart, ACount: Integer;
  const ALowHz, AHighHz: Double; const ABins: Integer = 16): Double;
var
  I, LEnd: Integer;
  LHp, LLp: TBiquadFilter;
  LSet: TBiquadSettings;
  LS, LFilt, LBandSum, LTotalSum: Double;
begin
  { True continuous-band energy ratio using 2nd-order Butterworth HPF -> LPF
    so pitched harmonic combs and broadband percussion are measured accurately. }
  if ABins < 0 then Exit(0);
  LBandSum := 0;
  LTotalSum := 0;
  LHp := nil;
  LLp := nil;
  try
    LSet := DefaultBiquadSettings;
    LSet.Kind := bkHighPass;
    LSet.FrequencyHz := Min(AClip.SampleRate * 0.46, Max(20.0, ALowHz));
    LSet.Q := Sqrt(0.5);
    LHp := TBiquadFilter.Create(AClip.SampleRate, LSet, 1);
    if AHighHz < AClip.SampleRate * 0.47 then
    begin
      LSet.Kind := bkLowPass;
      LSet.FrequencyHz := Max(ALowHz + 10.0, AHighHz);
      LLp := TBiquadFilter.Create(AClip.SampleRate, LSet, 1);
    end;
    LEnd := Min(AClip.FrameCount - 1, AStart + ACount - 1);
    for I := AStart to LEnd do
    begin
      LS := 0.5 * (AClip.SampleAt(I, 0) + AClip.SampleAt(I, AClip.Channels - 1));
      LFilt := LHp.Process(LS);
      if LLp <> nil then
        LFilt := LLp.Process(LFilt);
      LTotalSum := LTotalSum + LS * LS;
      LBandSum := LBandSum + LFilt * LFilt;
    end;
  finally
    LLp.Free;
    LHp.Free;
  end;
  if LTotalSum < 1e-18 then Exit(0);
  Result := LBandSum / LTotalSum;
end;

procedure TestKarplusAllpassTuningAndHF;
const
  CRates: array[0..1] of Integer = (24000, 48000);
  CMidiNotes: array[0..4] of Integer = (36, 48, 60, 72, 84);
var
  R, M, I, N, LPeakStep: Integer;
  LRate: Integer;
  LTargetHz, LScanHz, LPow, LBestPow, LBestHz, LCentsErr: Double;
  LSet: TKarplusSettings;
  LFac: TKarplusSourceFactory;
  LSrc: TAudioSource;
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LL, LR, LHfRatio, LTotalRms: Double;
begin
  { Verify Thiran allpass tuning accuracy across MIDI 36..84 at both 24 kHz and 48 kHz
    AND strong 2k..8k Hz harmonic retention on electric guitar voicing }
  LSet := DefaultKarplusSettings;
  LSet.Decay := 0.997;
  LSet.Brightness := 0.78;
  LSet.PluckPosition := 0.17;
  LSet.SustainSeconds := 2.4;
  LSet.BodyDrive := 0.38;
  LSet.PickAttack := 0.72;
  LFac := TKarplusSourceFactory.Create(LSet);
  try
    for R := 0 to 1 do
    begin
      LRate := CRates[R];
      for M := 0 to High(CMidiNotes) do
      begin
        LTargetHz := MidiFrequency(CMidiNotes[M]);
        N := Round(LRate * 0.18);
        SetLength(LSamples, N);
        LSrc := LFac.CreateSource(LRate, 4096 + R * 100 + M);
        try
          for I := 0 to N - 1 do
          begin
            Check(LSrc.ReadFrame(LTargetHz, LL, LR), 'Karplus allpass frame');
            Check((not IsNan(LL)) and (not IsInfinite(LL)) and (Abs(LL) < 2.0),
              'Karplus allpass finite bounded');
            LSamples[I] := LL;
          end;
        finally
          LSrc.Free;
        end;
        LClip := TAudioClip.Create(LRate, 1, LSamples);
        try
          { Scan +/-50 cents around target pitch after initial pick transient (25 ms..160 ms) }
          LBestPow := -1;
          LBestHz := LTargetHz;
          for LPeakStep := -50 to 50 do
          begin
            LScanHz := LTargetHz * Power(2.0, LPeakStep / 1200.0);
            LPow := GoertzelPower(LClip, Round(LRate * 0.025), Round(LRate * 0.13), LScanHz);
            if LPow > LBestPow then
            begin
              LBestPow := LPow;
              LBestHz := LScanHz;
            end;
          end;
          LCentsErr := Abs(1200.0 * Log2(LBestHz / LTargetHz));
          Check(LCentsErr <= 18.0,
            Format('Karplus Thiran allpass tuning MIDI %d @ %dHz err=%.1f cents',
              [CMidiNotes[M], LRate, LCentsErr]));
          if CMidiNotes[M] = 60 then
          begin
            LTotalRms := ClipRmsWindow(LClip, Round(LRate * 0.015), Round(LRate * 0.10));
            LHfRatio := BandEnergyRatio(LClip, Round(LRate * 0.015), Round(LRate * 0.10),
              2000.0, 7500.0, 24);
            WriteLn(Format('  Karplus MIDI 60 @ %dHz: RMS=%.1f dB, 2k-7.5k ratio=%.4f, err=%.1f c',
              [LRate, 20.0 * Log10(Max(1e-9, LTotalRms)), LHfRatio, LCentsErr]));
            Check(LHfRatio > 0.005, 'Karplus electric guitar retains crisp 2k-7.5k Hz harmonics');
          end;
        finally
          LClip.Free;
        end;
      end;
    end;
  finally
    LFac.Free;
  end;
end;

procedure TestVelocityAndKeyTrackTimbre;
var
  LToneSoft, LToneHard, LToneLow, LToneHigh, LToneLegacyA, LToneLegacyB: TFrameTone;
  LClipSoft, LClipHard, LClipLow, LClipHigh, LClipA, LClipB: TAudioClip;
  LHfSoft, LHfHard, LHfLow, LHfHigh: Double;
  LFilterModel: TVoiceFilterModel;
  I: Integer;
  LRejected: Boolean;
  LRecipe, LDecoded: TInstrumentRecipe;
begin
  { 1. Zero amounts produce exact bit-identical legacy output across all filter models }
  for LFilterModel := Low(TVoiceFilterModel) to High(TVoiceFilterModel) do
  begin
    LToneLegacyA := Default(TFrameTone);
    LToneLegacyA.GateFrames := 2400;
    LToneLegacyA.FrequencyHz := 220.0;
    LToneLegacyA.Velocity := 0.82;
    LToneLegacyA.Seed := 77;
    LToneLegacyA.Voice := DefaultSynthVoice;
    LToneLegacyA.Voice.Shape := wsSaw;
    LToneLegacyA.Voice.OscillatorQuality := oqPolynomial;
    LToneLegacyA.Voice.FilterModel := LFilterModel;
    LToneLegacyA.Voice.CutoffHz := 1600.0;
    Check((LToneLegacyA.Voice.VelocityCutoffAmount = 0) and
      (LToneLegacyA.Voice.KeyTrackAmount = 0), 'DefaultSynthVoice defaults timbre mods to 0');
    LToneLegacyB := LToneLegacyA;
    LClipA := RenderFrameTones([LToneLegacyA], 48000);
    LClipB := RenderFrameTones([LToneLegacyB], 48000);
    try
      for I := 0 to LClipA.FrameCount - 1 do
        Check(LClipA.SampleAt(I, 0) = LClipB.SampleAt(I, 0), 'Zero timbre mods bit-identical');
    finally
      LClipB.Free;
      LClipA.Free;
    end;
  end;

  { 2. VelocityCutoffAmount: hard hit blooms much brighter (>2k Hz ratio) than soft hit }
  LToneSoft := Default(TFrameTone);
  LToneSoft.GateFrames := 9600;
  LToneSoft.FrequencyHz := 220.0;
  LToneSoft.Velocity := 0.25;
  LToneSoft.Seed := 55;
  LToneSoft.Voice := DefaultSynthVoice;
  LToneSoft.Voice.Shape := wsSaw;
  LToneSoft.Voice.OscillatorQuality := oqPolynomial;
  LToneSoft.Voice.FilterModel := vfmSvf;
  LToneSoft.Voice.CutoffHz := 1600.0;
  LToneSoft.Voice.VelocityCutoffAmount := 0.70;
  LToneSoft.Voice.KeyTrackAmount := 0.0;
  LToneHard := LToneSoft;
  LToneHard.Velocity := 0.96;

  LClipSoft := RenderFrameTones([LToneSoft], 48000);
  LClipHard := RenderFrameTones([LToneHard], 48000);
  try
    LHfSoft := BandEnergyRatio(LClipSoft, 1200, 6000, 1800.0, 8000.0, 24);
    LHfHard := BandEnergyRatio(LClipHard, 1200, 6000, 1800.0, 8000.0, 24);
    WriteLn(Format('  Velocity-to-Cutoff HF ratio: soft=%.5f, hard=%.5f (x%.2f)',
      [LHfSoft, LHfHard, LHfHard / Max(1e-9, LHfSoft)]));
    Check(LHfHard > LHfSoft * 1.8, 'Hard velocity significantly brighter than soft velocity');
  finally
    LClipHard.Free;
    LClipSoft.Free;
  end;

  { 3. KeyTrackAmount: upper note opens filter relative to static cutoff and clamps below Nyquist }
  LToneLow := LToneHard;
  LToneLow.FrequencyHz := MidiFrequency(76); // E5 = 659.25 Hz
  LToneLow.Voice.CutoffHz := 1100.0;
  LToneLow.Voice.VelocityCutoffAmount := 0.0;
  LToneLow.Voice.KeyTrackAmount := 0.0;
  LToneHigh := LToneLow;
  LToneHigh.Voice.KeyTrackAmount := 0.75;
  LClipLow := RenderFrameTones([LToneLow], 48000);
  LClipHigh := RenderFrameTones([LToneHigh], 48000);
  try
    LHfLow := BandEnergyRatio(LClipLow, 1200, 6000, 1800.0, 8000.0, 24);
    LHfHigh := BandEnergyRatio(LClipHigh, 1200, 6000, 1800.0, 8000.0, 24);
    WriteLn(Format('  KeyTrack MIDI 76 HF ratio: off=%.5f, on=%.5f', [LHfLow, LHfHigh]));
    Check(LHfHigh > LHfLow * 1.5, 'Key tracking opens high notes relative to static cutoff');
  finally
    LClipHigh.Free;
    LClipLow.Free;
  end;

  { Extreme cutoff + velocity + high pitch clamps cleanly below Nyquist without error }
  LToneHigh.FrequencyHz := MidiFrequency(96);
  LToneHigh.Velocity := 1.0;
  LToneHigh.Voice.CutoffHz := 9500.0;
  LToneHigh.Voice.VelocityCutoffAmount := 1.0;
  LToneHigh.Voice.KeyTrackAmount := 1.0;
  LClipHigh := RenderFrameTones([LToneHigh], 24000);
  try
    Check(ClipRmsWindow(LClipHigh, 0, LClipHigh.FrameCount) > 0.001, 'Nyquist-clamped high cutoff renders cleanly');
  finally
    LClipHigh.Free;
  end;

  { Validation rejects invalid VelocityCutoffAmount / KeyTrackAmount }
  LToneHigh.Voice.VelocityCutoffAmount := 1.25;
  LRejected := False;
  try
    ValidateFrameTone(LToneHigh, 48000);
  except
    on EAudio do LRejected := True;
  end;
  Check(LRejected, 'Out-of-range VelocityCutoffAmount rejects');

  LToneHigh.Voice.VelocityCutoffAmount := 0.5;
  LToneHigh.Voice.KeyTrackAmount := -0.1;
  LRejected := False;
  try
    ValidateFrameTone(LToneHigh, 48000);
  except
    on EAudio do LRejected := True;
  end;
  Check(LRejected, 'Negative KeyTrackAmount rejects');

  { v4 binary codec preserves VelocityCutoffAmount & KeyTrackAmount }
  LRecipe := FindInstrumentRecipe(BuiltInInstrumentRecipes, 'crunch-guitar');
  Check((LRecipe.Zones[0].Voice.VelocityCutoffAmount > 0.4) and
    (LRecipe.Zones[0].Voice.KeyTrackAmount > 0.3), 'Catalog crunch-guitar enables timbre mods');
  LDecoded := DecodeInstrumentRecipe(EncodeInstrumentRecipe(LRecipe));
  Check(Abs(LDecoded.Zones[0].Voice.VelocityCutoffAmount -
    LRecipe.Zones[0].Voice.VelocityCutoffAmount) < 1e-12, 'v4 codec round-trips VelocityCutoffAmount');
  Check(Abs(LDecoded.Zones[0].Voice.KeyTrackAmount -
    LRecipe.Zones[0].Voice.KeyTrackAmount) < 1e-12, 'v4 codec round-trips KeyTrackAmount');
end;

procedure TestUnisonTriangleDriftAndAcousticSources;
var
  LUSet: TUnisonSettings;
  LUFac: TUnisonSourceFactory;
  LU1, LU2, LU3: TAudioSource;
  I: Integer;
  L1, R1, L2, R2, L3, R3, LDiffSeed, LEnergy: Double;
  LPartials: TAdditivePartials;
  LAddFac: TAdditiveSourceFactory;
  LFmFac: TFmSourceFactory;
  LSrc: TAudioSource;
  LSamples: TAudioSamples;
  LClip: TAudioClip;
  LAttackHi, LSustainHi: Double;
begin
  { Unison PolyBLAMP triangle + slow VCO drift determinism }
  LUSet := DefaultUnisonSettings;
  LUSet.Shape := wsTriangle;
  LUSet.Voices := 5;
  LUSet.DetuneCents := 18.0;
  LUSet.StereoSpread := 0.78;
  LUFac := TUnisonSourceFactory.Create(LUSet);
  try
    LU1 := LUFac.CreateSource(48000, 31415);
    LU2 := LUFac.CreateSource(48000, 31415);
    LU3 := LUFac.CreateSource(48000, 27182);
    try
      LDiffSeed := 0;
      LEnergy := 0;
      for I := 0 to 11999 do
      begin
        Check(LU1.ReadFrame(440.0, L1, R1), 'Unison tri read');
        Check(LU2.ReadFrame(440.0, L2, R2), 'Unison tri replay read');
        Check(LU3.ReadFrame(440.0, L3, R3), 'Unison tri alt-seed read');
        Check((Abs(L1 - L2) < 1e-12) and (Abs(R1 - R2) < 1e-12),
          'Unison PolyBLAMP + VCO drift deterministic for identical seed');
        Check((Abs(L1) < 2.5) and (Abs(R1) < 2.5), 'Unison PolyBLAMP tri bounded');
        LDiffSeed := LDiffSeed + Abs(L1 - L3);
        LEnergy := LEnergy + Abs(L1) + Abs(R1);
      end;
      Check(LEnergy > 100.0, 'Unison PolyBLAMP triangle strong output');
      Check(LDiffSeed > 50.0, 'Unison drift/phase varies cleanly across seeds');
    finally
      LU3.Free;
      LU2.Free;
      LU1.Free;
    end;
  finally
    LUFac.Free;
  end;

  { Piano multi-partial acoustic upper-harmonic decay (6+ partials) }
  SetLength(LPartials, 8);
  for I := 0 to 7 do
  begin
    LPartials[I].Ratio := I + 1.0;
    LPartials[I].Gain := 0.65 / (I + 1.0);
    LPartials[I].PhaseCycles := 0.0;
  end;
  LAddFac := TAdditiveSourceFactory.Create(LPartials);
  try
    LSrc := LAddFac.CreateSource(48000, 1);
    try
      SetLength(LSamples, 28800); // 0.60 s
      for I := 0 to High(LSamples) do
      begin
        LSrc.ReadFrame(261.63, L1, R1);
        LSamples[I] := L1;
      end;
    finally
      LSrc.Free;
    end;
    LClip := TAudioClip.Create(48000, 1, LSamples);
    try
      LAttackHi := GoertzelPower(LClip, 0, 2400, 261.63 * 6.0) /
        Max(1e-12, GoertzelPower(LClip, 0, 2400, 261.63));
      LSustainHi := GoertzelPower(LClip, 19200, 4800, 261.63 * 6.0) /
        Max(1e-12, GoertzelPower(LClip, 19200, 4800, 261.63));
      WriteLn(Format('  Piano 6th/1st harmonic ratio: attack=%.5f, sustain=%.5f',
        [LAttackHi, LSustainHi]));
      Check(LAttackHi > LSustainHi * 8.0, 'Acoustic piano upper partials decay faster than fundamental');
    finally
      LClip.Free;
    end;
  finally
    LAddFac.Free;
  end;

  { Electric piano decaying-index PM tine }
  LFmFac := TFmSourceFactory.Create(fsmPhase, 1.0, 1.5);
  try
    LSrc := LFmFac.CreateSource(48000, 1);
    try
      SetLength(LSamples, 38400); // 0.80 s
      for I := 0 to High(LSamples) do
      begin
        LSrc.ReadFrame(440.0, L1, R1);
        LSamples[I] := L1;
      end;
    finally
      LSrc.Free;
    end;
    LClip := TAudioClip.Create(48000, 1, LSamples);
    try
      LAttackHi := BandEnergyRatio(LClip, 0, 2400, 1200.0, 4000.0, 16);
      LSustainHi := BandEnergyRatio(LClip, 28800, 4800, 1200.0, 4000.0, 16);
      WriteLn(Format('  PM tine upper-sideband ratio: attack=%.5f, sustain=%.5f',
        [LAttackHi, LSustainHi]));
      Check(LAttackHi > LSustainHi * 2.0, 'PM tine blooms bright on attack and melts into warm sustain');
    finally
      LClip.Free;
    end;
  finally
    LFmFac.Free;
  end;
end;

procedure TestUpgradedPercussion48kHz;
const
  CRate = 48000;
var
  LChar: TPercussionCharacter;
  LSet: TPercussionSettings;
  LDrum: TPercussionInstrument;
  LTones1, LTones2, LTones3: TFrameTones;
  LClip, LClip2: TAudioClip;
  LRms, LRmsDb, LLowMid, LHigh, LDiff: Double;
  I: Integer;
begin
  for LChar := pcRichStudio to pcLiveRock do
  begin
    { Kick: healthy punch + woody 115..220 Hz phone-speaker knock + beater click }
    LSet := DefaultPercussionSettings(pkKick, CRate);
    LSet.Character := LChar;
    LDrum := TPercussionInstrument.Create(CRate, LSet);
    try
      LTones1 := LDrum.PlanHit(0, 118, 1001);
      LTones2 := LDrum.PlanHit(0, 118, 1001);
      LTones3 := LDrum.PlanHit(0, 118, 1002);
      Check(Length(LTones1) = 3, 'Upgraded kick has 3 layers (sub + shell knock + beater)');
      LClip := RenderFrameTones(LTones1, CRate, 9600);
      LClip2 := RenderFrameTones(LTones3, CRate, 9600);
      try
        LRms := ClipRmsWindow(LClip, 0, 6000);
        LRmsDb := 20.0 * Log10(Max(1e-9, LRms));
        LLowMid := BandEnergyRatio(LClip, 0, 2400, 115.0, 220.0, 10);
        LHigh := BandEnergyRatio(LClip, 0, 1200, 2600.0, 4800.0, 12);
        WriteLn(Format('  Kick (char=%d @48k): RMS=%.1f dB, 115-220Hz=%.4f, 2.6-4.8k=%.5f',
          [Ord(LChar), LRmsDb, LLowMid, LHigh]));
        Check(LRmsDb > -17.0, 'Upgraded kick has authoritative studio punch (> -17 dBFS)');
        Check(LLowMid > 0.02, 'Upgraded kick has audible woody 115-220Hz knock');
        Check(LHigh > 0.0005, 'Upgraded kick has crisp 2.6-4.8kHz beater click');
        { Per-hit micro-variation: same seed identical, different seed varies }
        Check(LTones1[0].Voice.CutoffHz = LTones2[0].Voice.CutoffHz, 'Kick hit replay exact');
        LDiff := 0;
        for I := 0 to 2400 do
          LDiff := LDiff + Abs(LClip.SampleAt(I, 0) - LClip2.SampleAt(I, 0));
        Check(LDiff > 0.01, 'Kick per-hit micro-variation produces distinct organic hits');
      finally
        LClip2.Free;
        LClip.Free;
      end;
    finally
      LDrum.Free;
    end;

    { Snare: full backbeat weight + dual-mode head + airy wire sizzle }
    LSet := DefaultPercussionSettings(pkSnare, CRate);
    LSet.Character := LChar;
    LDrum := TPercussionInstrument.Create(CRate, LSet);
    try
      LTones1 := LDrum.PlanHit(0, 116, 2001);
      LClip := RenderFrameTones(LTones1, CRate, 9600);
      try
        LRms := ClipRmsWindow(LClip, 0, 4800);
        LRmsDb := 20.0 * Log10(Max(1e-9, LRms));
        LHigh := BandEnergyRatio(LClip, 0, 4800, 3500.0, 12000.0, 20);
        WriteLn(Format('  Snare (char=%d @48k): RMS=%.1f dB, 3.5-12k=%.4f',
          [Ord(LChar), LRmsDb, LHigh]));
        Check(LRmsDb > -19.0, 'Upgraded snare sits at strong studio backbeat weight (> -19 dBFS)');
        Check(LHigh > 0.005, 'Upgraded snare retains airy 3.5-12kHz wire sizzle at 48 kHz');
      finally
        LClip.Free;
      end;
    finally
      LDrum.Free;
    end;

    { Closed Hat & Ride: 6-osc bronze modal cluster + air shimmer + stick tip }
    LSet := DefaultPercussionSettings(pkClosedHat, CRate);
    LSet.Character := LChar;
    LDrum := TPercussionInstrument.Create(CRate, LSet);
    try
      LTones1 := LDrum.PlanHit(0, 72, 3001);
      LClip := RenderFrameTones(LTones1, CRate, 4800);
      try
        LRms := ClipRmsWindow(LClip, 0, 2400);
        LRmsDb := 20.0 * Log10(Max(1e-9, LRms));
        LHigh := BandEnergyRatio(LClip, 0, 2400, 3500.0, 12000.0, 20);
        WriteLn(Format('  ClosedHat (char=%d @48k): RMS=%.1f dB, 3.5-12k=%.4f',
          [Ord(LChar), LRmsDb, LHigh]));
        Check(LRmsDb > -25.0, 'Upgraded hi-hat shimmers clearly (> -25 dBFS)');
        Check(LHigh > 0.01, 'Upgraded hi-hat has rich 3.5-12kHz bronze shimmer');
      finally
        LClip.Free;
      end;
    finally
      LDrum.Free;
    end;
  end;
end;

begin
  TestSvfAndLadder;
  TestKarplusAndUnison;
  TestPercussionEffectsAndCatalog;
  TestKarplusAllpassTuningAndHF;
  TestVelocityAndKeyTrackTimbre;
  TestUnisonTriangleDriftAndAcousticSources;
  TestUpgradedPercussion48kHz;
  WriteLn('PASS synth foundation: ', GChecks, ' checks');
end.
