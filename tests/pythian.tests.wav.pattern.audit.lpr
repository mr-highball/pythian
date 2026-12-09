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
program pythian.tests.wav.pattern.audit;

{$mode delphi}
{$H+}

uses
  Classes,
  SysUtils,
  Math,
  fpjson,
  pythian.audio,
  pythian.wave,
  pythian.tools.studio.metrics;

var
  GPassed: Integer = 0;
  GFailed: Integer = 0;

procedure AssertTrue(const ACond: Boolean; const AMsg: String);
begin
  if ACond then
  begin
    Inc(GPassed);
    WriteLn('  [PASS] ', AMsg);
  end
  else
  begin
    Inc(GFailed);
    WriteLn('  [FAIL] ', AMsg);
  end;
end;

function HasFlag(const AObj: TJSONObject; const AFlag: String): Boolean;
var
  LArr: TJSONArray;
  I: Integer;
begin
  Result := False;
  if (AObj = nil) or (AObj.Find('flags') = nil) then Exit;
  LArr := AObj.Arrays['flags'];
  for I := 0 to LArr.Count - 1 do
    if LArr.Strings[I] = AFlag then Exit(True);
end;

function EncodeClipToStream(const AClip: TAudioClip): TMemoryStream;
var
  LBytes: TAudioBytes;
begin
  Result := TMemoryStream.Create;
  LBytes := EncodeWavePcm16(AClip);
  if Length(LBytes) > 0 then
    Result.WriteBuffer(LBytes[0], Length(LBytes));
  Result.Position := 0;
end;

{ 1. Static repetitive 64s loop -> high repetition, long static run, high_repetition flag }
procedure TestStaticRepetitiveLoop;
const
  CRate = 44100;
  CDurSec = 64;
var
  LFrames, I: Integer;
  LSamples: TAudioSamples;
  T, LEnv, V: Double;
  LClip: TAudioClip;
  LStream: TMemoryStream;
  LAudit: TJSONObject;
begin
  WriteLn('=== 1. Static 64s Loop -> High Repetition & Static Run ===');
  LFrames := CRate * CDurSec;
  SetLength(LSamples, LFrames * 2);
  for I := 0 to LFrames - 1 do
  begin
    T := Double(I) / Double(CRate);
    LEnv := 1.0;
    if T > (CDurSec - 3.0) then
      LEnv := Max(0.0, (CDurSec - T) / 3.0);
    V := LEnv * (0.28 * Sin(2.0 * Pi * 110.0 * T) +
                 0.18 * Sin(2.0 * Pi * 165.0 * T) +
                 0.12 * Sin(2.0 * Pi * 220.0 * T));
    LSamples[I * 2] := Single(V);
    LSamples[I * 2 + 1] := Single(V * 0.96);
  end;
  LClip := TAudioClip.Create(CRate, 2, LSamples);
  try
    LStream := EncodeClipToStream(LClip);
    try
      LAudit := AnalyzeStudioWaveStreamPatternAudit(LStream, 8.0, 6, True);
      try
        AssertTrue(LAudit.Objects['repetition'].Floats['repetition_score_01'] >= 0.97,
          'Static loop repetition_score_01 >= 0.97 (' + FloatToStr(LAudit.Objects['repetition'].Floats['repetition_score_01']) + ')');
        AssertTrue(LAudit.Objects['repetition'].Floats['longest_static_run_sec'] >= 48.0,
          'Static loop longest_static_run_sec >= 48s (' + FloatToStr(LAudit.Objects['repetition'].Floats['longest_static_run_sec']) + 's)');
        AssertTrue(HasFlag(LAudit, 'high_repetition'), 'Flags high_repetition on static loop');
        AssertTrue(LAudit.Objects['ending'].Get('verdict', '') = 'smooth_ringout',
          '3s fade-out yields ending.verdict = smooth_ringout (' + LAudit.Objects['ending'].Get('verdict', '') + ')');
        AssertTrue(not LAudit.Objects['ending'].Booleans['abrupt_cutoff'], 'Smooth fade does NOT flag abrupt_cutoff');
        AssertTrue(LAudit.Arrays['timeline'].Count = 8, '64s at 8s window yields 8 timeline bins');
      finally
        LAudit.Free;
      end;
    finally
      LStream.Free;
    end;
  finally
    LClip.Free;
  end;
end;

{ 2. Multi-section contrasting 48s track -> low repetition, detected section boundaries, healthy }
procedure TestEvolvingMultiSectionTrack;
const
  CRate = 44100;
  CDurSec = 48;
var
  LFrames, I: Integer;
  LSamples: TAudioSamples;
  T, LEnv, V, F1, F2, F3, LGain: Double;
  LClip: TAudioClip;
  LStream: TMemoryStream;
  LAudit: TJSONObject;
begin
  WriteLn('=== 2. Evolving 48s Multi-Section Track -> Low Repetition & Boundaries ===');
  LFrames := CRate * CDurSec;
  SetLength(LSamples, LFrames * 2);
  for I := 0 to LFrames - 1 do
  begin
    T := Double(I) / Double(CRate);
    if T < 12.0 then
    begin
      { Section 1: Deep C bass + soft low-mid }
      F1 := 65.41; F2 := 130.81; F3 := 196.00; LGain := 0.25;
    end
    else if T < 24.0 then
    begin
      { Section 2: Bright F# / C# upper crunch }
      F1 := 369.99; F2 := 554.37; F3 := 1108.73; LGain := 0.55;
    end
    else if T < 36.0 then
    begin
      { Section 3: Warm E / B / G# mid-range }
      F1 := 164.81; F2 := 246.94; F3 := 415.30; LGain := 0.35;
    end
    else
    begin
      { Section 4: High-energy Bb / F / D peak with smooth 3s ringout }
      F1 := 233.08; F2 := 698.46; F3 := 1864.66; LGain := 0.60;
    end;
    LEnv := 1.0;
    if T > (CDurSec - 3.5) then
      LEnv := Max(0.0, (CDurSec - T) / 3.5);
    V := LGain * LEnv * (0.45 * Sin(2.0 * Pi * F1 * T) +
                         0.35 * Sin(2.0 * Pi * F2 * T) +
                         0.20 * Sin(2.0 * Pi * F3 * T));
    LSamples[I * 2] := Single(V);
    LSamples[I * 2 + 1] := Single(V * 0.90);
  end;
  LClip := TAudioClip.Create(CRate, 2, LSamples);
  try
    LStream := EncodeClipToStream(LClip);
    try
      LAudit := AnalyzeStudioWaveStreamPatternAudit(LStream, 6.0, 6, False);
      try
        AssertTrue(LAudit.Find('timeline') = nil, 'include_timeline=False omits timeline array');
        AssertTrue(LAudit.Objects['repetition'].Floats['repetition_score_01'] < 0.85,
          'Multi-section repetition_score_01 < 0.85 (' + FloatToStr(LAudit.Objects['repetition'].Floats['repetition_score_01']) + ')');
        AssertTrue(LAudit.Objects['repetition'].Integers['section_boundary_count'] >= 2,
          'Detects >= 2 acoustic section boundaries (' + IntToStr(LAudit.Objects['repetition'].Integers['section_boundary_count']) + ')');
        AssertTrue(not HasFlag(LAudit, 'high_repetition'), 'Does NOT flag high_repetition');
        AssertTrue(HasFlag(LAudit, 'healthy'), 'Clean multi-section WAV with smooth fade flags healthy');
      finally
        LAudit.Free;
      end;
    finally
      LStream.Free;
    end;
  finally
    LClip.Free;
  end;
end;

{ 3. Synthetic 934 Hz + 949 Hz beating pair + PCM click pop + abrupt cutoff }
procedure TestBeatingClickAndAbruptCutoff;
const
  CRate = 44100;
  CDurSec = 16;
var
  LFrames, I, LClickFrame: Integer;
  LSamples: TAudioSamples;
  T, V: Double;
  LClip: TAudioClip;
  LStream: TMemoryStream;
  LAudit, LArt, LHit: TJSONObject;
begin
  WriteLn('=== 3. Beating Pair (934+949 Hz), Seam Click Pop & Abrupt Ending ===');
  LFrames := CRate * CDurSec;
  SetLength(LSamples, LFrames * 2);
  LClickFrame := Round(6.25 * CRate);
  for I := 0 to LFrames - 1 do
  begin
    T := Double(I) / Double(CRate);
    { Two strong tones 15 Hz apart (recreating Sol's 934 Hz + 949 Hz flutter case!)
      over a quiet base tone so LEnv stays low enough for our click test. }
    V := 0.05 * Sin(2.0 * Pi * 934.0 * T) + 0.045 * Sin(2.0 * Pi * 949.0 * T);
    if I = LClickFrame then
      V := 0.88; { Sharp single-sample seam pop at t = 6.25s }
    LSamples[I * 2] := Single(V);
    LSamples[I * 2 + 1] := Single(V);
  end;
  LClip := TAudioClip.Create(CRate, 2, LSamples);
  try
    LStream := EncodeClipToStream(LClip);
    try
      LAudit := AnalyzeStudioWaveStreamPatternAudit(LStream, 4.0, 6, True);
      try
        LArt := LAudit.Objects['artifacts'];
        AssertTrue(LArt.Integers['beating_pairs_count'] >= 2,
          'Detects narrow-band beating pairs (' + IntToStr(LArt.Integers['beating_pairs_count']) + ')');
        AssertTrue(HasFlag(LAudit, 'narrowband_beating'), 'Flags narrowband_beating');
        if LArt.Arrays['worst_beating'].Count > 0 then
        begin
          LHit := LArt.Arrays['worst_beating'].Objects[0];
          AssertTrue((Abs(LHit.Floats['f1_hz'] - 934.0) < 3.0) and
                     (Abs(LHit.Floats['f2_hz'] - 949.0) < 3.0) and
                     (Abs(LHit.Floats['delta_hz'] - 15.0) < 2.0),
            'Pinpoints 934 Hz + 949 Hz (delta ~15 Hz): got ' +
            FloatToStr(LHit.Floats['f1_hz']) + ' + ' + FloatToStr(LHit.Floats['f2_hz']) +
            ' (d=' + FloatToStr(LHit.Floats['delta_hz']) + ' Hz)');
        end
        else
          AssertTrue(False, 'Expected worst_beating entry');

        AssertTrue(LArt.Integers['click_count'] >= 1,
          'Detects synthetic seam click pop (' + IntToStr(LArt.Integers['click_count']) + ')');
        AssertTrue(HasFlag(LAudit, 'click_or_seam_pop'), 'Flags click_or_seam_pop');
        if LArt.Arrays['worst_clicks'].Count > 0 then
        begin
          LHit := LArt.Arrays['worst_clicks'].Objects[0];
          AssertTrue(Abs(LHit.Floats['t_sec'] - 6.25) < 0.05,
            'Pinpoints click timestamp ~6.25s (got ' + FloatToStr(LHit.Floats['t_sec']) + 's)');
        end;

        AssertTrue(LAudit.Objects['ending'].Booleans['abrupt_cutoff'],
          'Hard full-level ending triggers abrupt_cutoff=true');
        AssertTrue(HasFlag(LAudit, 'abrupt_ending'), 'Flags abrupt_ending');
      finally
        LAudit.Free;
      end;
    finally
      LStream.Free;
    end;
  finally
    LClip.Free;
  end;
end;

{ 4. [v54-MCP-02] Mid-track phrase-cutoff decay detector: abrupt ~80ms mute vs smooth ~400ms ring-out }
procedure TestMidTrackPhraseCutoffs;
const
  CRate = 44100;
  CDurSec = 24;
  CPhrasePeriod = 3.0;
  CNoteDur = 1.5;
var
  LFrames, I, LPass: Integer;
  LSamples: TAudioSamples;
  T, LLocal, LRel, LEnv, V, LFreq: Double;
  LClip: TAudioClip;
  LStream: TMemoryStream;
  LAudit, LMC: TJSONObject;
begin
  WriteLn('=== 4. [v54-MCP-02] Mid-Track Phrase-Cutoff Decay Detector (Abrupt vs Natural Ring-Out) ===');
  LFrames := CRate * CDurSec;
  for LPass := 0 to 1 do
  begin
    SetLength(LSamples, LFrames * 2);
    for I := 0 to LFrames - 1 do
    begin
      T := Double(I) / Double(CRate);
      LLocal := T - Floor(T / CPhrasePeriod) * CPhrasePeriod;
      LFreq := 220.0 + 55.0 * (Floor(T / CPhrasePeriod) mod 4);
      if LLocal < 0.02 then
        LEnv := LLocal / 0.02
      else if LLocal < CNoteDur then
        LEnv := 1.0
      else
      begin
        LRel := LLocal - CNoteDur;
        if LPass = 0 then
          { Hard abrupt damper chop: drops -14 dB in ~60 ms }
          LEnv := Exp(-LRel / 0.032)
        else
          { Smooth natural electric guitar ring-out: drops -14 dB in ~450 ms }
          LEnv := Exp(-LRel / 0.28);
      end;
      if T > (CDurSec - 1.0) then
        LEnv := LEnv * Max(0.0, CDurSec - T);
      V := 0.35 * LEnv * (0.60 * Sin(2.0 * Pi * LFreq * T) +
                          0.28 * Sin(2.0 * Pi * LFreq * 2.0 * T) +
                          0.12 * Sin(2.0 * Pi * LFreq * 3.0 * T));
      LSamples[I * 2] := Single(V);
      LSamples[I * 2 + 1] := Single(V * 0.94);
    end;
    LClip := TAudioClip.Create(CRate, 2, LSamples);
    try
      LStream := EncodeClipToStream(LClip);
      try
        LAudit := AnalyzeStudioWaveStreamPatternAudit(LStream, 6.0, 2, False);
        try
          LMC := LAudit.Objects['artifacts'].Objects['midtrack_cutoffs'];
          AssertTrue(LMC <> nil, 'midtrack_cutoffs object exported');
          if LPass = 0 then
          begin
            AssertTrue(LMC.Integers['phrase_releases_count'] >= 5,
              'Abrupt pass detects >= 5 phrase releases (' + IntToStr(LMC.Integers['phrase_releases_count']) + ')');
            AssertTrue(LMC.Integers['abrupt_cutoff_count'] >= 4,
              'Abrupt pass detects >= 4 abrupt mid-track cutoffs (' + IntToStr(LMC.Integers['abrupt_cutoff_count']) + ')');
            AssertTrue(LMC.Floats['median_drop_14db_ms'] <= 125.0,
              'Abrupt pass median_drop_14db_ms <= 125ms (' + FloatToStr(LMC.Floats['median_drop_14db_ms']) + ' ms)');
            AssertTrue(HasFlag(LAudit, 'abrupt_midtrack_cutoffs'),
              'Abrupt pass raises abrupt_midtrack_cutoffs flag');
          end
          else
          begin
            AssertTrue(LMC.Integers['phrase_releases_count'] >= 5,
              'Natural ring-out pass detects >= 5 phrase releases (' + IntToStr(LMC.Integers['phrase_releases_count']) + ')');
            AssertTrue(LMC.Integers['abrupt_cutoff_count'] = 0,
              'Natural ring-out pass reports 0 abrupt cutoffs (got ' + IntToStr(LMC.Integers['abrupt_cutoff_count']) + ')');
            AssertTrue(LMC.Floats['median_drop_14db_ms'] >= 240.0,
              'Natural ring-out pass median_drop_14db_ms >= 240ms (' + FloatToStr(LMC.Floats['median_drop_14db_ms']) + ' ms)');
            AssertTrue(not HasFlag(LAudit, 'abrupt_midtrack_cutoffs'),
              'Natural ring-out pass does NOT raise abrupt_midtrack_cutoffs flag');
          end;
        finally
          LAudit.Free;
        end;
      finally
        LStream.Free;
      end;
    finally
      LClip.Free;
    end;
  end;
end;

begin
  TestStaticRepetitiveLoop;
  TestEvolvingMultiSectionTrack;
  TestBeatingClickAndAbruptCutoff;
  TestMidTrackPhraseCutoffs;
  WriteLn('========================================');
  WriteLn('WAV PATTERN AUDIT TESTS — PASSED: ', GPassed, '   FAILED: ', GFailed);
  if GFailed > 0 then ExitCode := 1;
end.
