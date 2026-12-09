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

program pythian.tests.clip.xray;

{$mode delphi}
{$H+}

uses
  SysUtils,
  Classes,
  Math,
  DateUtils,
  fpjson,
  pythian.audio,
  pythian.hash,
  pythian.resample,
  pythian.wave,
  pythian.music.observations,
  pythian.acoustic.profile,
  pythian.tools.studio.&library.discovery,
  pythian.tools.studio.clips,
  pythian.tools.studio.clip.xray;

var
  GChecks: Integer = 0;

procedure Require(const ACond: Boolean; const AMsg: String);
begin
  Inc(GChecks);
  if not ACond then
    raise Exception.Create('FAIL: ' + AMsg);
end;

function MakeGrooveClipWithFuzzGuitar(const ASampleRate, ASeconds: Integer;
  const ABpm, ASnareLaybackMs: Double): TAudioClip;
var
  N, I, LBarIdx, LStep: Integer;
  LStepSec, T, LBarSec, LRel, LKickEnv, LSnareEnv, LHatEnv, LSnareDelay: Double;
  LK, LS, LH, LFuzz, LBass, LNoise, LPrevN1, LPrevN2, LHpNoise, LMidiF: Double;
  LRng: Cardinal;
  LData: TAudioSamples;
begin
  N := ASampleRate * ASeconds;
  SetLength(LData, N * 2);
  LStepSec := 30.0 / ABpm; // 8th note duration
  LBarSec := LStepSec * 8.0;
  LSnareDelay := ASnareLaybackMs / 1000.0;
  LRng := $13579BDF;
  LPrevN1 := 0.0;
  LPrevN2 := 0.0;

  for I := 0 to N - 1 do
  begin
    T := I / ASampleRate;
    LBarIdx := Trunc(T / LBarSec);
    LStep := Trunc((T - LBarIdx * LBarSec) / LStepSec);
    if LStep > 7 then LStep := 7;
    LRel := (T - LBarIdx * LBarSec) - LStep * LStepSec;

    // White noise LCG + crisp 2nd-order high-pass (>6 kHz) for realistic bronze hi-hat
    LRng := Cardinal((QWord(LRng) * 1664525 + 1013904223) and $FFFFFFFF);
    LNoise := (Integer(LRng shr 16) / 32768.0) - 1.0;
    LHpNoise := 0.35 * (LNoise - 2.0 * LPrevN1 + LPrevN2);
    LPrevN2 := LPrevN1;
    LPrevN1 := LNoise;

    // Heavy fuzzed stoner power chord (E2=82.4Hz + B2=123.5Hz + E3=164.8Hz)
    if (LBarIdx and 1) = 0 then LMidiF := 82.41 else LMidiF := 98.00;
    LFuzz := Sin(2.0 * Pi * LMidiF * T) + 0.85 * Sin(2.0 * Pi * LMidiF * 1.498 * T) +
      0.65 * Sin(2.0 * Pi * LMidiF * 2.0 * T);
    LFuzz := (LFuzz * 3.8) / (1.0 + Abs(LFuzz * 3.8)) * 0.34;
    LBass := 0.24 * Sin(2.0 * Pi * (LMidiF * 0.5) * T);

    // Kick on steps 0, 3, 4
    LK := 0.0;
    if (LStep in [0, 3, 4]) and (LRel >= 0.0) and (LRel < 0.14) then
    begin
      LKickEnv := Exp(-LRel * 26.0);
      LK := 0.55 * LKickEnv * Sin(2.0 * Pi * (52.0 + 90.0 * Exp(-LRel * 42.0)) * LRel);
    end;

    // Laid-back human snare on steps 2 & 6 (delayed by ASnareLaybackMs!)
    LS := 0.0;
    if (LStep in [2, 6]) and (LRel >= LSnareDelay) and ((LRel - LSnareDelay) < 0.16) then
    begin
      LSnareEnv := Exp(-(LRel - LSnareDelay) * 28.0);
      LS := 0.58 * LSnareEnv * (0.45 * Sin(2.0 * Pi * 210.0 * (LRel - LSnareDelay)) + 0.55 * LNoise);
    end;

    // Crisp 8th closed hi-hat (true >6 kHz high-passed shimmer, zero snare-band bleed)
    LH := 0.0;
    if (LRel >= 0.0) and (LRel < 0.045) then
    begin
      LHatEnv := Exp(-LRel * 75.0);
      LH := 0.24 * LHatEnv * LHpNoise;
    end;

    LData[I * 2]     := Max(-0.96, Min(0.96, LFuzz + LBass + LK + LS + LH));
    LData[I * 2 + 1] := Max(-0.96, Min(0.96, LFuzz * 0.94 + LBass + LK + LS * 0.98 + LH * 1.05));
  end;

  Result := TAudioClip.Create(ASampleRate, 2, LData);
end;

procedure WriteClipToWav(const APath: String; const AClip: TAudioClip);
var
  LBytes: TAudioBytes;
  LFS: TFileStream;
begin
  LBytes := EncodeWavePcm16(AClip);
  LFS := TFileStream.Create(APath, fmCreate);
  try
    if Length(LBytes) > 0 then
      LFS.WriteBuffer(LBytes[0], Length(LBytes));
  finally
    LFS.Free;
  end;
end;

procedure TestPolyphaseResamplerSpeedAndAccuracy;
var
  LSrc, LDst48, LDst44: TAudioClip;
  LData: TAudioSamples;
  I, N: Integer;
  T0, T1: TDateTime;
  LElapsedMs, LPeak: Double;
begin
  WriteLn('--- Test 1: Polyphase Resampler Speed & Accuracy (48k->8k & 44.1k->8k, 30s) ---');
  N := 48000 * 30;
  SetLength(LData, N);
  for I := 0 to N - 1 do
    LData[I] := 0.65 * Sin(2.0 * Pi * 440.0 * (I / 48000.0)) +
                0.25 * Sin(2.0 * Pi * 1320.0 * (I / 48000.0));
  LSrc := TAudioClip.Create(48000, 1, LData);
  try
    T0 := Now;
    LDst48 := ResampleClip(LSrc, 8000);
    T1 := Now;
    try
      LElapsedMs := MilliSecondsBetween(T1, T0);
      LPeak := 0.0;
      for I := 0 to LDst48.FrameCount - 1 do
        if Abs(LDst48.SampleAt(I, 0)) > LPeak then LPeak := Abs(LDst48.SampleAt(I, 0));
      WriteLn(Format('  1A 48k->8k (30s): frames=%d elapsed=%.1f ms peak=%.4f',
        [LDst48.FrameCount, LElapsedMs, LPeak]));
      Require(LDst48.FrameCount = 8000 * 30, '48k->8k frame count must match exactly');
      Require((LPeak >= 0.60) and (LPeak <= 0.70), '48k->8k resampled signal amplitude must match 0.65*sin(f)+0.25*sin(3f) exact peak ~0.641');
      Require(LElapsedMs < 3500.0, 'Polyphase 30s 48k->8k resample must complete in well under 3.5s');
    finally
      LDst48.Free;
    end;
  finally
    LSrc.Free;
  end;

  // 44.1k -> 8k
  SetLength(LData, 44100 * 4);
  for I := 0 to High(LData) do
    LData[I] := 0.75 * Sin(2.0 * Pi * 330.0 * (I / 44100.0));
  LSrc := TAudioClip.Create(44100, 1, LData);
  try
    LDst44 := ResampleClip(LSrc, 8000);
    try
      LPeak := 0.0;
      for I := 0 to LDst44.FrameCount - 1 do
        if Abs(LDst44.SampleAt(I, 0)) > LPeak then LPeak := Abs(LDst44.SampleAt(I, 0));
      WriteLn(Format('  1B 44.1k->8k (4s): frames=%d peak=%.4f', [LDst44.FrameCount, LPeak]));
      Require((LDst44.FrameCount >= 31990) and (LDst44.FrameCount <= 32010), '44.1k->8k frame count accurate');
      Require((LPeak >= 0.70) and (LPeak <= 0.82), '44.1k->8k amplitude preserved cleanly');
    finally
      LDst44.Free;
    end;
  finally
    LSrc.Free;
  end;
end;

procedure TestSeparatedAcousticProfileUnderFuzz;
var
  LClip, LHarm, LPerc: TAudioClip;
  LObs: TMusicalObservations;
  LProfSep: TAcousticProfile;
begin
  WriteLn('--- Test 2: HPSS-Separated Acoustic Profile Under Heavy Fuzz Guitar ---');
  LClip := MakeGrooveClipWithFuzzGuitar(48000, 10, 100.0, 18.0);
  LHarm := nil;
  LPerc := nil;
  try
    LObs := MeasureMusicalObservationsWithClips(LClip, LHarm, LPerc);
    Require((LHarm <> nil) and (LHarm.FrameCount > 0), 'HPSS Harmonic clip must be populated');
    Require((LPerc <> nil) and (LPerc.FrameCount > 0), 'HPSS Percussive clip must be populated');
    Require(Length(LObs.HarmonicEnv) = Length(LObs.PercussiveEnv), 'Harmonic/Percussive envelopes must align');

    LProfSep := MeasureAcousticProfileSeparated(LClip, LHarm, LPerc, 600000);
    WriteLn(Format('  2A Separated under Fuzz: Layback=%.2f Grit=%.2f DrumPres=%.2f DynContrast=%.2f',
      [LProfSep.SnareLayback01, LProfSep.Grit01, LProfSep.DrumPresence01, LProfSep.DrumDynContrast01]));
    Require(LProfSep.Valid, 'Separated acoustic profile must be valid');
    Require(LProfSep.SnareLayback01 >= 0.25,
      Format('Separated HPSS profiling must recover laid-back snare under fuzz (got %.2f)', [LProfSep.SnareLayback01]));
    Require(LProfSep.DrumPresence01 >= 0.25, 'Drum presence must remain detected under fuzz');
  finally
    LPerc.Free;
    LHarm.Free;
    LClip.Free;
  end;
end;

procedure TestInspectStudioClipXRayAndAudio;
var
  LWorkRoot, LLibDir, LStageDir, LCatalogDir, LWavPath, LHarmUrl, LHarmHash, LAssetSha: String;
  LEntryId, LSnap: String;
  LRev, LP: Integer;
  LClip: TAudioClip;
  LDisc, LEntry, LBody, LRes, LSummary, LAudioObj, LForcedBody, LForcedRes: TJSONObject;
  LShortBody, LShortRes, LSaveBody, LSavedClip, LClipBody, LClipRes: TJSONObject;
  LSavedClipId: String;
  LStream: TFileStream;
  LRejected: Boolean;
begin
  WriteLn('--- Test 3: InspectStudioClipXRay & OpenStudioXRayAudio Round-Trip ---');
  if ParamCount >= 1 then
    LWorkRoot := ExpandFileName(ParamStr(1))
  else
    LWorkRoot := 'E:\CodexWork\pythian\tests\inpaint-stream\clip-xray-test';
  LLibDir := IncludeTrailingPathDelimiter(LWorkRoot) + 'library';
  LStageDir := IncludeTrailingPathDelimiter(LWorkRoot) + 'stage';
  LCatalogDir := IncludeTrailingPathDelimiter(LWorkRoot) + 'catalog';
  ForceDirectories(IncludeTrailingPathDelimiter(LLibDir) + 'collections' + PathDelim + 'test-rock');
  ForceDirectories(LStageDir);
  ForceDirectories(LCatalogDir);

  LWavPath := IncludeTrailingPathDelimiter(LLibDir) + 'collections' + PathDelim +
    'test-rock' + PathDelim + 'fuzz_groove_test.wav';
  LClip := MakeGrooveClipWithFuzzGuitar(48000, 10, 100.0, 14.0);
  try
    WriteClipToWav(LWavPath, LClip);
  finally
    LClip.Free;
  end;

  LDisc := DiscoverStudioLibrary(LCatalogDir, LLibDir);
  try
    LRev := LDisc.Get('revision', 0);
    Require((LRev > 0) and (LDisc.Arrays['entries'].Count >= 1), 'Library discovery must find test WAV');
    LEntry := LDisc.Arrays['entries'].Objects[0];
    LEntryId := LEntry.Get('entry_id', '');
    LSnap := LEntry.Get('entry_snapshot_sha256', '');
  finally
    LDisc.Free;
  end;

  LBody := TJSONObject.Create;
  try
    LBody.Add('revision', LRev);
    LBody.Add('entry', LEntryId);
    LBody.Add('snapshot', LSnap);
    LBody.Add('start_frame', Int64(0));
    LBody.Add('end_frame', Int64(48000 * 10));
    LBody.Add('waveform_bins', 120);
    LBody.Add('include_hpss_audio', True);

    LRes := InspectStudioClipXRay(LCatalogDir, LLibDir, LStageDir, LBody);
    try
      Require(LRes.Get('format', '') = StudioClipXRayFormat, 'Format must match StudioClipXRayFormat');
      LSummary := LRes.Objects['summary'];
      Require(LSummary <> nil, 'summary object must be present');
      Require(LSummary.Get('bar_count', 0) >= 3, 'Must detect >= 3 bars on 10s @ 100 BPM');
      Require((LSummary.Get('tempo_bpm', 0) >= 48) and (LSummary.Get('tempo_bpm', 0) <= 205),
        'Detected BPM must be sensible');
      Require(LSummary.Arrays['chroma_12'].Count = 12, 'summary.chroma_12 must contain 12 pitch classes');
      Require(LRes.Arrays['waveform_bins'].Count = 120, 'waveform_bins must match requested 120 bins');
      Require(LRes.Arrays['bars'].Count = LSummary.Get('bar_count', 0), 'bars array must match summary bar_count');
      Require(LRes.Find('step_probs') <> nil, 'step_probs object must be emitted');
      Require(LRes.Find('acoustic_profile') <> nil, 'acoustic_profile must be emitted');

      LAudioObj := LRes.Objects['hpss_audio'];
      Require((LAudioObj <> nil) and LAudioObj.Get('available', False), 'hpss_audio preview WAVs must be staged');
      LHarmUrl := LAudioObj.Get('harmonic_url', '');
      LP := Pos('hash=', LHarmUrl);
      Require(LP > 0, 'harmonic_url must contain hash=');
      LHarmHash := Copy(LHarmUrl, LP + 5, 64);
      Require(Length(LHarmHash) = 64, 'hpss_audio hash must be 64-hex SHA256');

      WriteLn(Format('  3A Clip X-Ray OK: bpm=%d key=%s bars=%d patterns=%d hpssHash=%s...',
        [LSummary.Get('tempo_bpm', 0), LSummary.Get('key_label', '?'),
         LSummary.Get('bar_count', 0), LRes.Arrays['drum_patterns'].Count, Copy(LHarmHash, 1, 12)]));

      // Verify both Harmonic and Percussive preview WAV streams open cleanly & SHA256 matches WAV bytes
      LStream := OpenStudioXRayAudio(LStageDir, LHarmHash, 'harmonic', LAssetSha);
      try
        Require(LStream.Size > 44, 'Harmonic preview WAV must be non-empty');
        Require(LAssetSha = Sha256Stream(LStream, LStream.Size),
          'Harmonic asset sha256 must match actual WAV bytes for DispatchListeningMedia');
      finally
        LStream.Free;
      end;

      LStream := OpenStudioXRayAudio(LStageDir, LHarmHash, 'percussive', LAssetSha);
      try
        Require(LStream.Size > 44, 'Percussive preview WAV must be non-empty');
        Require(LAssetSha = Sha256Stream(LStream, LStream.Size),
          'Percussive asset sha256 must match actual WAV bytes for DispatchListeningMedia');
      finally
        LStream.Free;
      end;

      // Verify strict path-traversal / invalid-hash rejection
      LRejected := False;
      try
        LStream := OpenStudioXRayAudio(LStageDir, '../evil', 'harmonic', LAssetSha);
        LStream.Free;
      except
        LRejected := True;
      end;
      Require(LRejected, 'OpenStudioXRayAudio must reject malformed/traversal hash');
    finally
      LRes.Free;
    end;

    // Verify Forced BPM grid probe overrides effective BPM cleanly
    LForcedBody := TJSONObject.Create;
    try
      LForcedBody.Add('revision', LRev);
      LForcedBody.Add('entry', LEntryId);
      LForcedBody.Add('snapshot', LSnap);
      LForcedBody.Add('start_frame', Int64(0));
      LForcedBody.Add('end_frame', Int64(48000 * 10));
      LForcedBody.Add('forced_tempo_bpm', 120);
      LForcedBody.Add('waveform_bins', 64);
      LForcedBody.Add('include_hpss_audio', False);
      LForcedRes := InspectStudioClipXRay(LCatalogDir, LLibDir, LStageDir, LForcedBody);
      try
        Require(LForcedRes.Objects['summary'].Get('tempo_bpm', 0) = 120,
          'forced_tempo_bpm must set tempo_bpm = 120');
        Require(LForcedRes.Get('forced_tempo_bpm', 0) = 120,
          'forced_tempo_bpm must be echoed on X-Ray response');
      finally
        LForcedRes.Free;
      end;
    finally
      LForcedBody.Free;
    end;

    // [MCP-02] Verify {entry_id, start_sec, end_sec} convenience path (no revision/snapshot!)
    LShortBody := TJSONObject.Create;
    try
      LShortBody.Add('entry_id', LEntryId);
      LShortBody.Add('start_sec', 1.0);
      LShortBody.Add('end_sec', 7.0);
      LShortBody.Add('waveform_bins', 64);
      LShortBody.Add('include_hpss_audio', False);
      LShortRes := InspectStudioClipXRay(LCatalogDir, LLibDir, LStageDir, LShortBody);
      try
        Require(LShortRes.Get('format', '') = StudioClipXRayFormat,
          '[MCP-02] entry_id + start_sec/end_sec must return valid Clip X-Ray');
        Require(Abs(LShortRes.Int64s['duration_ms'] - 6000) < 50,
          '[MCP-02] start_sec=1.0..end_sec=7.0 must inspect ~6000 ms window');
        Require(LShortRes.Objects['summary'].Get('bar_count', 0) >= 2,
          '[MCP-02] 6s window must detect >= 2 musical bars');
      finally
        LShortRes.Free;
      end;
    finally
      LShortBody.Free;
    end;

    // [MCP-02] Verify direct {clip_id} path on a saved lossless clip
    LSaveBody := TJSONObject.Create;
    LSavedClip := nil;
    LClipBody := nil;
    LClipRes := nil;
    try
      LSaveBody.Add('kind', 'library');
      LSaveBody.Add('id', LEntryId);
      LSaveBody.Add('snapshot_sha256', LSnap);
      LSaveBody.Add('discovery_revision', LRev);
      LSaveBody.Add('title', 'fuzz_groove_test.wav');
      LSaveBody.Add('sample_rate', 48000);
      LSaveBody.Add('frame_count', Int64(48000 * 10));
      LSaveBody.Add('start_frame', Int64(48000));
      LSaveBody.Add('end_frame', Int64(48000 * 6));
      LSaveBody.Add('label', 'MCP-02 Clip XRay Proof');
      LSavedClip := SaveStudioSingleClip(LCatalogDir, LLibDir, LSaveBody);
      LSavedClipId := LSavedClip.Get('clip_id', '');
      Require(LSavedClipId <> '', '[MCP-02] SaveStudioSingleClip must return clip_id');

      LClipBody := TJSONObject.Create;
      LClipBody.Add('clip_id', LSavedClipId);
      LClipBody.Add('waveform_bins', 64);
      LClipBody.Add('include_hpss_audio', False);
      LClipRes := InspectStudioClipXRay(LCatalogDir, LLibDir, LStageDir, LClipBody);
      Require(LClipRes.Get('format', '') = StudioClipXRayFormat,
        '[MCP-02] direct clip_id must return valid Clip X-Ray');
      Require(Abs(LClipRes.Int64s['duration_ms'] - 5000) < 50,
        '[MCP-02] direct clip_id must inspect exact 5000 ms saved clip');
    finally
      LClipRes.Free;
      LClipBody.Free;
      LSavedClip.Free;
      LSaveBody.Free;
    end;
  finally
    LBody.Free;
  end;
end;

begin
  TestPolyphaseResamplerSpeedAndAccuracy;
  TestSeparatedAcousticProfileUnderFuzz;
  TestInspectStudioClipXRayAndAudio;
  WriteLn(Format('PASS: pythian.tests.clip.xray (%d checks passed)', [GChecks]));
end.
