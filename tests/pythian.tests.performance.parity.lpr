(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

program pythian_tests_performance_parity;

{$mode delphi}
{$H+}

uses
  {$IFDEF UNIX}cthreads,{$ENDIF}
  Classes,
  SysUtils,
  Math,
  fpjson,
  pythian.audio,
  pythian.hash,
  pythian.wave,
  pythian.wave.stream,
  pythian.chord,
  pythian.percussion,
  pythian.acoustic.profile,
  pythian.music.controls,
  pythian.music.articulation,
  pythian.phys.types,
  pythian.phys.performer.fretted,
  pythian.phys.render,
  pythian.phys.drum.types,
  pythian.phys.drum.render,
  pythian.tone.rig,
  pythian.tools.studio.&library.discovery,
  pythian.tools.studio.projects,
  pythian.tools.studio.jobs,
  pythian.tools.studio.worker,
  pythian.tools.studio.wfc.edit,
  pythian.tools.studio.instrumental.output;

var
  GPassed: Integer = 0;
  GFailed: Integer = 0;

procedure Check(const ACondition: Boolean; const AName: String);
begin
  if ACondition then
    Inc(GPassed)
  else
  begin
    Inc(GFailed);
    WriteLn('  [FAIL] ', AName);
  end;
end;

function SamplesRms(const ASamples: TPhysFloatSamples; const AStartFrame, AEndFrame: Int64): Double;
var
  F: Int64;
  LSum, LL, LR: Double;
  LCnt: Int64;
begin
  LSum := 0.0;
  LCnt := 0;
  for F := AStartFrame to AEndFrame - 1 do
  begin
    if SizeInt(F) * 2 + 1 >= Length(ASamples) then Break;
    LL := ToFloat64(ASamples[SizeInt(F) * 2]);
    LR := ToFloat64(ASamples[SizeInt(F) * 2 + 1]);
    LSum := LSum + 0.5 * (LL * LL + LR * LR);
    Inc(LCnt);
  end;
  if LCnt <= 0 then Exit(0.0);
  Result := Sqrt(LSum / ToFloat64(LCnt));
end;

function SamplesMaxAbsDiff(const A, B: TPhysFloatSamples): Double;
var
  I: SizeInt;
  LD: Double;
begin
  Result := 0.0;
  if Length(A) <> Length(B) then Exit(999.0);
  for I := 0 to High(A) do
  begin
    LD := Abs(ToFloat64(A[I]) - ToFloat64(B[I]));
    if LD > Result then Result := LD;
  end;
end;

function FirstPhysOnsetFrame(const ASamples: TPhysFloatSamples;
  const AStartFrame, AEndFrame: Int64; const AThresh: Double): Int64;
var
  F: Int64;
begin
  for F := AStartFrame to AEndFrame - 1 do
  begin
    if SizeInt(F) * 2 + 1 >= Length(ASamples) then Break;
    if (Abs(ToFloat64(ASamples[SizeInt(F) * 2])) >= AThresh) or
       (Abs(ToFloat64(ASamples[SizeInt(F) * 2 + 1])) >= AThresh) then
      Exit(F);
  end;
  Result := -1;
end;

{ Gain-invariant normalized waveform RMS difference over [AStartFrame, AEndFrame):
  returns 0.0 for any pure scalar loudness scaling, > 0 for genuine timing,
  pitch, spectral, or pick-envelope shape divergence. }
function NormalizedWaveformRmsDiff(const A, B: TPhysFloatSamples;
  const AStartFrame, AEndFrame: Int64): Double;
var
  LRmsA, LRmsB, LSum, LLA, LRA, LLB, LRB, LDL, LDR: Double;
  F, LCnt: Int64;
begin
  LRmsA := SamplesRms(A, AStartFrame, AEndFrame);
  LRmsB := SamplesRms(B, AStartFrame, AEndFrame);
  if (LRmsA <= 1e-7) or (LRmsB <= 1e-7) then Exit(0.0);
  LSum := 0.0;
  LCnt := 0;
  for F := AStartFrame to AEndFrame - 1 do
  begin
    if (SizeInt(F) * 2 + 1 >= Length(A)) or (SizeInt(F) * 2 + 1 >= Length(B)) then Break;
    LLA := ToFloat64(A[SizeInt(F) * 2]) / LRmsA;
    LRA := ToFloat64(A[SizeInt(F) * 2 + 1]) / LRmsA;
    LLB := ToFloat64(B[SizeInt(F) * 2]) / LRmsB;
    LRB := ToFloat64(B[SizeInt(F) * 2 + 1]) / LRmsB;
    LDL := LLA - LLB;
    LDR := LRA - LRB;
    LSum := LSum + 0.5 * (LDL * LDL + LDR * LDR);
    Inc(LCnt);
  end;
  if LCnt <= 0 then Exit(0.0);
  Result := Sqrt(LSum / ToFloat64(LCnt));
end;

{ Gain-invariant high-frequency spectral brightness proxy:
  first-difference energy divided by total signal energy. }
function HighFreqEnergyRatio(const ASamples: TPhysFloatSamples;
  const AStartFrame, AEndFrame: Int64): Double;
var
  F: Int64;
  LSig, LDiff, LM, LPrev, LD: Double;
begin
  LSig := 0.0;
  LDiff := 0.0;
  LPrev := 0.0;
  for F := AStartFrame to AEndFrame - 1 do
  begin
    if SizeInt(F) * 2 + 1 >= Length(ASamples) then Break;
    LM := 0.5 * (ToFloat64(ASamples[SizeInt(F) * 2]) + ToFloat64(ASamples[SizeInt(F) * 2 + 1]));
    LSig := LSig + LM * LM;
    if F > AStartFrame then
    begin
      LD := LM - LPrev;
      LDiff := LDiff + LD * LD;
    end;
    LPrev := LM;
  end;
  if LSig <= 1e-9 then Exit(0.0);
  Result := LDiff / LSig;
end;

{ Detects local hit onset in dense fills where prior hits may still ring:
  searches [AExpected - 144 .. AExpected + 576] for a sharp transient energy jump
  exceeding pre-hit energy in [AExpected - 720 .. AExpected - 144]. }
function DetectLocalHitOnset(const ASamples: TPhysFloatSamples;
  const AExpectedFrame: Int64; const AMinPeak: Double): Int64;
var
  LPreRms, LThresh, LPeak, LV: Double;
  F, LWinStart, LWinEnd, LBestFrame: Int64;
begin
  LPreRms := SamplesRms(ASamples, Max(Int64(0), AExpectedFrame - 720),
    Max(Int64(0), AExpectedFrame - 144));
  LThresh := Max(AMinPeak, LPreRms * 1.65);
  LWinStart := Max(Int64(0), AExpectedFrame - 144);
  LWinEnd := AExpectedFrame + 576;
  for F := LWinStart to LWinEnd do
  begin
    if SizeInt(F) * 2 + 1 >= Length(ASamples) then Break;
    LV := Max(Abs(ToFloat64(ASamples[SizeInt(F) * 2])),
              Abs(ToFloat64(ASamples[SizeInt(F) * 2 + 1])));
    if LV >= LThresh then Exit(F);
  end;
  { Fallback: locate local attack peak if pre-hit ring was very loud }
  LPeak := 0.0;
  LBestFrame := -1;
  for F := LWinStart to LWinEnd do
  begin
    if SizeInt(F) * 2 + 1 >= Length(ASamples) then Break;
    LV := Max(Abs(ToFloat64(ASamples[SizeInt(F) * 2])),
              Abs(ToFloat64(ASamples[SizeInt(F) * 2 + 1])));
    if LV > LPeak then
    begin
      LPeak := LV;
      LBestFrame := F;
    end;
  end;
  if LPeak >= AMinPeak then Exit(LBestFrame);
  Result := -1;
end;

function SamplesHash(const ASamples: TPhysFloatSamples): String;
var
  LBytes: TAudioBytes;
  I: SizeInt;
  LQ: Integer;
  LV: Double;
begin
  SetLength(LBytes, Length(ASamples) * 2);
  for I := 0 to High(ASamples) do
  begin
    LV := Max(-1.0, Min(1.0, ToFloat64(ASamples[I])));
    LQ := Round(LV * 32767.0);
    if LQ < -32768 then LQ := -32768
    else if LQ > 32767 then LQ := 32767;
    LBytes[I * 2] := Byte(LQ and $FF);
    LBytes[I * 2 + 1] := Byte((LQ shr 8) and $FF);
  end;
  Result := Sha256Bytes(LBytes);
end;

procedure TestP2StringAndBassExpression;
const
  CSR = 48000;
  CTotal = 120000; { 2.5 s }
var
  LLedger: TPhysicalRoleLedger;
  LResBase, LResAlt, LResRepeat: TPhysicalRoleRenderResult;
  LNote: TMusicalNoteRequest;
  LProf: TAcousticProfile;
  LNormDiff, LActiveRms, LTailRms, LPreBase, LPrePick, LBodyBase, LBodyPick: Double;
  LRatioOn, LRatioOff, LHfOn, LHfOff: Double;
  procedure BuildRoleLedgerEx(var ALedger: TPhysicalRoleLedger;
    const ARole: Integer; const AInst: String; const APitch: Integer;
    const AAttackDyn, AToneMot, APitchMot, APickSep: Double);
  var
    K: Integer;
  begin
    ALedger := Default(TPhysicalRoleLedger);
    ALedger.RoleIndex := ARole;
    ALedger.DefaultInstrumentId := AInst;
    ALedger.PickClock.ByFrame := True;
    ALedger.ToneRig := DefaultRoleToneRig;
    ALedger.ToneRig.Enabled := True;
    ALedger.ToneRig.DriveEnabled := True;
    ALedger.ToneRig.ToneEnabled := True;
    ALedger.ToneRig.AttackDynamics := AAttackDyn;
    ALedger.ToneRig.ToneMotion := AToneMot;
    ALedger.ToneRig.PitchMotion := APitchMot;
    ALedger.ToneRig.PickSeparation := APickSep;
    { 3 repeated picks (K=0..2 with loud/soft contrast) + 1 sustained bent/tone-swept note (K=3) + trailing decay }
    for K := 0 to 3 do
    begin
      LNote := Default(TMusicalNoteRequest);
      LNote.MidiNote := APitch + IfThen(K = 3, 5, 0);
      LNote.Velocity01 := IfThen(K in [0, 3], 0.95, 0.30);
      LNote.Expressive01 := 0.85;
      LNote.StartFrame := Int64(K) * 18000;
      LNote.EndFrame := LNote.StartFrame + IfThen(K = 3, 28000, 18000);
      LNote.ToneHz[0] := 340; LNote.ToneHz[1] := 2400; LNote.ToneHz[2] := 520;
      LNote.PitchCents[0] := -55; LNote.PitchCents[1] := 48; LNote.PitchCents[2] := 82;
      LNote.PitchCents[3] := -38; LNote.PitchCents[4] := 60;
      AppendPhysicalLedgerNote(ALedger, LNote, AInst);
    end;
  end;
begin
  WriteLn('=== Test 1 (P2): Single-Factor Gain-Invariant String & Bass Expression + Decay ===');
  LProf := DefaultAcousticProfile;

  { ---- A. Picked Bass (Role 0): Determinism, Decay, PickSeparation alone, PitchMotion alone ---- }
  BuildRoleLedgerEx(LLedger, 0, 'picked-rock-bass', 40, 0.0, 0.0, 0.0, 0.0);
  RenderPhysicalRoleStem(LLedger, CSR, CTotal, pqtDraft, LProf, 0, 2026, LResBase);
  RenderPhysicalRoleStem(LLedger, CSR, CTotal, pqtDraft, LProf, 0, 2026, LResRepeat);
  Check(LResBase.Active and (Length(LResBase.Samples) = CTotal * 2), 'P2 bass baseline renders exact length');
  Check((LResBase.RmsLevel > 0.005) and (LResBase.PeakLevel < 1.05), 'P2 bass level finite and headroom-safe');
  Check(SamplesHash(LResBase.Samples) = SamplesHash(LResRepeat.Samples), 'P2 bass deterministic repeat bit-identical');
  LActiveRms := SamplesRms(LResBase.Samples, 54000, 82000);
  LTailRms := SamplesRms(LResBase.Samples, 102000, 118000);
  Check(LTailRms < LActiveRms * 0.35, 'P2 bass decays cleanly after note release');

  { P2-Bass Factor 1: PickSeparation ONLY (Attack=0, Tone=0, Pitch=0 fixed) }
  BuildRoleLedgerEx(LLedger, 0, 'picked-rock-bass', 40, 0.0, 0.0, 0.0, 0.85);
  RenderPhysicalRoleStem(LLedger, CSR, CTotal, pqtDraft, LProf, 0, 2026, LResAlt);
  LNormDiff := NormalizedWaveformRmsDiff(LResBase.Samples, LResAlt.Samples, 15000, 38000);
  LPreBase := SamplesRms(LResBase.Samples, 17100, 17980);
  LBodyBase := Max(1e-6, SamplesRms(LResBase.Samples, 2000, 12000));
  LPrePick := SamplesRms(LResAlt.Samples, 17100, 17980);
  LBodyPick := Max(1e-6, SamplesRms(LResAlt.Samples, 2000, 12000));
  Check(LNormDiff > 0.04,
    Format('P2 bass PickSeparation-only gain-invariant waveform delta > 0.04 (%.4f)', [LNormDiff]));
  Check((LPrePick / LBodyPick) < (LPreBase / LBodyBase) * 0.92,
    Format('P2 bass PickSeparation-only damps pre-attack gap before repeated pick (%.4f < %.4f)',
      [LPrePick / LBodyPick, LPreBase / LBodyBase]));

  { P2-Bass Factor 2: Velocity dynamics (clean non-overlapping loud vs soft pick) & pitch-lock guard }
  LLedger := Default(TPhysicalRoleLedger);
  LLedger.RoleIndex := 0;
  LLedger.DefaultInstrumentId := 'picked-rock-bass';
  LLedger.PickClock.ByFrame := True;
  LLedger.ToneRig := DefaultRoleToneRig;
  LLedger.ToneRig.Enabled := True;
  LLedger.ToneRig.DriveEnabled := False;
  LLedger.ToneRig.ToneEnabled := False;
  LNote := Default(TMusicalNoteRequest);
  LNote.MidiNote := 40; LNote.Velocity01 := 0.95; LNote.Expressive01 := 0.85;
  LNote.StartFrame := 0; LNote.EndFrame := 18000;
  AppendPhysicalLedgerNote(LLedger, LNote, 'picked-rock-bass');
  LNote := Default(TMusicalNoteRequest);
  LNote.MidiNote := 40; LNote.Velocity01 := 0.28; LNote.Expressive01 := 0.15;
  LNote.StartFrame := 60000; LNote.EndFrame := 78000;
  AppendPhysicalLedgerNote(LLedger, LNote, 'picked-rock-bass');
  RenderPhysicalRoleStem(LLedger, CSR, CTotal, pqtDraft, LProf, 0, 2026, LResAlt);
  LRatioOn := SamplesRms(LResAlt.Samples, 0, 16000) / Max(1e-6, SamplesRms(LResAlt.Samples, 60000, 76000));
  Check(LRatioOn > 1.12,
    Format('P2 bass preserves velocity dynamic contrast between isolated loud and soft picks (ratio=%.3f)', [LRatioOn]));
  BuildRoleLedgerEx(LLedger, 0, 'picked-rock-bass', 40, 0.0, 0.0, 1.0, 0.0);
  RenderPhysicalRoleStem(LLedger, CSR, CTotal, pqtDraft, LProf, 0, 2026, LResAlt);
  LNormDiff := NormalizedWaveformRmsDiff(LResBase.Samples, LResAlt.Samples, 54000, 82000);
  Check(LNormDiff < 1e-6,
    Format('P2 bass locks low-end tuning against lead PitchMotion bend curves (delta=%.6f)', [LNormDiff]));

  { ---- B. Crunch Guitar Lead (Role 2): All 4 Expression Factors Isolated Individually ---- }
  BuildRoleLedgerEx(LLedger, 2, 'crunch-guitar', 64, 0.0, 0.0, 0.0, 0.0);
  RenderPhysicalRoleStem(LLedger, CSR, CTotal, pqtDraft, LProf, 0, 2026, LResBase);
  Check(LResBase.Active and (LResBase.RmsLevel > 0.005), 'P2 lead guitar baseline renders audibly');
  LActiveRms := SamplesRms(LResBase.Samples, 54000, 82000);
  LTailRms := SamplesRms(LResBase.Samples, 102000, 118000);
  Check(LTailRms < LActiveRms * 0.35, 'P2 lead guitar decays cleanly after release');

  { P2-Lead Factor 1: PickSeparation ONLY }
  BuildRoleLedgerEx(LLedger, 2, 'crunch-guitar', 64, 0.0, 0.0, 0.0, 0.85);
  RenderPhysicalRoleStem(LLedger, CSR, CTotal, pqtDraft, LProf, 0, 2026, LResAlt);
  LNormDiff := NormalizedWaveformRmsDiff(LResBase.Samples, LResAlt.Samples, 15000, 38000);
  LPreBase := SamplesRms(LResBase.Samples, 17100, 17980);
  LBodyBase := Max(1e-6, SamplesRms(LResBase.Samples, 2000, 12000));
  LPrePick := SamplesRms(LResAlt.Samples, 17100, 17980);
  LBodyPick := Max(1e-6, SamplesRms(LResAlt.Samples, 2000, 12000));
  Check(LNormDiff > 0.04,
    Format('P2 lead PickSeparation-only gain-invariant waveform delta > 0.04 (%.4f)', [LNormDiff]));
  Check((LPrePick / LBodyPick) < (LPreBase / LBodyBase) * 0.92,
    Format('P2 lead PickSeparation-only damps pre-attack gap before repeated pick (%.4f < %.4f)',
      [LPrePick / LBodyPick, LPreBase / LBodyBase]));

  { P2-Lead Factor 2: PitchMotion ONLY }
  BuildRoleLedgerEx(LLedger, 2, 'crunch-guitar', 64, 0.0, 0.0, 1.0, 0.0);
  RenderPhysicalRoleStem(LLedger, CSR, CTotal, pqtDraft, LProf, 0, 2026, LResAlt);
  LNormDiff := NormalizedWaveformRmsDiff(LResBase.Samples, LResAlt.Samples, 54000, 82000);
  Check(LNormDiff > 0.15,
    Format('P2 lead PitchMotion-only gain-invariant waveform delta > 0.15 (%.4f)', [LNormDiff]));

  { P2-Lead Factor 3: ToneMotion ONLY (spectral brightness shift + gain-invariant shape delta) }
  BuildRoleLedgerEx(LLedger, 2, 'crunch-guitar', 64, 0.0, 1.0, 0.0, 0.0);
  RenderPhysicalRoleStem(LLedger, CSR, CTotal, pqtDraft, LProf, 0, 2026, LResAlt);
  LNormDiff := NormalizedWaveformRmsDiff(LResBase.Samples, LResAlt.Samples, 54000, 82000);
  LHfOff := HighFreqEnergyRatio(LResBase.Samples, 54000, 82000);
  LHfOn := HighFreqEnergyRatio(LResAlt.Samples, 54000, 82000);
  Check(LNormDiff > 0.04,
    Format('P2 lead ToneMotion-only gain-invariant waveform delta > 0.04 (%.4f)', [LNormDiff]));
  Check(Abs(LHfOn - LHfOff) > 0.002,
    Format('P2 lead ToneMotion-only shifts gain-invariant spectral brightness (on=%.5f vs off=%.5f)',
      [LHfOn, LHfOff]));

  { P2-Lead Factor 4: AttackDynamics ONLY (gain-invariant loud-to-soft dynamic contrast ratio) }
  BuildRoleLedgerEx(LLedger, 2, 'crunch-guitar', 64, 1.0, 0.0, 0.0, 0.0);
  RenderPhysicalRoleStem(LLedger, CSR, CTotal, pqtDraft, LProf, 0, 2026, LResAlt);
  LRatioOff := SamplesRms(LResBase.Samples, 0, 16000) / Max(1e-6, SamplesRms(LResBase.Samples, 18000, 34000));
  LRatioOn := SamplesRms(LResAlt.Samples, 0, 16000) / Max(1e-6, SamplesRms(LResAlt.Samples, 18000, 34000));
  Check(LRatioOn > LRatioOff * 1.15,
    Format('P2 lead AttackDynamics-only widens gain-invariant loud/soft ratio (on=%.3f > off=%.3f)',
      [LRatioOn, LRatioOff]));
end;

procedure TestP3PercussionKitAccentsChokeAndClocks;
const
  CSR = 48000;
  CTotal = 144000; { 3.0 s }
var
  LKit: TPercussionCharacter;
  LProf: TAcousticProfile;
  LSparse, LUnchoked, LFill, LSimOC, LSimCO: TPhysicalDrumLedger;
  LResSparse, LResSparseRep, LResUnchoked, LResFill, LResSimOC, LResSimCO: TPhysicalDrumRenderResult;
  LHit: TPhysicalDrumHitInput;
  LOnKick, LOnSnare, LOnHat, LOnHit, LExpFrame: Int64;
  LRmsChoked, LRmsUnchoked, LRmsAccent, LRmsGhost, LRmsSimOC, LRmsSimCO: Double;
  I: Integer;
  LKitName: String;
  procedure AddHit(var ALedger: TPhysicalDrumLedger; const AFrame: Int64;
    const APiece: TPercussionKind; const AMidi, AVel, AStep: Integer;
    const AIsFill: Boolean; const ASeed: Cardinal);
  begin
    LHit := Default(TPhysicalDrumHitInput);
    LHit.Frame := AFrame;
    LHit.Piece := APiece;
    LHit.MidiNote := AMidi;
    LHit.Velocity := AVel;
    LHit.Kit := ALedger.DefaultKit;
    LHit.BarIndex := Integer(AFrame div 48000);
    LHit.StepInBar := AStep;
    LHit.IsFillBar := AIsFill;
    LHit.Seed := ASeed;
    AppendPhysicalDrumHit(ALedger, LHit);
  end;
begin
  WriteLn('=== Test 2 (P3): Kit Accents, Hat Choke, Simultaneous Open+Closed Hat & Every-Hit Fill Clocks ===');
  LProf := DefaultAcousticProfile;

  for LKit in [pcLiveRock, pcAnalog808] do
  begin
    LKitName := PercussionCharacterKey(LKit);

    { Sparse beat with open hat at 24000 choked by closed hat at 36000, plus ghost vs accented snare }
    InitPhysicalDrumLedger(LSparse, LKit);
    AddHit(LSparse, 12000, pkKick, 36, 114, 0, False, 101);
    AddHit(LSparse, 24000, pkOpenHat, 46, 108, 4, False, 102);
    AddHit(LSparse, 36000, pkClosedHat, 42, 76, 8, False, 103); { Chokes open hat! }
    AddHit(LSparse, 48000, pkSnare, 38, 122, 4, False, 104);   { Accented backbeat }
    AddHit(LSparse, 96000, pkSnare, 38, 44, 6, False, 105);    { Ghost note }

    { Identical open hat WITHOUT closed-hat choke at 36000 }
    InitPhysicalDrumLedger(LUnchoked, LKit);
    AddHit(LUnchoked, 12000, pkKick, 36, 114, 0, False, 101);
    AddHit(LUnchoked, 24000, pkOpenHat, 46, 108, 4, False, 102);
    AddHit(LUnchoked, 48000, pkSnare, 38, 122, 4, False, 104);
    AddHit(LUnchoked, 96000, pkSnare, 38, 44, 6, False, 105);

    RenderPhysicalDrumStems(LSparse, CSR, CTotal, pqtDraft, LProf, 5555, LResSparse);
    RenderPhysicalDrumStems(LSparse, CSR, CTotal, pqtDraft, LProf, 5555, LResSparseRep);
    RenderPhysicalDrumStems(LUnchoked, CSR, CTotal, pqtDraft, LProf, 5555, LResUnchoked);

    Check(LResSparse.Active and (LResSparse.HitCount = 5), 'P3 ' + LKitName + ' sparse beat renders all 5 hits');
    Check((SamplesHash(LResSparse.Stems[0]) = SamplesHash(LResSparseRep.Stems[0])) and
          (SamplesHash(LResSparse.Stems[1]) = SamplesHash(LResSparseRep.Stems[1])) and
          (SamplesHash(LResSparse.Stems[2]) = SamplesHash(LResSparseRep.Stems[2])),
      'P3 ' + LKitName + ' deterministic repeat bit-identical on all 3 drum stems');

    { Verify onset clock accuracy within <= 12 ms (576 frames) of intended score frames }
    LOnKick := FirstPhysOnsetFrame(LResSparse.Stems[0], 11000, 15000, 0.004);
    LOnHat := FirstPhysOnsetFrame(LResSparse.Stems[2], 23000, 27000, 0.002);
    LOnSnare := FirstPhysOnsetFrame(LResSparse.Stems[1], 47000, 51000, 0.004);
    Check((LOnKick >= 0) and (Abs(LOnKick - 12000) <= 576),
      Format('P3 %s kick onset aligned within 12ms (delta=%d)', [LKitName, LOnKick - 12000]));
    Check((LOnHat >= 0) and (Abs(LOnHat - 24000) <= 576),
      Format('P3 %s hat onset aligned within 12ms (delta=%d)', [LKitName, LOnHat - 24000]));
    Check((LOnSnare >= 0) and (Abs(LOnSnare - 48000) <= 576),
      Format('P3 %s snare onset aligned within 12ms (delta=%d)', [LKitName, LOnSnare - 48000]));

    { Verify hat closure/choke cuts open-hat ring cleanly after choke settles }
    LRmsChoked := SamplesRms(LResSparse.Stems[2], 44000, 62000);
    LRmsUnchoked := SamplesRms(LResUnchoked.Stems[2], 44000, 62000);
    Check(LRmsChoked < LRmsUnchoked * 0.72,
      Format('P3 %s closed hat chokes ringing open hat (choked=%.4f < unchoked=%.4f)',
        [LKitName, LRmsChoked, LRmsUnchoked]));

    { Simultaneous open + closed hat on the EXACT SAME FRAME (24000), tested in BOTH orders! }
    InitPhysicalDrumLedger(LSimOC, LKit);
    AddHit(LSimOC, 24000, pkOpenHat, 46, 110, 4, False, 301);
    AddHit(LSimOC, 24000, pkClosedHat, 42, 92, 4, False, 302);
    RenderPhysicalDrumStems(LSimOC, CSR, CTotal, pqtDraft, LProf, 5557, LResSimOC);

    InitPhysicalDrumLedger(LSimCO, LKit);
    AddHit(LSimCO, 24000, pkClosedHat, 42, 92, 4, False, 302);
    AddHit(LSimCO, 24000, pkOpenHat, 46, 110, 4, False, 301);
    RenderPhysicalDrumStems(LSimCO, CSR, CTotal, pqtDraft, LProf, 5557, LResSimCO);

    LOnHat := FirstPhysOnsetFrame(LResSimOC.Stems[2], 23000, 27000, 0.002);
    Check((LOnHat >= 0) and (Abs(LOnHat - 24000) <= 576),
      Format('P3 %s simultaneous open+closed hat (O,C) onset aligned within 12ms (delta=%d)',
        [LKitName, LOnHat - 24000]));
    LOnHat := FirstPhysOnsetFrame(LResSimCO.Stems[2], 23000, 27000, 0.002);
    Check((LOnHat >= 0) and (Abs(LOnHat - 24000) <= 576),
      Format('P3 %s simultaneous closed+open hat (C,O) onset aligned within 12ms (delta=%d)',
        [LKitName, LOnHat - 24000]));
    LRmsSimOC := SamplesRms(LResSimOC.Stems[2], 34000, 56000);
    LRmsSimCO := SamplesRms(LResSimCO.Stems[2], 34000, 56000);
    LRmsUnchoked := SamplesRms(LResUnchoked.Stems[2], 34000, 56000);
    Check((LRmsSimOC < LRmsUnchoked * 0.65) and (LRmsSimCO < LRmsUnchoked * 0.65),
      Format('P3 %s simultaneous open+closed hat clamps ring in BOTH orders (OC=%.4f, CO=%.4f < open=%.4f)',
        [LKitName, LRmsSimOC, LRmsSimCO, LRmsUnchoked]));
    Check((LResSimOC.PeakLevels[2] < 1.15) and (LResSimCO.PeakLevels[2] < 1.15),
      'P3 ' + LKitName + ' simultaneous open+closed hat stays headroom-safe');

    { Verify accent snare > ghost snare }
    LRmsAccent := SamplesRms(LResSparse.Stems[1], 48000, 58000);
    LRmsGhost := SamplesRms(LResSparse.Stems[1], 96000, 106000);
    Check(LRmsAccent > LRmsGhost * 1.35,
      Format('P3 %s accented snare louder than ghost (accent=%.4f vs ghost=%.4f)',
        [LKitName, LRmsAccent, LRmsGhost]));

    { Busy fill + conflicting simultaneous hits (kick + snare + tom + hat) with EVERY hit onset checked }
    InitPhysicalDrumLedger(LFill, LKit);
    AddHit(LFill, 12000, pkKick, 36, 118, 0, True, 200);
    AddHit(LFill, 12000, pkSnare, 38, 112, 0, True, 201);
    AddHit(LFill, 12000, pkOpenHat, 46, 100, 0, True, 202);
    for I := 0 to 7 do
      AddHit(LFill, 24000 + Int64(I) * 6000, pkSnare, 38, 72 + I * 6, 8 + I, True, Cardinal(210 + I));
    AddHit(LFill, 78000, pkTom, 45, 110, 14, True, 220);
    AddHit(LFill, 84000, pkKick, 36, 120, 0, False, 221);
    AddHit(LFill, 84000, pkOpenHat, 49, 122, 0, False, 222);

    RenderPhysicalDrumStems(LFill, CSR, CTotal, pqtDraft, LProf, 5556, LResFill);
    Check(LResFill.Active and (LResFill.HitCount = 14), 'P3 ' + LKitName + ' busy fill renders all 14 hits');
    Check((LResFill.RmsLevels[0] > 0.002) and (LResFill.RmsLevels[1] > 0.002) and (LResFill.RmsLevels[2] > 0.001),
      'P3 ' + LKitName + ' simultaneous conflicting hits remain active on all 3 isolated stems');
    Check((LResFill.PeakLevels[0] < 1.15) and (LResFill.PeakLevels[1] < 1.15) and (LResFill.PeakLevels[2] < 1.15),
      'P3 ' + LKitName + ' busy fill maintains bounded non-exploding peaks');

    { Verify expected onset alignment (<= 12 ms) for EVERY hit in the busy fill! }
    LOnHit := DetectLocalHitOnset(LResFill.Stems[0], 12000, 0.004);
    Check((LOnHit >= 0) and (Abs(LOnHit - 12000) <= 576),
      Format('P3 %s fill hit #1 kick@12000 aligned <= 12ms (delta=%d)', [LKitName, LOnHit - 12000]));
    LOnHit := DetectLocalHitOnset(LResFill.Stems[1], 12000, 0.004);
    Check((LOnHit >= 0) and (Abs(LOnHit - 12000) <= 576),
      Format('P3 %s fill hit #2 snare@12000 aligned <= 12ms (delta=%d)', [LKitName, LOnHit - 12000]));
    LOnHit := DetectLocalHitOnset(LResFill.Stems[2], 12000, 0.002);
    Check((LOnHit >= 0) and (Abs(LOnHit - 12000) <= 576),
      Format('P3 %s fill hit #3 openhat@12000 aligned <= 12ms (delta=%d)', [LKitName, LOnHit - 12000]));
    for I := 0 to 7 do
    begin
      LExpFrame := 24000 + Int64(I) * 6000;
      LOnHit := DetectLocalHitOnset(LResFill.Stems[1], LExpFrame, 0.004);
      Check((LOnHit >= 0) and (Abs(LOnHit - LExpFrame) <= 576),
        Format('P3 %s fill snare 16th #%d@%d aligned <= 12ms (delta=%d)',
          [LKitName, I + 1, LExpFrame, LOnHit - LExpFrame]));
    end;
    LOnHit := DetectLocalHitOnset(LResFill.Stems[1], 78000, 0.003);
    Check((LOnHit >= 0) and (Abs(LOnHit - 78000) <= 576),
      Format('P3 %s fill tom@78000 aligned <= 12ms (delta=%d)', [LKitName, LOnHit - 78000]));
    LOnHit := DetectLocalHitOnset(LResFill.Stems[0], 84000, 0.004);
    Check((LOnHit >= 0) and (Abs(LOnHit - 84000) <= 576),
      Format('P3 %s fill downbeat kick@84000 aligned <= 12ms (delta=%d)', [LKitName, LOnHit - 84000]));
    LOnHit := DetectLocalHitOnset(LResFill.Stems[2], 84000, 0.002);
    Check((LOnHit >= 0) and (Abs(LOnHit - 84000) <= 576),
      Format('P3 %s fill crash/hat@84000 aligned <= 12ms (delta=%d)', [LKitName, LOnHit - 84000]));
  end;
end;

procedure WriteSyntheticTrackWav(const APath: String);
const
  CSR = 48000;
  CFrames = CSR * 12;
var
  LStream: TFileStream;
  LHdr: TAudioBytes;
  LBuf: array[0..4095] of SmallInt;
  F, LChunk, I: Integer;
  T, LBass, LPad, LLead, LKick, LSnare, LHat, LNoise, LV, LBeatFrac, LSnFrac, LHatFrac: Double;
  LRng: Cardinal;
  LS: SmallInt;
begin
  ForceDirectories(ExtractFileDir(APath));
  LStream := TFileStream.Create(APath, fmCreate);
  try
    LHdr := WavePcm16Header(CSR, 2, CFrames);
    LStream.WriteBuffer(LHdr[0], Length(LHdr));
    LRng := 2463534242;
    F := 0;
    while F < CFrames do
    begin
      LChunk := Min(2048, CFrames - F);
      for I := 0 to LChunk - 1 do
      begin
        LRng := LRng xor (LRng shl 13);
        LRng := LRng xor (LRng shr 17);
        LRng := LRng xor (LRng shl 5);
        LNoise := (Integer(LRng and $FFFF) / 32768.0) - 1.0;
        T := (F + I) / CSR;
        LBeatFrac := Frac(T * 2.0);
        LSnFrac := Frac(T * 1.0 + 0.5);
        LHatFrac := Frac(T * 4.0);
        LBass := 0.22 * Sin(2.0 * Pi * 82.41 * T) * Exp(-2.5 * LBeatFrac);
        LPad := 0.12 * Sin(2.0 * Pi * 246.94 * T) + 0.10 * Sin(2.0 * Pi * 329.63 * T);
        LLead := 0.16 * Sin(2.0 * Pi * (440.0 + 110.0 * Ord(Frac(T * 1.0) > 0.5)) * T) *
                 Exp(-3.5 * LHatFrac);
        LKick := (0.42 * Sin(2.0 * Pi * (52.0 + 140.0 * Exp(-55.0 * LBeatFrac)) * LBeatFrac) +
                  0.14 * LNoise * Exp(-95.0 * LBeatFrac)) * Exp(-14.0 * LBeatFrac);
        LSnare := (0.18 * Sin(2.0 * Pi * 195.0 * T) + 0.34 * LNoise) * Exp(-26.0 * LSnFrac);
        LHat := 0.18 * LNoise * Exp(-65.0 * LHatFrac);
        LV := Max(-0.92, Min(0.92, LBass + LPad + LLead + LKick + LSnare + LHat));
        LS := SmallInt(Round(LV * 32767.0));
        LBuf[I * 2] := LS;
        LBuf[I * 2 + 1] := LS;
      end;
      LStream.WriteBuffer(LBuf[0], LChunk * 4);
      Inc(F, LChunk);
    end;
  finally
    LStream.Free;
  end;
end;

procedure TestP4FiveOfFiveByteExactUnarmedStems(const ARoot: String);
var
  LCatalog, LLibDir, LWavPath: String;
  LDisc, LEntry, LClip, LItem, LPl, LWrite, LProj: TJSONObject;
  LMg, LInst, LJobReq, LEnq: TJSONObject;
  LBaseJob, LWfcJob, LSoundJob, LEvalReq, LEvalRes, LBuiltReq, LReperfReq, LToneRigHarm: TJSONObject;
  LPartsArrBase, LPartsArrWfc, LPartsArrSound, LToneRigs: TJSONArray;
  I, LMatchWfc, LMatchSound: Integer;
  LBaseSha, LWfcSha, LSoundSha: String;
  LBaseRes, LWfcRes, LSoundRes: TJSONObject;
begin
  WriteLn('=== Test 3 (P4): Physical Strings + Physical Drums 5/5 Byte-Exact Unarmed Stems ===');
  LCatalog := IncludeTrailingPathDelimiter(ARoot) + 'catalog';
  LLibDir := IncludeTrailingPathDelimiter(ARoot) + 'library';
  LWavPath := IncludeTrailingPathDelimiter(LLibDir) + 'collections' + PathDelim + 'perf' + PathDelim + 'perf_seed.wav';
  ForceDirectories(LCatalog);
  WriteSyntheticTrackWav(LWavPath);

  LDisc := DiscoverStudioLibrary(LCatalog, LLibDir);
  LProj := nil; LBaseJob := nil; LWfcJob := nil; LSoundJob := nil;
  try
    LEntry := LDisc.Arrays['entries'].Objects[0];
    LClip := TJSONObject.Create([
      'start_frame', Int64(0),
      'end_frame', LEntry.Int64s['frame_count'],
      'included', True,
      'classifications', TJSONArray.Create(['synthetic'])]);
    LItem := TJSONObject.Create([
      'kind', 'library',
      'id', LEntry.Strings['entry_id'],
      'snapshot_sha256', LEntry.Strings['entry_snapshot_sha256'],
      'discovery_revision', LDisc.Integers['revision'],
      'title', 'perf_seed',
      'sample_rate', LEntry.Int64s['sample_rate'],
      'frame_count', LEntry.Int64s['frame_count'],
      'influence', 4,
      'extent', 'clips',
      'clips', TJSONArray.Create([LClip])]);
    LPl := TJSONObject.Create(['format', StudioPlaylistFormat, 'items', TJSONArray.Create([LItem])]);
    LWrite := TJSONObject.Create([
      'format', StudioProjectWriteFormat,
      'project_id', 'm6-perf-proj',
      'expected_revision', 0,
      'name', 'Performance Parity P4 Test',
      'style_intent', '',
      'learning_mode', 'instrumental',
      'sources', TJSONArray.Create,
      'playlist', LPl]);
    try
      LProj := SaveStudioProject(LCatalog, LWrite);
    finally
      LWrite.Free;
    end;

    { 1. Base take with physical strings + physical drums + frame_arc_v1 }
    LMg := TJSONObject.Create([
      'evolution_steps', 0,
      'physical_strings', True,
      'physical_drums', 'on',
      'physical_quality', 'draft',
      'harmonic_clash_guard', True]);
    LInst := TJSONObject.Create([
      'tempo_bpm', 120,
      'tonic', 0,
      'cells', 16,
      'instruments', TJSONArray.Create(['picked-rock-bass', 'crunch-guitar', 'fuzz-guitar']),
      'levels', TJSONArray.Create([86, 82, 78, 86, 82, 60]),
      'multi_graph', LMg]);
    LJobReq := TJSONObject.Create([
      'format', StudioJobWriteFormat,
      'job_id', 'm6-perf-base',
      'kind', 'instrumental_generate',
      'project_id', LProj.Strings['project_id'],
      'project_revision', LProj.Integers['revision'],
      'project_snapshot_sha256', LProj.Strings['snapshot_sha256'],
      'duration_ms', Int64(10000),
      'seeds', TJSONArray.Create([2026]),
      'instrumental', LInst]);
    try
      LEnq := EnqueueStudioJob(LCatalog, LJobReq);
      LEnq.Free;
    finally
      LJobReq.Free;
    end;
    RunStudioWorker(LCatalog, 'm6-perf-base', LLibDir);
    LBaseJob := ReadStudioJob(LCatalog, 'm6-perf-base');
    Check(LBaseJob.Strings['status'] = 'completed', 'P4 base physical strings+drums take completed');
    LBaseRes := LBaseJob.Objects['results'];
    Check(LBaseRes.Get('physical_arc_clock', '') = PhysicalArcFrameClock,
      'P4 base take records physical_arc_clock=frame_arc_v1');
    Check(LBaseRes.Objects['physical_modeling'].Objects['drums'].Get('active', False),
      'P4 base take rendered physical drums');

    { 2. Targeted WFC Lead Edit on bars 2..3 (physical strings + physical drums active!) }
    LEvalReq := TJSONObject.Create([
      'job_id', 'm6-perf-wfc-lead',
      'wfc_script', 'prefer lead bars 2..3 active weight 6 label "p4_lead_edit";',
      'seed', 4041,
      'origin', 'pascal']);
    LEvalRes := nil;
    LBuiltReq := nil;
    try
      LBuiltReq := BuildStudioWfcEditJobRequest(LCatalog, 'm6-perf-base', LEvalReq, LEvalRes);
      Check((LBuiltReq <> nil) and (LEvalRes <> nil) and LEvalRes.Booleans['valid'],
        'P4 WFC lead edit request valid');
      LEnq := EnqueueStudioJob(LCatalog, LBuiltReq);
      LEnq.Free;
    finally
      LBuiltReq.Free;
      LEvalRes.Free;
      LEvalReq.Free;
    end;
    RunStudioWorker(LCatalog, 'm6-perf-wfc-lead', LLibDir);
    LWfcJob := ReadStudioJob(LCatalog, 'm6-perf-wfc-lead');
    Check(LWfcJob.Strings['status'] = 'completed', 'P4 WFC lead edit completed');
    LWfcRes := LWfcJob.Objects['results'];
    Check(LWfcRes.Get('physical_arc_clock', '') = PhysicalArcFrameClock,
      'P4 WFC edit preserves physical_arc_clock=frame_arc_v1');

    LPartsArrBase := LBaseRes.Arrays['parts'];
    LPartsArrWfc := LWfcRes.Arrays['parts'];
    LMatchWfc := 0;
    for I := 0 to 5 do
    begin
      if I = 2 then Continue; { Lead was armed }
      LBaseSha := LPartsArrBase.Objects[I].Strings['wav_sha256'];
      LWfcSha := LPartsArrWfc.Objects[I].Strings['wav_sha256'];
      if LBaseSha = LWfcSha then Inc(LMatchWfc)
      else WriteLn(Format('  [DIFF WFC] part %d base=%s wfc=%s', [I, Copy(LBaseSha, 1, 12), Copy(LWfcSha, 1, 12)]));
    end;
    Check(LMatchWfc = 5, Format('P4 WFC lead edit keeps ALL 5/5 unarmed physical stems byte-identical (%d/5)', [LMatchWfc]));

    { 3. Targeted Sound/Tone-Rig Edit changing ONLY Harmony (part 1) }
    LToneRigHarm := TJSONObject.Create([
      'enabled', True,
      'preset_id', 'p4_bright_harmony',
      'drive_enabled', True,
      'drive_amount', 0.85,
      'fuzz_amount', 0.45,
      'tone_enabled', True,
      'bass', 0.25,
      'mid', 0.72,
      'treble', 0.90,
      'presence', 0.88]);
    LToneRigs := TJSONArray.Create;
    LToneRigs.Add(TJSONNull.Create);
    LToneRigs.Add(LToneRigHarm);
    LToneRigs.Add(TJSONNull.Create);
    LReperfReq := TJSONObject.Create([
      'format', StudioJobWriteFormat,
      'job_id', 'm6-perf-sound-harm',
      'kind', 'instrumental_reperform',
      'project_id', LProj.Strings['project_id'],
      'project_revision', LProj.Integers['revision'],
      'project_snapshot_sha256', LProj.Strings['snapshot_sha256'],
      'parent_job_id', 'm6-perf-base',
      'parent_plan_sha256', LBaseRes.Strings['plan_sha256'],
      'tone_rigs', LToneRigs,
      'variant_label', 'P4 Harmony Tone Rig Only']);
    try
      LEnq := EnqueueStudioJob(LCatalog, LReperfReq);
      LEnq.Free;
    finally
      LReperfReq.Free;
    end;
    RunStudioWorker(LCatalog, 'm6-perf-sound-harm', LLibDir);
    LSoundJob := ReadStudioJob(LCatalog, 'm6-perf-sound-harm');
    Check(LSoundJob.Strings['status'] = 'completed', 'P4 targeted Harmony sound edit completed');
    LSoundRes := LSoundJob.Objects['results'];
    LPartsArrSound := LSoundRes.Arrays['parts'];
    Check(LPartsArrSound.Objects[1].Strings['wav_sha256'] <> LPartsArrBase.Objects[1].Strings['wav_sha256'],
      'P4 targeted Harmony sound edit changes Harmony stem audibly');
    LMatchSound := 0;
    for I := 0 to 5 do
    begin
      if I = 1 then Continue; { Harmony was edited }
      LBaseSha := LPartsArrBase.Objects[I].Strings['wav_sha256'];
      LSoundSha := LPartsArrSound.Objects[I].Strings['wav_sha256'];
      if LBaseSha = LSoundSha then Inc(LMatchSound)
      else WriteLn(Format('  [DIFF SOUND] part %d base=%s sound=%s', [I, Copy(LBaseSha, 1, 12), Copy(LSoundSha, 1, 12)]));
    end;
    Check(LMatchSound = 5, Format('P4 targeted Harmony sound edit keeps ALL 5/5 unrelated stems byte-identical (%d/5)', [LMatchSound]));
  finally
    LSoundJob.Free;
    LWfcJob.Free;
    LBaseJob.Free;
    LProj.Free;
    LDisc.Free;
  end;
end;

var
  LRoot: String;
begin
  if ParamCount >= 1 then
    LRoot := ParamStr(1)
  else
    LRoot := IncludeTrailingPathDelimiter(GetTempDir) + 'pythian_m6_perf_' + IntToStr(Random(999999));
  ForceDirectories(LRoot);

  TestP2StringAndBassExpression;
  TestP3PercussionKitAccentsChokeAndClocks;
  TestP4FiveOfFiveByteExactUnarmedStems(LRoot);

  WriteLn(Format('=== PERFORMANCE PARITY (P2-P4) SUMMARY: %d passed, %d failed ===', [GPassed, GFailed]));
  if GFailed > 0 then Halt(1);
end.
