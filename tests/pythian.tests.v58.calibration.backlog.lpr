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
program pythian.tests.v58.calibration.backlog;

{$mode delphi}
{$H+}

uses
  Classes, SysUtils, Math, fpjson,
  pythian.audio,
  pythian.wave,
  pythian.percussion,
  pythian.acoustic.profile,
  pythian.phys.types,
  pythian.phys.render,
  pythian.phys.drum.types,
  pythian.phys.drum.cymbal,
  pythian.phys.drum.membrane,
  pythian.tools.studio.metrics,
  pythian.tools.studio.collab,
  pythian.tools.studio.mcp.schema;

var
  GPassCount: Integer = 0;
  GFailCount: Integer = 0;

procedure AssertTrue(const ACond: Boolean; const AMsg: String);
begin
  if ACond then
    Inc(GPassCount)
  else
  begin
    Inc(GFailCount);
    WriteLn('FAIL: ', AMsg);
  end;
end;

function MakeWavStream(const ASamplesL, ASamplesR: array of Double; const ARate: Integer): TMemoryStream;
var
  LClip: TAudioClip;
  LSamps: TAudioSamples;
  LBytes: TAudioBytes;
  I: Integer;
begin
  Result := TMemoryStream.Create;
  SetLength(LSamps, Length(ASamplesL) * 2);
  for I := 0 to High(ASamplesL) do
  begin
    LSamps[I * 2] := Single(ASamplesL[I]);
    LSamps[I * 2 + 1] := Single(ASamplesR[I]);
  end;
  LClip := TAudioClip.Create(ARate, 2, LSamps);
  try
    LBytes := EncodeWavePcm16(LClip);
    if Length(LBytes) > 0 then
      Result.WriteBuffer(LBytes[0], Length(LBytes));
    Result.Position := 0;
  finally
    LClip.Free;
  end;
end;

procedure TestCalibratedHiHatAndSnare;
const
  CRate = 48000;
  CLen = 24000;
var
  LRig: TPhysicalDrumRig;
  LCym: TPhysicalBronzeCymbal;
  LSnare: TPhysicalMembraneDrum;
  LEv: TDrumStrikeEvent;
  I: Integer;
  LOh, LS, LHatPeak, LHatSq, LSnPeak, LSnSq, LHatCrest, LSnCrest: Double;
  LHatRms, LSnRms, LCrossHz: Double;
  LPrev, LCross: Double;
begin
  AssertTrue(FindPhysicalDrumPreset('stoner_bonham_room', LRig), 'stoner_bonham_room preset exists');
  AssertTrue(LRig.HatBrightness01 <= 0.42, 'stoner_bonham_room uses dark vintage bronze hats');

  { 1A: Calibrated Closed Hi-Hat — controlled headroom, realistic crest, bronze body }
  LCym := TPhysicalBronzeCymbal.Create(CRate, pqtStudio, LRig, pcLiveRock, 5801);
  try
    LEv := Default(TDrumStrikeEvent);
    LEv.Piece := pkClosedHat; LEv.Kit := pcLiveRock;
    LEv.RawVelocity01 := 0.90; LEv.EffectiveVelocity01 := 0.90;
    LEv.HatOpenness01 := 0.10; LEv.BeaterHardness01 := 0.75; LEv.Seed := 11;
    LCym.TriggerStrike(LEv, LRig);
    LHatPeak := 0.0; LHatSq := 0.0; LPrev := 0.0; LCross := 0.0;
    for I := 0 to 4799 do { 100 ms closed hat hit }
    begin
      LS := LCym.StepSample(LOh);
      if Abs(LS) > LHatPeak then LHatPeak := Abs(LS);
      LHatSq := LHatSq + LS * LS;
      if (I > 0) and (((LPrev <= 0.0) and (LS > 0.0)) or ((LPrev >= 0.0) and (LS < 0.0))) then
        LCross := LCross + 1.0;
      LPrev := LS;
    end;
    LHatRms := Sqrt(LHatSq / 4800.0);
    LHatCrest := 20.0 * Log10(Max(1E-9, LHatPeak) / Max(1E-9, LHatRms));
    LCrossHz := (LCross * 0.5) * (Double(CRate) / 4800.0);
    AssertTrue((LHatPeak > 0.04) and (LHatPeak <= 0.42),
      'Calibrated hi-hat keeps studio headroom <= 0.42 instead of overpowering mix (peak=' +
      FormatFloat('0.000', LHatPeak) + ')');
    AssertTrue(LHatCrest < 21.5,
      'Calibrated hi-hat eliminates 29 dB razor spike (crest=' + FormatFloat('0.1', LHatCrest) + ' dB)');
    AssertTrue((LCrossHz >= 1800.0) and (LCrossHz <= 7200.0),
      'Calibrated hi-hat sits in authentic B20 bronze band 1.8..7.2 kHz (zcHz=' +
      FormatFloat('0', LCrossHz) + ' Hz)');
  finally
    LCym.Free;
  end;

  { 1B: Calibrated Acoustic Snare — fuller shell body & controlled crest }
  LSnare := TPhysicalMembraneDrum.Create(pkSnare, CRate, pqtStudio, LRig, pcLiveRock, 5802);
  try
    LEv := Default(TDrumStrikeEvent);
    LEv.Piece := pkSnare; LEv.Kit := pcLiveRock;
    LEv.RawVelocity01 := 0.92; LEv.EffectiveVelocity01 := 0.92;
    LEv.StrikeRadius01 := 0.22; LEv.BeaterHardness01 := 0.72; LEv.Seed := 22;
    LSnare.TriggerStrike(LEv, LRig);
    LSnPeak := 0.0; LSnSq := 0.0;
    for I := 0 to 9599 do { 200 ms snare hit + body }
    begin
      LS := LSnare.StepSample(LOh);
      if Abs(LS) > LSnPeak then LSnPeak := Abs(LS);
      LSnSq := LSnSq + LS * LS;
    end;
    LSnRms := Sqrt(LSnSq / 9600.0);
    LSnCrest := 20.0 * Log10(Max(1E-9, LSnPeak) / Max(1E-9, LSnRms));
    AssertTrue((LSnPeak > 0.30) and (LSnPeak <= 0.80),
      'Calibrated snare hits cleanly with preamp headroom (peak=' + FormatFloat('0.000', LSnPeak) + ')');
    AssertTrue(LSnCrest < 22.5,
      'Calibrated snare lifts woody body and avoids 29 dB spike (crest=' + FormatFloat('0.1', LSnCrest) + ' dB)');
  finally
    LSnare.Free;
  end;
end;

procedure TestUniversalSpectralTiltOnPhysicalStrings;
const
  CRate = 48000;
  CN = 24000;
var
  LBase, LZero, LDarkOut, LBrightOut: TPhysFloatSamples;
  LDarkProf, LBrightProf: TAcousticProfile;
  I: Integer;
  T, X, LMaxDiff: Double;
  function BandShare(const ASamp: TPhysFloatSamples; const ACutHz: Double; const AIsHigh: Boolean): Double;
  var
    K: Integer;
    A, St, M, EBand, ETot, V: Double;
  begin
    A := Exp(-2.0 * Pi * ACutHz / Double(CRate));
    St := 0.0; EBand := 0.0; ETot := 0.0;
    for K := 0 to CN - 1 do
    begin
      M := 0.5 * (Double(ASamp[K * 2]) + Double(ASamp[K * 2 + 1]));
      St := A * St + (1.0 - A) * M;
      if AIsHigh then V := M - St else V := St;
      EBand := EBand + V * V;
      ETot := ETot + M * M;
    end;
    Result := 10.0 * Log10(Max(1E-12, EBand) / Max(1E-12, ETot));
  end;
  function StemRms(const ASamp: TPhysFloatSamples): Double;
  var
    K: Integer;
    S, M: Double;
  begin
    S := 0.0;
    for K := 0 to CN - 1 do
    begin
      M := 0.5 * (Double(ASamp[K * 2]) + Double(ASamp[K * 2 + 1]));
      S := S + M * M;
    end;
    Result := Sqrt(S / Double(CN));
  end;
var
  LBaseLo, LDarkLo, LBaseHi, LDarkHi, LBrightHi, LBaseRms, LDarkRms: Double;
begin
  { Broadband guitar-like 3-harmonic test signal: 220 Hz chest + 1100 Hz mid + 3400 Hz fizz }
  SetLength(LBase, CN * 2);
  for I := 0 to CN - 1 do
  begin
    T := Double(I) / Double(CRate);
    X := 0.14 * Sin(2.0 * Pi * 220.0 * T) +
         0.28 * Sin(2.0 * Pi * 1100.0 * T) +
         0.24 * Sin(2.0 * Pi * 3400.0 * T);
    LBase[I * 2] := Single(X);
    LBase[I * 2 + 1] := Single(X);
  end;

  LDarkProf := DefaultAcousticProfile;
  LDarkProf.Valid := True;
  LDarkProf.Brightness01 := 0.30;
  LDarkProf.SpectralCentroidHz := 1250.0;
  LDarkProf.Rolloff85Hz := 3600.0;
  LDarkProf.SubWeight01 := 0.42;

  LBrightProf := DefaultAcousticProfile;
  LBrightProf.Valid := True;
  LBrightProf.Brightness01 := 0.84;
  LBrightProf.SpectralCentroidHz := 3200.0;
  LBrightProf.Rolloff85Hz := 9800.0;
  LBrightProf.SubWeight01 := 0.20;

  { 2A: alignment=0 is exact bit-identical bypass }
  LZero := Copy(LBase);
  ApplyAcousticSpectralTiltToStereoSamples(LZero, CN, CRate, 1, LDarkProf, 0.0);
  LMaxDiff := 0.0;
  for I := 0 to High(LBase) do
    if Abs(LZero[I] - LBase[I]) > LMaxDiff then LMaxDiff := Abs(LZero[I] - LBase[I]);
  AssertTrue(LMaxDiff = 0.0, 'Adaptive spectral tilt alignment=0 is exact bit-identical bypass');

  { 2B: Dark source warms low-chest (<480 Hz) & tames >2200 Hz while keeping RMS stable }
  LDarkOut := Copy(LBase);
  ApplyAcousticSpectralTiltToStereoSamples(LDarkOut, CN, CRate, 1, LDarkProf, 0.65);
  LBaseLo := BandShare(LBase, 480.0, False);
  LDarkLo := BandShare(LDarkOut, 480.0, False);
  LBaseHi := BandShare(LBase, 2200.0, True);
  LDarkHi := BandShare(LDarkOut, 2200.0, True);
  LBaseRms := StemRms(LBase);
  LDarkRms := StemRms(LDarkOut);
  AssertTrue(LDarkLo > LBaseLo + 2.0,
    'Dark warm profile boosts <480 Hz low-chest share (' + FormatFloat('0.0', LBaseLo) +
    ' -> ' + FormatFloat('0.0', LDarkLo) + ' dB)');
  AssertTrue(LDarkHi < LBaseHi - 2.0,
    'Dark warm profile tames >2200 Hz fizz share (' + FormatFloat('0.0', LBaseHi) +
    ' -> ' + FormatFloat('0.0', LDarkHi) + ' dB)');
  AssertTrue(Abs(20.0 * Log10(LDarkRms / Max(1E-9, LBaseRms))) < 1.2,
    'Closed-loop spectral tilt preserves stem RMS within +/-1.2 dB');

  { 2C: Bright airy profile on same signal keeps upper presence well above dark profile }
  LBrightOut := Copy(LBase);
  ApplyAcousticSpectralTiltToStereoSamples(LBrightOut, CN, CRate, 1, LBrightProf, 0.70);
  LBrightHi := BandShare(LBrightOut, 2200.0, True);
  AssertTrue(LBrightHi > LDarkHi + 1.8,
    'Bright source profile keeps upper presence well above dark profile (' +
    FormatFloat('0.0', LBrightHi) + ' vs ' + FormatFloat('0.0', LDarkHi) + ' dB)');
end;

procedure TestTransientClickAndGainInvariantBeatingAndTiltTelemetry;
const
  CRate = 48000;
  CN = 48000 * 5;
var
  SL, SR: array of Double;
  S1, S2, SGlitch: TMemoryStream;
  A1, A2, AG: TJSONObject;
  I, B1, B2: Integer;
  T, V: Double;
begin
  SetLength(SL, CN);
  SetLength(SR, CN);

  { 3A: Clean smooth startup (+0.020 at frame 0) + 2 beating tones (934 Hz + 949 Hz) }
  for I := 0 to CN - 1 do
  begin
    T := Double(I) / Double(CRate);
    V := 0.10 * Sin(2.0 * Pi * 934.0 * T) + 0.09 * Sin(2.0 * Pi * 949.0 * T) +
         0.08 * Sin(2.0 * Pi * 220.0 * T);
    if I < 20 then V := V + 0.015 * (1.0 - Double(I) / 20.0);
    SL[I] := V;
    SR[I] := V;
  end;
  S1 := MakeWavStream(SL, SR, CRate);
  for I := 0 to CN - 1 do
  begin
    SL[I] := SL[I] * 1.585; { +4.0 dB gain shift }
    SR[I] := SR[I] * 1.585;
  end;
  S2 := MakeWavStream(SL, SR, CRate);

  { 3B: Genuine mid-track 1-sample digital seam click (+0.85 spike in quiet passage) }
  for I := 0 to CN - 1 do
  begin
    T := Double(I) / Double(CRate);
    SL[I] := 0.04 * Sin(2.0 * Pi * 330.0 * T);
    SR[I] := SL[I];
  end;
  SL[CRate * 2] := 0.90;
  SR[CRate * 2] := 0.90;
  SGlitch := MakeWavStream(SL, SR, CRate);

  A1 := nil; A2 := nil; AG := nil;
  try
    A1 := AnalyzeStudioWaveStreamPatternAudit(S1, 4.0, 6, False);
    A2 := AnalyzeStudioWaveStreamPatternAudit(S2, 4.0, 6, False);
    AG := AnalyzeStudioWaveStreamPatternAudit(SGlitch, 4.0, 6, False);

    AssertTrue(A1.Objects['artifacts'].Get('click_count', -1) = 0,
      'Smooth startup ramp (+0.015) triggers zero false sample-zero clicks');
    AssertTrue(AG.Objects['artifacts'].Get('click_count', 0) >= 1,
      'Genuine mid-track digital seam spike (+0.86) is reliably detected');
    B1 := A1.Objects['artifacts'].Get('beating_pairs_count', 0);
    B2 := A2.Objects['artifacts'].Get('beating_pairs_count', 0);
    AssertTrue((B1 > 0) and (B1 = B2),
      'Level-normalized beating detector is gain-invariant across +4 dB shift (' +
      IntToStr(B1) + ' vs ' + IntToStr(B2) + ')');
    AssertTrue(A1.Objects['summary'].Find('crest_db') <> nil,
      'WAV pattern audit summary exposes crest_db telemetry');
    AssertTrue((A1.Objects['summary'].Find('spectral_tilt_db') <> nil) and
      (A1.Objects['summary'].Objects['spectral_tilt_db'].Find('air_6k_16k_db') <> nil) and
      (A1.Objects['summary'].Objects['spectral_tilt_db'].Find('low_120_500_db') <> nil),
      'WAV pattern audit summary exposes 5-band spectral_tilt_db telemetry');
  finally
    AG.Free; A2.Free; A1.Free;
    SGlitch.Free; S2.Free; S1.Free;
  end;
end;

procedure TestUtf8CollabAndMcpSchema;
const
  CUtf8Sample = 'Pass 3: 46 '#$E2#$86#$92' 9 pairs '#$E2#$80#$94' smooth ringout'#$E2#$80#$A6;
var
  LTmpDir, LRevId, LReadBody: String;
  LSum, LOut, LRev, LCmtReq, LCmtRes, LList, LTool: TJSONObject;
  LTools: TJSONArray;
  I: Integer;
  LHasLearnPhysDrums, LHasLearnDrumRig, LHasMasterSummary: Boolean;
begin
  LTmpDir := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'pythian_v58_utf8_' + IntToStr(GetProcessID);
  ForceDirectories(LTmpDir);
  LSum := TJSONObject.Create(['job_id', 'test-v58']);
  LOut := TJSONObject.Create(['ok', True]);
  LRev := nil; LCmtReq := nil; LCmtRes := nil; LList := nil;
  try
    LRev := CreateStudioCollabReview(LTmpDir, 'antigravity', 'reperform', 'UTF-8 Test', LSum, LOut, 15.0);
    LRevId := LRev.Get('review_id', '');
    AssertTrue(LRevId <> '', 'Collab review created for UTF-8 round-trip test');

    LCmtReq := TJSONObject.Create([
      'body', CUtf8Sample,
      'agent_id', 'sol-critic',
      'role', 'collaborator',
      'severity', 'info'
    ]);
    LCmtRes := AddStudioCollabComment(LTmpDir, LRevId, LCmtReq);
    AssertTrue(LCmtRes.Get('comment_count', 0) = 1, 'UTF-8 collab comment persisted');

    LList := GetStudioCollabReview(LTmpDir, LRevId, 'antigravity');
    LReadBody := '';
    if (LList.Find('review') <> nil) and (LList.Objects['review'].Find('comments') <> nil) and
       (LList.Objects['review'].Arrays['comments'].Count > 0) then
      LReadBody := LList.Objects['review'].Arrays['comments'].Objects[0].Get('body', '')
    else if (LList.Find('comments') <> nil) and (LList.Arrays['comments'].Count > 0) then
      LReadBody := LList.Arrays['comments'].Objects[0].Get('body', '');
    AssertTrue(LReadBody = CUtf8Sample, 'UTF-8 arrows/em-dashes/ellipsis survive collab disk round-trip lossless');
    AssertTrue(Pos(#26, LReadBody) = 0, 'Zero CP1252 SUB (\u001a) corruption in collab comment body');
  finally
    LList.Free; LCmtRes.Free; LCmtReq.Free; LRev.Free; LOut.Free; LSum.Free;
  end;

  LHasLearnPhysDrums := False;
  LHasLearnDrumRig := False;
  LHasMasterSummary := False;
  LTools := BuildStudioMcpToolsList;
  try
    for I := 0 to LTools.Count - 1 do
    begin
      LTool := LTools.Objects[I];
      if LTool.Get('name', '') = 'studio_learn_clip' then
      begin
        LHasLearnPhysDrums := LTool.Objects['inputSchema'].Objects['properties'].Find('physical_drums') <> nil;
        LHasLearnDrumRig := LTool.Objects['inputSchema'].Objects['properties'].Find('drum_rig') <> nil;
      end
      else if LTool.Get('name', '') = 'studio_master_create' then
      begin
        LHasMasterSummary := (LTool.Objects['inputSchema'].Objects['properties'].Find('review_summary') <> nil) and
          (LTool.Objects['inputSchema'].Objects['properties'].Find('related_job_ids') <> nil);
      end;
    end;
    AssertTrue(LHasLearnPhysDrums and LHasLearnDrumRig,
      'studio_learn_clip schema exposes explicit physical_drums and drum_rig');
    AssertTrue(LHasMasterSummary,
      'studio_master_create schema exposes review_summary and related_job_ids');
  finally
    LTools.Free;
  end;
end;

begin
  SetMultiByteConversionCodePage(CP_UTF8);
  TestCalibratedHiHatAndSnare;
  TestUniversalSpectralTiltOnPhysicalStrings;
  TestTransientClickAndGainInvariantBeatingAndTiltTelemetry;
  TestUtf8CollabAndMcpSchema;

  WriteLn('v58 calibration & backlog tests: ', GPassCount, ' passed, ', GFailCount, ' failed');
  if GFailCount > 0 then
    Halt(1);
end.
