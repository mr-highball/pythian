(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program phys_rigs_checks;

{$mode delphi}
{$H+}

uses
  Classes, SysUtils, Math,
  pythian.audio,
  pythian.wave,
  pythian.hash,
  pythian.phys.types,
  pythian.phys.linalg,
  pythian.phys.strings.sav,
  pythian.phys.exciter.pluck,
  pythian.phys.exciter.bow,
  pythian.phys.exciter.hammer,
  pythian.phys.body.modal,
  pythian.phys.body.mesh,
  pythian.phys.obstacles.world,
  pythian.phys.pickup,
  pythian.phys.amp.wdf,
  pythian.phys.speaker,
  pythian.phys.performer.fretted,
  pythian.phys.performer.bowed,
  pythian.phys.telemetry,
  pythian.phys.rig,
  pythian.phys.section;

const
  CRate = 44100;

var
  GChecks: Integer = 0;
  GAuditionDir: String = '';

procedure Check(const ACond: Boolean; const AMsg: String);
begin
  Inc(GChecks);
  if not ACond then
    raise Exception.Create('FAIL: ' + AMsg);
end;

function ComputeRmsAndPeak(const ASamples: TAudioSamples;
  out APeak: Double; out AZeroCrossHz: Double): Double;
var
  I, LFrames, LZC: Integer;
  LSumSq, LM, LPrev: Double;
begin
  LFrames := Length(ASamples) div 2;
  LSumSq := 0.0;
  APeak := 0.0;
  LZC := 0;
  LPrev := 0.0;
  for I := 0 to LFrames - 1 do
  begin
    LM := 0.5 * (ASamples[I * 2] + ASamples[I * 2 + 1]);
    if IsNan(LM) or IsInfinite(LM) then
      raise Exception.Create('NaN/Inf detected in physical audio output!');
    LSumSq := LSumSq + LM * LM;
    if Abs(ASamples[I * 2]) > APeak then APeak := Abs(ASamples[I * 2]);
    if Abs(ASamples[I * 2 + 1]) > APeak then APeak := Abs(ASamples[I * 2 + 1]);
    if (I > 0) and (((LPrev < 0.0) and (LM >= 0.0)) or ((LPrev >= 0.0) and (LM < 0.0))) then
      Inc(LZC);
    LPrev := LM;
  end;
  if LFrames > 0 then
  begin
    Result := Sqrt(LSumSq / ToFloat64(LFrames));
    AZeroCrossHz := (ToFloat64(LZC) * 0.5 * ToFloat64(CRate)) / ToFloat64(LFrames);
  end
  else
  begin
    Result := 0.0;
    AZeroCrossHz := 0.0;
  end;
end;

procedure MaybeSaveAuditionWav(const AName: String; const ASamples: TAudioSamples);
var
  LClip: TAudioClip;
  LBytes: TAudioBytes;
  LFS: TFileStream;
begin
  if GAuditionDir = '' then Exit;
  LClip := TAudioClip.Create(CRate, 2, ASamples);
  try
    LBytes := EncodeWavePcm16(LClip);
    LFS := TFileStream.Create(IncludeTrailingPathDelimiter(GAuditionDir) + AName + '.wav', fmCreate);
    try
      if Length(LBytes) > 0 then
        LFS.WriteBuffer(LBytes[0], Length(LBytes));
    finally
      LFS.Free;
    end;
  finally
    LClip.Free;
  end;
end;

function SamplesSha256(const ASamples: TAudioSamples): String;
var
  LClip: TAudioClip;
begin
  LClip := TAudioClip.Create(CRate, 2, ASamples);
  try
    Result := Sha256Bytes(EncodeWavePcm16(LClip));
  finally
    LClip.Free;
  end;
end;

function AddNote(var AArr: TMusicalNoteRequests; const AStartSec, ADurSec: Double;
  const AMidi: Integer; const AVel: Double; const AStacc: Double = 0.0;
  const AExpr: Double = 0.3; const AChordId: Integer = -1): Integer;
var
  LIdx: Integer;
begin
  LIdx := Length(AArr);
  SetLength(AArr, LIdx + 1);
  AArr[LIdx].StartFrame := Round(AStartSec * CRate);
  AArr[LIdx].EndFrame := Round((AStartSec + ADurSec) * CRate);
  AArr[LIdx].MidiNote := AMidi;
  AArr[LIdx].Velocity01 := AVel;
  AArr[LIdx].Staccato01 := AStacc;
  AArr[LIdx].Expressive01 := AExpr;
  AArr[LIdx].ChordGroupId := AChordId;
  AArr[LIdx].StrumStepFrames := 0;
  Result := LIdx;
end;

procedure TestCabinetRadiation;

  procedure CheckAxis(const AKind: TPhysicalInstrumentKind; const ARate: Integer;
    const AOnAxis: Boolean);
  var
    LProfile: TPhysicalRigProfile;
    LSpec: TSpeakerSpec;
    LCutoff, LPower, LReference, LRatio: Double;

    function MeasurePower: Double;
    var
      LCabinet: TPhysicalSpeakerCabinet;
      I: Integer;
      LLeft, LRight, LFeedback: Double;
    begin
      Result := 0.0;
      LCabinet := TPhysicalSpeakerCabinet.Create(LSpec, ARate);
      try
        for I := 0 to ARate div 10 - 1 do
        begin
          LCabinet.ProcessSample(0.1 * Sin(2.0 * Pi * LCutoff * I / ARate),
            LLeft, LRight, LFeedback);
          if I >= ARate div 20 then
            Result := Result + Sqr(LLeft);
        end;
      finally
        LCabinet.Free;
      end;
    end;

  begin
    LProfile := DefaultPhysicalRigProfile(AKind);
    LSpec := LProfile.Speaker;
    LSpec.MicStereoWidth := 0.0;
    LSpec.MotorNonlinearity := 0.0;
    LSpec.MicOnAxisMix := Ord(AOnAxis);
    LSpec.MicOffAxisMix := Ord(not AOnAxis);
    if AOnAxis then
      LCutoff := LSpec.CabinetCutoffHz * 1.12
    else
      LCutoff := LSpec.CabinetCutoffHz * 0.82;
    LPower := MeasurePower;
    { Compare the same driver and mic with the cutoff raised to the 0.4 Fs
      limit. Cancel that reference filter's small residual attenuation. }
    LSpec.CabinetCutoffHz := ARate;
    LReference := MeasurePower;
    LRatio := Sqr(Sin(Pi * LCutoff / ARate) / Sin(Pi * 0.40));
    LReference := LReference * Power(1.0 + (Power(2.0, 1.0 / 3.0) - 1.0) * LRatio, 3);
    LRatio := LPower / Max(1e-12, LReference);
    Check(Abs(LRatio - 0.5) < 0.01,
      Format('Cabinet %.1f Hz at %d Hz should pass half power, got %.4f',
        [LCutoff, ARate, LRatio]));
  end;

var
  LRate: Integer;
begin
  LRate := 48000;
  while LRate <= 192000 do
  begin
    CheckAxis(pikElectricGuitarClean, LRate, True);
    CheckAxis(pikElectricGuitarFuzz, LRate, False);
    CheckAxis(pikElectricGuitarCrunch, LRate, True);
    CheckAxis(pikElectricBassPicked, LRate, False);
    LRate := LRate * 2;
  end;
end;

procedure TestCabinetMicMix;
var
  LProfile: TPhysicalRigProfile;
  LSpec: TSpeakerSpec;
  LMono, LWide, LMuted: TPhysicalSpeakerCabinet;
  LInput, LM, LS, LLeft, LRight, LFeed, LWideFeed, LMuteFeed: Double;
  LMidPower, LSidePower, LMutedPeak, LWidthError, LWidthChange: Double;
  LMonoLeft, LMonoRight: Double;
  I: Integer;
begin
  LProfile := DefaultPhysicalRigProfile(pikElectricGuitarFuzz);
  LSpec := LProfile.Speaker;
  LMono := nil;
  LWide := nil;
  LMuted := nil;
  try
    LSpec.MicStereoWidth := 0.0;
    LMono := TPhysicalSpeakerCabinet.Create(LSpec, CRate);
    LSpec.MicStereoWidth := 1.0;
    LWide := TPhysicalSpeakerCabinet.Create(LSpec, CRate);
    LSpec.MicOnAxisMix := 0.0;
    LSpec.MicOffAxisMix := 0.0;
    LMuted := TPhysicalSpeakerCabinet.Create(LSpec, CRate);
    LMidPower := 0.0;
    LSidePower := 0.0;
    LWidthError := 0.0;
    LWidthChange := 0.0;
    LMutedPeak := 0.0;
    for I := 0 to CRate div 10 - 1 do
    begin
      { D5 has a half-period close to the stereo decorrelation delay. }
      LInput := 0.2 * Sin(2.0 * Pi * MidiNoteToHz(74) * I / CRate);
      LMono.ProcessSample(LInput, LMonoLeft, LMonoRight, LFeed);
      LWide.ProcessSample(LInput, LLeft, LRight, LWideFeed);
      LM := 0.5 * (LLeft + LRight);
      LS := 0.5 * (LLeft - LRight);
      LMidPower := LMidPower + Sqr(LM);
      LSidePower := LSidePower + Sqr(LS);
      LWidthChange := LWidthChange + Sqr(LLeft - LMonoLeft);
      LWidthError := Max(LWidthError, Abs(LM - 0.5 * (LMonoLeft + LMonoRight)));
      LWidthError := Max(LWidthError, Abs(LWideFeed - LFeed));
      LMuted.ProcessSample(LInput, LLeft, LRight, LMuteFeed);
      LMutedPeak := Max(LMutedPeak, Max(Abs(LLeft), Abs(LRight)));
    end;
    Check((LMidPower > 1e-6) and (LSidePower < LMidPower * 0.25),
      'The direct cabinet tone survives mono playback at full stereo width');
    Check((LWidthChange > 1e-8) and (LWidthError < 1e-10),
      'Stereo width changes the sides while preserving mono and acoustic return');
    Check(LMutedPeak = 0.0, 'Muted cabinet mics cannot leak into the stereo difference');
  finally
    LMuted.Free;
    LWide.Free;
    LMono.Free;
  end;
end;

procedure TestElectricGuitarAndBass;
var
  LProf, LBassProf: TPhysicalRigProfile;
  LRig, LRig2, LBassRig: TPhysicalStringRig;
  LNotes, LBassNotes: TMusicalNoteRequests;
  LSamp1, LSamp2, LBassSamp: TAudioSamples;
  LRms, LPeak, LZc, LBassRms, LBassPeak, LBassZc: Double;
  LHash1, LHash2: String;
  LTelPath: String;
  LTel: TPhysicalTelemetryWriter;
begin
  { 1. Stoner/Rock Fuzz Lead + Power Chords + Hammer-on/Slide/Bend + Telemetry + Determinism }
  LProf := DefaultPhysicalRigProfile(pikElectricGuitarFuzz, pqtStudio);
  LNotes := nil;
  { Opening blues-stoner riff with hammer-ons, slides, and high screaming bend }
  AddNote(LNotes, 0.05, 0.45, 52, 0.80, 0.0, 0.4); { E3 }
  AddNote(LNotes, 0.50, 0.25, 55, 0.72, 0.0, 0.5); { G3 -> hammer-on }
  AddNote(LNotes, 0.75, 0.35, 57, 0.76, 0.0, 0.6); { A3 -> hammer-on }
  AddNote(LNotes, 1.10, 0.90, 59, 0.92, 0.0, 0.9); { B3 -> physical Kirchhoff bend + vibrato! }
  AddNote(LNotes, 2.05, 0.40, 57, 0.70, 0.0, 0.4); { A3 }
  AddNote(LNotes, 2.45, 0.40, 55, 0.68, 0.0, 0.4); { G3 }
  AddNote(LNotes, 2.85, 1.40, 52, 0.88, 0.0, 0.85); { Long sustained E3 -> speaker SPL feedback bloom! }

  LRig := TPhysicalStringRig.Create(LProf, CRate, 12345);
  LRig2 := TPhysicalStringRig.Create(LProf, CRate, 12345);
  LTel := nil;
  try
    if GAuditionDir <> '' then
    begin
      LTelPath := IncludeTrailingPathDelimiter(GAuditionDir) + 'fuzz_guitar_telemetry.jsonl';
      LTel := TPhysicalTelemetryWriter.CreateToFile(LTelPath);
      LRig.SetTelemetryWriter(LTel, 60.0);
    end;
    LRig.PlanAndScheduleNotes(LNotes);
    LRig.RenderFrames(Round(4.5 * CRate), LSamp1);

    LRig2.PlanAndScheduleNotes(LNotes);
    LRig2.RenderFrames(Round(4.5 * CRate), LSamp2);

    LRms := ComputeRmsAndPeak(LSamp1, LPeak, LZc);
    WriteLn(Format('Fuzz Guitar (96kHz SAV+WDF+Cab+Feedback): RMS=%.4f Peak=%.4f ZC=%.1fHz Rail=%.3f',
      [LRms, LPeak, LZc, LRig.Amp.RailVoltageFrac]));
    Check((LRms > 0.02) and (LPeak <= 1.0), 'Fuzz guitar produces healthy non-clipping audio');
    Check(LRig.Amp.RailVoltageFrac <= 1.0, 'Tube amp rail voltage stays valid');

    { Bit-exact determinism check }
    LHash1 := SamplesSha256(LSamp1);
    LHash2 := SamplesSha256(LSamp2);
    Check(LHash1 = LHash2, 'Physical rig rendering is 100% bit-exact deterministic');

    MaybeSaveAuditionWav('audition_01_fuzz_lead', LSamp1);
  finally
    LTel.Free;
    LRig2.Free;
    LRig.Free;
  end;

  { 1b. Draft 48 kHz (+2x Amp OS) vs Studio 96 kHz invariance & high-fret anti-aliasing }
  LNotes := nil;
  AddNote(LNotes, 0.05, 0.45, 52, 0.90, 0.0, 0.5); { E3 }
  AddNote(LNotes, 0.50, 0.45, 55, 0.90, 0.0, 0.6); { G3 }
  AddNote(LNotes, 0.95, 0.55, 57, 0.92, 0.0, 0.7); { A3 }
  LRig := TPhysicalStringRig.Create(DefaultPhysicalRigProfile(pikElectricGuitarFuzz, pqtDraft), CRate, 4444);
  LRig2 := TPhysicalStringRig.Create(DefaultPhysicalRigProfile(pikElectricGuitarFuzz, pqtStudio), CRate, 4444);
  try
    LRig.PlanAndScheduleNotes(LNotes);
    LRig.RenderFrames(Round(1.6 * CRate), LSamp1);
    LRig2.PlanAndScheduleNotes(LNotes);
    LRig2.RenderFrames(Round(1.6 * CRate), LSamp2);
    LRms := ComputeRmsAndPeak(LSamp1, LPeak, LZc);
    LBassRms := ComputeRmsAndPeak(LSamp2, LBassPeak, LBassZc);
    WriteLn(Format('Fuzz Mid-Fret Draft(48k+2xAmp) vs Studio(96k): RMS %.4f vs %.4f, Pk %.4f vs %.4f',
      [LRms, LBassRms, LPeak, LBassPeak]));
    Check((LRms / Max(1e-6, LBassRms) >= 0.75) and (LRms / Max(1e-6, LBassRms) <= 1.30),
      'Draft 48 kHz and Studio 96 kHz match mid-register loudness within +-30%');
  finally
    LRig2.Free;
    LRig.Free;
  end;

  LNotes := nil;
  AddNote(LNotes, 0.05, 0.45, 76, 0.90, 0.0, 0.6); { E5 }
  AddNote(LNotes, 0.50, 0.45, 79, 0.90, 0.0, 0.7); { G5 }
  AddNote(LNotes, 0.95, 0.55, 81, 0.92, 0.0, 0.8); { A5 }
  LRig := TPhysicalStringRig.Create(DefaultPhysicalRigProfile(pikElectricGuitarFuzz, pqtDraft), CRate, 4444);
  LRig2 := TPhysicalStringRig.Create(DefaultPhysicalRigProfile(pikElectricGuitarFuzz, pqtStudio), CRate, 4444);
  try
    LRig.PlanAndScheduleNotes(LNotes);
    LRig.RenderFrames(Round(1.6 * CRate), LSamp1);
    LRig2.PlanAndScheduleNotes(LNotes);
    LRig2.RenderFrames(Round(1.6 * CRate), LSamp2);
    LRms := ComputeRmsAndPeak(LSamp1, LPeak, LZc);
    LBassRms := ComputeRmsAndPeak(LSamp2, LBassPeak, LBassZc);
    WriteLn(Format('Fuzz High-Fret Draft(48k+2xAmp) vs Studio(96k): RMS %.4f vs %.4f, Pk %.4f vs %.4f, ZC %.0fHz vs %.0fHz',
      [LRms, LBassRms, LPeak, LBassPeak, LZc, LBassZc]));
    Check((LRms > 0.04) and (LPeak <= 1.0), 'Draft 48 kHz high-fret fuzz stays healthy and non-clipping');
    Check((LPeak / Max(1e-6, LBassPeak) >= 0.75) and (LPeak / Max(1e-6, LBassPeak) <= 1.30),
      'Draft 48 kHz and Studio 96 kHz match high-fret attack peak within +-30%');
    Check((LZc / Max(1.0, LBassZc) >= 0.65) and (LZc / Max(1.0, LBassZc) <= 1.35),
      'Draft 48 kHz 2x amp oversampling avoids high-fret aliasing brightness blow-up');
  finally
    LRig2.Free;
    LRig.Free;
  end;

  { 2. Crunch Rhythm Guitar Power Chords + Palm Mute Chug }
  LProf := DefaultPhysicalRigProfile(pikElectricGuitarCrunch, pqtStudio);
  LNotes := nil;
  { Palm-muted E5 chugs -> open ringing G5 -> A5 -> E5 power chord }
  AddNote(LNotes, 0.05, 0.28, 40, 0.85, 0.85, 0.2, 1);
  AddNote(LNotes, 0.05, 0.28, 47, 0.82, 0.85, 0.2, 1);
  AddNote(LNotes, 0.38, 0.28, 40, 0.82, 0.85, 0.2, 2);
  AddNote(LNotes, 0.38, 0.28, 47, 0.80, 0.85, 0.2, 2);
  AddNote(LNotes, 0.72, 0.85, 43, 0.90, 0.0, 0.5, 3); { Open G5 }
  AddNote(LNotes, 0.72, 0.85, 50, 0.88, 0.0, 0.5, 3);
  AddNote(LNotes, 0.72, 0.85, 55, 0.84, 0.0, 0.5, 3);
  AddNote(LNotes, 1.62, 0.85, 45, 0.90, 0.0, 0.5, 4); { Open A5 }
  AddNote(LNotes, 1.62, 0.85, 52, 0.88, 0.0, 0.5, 4);
  AddNote(LNotes, 1.62, 0.85, 57, 0.84, 0.0, 0.5, 4);
  AddNote(LNotes, 2.52, 1.60, 40, 0.92, 0.0, 0.6, 5); { Big ringing E5 }
  AddNote(LNotes, 2.52, 1.60, 47, 0.90, 0.0, 0.6, 5);
  AddNote(LNotes, 2.52, 1.60, 52, 0.86, 0.0, 0.6, 5);

  LRig := TPhysicalStringRig.Create(LProf, CRate, 54321);
  try
    LRig.PlanAndScheduleNotes(LNotes);
    LRig.RenderFrames(Round(4.3 * CRate), LSamp1);
    LRms := ComputeRmsAndPeak(LSamp1, LPeak, LZc);
    WriteLn(Format('Crunch Rhythm Guitar (Power Chords + Palm Mute): RMS=%.4f Peak=%.4f ZC=%.1fHz',
      [LRms, LPeak, LZc]));
    Check(LRms > 0.02, 'Crunch power chords produce strong audio');
    MaybeSaveAuditionWav('audition_02_crunch_chords', LSamp1);
  finally
    LRig.Free;
  end;

  { 3. Picked Rock Bass }
  LBassProf := DefaultPhysicalRigProfile(pikElectricBassPicked, pqtStudio);
  LBassNotes := nil;
  AddNote(LBassNotes, 0.05, 0.45, 28, 0.88, 0.2, 0.3); { E1 }
  AddNote(LBassNotes, 0.55, 0.45, 28, 0.82, 0.3, 0.3);
  AddNote(LBassNotes, 1.05, 0.45, 31, 0.86, 0.1, 0.4); { G1 }
  AddNote(LBassNotes, 1.55, 0.45, 33, 0.88, 0.1, 0.4); { A1 }
  AddNote(LBassNotes, 2.05, 0.95, 28, 0.92, 0.0, 0.5); { E1 ring }

  LBassRig := TPhysicalStringRig.Create(LBassProf, CRate, 777);
  try
    LBassRig.PlanAndScheduleNotes(LBassNotes);
    LBassRig.RenderFrames(Round(3.2 * CRate), LBassSamp);
    LBassRms := ComputeRmsAndPeak(LBassSamp, LBassPeak, LBassZc);
    WriteLn(Format('Picked Rock Bass: RMS=%.4f Peak=%.4f ZC=%.1fHz', [LBassRms, LBassPeak, LBassZc]));
    Check(LBassRms > 0.02, 'Picked rock bass produces healthy sub/low-mid output');
    MaybeSaveAuditionWav('audition_03_picked_bass', LBassSamp);
  finally
    LBassRig.Free;
  end;
end;

procedure TestAcousticWorldAndSympatheticCoupling;
var
  LProf, LSitarProf: TPhysicalRigProfile;
  LRig, LSitarRig: TPhysicalStringRig;
  LNotes: TMusicalNoteRequests;
  LSamp: TAudioSamples;
  LRms, LPeak, LZc, LSympEnergy: Double;
  LMesh: TPhysBodyMesh;
  LMeshModes: TBodyEigenModes;
  LObjMesh: TPhysBodyMesh;
begin
  { 1. Acoustic Dreadnought Guitar (Orthotropic Spruce + Helmholtz A0/T1 Doublet) }
  LProf := DefaultPhysicalRigProfile(pikAcousticSteelGuitar, pqtStudio);
  LNotes := nil;
  { Arpeggiated + strummed Em9 acoustic guitar chord }
  AddNote(LNotes, 0.05, 1.60, 40, 0.78, 0.0, 0.4, 1);
  AddNote(LNotes, 0.05, 1.60, 47, 0.74, 0.0, 0.4, 1);
  AddNote(LNotes, 0.05, 1.60, 52, 0.72, 0.0, 0.4, 1);
  AddNote(LNotes, 0.05, 1.60, 55, 0.70, 0.0, 0.4, 1);
  AddNote(LNotes, 0.05, 1.60, 59, 0.68, 0.0, 0.4, 1);
  AddNote(LNotes, 0.05, 1.60, 66, 0.74, 0.0, 0.4, 1);
  AddNote(LNotes, 1.75, 0.45, 55, 0.68);
  AddNote(LNotes, 2.20, 0.45, 59, 0.72);
  AddNote(LNotes, 2.65, 1.10, 64, 0.78);

  LRig := TPhysicalStringRig.Create(LProf, CRate, 2026);
  try
    Check(LRig.Body.ModeCount >= 100, 'Dreadnought orthotropic + Helmholtz body has >=100 modes');
    LRig.PlanAndScheduleNotes(LNotes);
    LRig.RenderFrames(Round(4.0 * CRate), LSamp);
    LRms := ComputeRmsAndPeak(LSamp, LPeak, LZc);
    WriteLn(Format('Acoustic Dreadnought (%d body modes): RMS=%.4f Peak=%.4f ZC=%.1fHz',
      [LRig.Body.ModeCount, LRms, LPeak, LZc]));
    Check(LRms > 0.015, 'Acoustic dreadnought radiates healthy stereo sound');
    MaybeSaveAuditionWav('audition_04_acoustic_guitar', LSamp);

    { Phase 5 verification: Extract eigenmodes directly from a 3D soundboard mesh! }
    LMesh := BuildParametricSoundboardMesh(0.505, 0.398, 0.008, 9, 7);
    LMeshModes := ExtractBodyModesFromMesh(LMesh, LProf.Body, 48);
    WriteLn(Format('Phase 5 3D Mesh Modal Extraction: %d verts, %d tris -> %d eigenmodes (f0=%.1f Hz)',
      [Length(LMesh.Vertices), Length(LMesh.Triangles), Length(LMeshModes),
       IfThen(Length(LMeshModes) > 0, LMeshModes[0].FreqHz, 0.0)]));
    Check(Length(LMeshModes) >= 12, '3D mesh eigensolver extracts >=12 audible structural modes');

    { Verify Wavefront OBJ text parser round-trip }
    LObjMesh := ParseObjMeshText(
      'v 0 0 0' + LineEnding + 'v 0.4 0 0' + LineEnding +
      'v 0.4 0.3 0.01' + LineEnding + 'v 0 0.3 0' + LineEnding +
      'f 1 2 3 4');
    Check((Length(LObjMesh.Vertices) = 4) and (Length(LObjMesh.Triangles) = 2),
      'OBJ quad triangulation parser works cleanly');

    LRig.Reset;
    LRig.LoadCustomBodyModes(LMeshModes);
    LRig.ClearScheduledGestures;
    LRig.PlanAndScheduleNotes(LNotes);
    LRig.RenderFrames(Round(1.2 * CRate), LSamp);
    LRms := ComputeRmsAndPeak(LSamp, LPeak, LZc);
    Check(LRms > 0.005, 'Custom 3D mesh modal bank produces real coupled body sound');
  finally
    LRig.Free;
  end;

  { 2. Indian Sitar (Jawari curved bridge + 8 bridge-coupled sympathetic taraf strings!) }
  LSitarProf := DefaultPhysicalRigProfile(pikSitar, pqtStudio);
  TuneSympatheticStringsToTonic(LSitarProf, 0, False); { C major/raga sympathetic ring }
  ConfigureJawariBridge(LSitarProf, 0.72);
  LNotes := nil;
  AddNote(LNotes, 0.05, 0.90, 60, 0.85, 0.0, 0.8);
  AddNote(LNotes, 0.95, 0.60, 64, 0.78, 0.0, 0.7);
  AddNote(LNotes, 1.55, 1.35, 67, 0.88, 0.0, 0.9);
  LSitarRig := TPhysicalStringRig.Create(LSitarProf, CRate, 888);
  try
    LSitarRig.PlanAndScheduleNotes(LNotes);
    LSitarRig.RenderFrames(Round(3.2 * CRate), LSamp);
    LRms := ComputeRmsAndPeak(LSamp, LPeak, LZc);
    LSympEnergy := LSitarRig.TotalEnergyJ;
    WriteLn(Format('Indian Sitar (Jawari + 8 Sympathetic Taraf): RMS=%.4f Peak=%.4f TailE=%.3e',
      [LRms, LPeak, LSympEnergy]));
    Check(LRms > 0.015, 'Sitar jawari + sympathetic strings radiate rich sound');
    MaybeSaveAuditionWav('audition_05_sitar_jawari', LSamp);
  finally
    LSitarRig.Free;
  end;
end;

procedure TestBowedAndSectionAndPiano;
var
  LProf: TPhysicalRigProfile;
  LRig: TPhysicalStringRig;
  LSec: TStringSectionEnsemble;
  LNotes, LPianoNotes: TMusicalNoteRequests;
  LSamp, LSampSoft, LSampLoud: TAudioSamples;
  LRms, LPeak, LZc, LZcSoft, LZcLoud, LRmsSoft, LRmsLoud: Double;
begin
  { 1. Solo Violin (Thermal Elasto-Plastic Rosin Bow + Torsional Waves + Stradivari A0/B1 Body) }
  LProf := DefaultPhysicalRigProfile(pikSoloViolin, pqtStudio);
  LNotes := nil;
  AddNote(LNotes, 0.05, 0.95, 69, 0.76, 0.0, 0.7); { A4 }
  AddNote(LNotes, 1.02, 0.75, 72, 0.82, 0.0, 0.8); { C5 }
  AddNote(LNotes, 1.78, 0.75, 74, 0.84, 0.0, 0.8); { D5 legato }
  AddNote(LNotes, 2.55, 1.35, 76, 0.88, 0.0, 0.9); { E5 vibrato }

  LRig := TPhysicalStringRig.Create(LProf, CRate, 31415);
  try
    LRig.PlanAndScheduleNotes(LNotes);
    LRig.RenderFrames(Round(4.2 * CRate), LSamp);
    LRms := ComputeRmsAndPeak(LSamp, LPeak, LZc);
    WriteLn(Format('Solo Violin (Thermal Elasto-Plastic Bow + Torsion): RMS=%.4f Peak=%.4f ZC=%.1fHz',
      [LRms, LPeak, LZc]));
    Check((LRms > 0.015) and (LPeak <= 1.0), 'Solo violin thermal bow sustains real Helmholtz tone');
    MaybeSaveAuditionWav('audition_06_solo_violin', LSamp);
  finally
    LRig.Free;
  end;

  { 2. Multi-Player Bowed Chamber String Section (4 physically distinct instruments!) }
  LProf := DefaultPhysicalRigProfile(pikBowedEnsemble, pqtStudio);
  LSec := TStringSectionEnsemble.Create(LProf, CRate, 9999);
  try
    Check(LSec.PlayerCount = 4, 'Bowed section spawns 4 physically distinct players in Studio tier');
    LSec.PlanAndScheduleNotes(LNotes);
    LSec.RenderFrames(Round(4.2 * CRate), LSamp);
    LRms := ComputeRmsAndPeak(LSamp, LPeak, LZc);
    WriteLn(Format('4-Player Bowed String Section: RMS=%.4f Peak=%.4f ZC=%.1fHz',
      [LRms, LPeak, LZc]));
    Check(LRms > 0.015, 'Multi-player physical string section produces rich stereo audio');
    MaybeSaveAuditionWav('audition_07_bowed_section', LSamp);
  finally
    LSec.Free;
  end;

  { 3. Concert Grand Piano (Hunt-Crossley Nonlinear Felt Hammer + Bi-Cord Soundboard) }
  LProf := DefaultPhysicalRigProfile(pikGrandPiano, pqtStudio);
  LRig := TPhysicalStringRig.Create(LProf, CRate, 27182);
  try
    { Verify Hunt-Crossley nonlinear felt brilliance: forte > piano in level & upper-partial ZC! }
    LPianoNotes := nil;
    AddNote(LPianoNotes, 0.02, 0.70, 60, 0.25);
    LRig.PlanAndScheduleNotes(LPianoNotes);
    LRig.RenderFrames(Round(0.8 * CRate), LSampSoft);
    LRmsSoft := ComputeRmsAndPeak(LSampSoft, LPeak, LZcSoft);

    LRig.Reset; LRig.ClearScheduledGestures;
    LPianoNotes := nil;
    AddNote(LPianoNotes, 0.02, 0.70, 60, 0.96);
    LRig.PlanAndScheduleNotes(LPianoNotes);
    LRig.RenderFrames(Round(0.8 * CRate), LSampLoud);
    LRmsLoud := ComputeRmsAndPeak(LSampLoud, LPeak, LZcLoud);
    WriteLn(Format('Grand Piano Felt Hammer Velocity Dynamics: pp RMS=%.4f (ZC=%.0fHz) vs ff RMS=%.4f (ZC=%.0fHz)',
      [LRmsSoft, LZcSoft, LRmsLoud, LZcLoud]));
    Check(LRmsLoud > LRmsSoft * 2.5, 'Piano felt hammer forte is substantially louder than pianissimo');

    { Expressive chord + melody phrase audition }
    LRig.Reset; LRig.ClearScheduledGestures;
    LPianoNotes := nil;
    AddNote(LPianoNotes, 0.05, 1.80, 48, 0.72);
    AddNote(LPianoNotes, 0.06, 1.80, 55, 0.66);
    AddNote(LPianoNotes, 0.07, 1.80, 64, 0.70);
    AddNote(LPianoNotes, 0.55, 0.60, 67, 0.78);
    AddNote(LPianoNotes, 1.15, 0.60, 71, 0.82);
    AddNote(LPianoNotes, 1.75, 1.60, 72, 0.86);
    LRig.PlanAndScheduleNotes(LPianoNotes);
    LRig.RenderFrames(Round(3.6 * CRate), LSamp);
    LRms := ComputeRmsAndPeak(LSamp, LPeak, LZc);
    Check(LRms > 0.015, 'Grand piano bi-cord soundboard produces rich output');
    MaybeSaveAuditionWav('audition_08_grand_piano', LSamp);
  finally
    LRig.Free;
  end;
end;

procedure TestPickupHarmonicTuning;
  function PeakHzInBand(const ASamp: TAudioSamples; const AT0, AT1, AF0, AF1, AStep: Double): Double;
  var
    LF0, LF1, N, I, S, LSteps: Integer;
    LW: array of Double;
    LFreq, LOmega, LCosS, LSinS, LCR, LSR, LCRn, LSRn, LRe, LIm, LVal, LPow, LBestP: Double;
  begin
    LF0 := Max(0, Round(AT0 * CRate));
    LF1 := Min(Length(ASamp) div 2, Round(AT1 * CRate));
    N := LF1 - LF0;
    Result := AF0;
    LBestP := -1.0;
    if N < 64 then Exit;
    SetLength(LW, N);
    for I := 0 to N - 1 do
      LW[I] := 0.5 * (1.0 - Cos(2.0 * Pi * I / (N - 1)));
    LSteps := Round((AF1 - AF0) / AStep) + 1;
    for S := 0 to LSteps - 1 do
    begin
      LFreq := AF0 + S * AStep;
      LOmega := 2.0 * Pi * LFreq / ToFloat64(CRate);
      LCosS := Cos(LOmega); LSinS := Sin(LOmega);
      LCR := 1.0; LSR := 0.0; LRe := 0.0; LIm := 0.0;
      for I := 0 to N - 1 do
      begin
        LVal := 0.5 * (ASamp[(LF0 + I) * 2] + ASamp[(LF0 + I) * 2 + 1]) * LW[I];
        LRe := LRe + LVal * LCR;
        LIm := LIm - LVal * LSR;
        LCRn := LCR * LCosS - LSR * LSinS;
        LSRn := LSR * LCosS + LCR * LSinS;
        LCR := LCRn; LSR := LSRn;
      end;
      LPow := LRe * LRe + LIm * LIm;
      if LPow > LBestP then
      begin
        LBestP := LPow;
        Result := LFreq;
      end;
    end;
  end;

  procedure CheckFrettedPickupNote(const ALabel: String; const AStrIdx: Integer;
    const AFret: Double; const AMidi: Integer; const AVel: Double; const AHarm: Integer);
  var
    LProf: TPhysicalRigProfile;
    LRig: TPhysicalStringRig;
    LG: TStringGestureEvents;
    LSamp: TAudioSamples;
    LTarget, LMeas, LCents: Double;
  begin
    LProf := DefaultPhysicalRigProfile(pikElectricGuitarFuzz, pqtStudio);
    LProf.Amp.Enabled := False;
    LProf.Speaker.Enabled := False;
    SetLength(LG, 1);
    LG[0] := Default(TStringGestureEvent);
    LG[0].StartFrame := 2400;
    LG[0].EndFrame := 2400 + Round(0.55 * CRate);
    LG[0].StringIndex := AStrIdx;
    LG[0].MidiNote := AMidi;
    LG[0].FretIndex := AFret;
    LG[0].SlideFromFret := -1.0;
    LG[0].Articulation := saPickDown;
    LG[0].Velocity01 := AVel;
    LG[0].ExcitePosRatio := 0.19;
    LG[0].PickAngleRad := 0.34;
    LRig := TPhysicalStringRig.Create(LProf, CRate, 12345);
    try
      LRig.ScheduleGestures(LG);
      LRig.RenderFrames(Round(0.65 * CRate), LSamp);
    finally
      LRig.Free;
    end;
    LTarget := MidiNoteToHz(AMidi) * AHarm;
    LMeas := PeakHzInBand(LSamp, 0.10, 0.48, LTarget * 0.94, LTarget * 1.06, 0.25);
    LCents := Abs(1200.0 * Log2(LMeas / LTarget));
    WriteLn(Format('Pickup+SAV Tuning %s H%d: meas=%.1fHz target=%.1fHz err=%.1fc',
      [ALabel, AHarm, LMeas, LTarget, LCents]));
    Check(LCents < 12.0, Format('%s H%d stays within 12 cents (no Stratitis/SAV drift; got %.1fc)',
      [ALabel, AHarm, LCents]));
  end;

  procedure CheckBendTravel;
  var
    LProfile: TPhysicalRigProfile;
    LRig: TPhysicalStringRig;
    LNotes: TStringGestureEvents;
    LSamples: TAudioSamples;
    I: Integer;

    procedure CheckPitch(const AStart, AEnd: Double; const AMidiNote: Integer);
    var
      LMeasured: Double;
      LTarget: Double;
    begin
      LMeasured := PeakHzInBand(LSamples, AStart, AEnd, 180.0, 235.0, 0.25);
      LTarget := MidiNoteToHz(AMidiNote);
      Check(Abs(1200.0 * Log2(LMeasured / LTarget)) < 15.0,
        Format('Bend at %.2fs measured %.2f Hz, expected %.2f Hz',
          [AStart, LMeasured, LTarget]));
    end;

    procedure CheckVibratoCycle(const APeakTime: Double);
    var
      LPeak: Double;
      LReleased: Double;
      LTravel: Double;
    begin
      LPeak := PeakHzInBand(LSamples, APeakTime - 0.03, APeakTime + 0.03,
        180.0, 215.0, 0.125);
      LReleased := PeakHzInBand(LSamples, APeakTime + 0.07, APeakTime + 0.13,
        180.0, 215.0, 0.125);
      LTravel := 1200.0 * Log2(LPeak / LReleased);
      Check((LTravel > 12.0) and (LTravel < 24.0),
        Format('18-cent vibrato at %.2fs moved %.2f cents', [APeakTime, LTravel]));
      Check(Abs(1200.0 * Log2(LReleased / MidiNoteToHz(55))) < 12.0,
        'Releasing a fretted bend returns to the unbent pitch');
    end;

    procedure CheckOffset(const ATime, ACents: Double);
    var
      LMeasured, LOffset: Double;
    begin
      LMeasured := PeakHzInBand(LSamples, ATime - 0.04, ATime + 0.04,
        180.0, 215.0, 0.125);
      LOffset := 1200.0 * Log2(LMeasured / MidiNoteToHz(55));
      Check(Abs(LOffset - ACents) < 12.0,
        Format('Pitch offset at %.2fs was %.2f cents, expected %.2f',
          [ATime, LOffset, ACents]));
    end;

  begin
    { Four picks on the D string. Bend up, release a pre-bend, play
      ordinary finger vibrato, then cross both sides of a measured G. }
    LProfile := DefaultPhysicalRigProfile(pikElectricGuitarFuzz, pqtDraft);
    LProfile.Amp.Enabled := False;
    LProfile.Speaker.Enabled := False;
    SetLength(LNotes, 4);
    for I := 0 to High(LNotes) do
    begin
      LNotes[I] := Default(TStringGestureEvent);
      LNotes[I].StartFrame := I * CRate;
      LNotes[I].EndFrame := (I + 1) * CRate;
      LNotes[I].StringIndex := 2;
      LNotes[I].MidiNote := 55;
      LNotes[I].FretIndex := 5.0;
      LNotes[I].SlideFromFret := -1.0;
      LNotes[I].Articulation := saPickDown;
      LNotes[I].Velocity01 := 0.65;
      LNotes[I].ExcitePosRatio := 0.19;
      LNotes[I].PickAngleRad := 0.33;
      LNotes[I].BendStartFrac := 0.20;
      LNotes[I].BendPeakFrac := 0.40;
    end;
    LNotes[0].TargetBendSemitones := 2.0;
    LNotes[1].BendSemitones := 2.0;
    LNotes[2].VibratoDepthCents := 18.0;
    LNotes[2].VibratoRateHz := 5.0;
    LNotes[2].VibratoDelaySec := 0.10;
    LNotes[3].HasPitchMotion := True;
    LNotes[3].PitchCents[0] := -35;
    LNotes[3].PitchCents[1] := -35;
    LNotes[3].PitchCents[3] := 35;
    LNotes[3].PitchCents[4] := 35;
    LRig := TPhysicalStringRig.Create(LProfile, CRate, 12345);
    try
      LRig.ScheduleGestures(LNotes);
      LRig.RenderFrames(4 * CRate, LSamples);
    finally
      LRig.Free;
    end;
    CheckPitch(0.04, 0.18, 55);
    CheckPitch(0.45, 0.60, 57);
    CheckPitch(0.75, 0.94, 57);
    CheckPitch(1.04, 1.18, 57);
    CheckPitch(1.45, 1.65, 55);
    CheckVibratoCycle(2.35);
    CheckVibratoCycle(2.75);
    CheckOffset(3.20, -35);
    CheckOffset(3.50, 0);
    CheckOffset(3.80, 35);
  end;

  procedure CheckFretReturn;
  const
    COnsets: array[0..3] of Double = (0.0, 0.25, 0.50, 1.55);
  var
    LProfile: TPhysicalRigProfile;
    LRig: TPhysicalStringRig;
    LNotes: TStringGestureEvents;
    LSamples: TAudioSamples;
    I: Integer;
    LMeasured: Double;
    LExpected: Double;
  begin
    { On the same G string, return to C after an open note, then again
      after an 800 ms rest that fully releases the fretting hand. }
    LProfile := DefaultPhysicalRigProfile(pikElectricGuitarFuzz, pqtDraft);
    LProfile.Amp.Enabled := False;
    LProfile.Speaker.Enabled := False;
    SetLength(LNotes, Length(COnsets));
    for I := 0 to High(LNotes) do
    begin
      LNotes[I] := Default(TStringGestureEvent);
      LNotes[I].StartFrame := Round(COnsets[I] * CRate);
      LNotes[I].EndFrame := LNotes[I].StartFrame + CRate div 4;
      LNotes[I].StringIndex := 3;
      LNotes[I].MidiNote := 60;
      LNotes[I].FretIndex := 5.0;
      LNotes[I].SlideFromFret := -1.0;
      LNotes[I].Articulation := saPickDown;
      LNotes[I].Velocity01 := 0.66;
      LNotes[I].ExcitePosRatio := 0.19;
      LNotes[I].PickAngleRad := 0.34;
    end;
    LNotes[1].MidiNote := 55;
    LNotes[1].FretIndex := 0.0;
    LRig := TPhysicalStringRig.Create(LProfile, CRate, 12345);
    try
      LRig.ScheduleGestures(LNotes);
      LRig.RenderFrames(LNotes[High(LNotes)].EndFrame, LSamples);
    finally
      LRig.Free;
    end;
    for I := 0 to High(LNotes) do
    begin
      { Include both open and fretted fundamentals in the search. }
      LMeasured := PeakHzInBand(LSamples, COnsets[I] + 0.05, COnsets[I] + 0.21,
        180.0, 290.0, 0.25);
      LExpected := MidiNoteToHz(LNotes[I].MidiNote);
      Check(Abs(1200.0 * Log2(LMeasured / LExpected)) < 18.0,
        Format('G string at %.2fs measured %.2f Hz, expected %.2f Hz',
          [COnsets[I], LMeasured, LExpected]));
    end;
  end;
begin
  { Guard against Stratitis magnetic pull, decoupled SAV psi drift, and fretted FD dispersion }
  CheckFrettedPickupNote('Bb3(G-f3)', 3, 3.0, 58, 0.66, 4);
  CheckFrettedPickupNote('Eb4(B-f4)', 4, 4.0, 63, 0.63, 7);
  CheckFrettedPickupNote('Bb4(e-f6)', 5, 6.0, 70, 0.94, 2);
  CheckBendTravel;
  CheckFretReturn;
end;

begin
  if (ParamCount >= 2) and (ParamStr(1) = '--audition') then
  begin
    GAuditionDir := ParamStr(2);
    ForceDirectories(GAuditionDir);
  end;
  if (ParamCount >= 3) and (ParamStr(3) = '--bowed-piano-only') then
    TestBowedAndSectionAndPiano
  else
  begin
    TestCabinetRadiation;
    TestCabinetMicMix;
    TestElectricGuitarAndBass;
    TestPickupHarmonicTuning;
    TestAcousticWorldAndSympatheticCoupling;
    TestBowedAndSectionAndPiano;
  end;

  WriteLn(Format('PASS phys_rigs_checks (%d checks)', [GChecks]));
end.
