(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program StudioLongFormInpaintRegression;
{$mode delphi}
{$H+}
uses
  {$ifdef unix}cthreads,{$endif}
  Classes, SysUtils, Math, fpjson,
  pythian.audio, pythian.wave, pythian.chord, pythian.music.decisions, pythian.music.controls,
  pythian.music.articulation, pythian.phys.render,
  pythian.tools.studio.&library.discovery,
  pythian.tools.studio.instrumental.output,
  pythian.tools.studio.instrumental.settings,
  pythian.tools.studio.projects,
  pythian.tools.studio.jobs,
  pythian.tools.studio.styles,
  pythian.tools.studio.sounds,
  pythian.tools.studio.worker,
  pythian.tools.studio.decisions,
  pythian.tools.studio.xray,
  pythian.tools.studio.tone,
  pythian.tools.studio.inpaint;

var
  GChecks: Integer = 0;

procedure Check(const ACond: Boolean; const AMsg: String);
begin
  Inc(GChecks);
  if not ACond then
    raise EAudio.Create('FAIL: ' + AMsg);
end;

function MakeGrooveWav(const ASampleRate, ASeconds: Integer; const ABpm: Double): TAudioClip;
var
  N, I, LBarIdx, LStep: Integer;
  LStepSec, T, LBarSec, LRel, LKickEnv, LSnareEnv, LHatEnv, LMidiF: Double;
  LFuzz, LBass, LK, LS, LH, LNoise, LPrev1, LPrev2, LHp: Double;
  LRng: Cardinal;
  LData: TAudioSamples;
begin
  N := ASampleRate * ASeconds;
  SetLength(LData, N * 2);
  LStepSec := 30.0 / ABpm;
  LBarSec := LStepSec * 8.0;
  LRng := $2468ACE1;
  LPrev1 := 0.0;
  LPrev2 := 0.0;
  for I := 0 to N - 1 do
  begin
    T := I / ASampleRate;
    LBarIdx := Trunc(T / LBarSec);
    LStep := Min(7, Trunc((T - LBarIdx * LBarSec) / LStepSec));
    LRel := (T - LBarIdx * LBarSec) - LStep * LStepSec;

    LRng := Cardinal((QWord(LRng) * 1664525 + 1013904223) and $FFFFFFFF);
    LNoise := (Integer(LRng shr 16) / 32768.0) - 1.0;
    LHp := 0.35 * (LNoise - 2.0 * LPrev1 + LPrev2);
    LPrev2 := LPrev1;
    LPrev1 := LNoise;

    case LBarIdx mod 4 of
      0: LMidiF := 82.41;
      1: LMidiF := 98.00;
      2: LMidiF := 110.00;
    else LMidiF := 73.42;
    end;
    LFuzz := Sin(2.0 * Pi * LMidiF * T) + 0.8 * Sin(2.0 * Pi * LMidiF * 1.498 * T) +
      0.5 * Sin(2.0 * Pi * LMidiF * 2.0 * T);
    LFuzz := (LFuzz * 3.5) / (1.0 + Abs(LFuzz * 3.5)) * 0.32;
    LBass := 0.25 * Sin(2.0 * Pi * (LMidiF * 0.5) * T);

    LK := 0.0;
    if (LStep in [0, 3, 4]) and (LRel >= 0.0) and (LRel < 0.13) then
    begin
      LKickEnv := Exp(-LRel * 26.0);
      LK := 0.55 * LKickEnv * Sin(2.0 * Pi * (52.0 + 88.0 * Exp(-LRel * 40.0)) * LRel);
    end;
    LS := 0.0;
    if (LStep in [2, 6]) and (LRel >= 0.0) and (LRel < 0.14) then
    begin
      LSnareEnv := Exp(-LRel * 28.0);
      LS := 0.56 * LSnareEnv * (0.45 * Sin(2.0 * Pi * 205.0 * LRel) + 0.55 * LNoise);
    end;
    LH := 0.0;
    if (LRel >= 0.0) and (LRel < 0.04) then
    begin
      LHatEnv := Exp(-LRel * 72.0);
      LH := 0.24 * LHatEnv * LHp;
    end;
    LData[I * 2]     := Max(-0.96, Min(0.96, LFuzz + LBass + LK + LS + LH));
    LData[I * 2 + 1] := Max(-0.96, Min(0.96, LFuzz * 0.94 + LBass + LK + LS * 0.98 + LH * 1.04));
  end;
  Result := TAudioClip.Create(ASampleRate, 2, LData);
end;

function MakePartsArray(const P0, P1, P2, P3, P4, P5: Boolean): TJSONArray;
begin
  Result := TJSONArray.Create;
  Result.Add(P0); Result.Add(P1); Result.Add(P2);
  Result.Add(P3); Result.Add(P4); Result.Add(P5);
end;

function PartHasBlameRev(const AHist: TJSONObject; const APart, ARev: Integer): Boolean;
var
  LSpans: TJSONArray;
  I: Integer;
begin
  Result := False;
  LSpans := AHist.Arrays['parts'].Objects[APart].Arrays['blame_spans'];
  for I := 0 to LSpans.Count - 1 do
    if LSpans.Objects[I].Integers['rev_index'] = ARev then
      Exit(True);
end;

function ReadPartSignature(const ARoot, AJobId: String; const APart: Integer): String;
var
  LJob: TJSONObject;
  LFile: TStream;
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
  C, T: Integer;
  SB: TStringList;
begin
  Result := '';
  LJob := ReadStudioJob(ARoot, AJobId);
  LFile := nil;
  LReader := nil;
  SB := TStringList.Create;
  try
    LFile := OpenStudioDecisionJournal(ARoot, LJob.Objects['results'].Objects['decisions']);
    LReader := TMusicDecisionReader.Create(LFile);
    while LReader.TryNext(LChunk) do
      for C := 0 to High(LChunk.Cells) do
        if APart <= High(LChunk.Cells[C].Parts) then
        begin
          if LChunk.Cells[C].Parts[APart].Action <> caRest then
          begin
            for T := 0 to High(LChunk.Cells[C].Parts[APart].Tones) do
              SB.Add(IntToStr(LChunk.FirstCell + C) + ':' +
                IntToStr(Ord(LChunk.Cells[C].Parts[APart].Action)) + ':' +
                IntToStr(LChunk.Cells[C].Parts[APart].Tones[T].Pitch) + ',' +
                IntToStr(LChunk.Cells[C].Parts[APart].Tones[T].Velocity));
          end;
        end;
    Result := SB.Text;
  finally
    SB.Free;
    LReader.Free;
    LFile.Free;
    LJob.Free;
  end;
end;

function CountDecisionChunks(const ARoot: String; const AReceipt: TJSONObject): Int64;
var
  LFile: TStream;
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
begin
  Result := 0;
  LFile := nil;
  LReader := nil;
  try
    LFile := OpenStudioDecisionJournal(ARoot, AReceipt);
    LReader := TMusicDecisionReader.Create(LFile);
    while LReader.TryNext(LChunk) do Inc(Result);
  finally
    LReader.Free;
    LFile.Free;
  end;
end;

procedure CheckJoinEdit(const ACatalog, AName: String; const ABaseVersion: Integer;
  const ASplit, AEditLead, AAddJoin: Boolean; const AHeldSweep: Boolean = False);
var
  LBase, LOver: TMemoryStream;
  LResult: TFileStream;
  LReader: TMusicDecisionReader;
  LChunk: TMusicDecisionChunk;
  LMeta: TJSONObject;
  LFlags: TStudioInpaintPartFlags;
  LChanged, LStart, LEnd: Int64;
  I, LJoins, LHolds: Integer;

  procedure WriteNotes(const AStream: TStream; const AVersion: Integer;
    const AHold: Boolean);
  var
    C: TMusicDecisionChunk;
    W: TMusicDecisionWriter;
    J, P: Integer;
  begin
    C := Default(TMusicDecisionChunk);
    C.Version := AVersion;
    SetLength(C.Previous, 6);
    SetLength(C.Cells, 2 + Ord(AHold));
    for J := 0 to High(C.Cells) do
      with C.Cells[J] do
      begin
        if AHold and (J > 0) then FrameCount := 1000 else FrameCount := 2000;
        SetLength(Parts, 6);
        Parts[2].Action := caAttack;
        if J = 2 then Parts[2].Action := caHold;
        SetLength(Parts[2].Tones, 1);
        Parts[2].Tones[0].Pitch := 60 + 2 * Ord(J > 0);
        Parts[2].Tones[0].Velocity := 88;
        if AVersion >= MusicDecisionExpressionVersion then
        begin
          SetLength(Expression, 6);
          for P := 0 to 5 do Expression[P] := DefaultMusicalExpression;
        end;
        if AVersion >= MusicDecisionGateVersion then
        begin
          SetLength(Gates, 6);
          Gates[2].JoinPrevious := (J = 1) and (AVersion >= MusicDecisionJoinVersion);
          if (J = 1) and (AVersion >= MusicDecisionToneVersion) then Gates[2].ToneHz[1] := 777;
          if (J = 2) and (AVersion >= MusicDecisionHeldToneVersion) then Gates[2].ToneHz[0] := 385;
          if (J = 1) and (AVersion >= MusicDecisionPitchVersion) then
          begin
            Gates[2].PitchCents[0] := -22;
            Gates[2].PitchCents[2] := 22;
          end;
        end;
      end;
    W := TMusicDecisionWriter.Create(AStream);
    try
      W.Append(C);
      W.Seal;
    finally
      W.Free;
    end;
    AStream.Position := 0;
  end;

begin
  LFlags := Default(TStudioInpaintPartFlags);
  if AEditLead then LFlags[2] := True else LFlags[0] := True;
  LBase := TMemoryStream.Create;
  LOver := TMemoryStream.Create;
  LReader := nil;
  LResult := nil;
  LMeta := nil;
  try
    if AAddJoin then
    begin
      WriteNotes(LBase, ABaseVersion, False);
      if AHeldSweep then WriteNotes(LOver, MusicDecisionHeldToneVersion, ASplit)
      else WriteNotes(LOver, MusicDecisionPitchVersion, ASplit);
    end
    else
    begin
      WriteNotes(LBase, MusicDecisionPitchVersion, False);
      WriteNotes(LOver, ABaseVersion, ASplit);
    end;
    LMeta := SpliceStudioDecisionJournal(ACatalog, AName, '', LBase, LOver,
      LFlags, 0, 4000, False, False, LChanged, LStart, LEnd);
    Check(LChanged = Ord(AEditLead), AName + ' must count the edited attack or hold exactly once');
    LResult := OpenStudioDecisionJournal(ACatalog, LMeta);
    LReader := TMusicDecisionReader.Create(LResult);
    LJoins := 0;
    LHolds := 0;
    while LReader.TryNext(LChunk) do
      for I := 0 to High(LChunk.Cells) do
      begin
        if (LChunk.Cells[I].Parts[2].Action = caHold) and
           HasMusicTone(LChunk.Cells[I].Gates[2].ToneHz) then
        begin
          Inc(LHolds);
          Check((I = 2) and (LChunk.Cells[I].Gates[2].ToneHz[0] = 385),
            AName + ' moved a held sweep');
        end;
        if LChunk.Cells[I].Gates[2].JoinPrevious then
        begin
          Check((I = 1) and (LChunk.Cells[I].Parts[2].Action = caAttack),
            AName + ' moved a join off the attack');
          Check(LChunk.Cells[I].Gates[2].ToneHz[1] = 777, AName + ' lost a tone curve');
          Check(LChunk.Cells[I].Gates[2].PitchCents[0] = -22, AName + ' lost pitch motion');
          Inc(LJoins);
        end;
      end;
    Check(LHolds = Ord(AHeldSweep and AEditLead), AName + ' lost or invented a held sweep');
    Check((LReader.FrameCount = 4000) and (LJoins = Ord(AHeldSweep or (AAddJoin = AEditLead))),
      AName + ' changed duration or lost the requested articulation');
  finally
    LReader.Free;
    LResult.Free;
    LMeta.Free;
    LOver.Free;
    LBase.Free;
  end;
end;

procedure CheckPlayedLead(const ACatalog, AName: String; const ANewPitch: Integer;
  const AAmbiguous: Boolean);
var
  LPlayed, LOld, LNew: TMemoryStream;
  LResult: TFileStream;
  LReader: TMusicDecisionReader;
  C: TMusicDecisionChunk;
  LMeta, LReport: TJSONObject;
  LFlags: TStudioInpaintPartFlags;
  LChanged, LStart, LEnd: Int64;
  LPitch, I: Integer;

  procedure WriteLead(const S: TStream; const APlayed: Boolean; const APitch: Integer);
  var
    Part: TMusicDecisionChunk;
    Writer: TMusicDecisionWriter;
    J, P: Integer;
  begin
    Part := Default(TMusicDecisionChunk);
    Part.Version := MusicDecisionHeldToneVersion;
    SetLength(Part.Previous, 6);
    if APlayed then SetLength(Part.Cells, 6) else SetLength(Part.Cells, 2);
    for J := 0 to High(Part.Cells) do
      with Part.Cells[J] do
      begin
        if APlayed then FrameCount := 1000 else FrameCount := 3000;
        SetLength(Parts, 6);
        SetLength(Expression, 6);
        SetLength(Gates, 6);
        for P := 0 to 5 do Expression[P] := DefaultMusicalExpression;
        Parts[1].Action := caAttack;
        SetLength(Parts[1].Tones, 1);
        Parts[1].Tones[0].Pitch := 48;
        Parts[1].Tones[0].Velocity := 80;
        if APlayed and ((J = 2) or ((J = 3) and not AAmbiguous)) then Continue;
        Parts[2].Action := caAttack;
        SetLength(Parts[2].Tones, 1);
        Parts[2].Tones[0].Pitch := APitch;
        Parts[2].Tones[0].Velocity := 96;
        if APlayed then
        begin
          Parts[2].Tones[0].Velocity := 55;
          if J < 2 then Parts[2].Tones[0].Pitch := 62 + J;
          if J = 4 then
          begin
            Gates[2].PitchCents[0] := -22;
            Gates[2].PitchCents[2] := 22;
          end;
          if J = 5 then
          begin
            Parts[2].Action := caHold;
            Gates[2].ToneHz[0] := 385;
          end;
        end
        else if J = 0 then Parts[2].Tones[0].Pitch := 60;
      end;
    Writer := TMusicDecisionWriter.Create(S);
    try
      Writer.Append(Part);
      Writer.Seal;
    finally
      Writer.Free;
    end;
    S.Position := 0;
  end;

begin
  LFlags := Default(TStudioInpaintPartFlags);
  LFlags[2] := True;
  LPlayed := TMemoryStream.Create;
  LOld := TMemoryStream.Create;
  LNew := TMemoryStream.Create;
  LReport := TJSONObject.Create;
  LMeta := nil;
  LReader := nil;
  LResult := nil;
  try
    WriteLead(LPlayed, True, 67);
    WriteLead(LOld, False, 67);
    WriteLead(LNew, False, ANewPitch);
    LMeta := SpliceStudioDecisionJournal(ACatalog, AName, '', LPlayed, LNew,
      LFlags, 0, 6000, False, False, LChanged, LStart, LEnd, nil, LOld, True, LReport);
    LResult := OpenStudioDecisionJournal(ACatalog, LMeta);
    LReader := TMusicDecisionReader.Create(LResult);
    Check(LReader.TryNext(C) and (Length(C.Cells) = 6), AName + ' preserves the played clock');
    if AAmbiguous then
    begin
      Check((LReport.Get('lead_mapping', '') = 'score_overlay') and
        (LReport.Find('repitched_cells') = nil), AName + ' reports ambiguous attack mapping');
      Check(C.Cells[3].Parts[2].Tones[0].Pitch = 60, AName + ' guards the new overlay');
      Exit;
    end;
    LPitch := ANewPitch;
    if LPitch = 61 then LPitch := 60;
    Check((LReport.Get('lead_mapping', '') = 'played_attacks') and
      (LReport.Get('repitched_cells', -1) = 2 * Ord(LPitch <> 67)) and
      (LChanged = LReport.Integers['repitched_cells']), AName + ' reports only changed played cells');
    for I := 0 to 1 do
      Check(C.Cells[I].Parts[2].Tones[0].Pitch = 62 + I, AName + ' keeps the performed pickup');
    Check((C.Cells[2].Parts[2].Action = caRest) and (C.Cells[3].Parts[2].Action = caRest),
      AName + ' keeps the pause before the late attack');
    Check((C.Cells[4].Parts[2].Action = caAttack) and (C.Cells[5].Parts[2].Action = caHold),
      AName + ' retains the held join');
    for I := 4 to 5 do
      Check((C.Cells[I].Parts[2].Tones[0].Pitch = LPitch) and
        (C.Cells[I].Parts[2].Tones[0].Velocity = 55), AName + ' retains velocity through the hold');
    Check((C.Cells[4].Gates[2].PitchCents[0] = -22) and (C.Cells[5].Gates[2].ToneHz[0] = 385),
      AName + ' retains pick and held tone detail');
  finally
    LReader.Free;
    LResult.Free;
    LMeta.Free;
    LReport.Free;
    LPlayed.Free;
    LOld.Free;
    LNew.Free;
  end;
end;

procedure CheckDelayedToneCue(const ACatalog: String);
const
  Job = 'lf-600s-v0';
  Onset = 2385 * 12000 + 692;
var
  Body, Meta: TJSONObject;
  Wav: TAudioBytes;
  Delta: Integer;
  Rejected: Boolean;
begin
  { Only the performed receipt on the job contains the delayed entry. }
  Meta := TJSONObject.Create(['seed', 731]);
  try
    WriteStudioJSONNew(StudioJobDirectory(ACatalog, Job) + PathDelim +
      'instrumental-stream-completed.json', Meta);
  finally
    Meta.Free;
  end;
  Body := TJSONObject.Create(['role', 2, 'instrument_id', 'sine',
    'job_id', Job, 'physical_strings', False, 'source_mode', 'song']);
  try
    for Delta := -1 to 1 do
    begin
      Body.Int64s['start_frame'] := Onset + Delta;
      Rejected := False;
      try
        RenderStudioTonePreviewWav(ACatalog, Body, Wav);
      except
        on E: EAudio do
        begin
          if Pos('No saved attack', E.Message) = 0 then raise;
          Rejected := True;
        end;
      end;
      if Delta = 0 then
        Check(not Rejected and (Length(Wav) > 44), 'X-Ray onset failed in the pedalboard')
      else
        Check(Rejected, 'An adjacent frame incorrectly selected a delayed onset');
    end;
  finally
    Body.Free;
  end;
end;

procedure CheckPlayedIdentityParity(const AExpected, AActual: TJSONObject;
  const ALabel: String; const ACheckSettings: Boolean;
  const AEditedRole: String = '');
var
  ERoles, ARoles, EPlayers, APlayers: TJSONArray;
  ERole, ARole, EP, AP, EDrums, ADrums: TJSONObject;
  R, P: Integer;
begin
  Check((AExpected.Find('physical_modeling') is TJSONObject) and
    (AActual.Find('physical_modeling') is TJSONObject),
    ALabel + ' publishes physical-modeling evidence');
  Check(AExpected.Objects['physical_modeling'].Get('active', False) and
    AActual.Objects['physical_modeling'].Get('active', False),
    ALabel + ' compares active physical performances');
  ERoles := AExpected.Objects['physical_modeling'].Arrays['roles'];
  ARoles := AActual.Objects['physical_modeling'].Arrays['roles'];
  Check(ERoles.Count = ARoles.Count, ALabel + ' preserves played role count');
  for R := 0 to ERoles.Count - 1 do
  begin
    ERole := ERoles.Objects[R]; ARole := ARoles.Objects[R];
    Check(ERole.Strings['role'] = ARole.Strings['role'],
      Format('%s role %d identity is stable', [ALabel, R]));
    EPlayers := ERole.Arrays['players']; APlayers := ARole.Arrays['players'];
    Check((EPlayers.Count > 0) and (EPlayers.Count = APlayers.Count),
      Format('%s role %s preserves actual player row count', [ALabel, ERole.Strings['role']]));
    for P := 0 to EPlayers.Count - 1 do
    begin
      EP := EPlayers.Objects[P]; AP := APlayers.Objects[P];
      Check((EP.Get('instrument', '') <> '') and
        (EP.Strings['instrument'] = AP.Strings['instrument']),
        Format('%s role %s player %d preserves played instrument ID',
          [ALabel, ERole.Strings['role'], P]));
      Check((EP.Integers['notes'] > 0) and (AP.Integers['notes'] > 0) and
        ((ERole.Strings['role'] = AEditedRole) or (EP.Integers['notes'] = AP.Integers['notes'])),
        Format('%s role %s player %d has notes and preserves unedited counts',
          [ALabel, ERole.Strings['role'], P]));
      Check((EP.Find('paired') is TJSONBoolean) and (AP.Find('paired') is TJSONBoolean) and
        (EP.Booleans['paired'] = AP.Booleans['paired']),
        Format('%s role %s player %d preserves paired-player identity',
          [ALabel, ERole.Strings['role'], P]));
      Check((EP.Find('amp_gain_db') <> nil) = (AP.Find('amp_gain_db') <> nil),
        Format('%s role %s player %d preserves amp metadata presence',
          [ALabel, ERole.Strings['role'], P]));
      if EP.Find('amp_gain_db') <> nil then
      begin
        Check(EP.Floats['amp_gain_db'] = AP.Floats['amp_gain_db'],
          Format('%s role %s player %d preserves amp gain',
            [ALabel, ERole.Strings['role'], P]));
        Check((EP.Find('direct_low_pct') <> nil) and (AP.Find('direct_low_pct') <> nil) and
          (EP.Integers['direct_low_pct'] = AP.Integers['direct_low_pct']),
          Format('%s role %s player %d preserves direct-low blend',
            [ALabel, ERole.Strings['role'], P]));
      end;
    end;
  end;
  EDrums := AExpected.Objects['physical_modeling'].Objects['drums'];
  ADrums := AActual.Objects['physical_modeling'].Objects['drums'];
  Check((EDrums.Strings['kit'] = ADrums.Strings['kit']) and
    (EDrums.Integers['hits'] = ADrums.Integers['hits']),
    ALabel + ' preserves the actually played drum kit and hit count');
  Check(EDrums.Integers['human_feel_pct'] = ADrums.Integers['human_feel_pct'],
    ALabel + ' preserves physical drum feel');
  if ACheckSettings then
    Check(AExpected.Objects['settings'].AsJSON = AActual.Objects['settings'].AsJSON,
      ALabel + ' preserves replay mix and player settings');
end;

procedure RunSuite(const ARoot: String);
var
  LCatalog, LLibrary, LWavPath, LSnapSha, LStyleId: String;
  LLongPlan, LV1Plan, LV2Plan, LPhysPlan: String;
  LReplayJournalSha: String;
  LGateParentPerfSha, LGateControlPerfSha, LGateEditPerfSha, LGateControlDecisionSha: String;
  LGateParentPlan, LGateEditPlan, LGateChildPlan: String;
  LV0Lead, LV1Lead, LV3Lead, LV0Bass, LV2Bass, LV3Bass: String;
  LClip: TAudioClip;
  LDisc, LEntry, LWrite, LPlaylist, LItem, LProject: TJSONObject;
  LReq, LJob, LStyleWrite, LStyleRec, LXRay, LHist, LProv: TJSONObject;
  LEdit, LCtrls, LMeta, LRev, LMg, LEst600: TJSONObject;
  LSpans, LBars, LPartsArr: TJSONArray;
  LLastSpan, LFirstSpan, LBarStartObj, LBarEndObj, LAuxObj, LPhysObj: TJSONObject;
  LPassEdit: TStudioPassageEdit;
  LWriter0, LWriterOv, LPerformance: TStudioDecisionWriter;
  LChunk, LPerfChunk: TMusicDecisionChunk;
  LRec0, LRec1, LPerformed, LEv0, LEv1, LReq0, LReq1, LProd600: TJSONObject;
  LBaseStream, LOverStream: TFileStream;
  LSpliceChg, LSpliceS, LSpliceE: Int64;
  LReplayFrames, LReplaySegments: Int64;
  LSpliceParts: TStudioInpaintPartFlags;
  LCellIdx, LChunkIdx, LP: Integer;
  LStartF, LEndF, LMusicFrames, LTotalCells: Int64;
  LBarCount, I, J, LExpectedLv: Integer;
  LTopKeys: array[0..127] of Integer;
  LSoundDesign, LMixObj, LMixPart: TJSONObject;
  LOldCwd: String;
  LTruncArr: TJSONArray;
  LCustomGains: array[0..5] of Double;
  LReperfLevels: array[0..5] of Integer;
  LGateControlPartSha, LGateEditPartSha: array[0..5] of String;
  LGateRejected: Boolean;
  LGateReleaseVisible: Boolean;
  LPrev0, LPrevOv: TChordFrame;

  procedure AddReturnExamples(const AResults: TJSONObject);
  var
    LRows, LExamples, LSteps: TJSONArray;
    LSource, LAnswer: TJSONObject;
    S: Integer;
  begin
    LRows := AResults.Objects['phrase_graph'].Arrays['phrases'];
    LSteps := TJSONArray.Create;
    for S := 0 to 15 do LSteps.Add(TJSONObject.Create(['action', Ord(S <> 8)]));
    LSource := TJSONObject.Create(['source_id', 'take-a', 'sample_rate', 48000,
      'first_frame', 48000, 'end_frame', 240000]);
    LExamples := AResults.Objects['learned_style'].Objects['motif_bank'].Arrays['motifs'].Objects[0].Arrays['examples'];
    with AResults.Objects['learned_style'].Objects['motif_bank'].Arrays['motifs'].Objects[0] do
    begin
      Add('sub_counts', TJSONArray.Create([1, 1, 1, 2, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0]));
      Add('sub_delta1', TJSONArray.Create([0, 0, 0, -7, 0, 0, 0, 0,
        0, 0, 0, 0, 0, 0, 0, 0]));
    end;
    LAnswer := TJSONObject(LSource.Clone);
    LAnswer.Add('lead_attacks', TJSONArray.Create([60, 61, 65, 58, -1, -1, -1, -1,
      -1, -1, -1, -1, -1, -1, -1, -1]));
    LExamples.Add(LAnswer);
    AResults.Objects['phrase_graph'].Add('opening', TJSONObject.Create(['steps', LSteps,
      'split_step', 14, 'phrase_end_step', 16, 'answer_start_step', 0,
      'head', LExamples.Objects[1].Clone, 'answer', LAnswer.Clone]));
    LRows.Add(TJSONObject.Create(['phrase', 2, 'plays_hook', True, 'start_bar', 296, 'end_bar', 297,
      'hook_answer', TJSONObject.Create(['slot', 0, 'example', 2, 'start_step', 2, 'kind', 'backed',
        'source', LSource.Clone])]));
    LRows.Objects[2].Objects['hook_answer'].Objects['source'].Integers['first_frame'] := 48001;
    LRows.Add(TJSONObject.Create(['phrase', 3, 'plays_hook', True, 'start_bar', 298, 'end_bar', 299,
      'hook_answer', TJSONObject.Create(['slot', 0, 'example', 2, 'start_step', 2, 'kind', 'backed',
        'source', LSource])]));
  end;

begin
  LCatalog := IncludeTrailingPathDelimiter(ARoot) + 'catalog';
  LLibrary := IncludeTrailingPathDelimiter(ARoot) + 'library';
  ForceDirectories(LCatalog);
  ForceDirectories(IncludeTrailingPathDelimiter(ARoot) + 'inbox');
  ForceDirectories(IncludeTrailingPathDelimiter(LLibrary) + 'collections' + PathDelim + 'rock-test');
  LOldCwd := GetCurrentDir;
  SetCurrentDir(ARoot);
  try

  CheckPlayedLead(LCatalog, 'late-pick', 64, False);
  CheckPlayedLead(LCatalog, 'late-pick-guarded', 61, False);
  CheckPlayedLead(LCatalog, 'late-pick-same', 67, False);
  CheckPlayedLead(LCatalog, 'ambiguous-picks', 61, True);
  CheckJoinEdit(LCatalog, 'join-old', MusicDecisionVersion, False, True, True);
  CheckJoinEdit(LCatalog, 'join-add', MusicDecisionGateVersion, False, True, True);
  CheckJoinEdit(LCatalog, 'join-remove', MusicDecisionGateVersion, False, True, False);
  CheckJoinEdit(LCatalog, 'join-overlay', MusicDecisionGateVersion, True, True, True);
  CheckJoinEdit(LCatalog, 'join-untouched', MusicDecisionGateVersion, True, False, False);
  CheckJoinEdit(LCatalog, 'held-overlay', MusicDecisionPitchVersion, True, True, True, True);
  CheckJoinEdit(LCatalog, 'held-untouched', MusicDecisionPitchVersion, True, False, True, True);

  { === 0. [LIB-05] 600s Physical Modeling Frame Threshold Check === }
  WriteLn('--- 0. [LIB-05] 600s + tail physical threshold check ---');
  LEst600 := StudioInstrumentalOutputEstimateFrames(Int64(600) * 48000, 165313, 48000);
  try
    Check(LEst600.Int64s['frame_count'] = 28965313, '600s + 165313 tail = 28,965,313 frames');
    Check(not LEst600.Booleans['master_only'], '600s music_frames must NOT be master_only');
    Check(LEst600.Int64s['frame_count'] <= StudioMasterOnlyThresholdFrames,
      '[LIB-05] 600s + tail frames must fit inside StudioMasterOnlyThresholdFrames');
  finally
    LEst600.Free;
  end;

  { === 1. Create synthetic rock groove source & learn a Saved Style === }
  WriteLn('--- 1. Synthesize 12s rock groove WAV, learn playlist & save style ---');
  LWavPath := IncludeTrailingPathDelimiter(LLibrary) + 'collections' + PathDelim +
    'rock-test' + PathDelim + 'stoner_groove.wav';
  LClip := MakeGrooveWav(48000, 12, 120.0);
  try
    SaveWavePcm16(LWavPath, LClip);
  finally
    LClip.Free;
  end;

  LDisc := DiscoverStudioLibrary(LCatalog, LLibrary);
  try
    Check(LDisc.Arrays['entries'].Count = 1, 'Discovered synthetic rock WAV');
    LEntry := LDisc.Arrays['entries'].Objects[0];

    LPlaylist := TJSONObject.Create;
    LPlaylist.Add('format', StudioPlaylistFormat);
    LItem := TJSONObject.Create;
    LItem.Add('kind', 'library');
    LItem.Add('id', LEntry.Strings['entry_id']);
    LItem.Add('snapshot_sha256', LEntry.Strings['entry_snapshot_sha256']);
    LItem.Add('discovery_revision', LDisc.Integers['revision']);
    LItem.Add('title', LEntry.Strings['original_name']);
    LItem.Add('sample_rate', LEntry.Int64s['sample_rate']);
    LItem.Add('frame_count', LEntry.Int64s['frame_count']);
    LItem.Add('influence', 5);
    LItem.Add('extent', 'whole');
    LItem.Add('clips', TJSONArray.Create);
    LPlaylist.Add('items', TJSONArray.Create([LItem]));

    LWrite := TJSONObject.Create(['format', StudioProjectWriteFormat,
      'project_id', 'longform-proj', 'expected_revision', 0,
      'name', 'LongForm Stoner Proof', 'style_intent', 'stoner rock fuzz guitar',
      'learning_mode', 'instrumental', 'sources', TJSONArray.Create,
      'playlist', LPlaylist]);
    try
      LProject := SaveStudioProject(LCatalog, LWrite);
      try
        LSnapSha := LProject.Strings['snapshot_sha256'];
      finally
        LProject.Free;
      end;
    finally
      LWrite.Free;
    end;
  finally
    LDisc.Free;
  end;

  { Learn & generate a 10s seed track with physical_strings=draft, custom sound_design mix gains,
    and aux_percussion=cowbell to verify [LIB-05], [LIB-07], [MCP-14], [MCP-12], [MCP-13] }
  WriteLn('--- 2. [LIB-05]/[LIB-07]/[MCP-14] Seed track: draft physical strings + real mix gains + cowbell aux ---');
  LSoundDesign := StudioStyleDefaultSoundDesign('stoner rock', 'picked-rock-bass', 'fuzz-guitar', 'clean-guitar', 48000);
  Check(LSoundDesign <> nil, 'Built-in stoner rock sound_design created');
  LCustomGains[0] := 0.88; LCustomGains[1] := 0.72; LCustomGains[2] := 0.91;
  LCustomGains[3] := 0.85; LCustomGains[4] := 0.78; LCustomGains[5] := 0.62;
  LMixObj := LSoundDesign.Objects['mix'];
  for I := 0 to 5 do
  begin
    LMixPart := LMixObj.Arrays['parts'].Objects[I];
    LMixPart.Floats['gain'] := LCustomGains[I];
  end;

  LMg := TJSONObject.Create;
  LMg.Add('physical_strings', True);
  LMg.Add('physical_quality', 'draft');
  LMg.Add('orchestration_mode', 'lock_trio');
  LMg.Add('aux_percussion', 'cowbell');

  LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
    'job_id', 'lf-seed-phys', 'kind', 'instrumental_generate',
    'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha,
    'duration_ms', Int64(10000),
    'seeds', TJSONArray.Create([707]),
    'instrumental', TJSONObject.Create([
      'tempo_bpm', 120, 'tonic', 4, 'cells', 40,
      'instruments', TJSONArray.Create(['picked-rock-bass', 'fuzz-guitar', 'clean-guitar']),
      'levels', TJSONArray.Create([100, 100, 100, 100, 100, 100]),
      'multi_graph', LMg,
      'sound_design', LSoundDesign])]);
  try
    LJob := EnqueueStudioJob(LCatalog, LReq);
    LJob.Free;
  finally
    LReq.Free;
  end;
  Check(RunStudioWorker(LCatalog, 'lf-seed-phys', LLibrary), 'Seed physical-string job completes');

  LJob := ReadStudioJob(LCatalog, 'lf-seed-phys');
  try
    Check(LJob.Strings['status'] = 'completed', 'Seed job status completed');
    LPhysPlan := LJob.Objects['results'].Strings['plan_sha256'];
    Check(LJob.Objects['results'].Get('lead_pick_clock', '') = LeadPickFrameClock,
      'New Studio takes retain the stroke clock');
  finally
    LJob.Free;
  end;

  LXRay := ReadStudioJobXRay(LCatalog, 'lf-seed-phys');
  try
    Check(LXRay.Get('lead_pick_clock', '') = LeadPickFrameClock,
      'X-Ray reports the actual take clock');
    Check((LXRay.Find('recipe_instruments') is TJSONArray) and
      (LXRay.Arrays['recipe_instruments'].Count = 3) and
      (LXRay.Arrays['recipe_instruments'].Strings[1] = 'fuzz-guitar'),
      '[PLAYER] X-Ray distinguishes the saved recipe from editor defaults');
    Check((LXRay.Get('take_seed', 0) = 707) and
      (LXRay.Objects['player_settings'].Get('physical_quality', '') = 'draft') and
      LXRay.Objects['player_settings'].Get('physical_strings', False) and
      (LXRay.Objects['player_settings'].Find('orchestration_mode') = nil),
      'Bar edits can reuse the output seed and explicit synthesis choices');
    with LXRay.Objects['score'] do
    begin
      Check((Arrays['bar_frames'].Count >= 2) and (Arrays['bar_frames'].Int64s[0] = 0) and
        (Arrays['bar_frames'].Int64s[Arrays['bar_frames'].Count - 1] = 480000),
        'X-Ray uses the exact ten-second music clock before effect tails');
      for I := 0 to Arrays['bar_frames'].Count - 2 do
        Check(Arrays['bar_frames'].Int64s[I] = Arrays['cells'].Objects[I * 8].Int64s['start_frame'],
          'X-Ray bar does not match the logical score');
      Check((Integers['performed_count'] > 0) and
        (Arrays['performed'].Count = Integers['performed_count']), 'Missing performed preview');
      LStartF := 0;
      FillChar(LTopKeys, SizeOf(LTopKeys), 0);
      for I := 0 to Arrays['performed'].Count - 1 do
        with Arrays['performed'].Objects[I] do
        begin
          Check(Int64s['start_frame'] = LStartF, 'Discontinuous performance preview');
          for J := 0 to Arrays['drums'].Count - 1 do
            with Arrays['drums'].Objects[J] do
            begin
              Check(Get('midi', -1) in [0..127], 'Missing drum key in X-Ray');
              if Integers['drum'] = 2 then Inc(LTopKeys[Integers['midi']]);
            end;
          Inc(LStartF, Int64s['frame_count']);
        end;
      Check(LStartF = 480000, 'Performance preview did not reach the music end');
      Check((Find('cymbals') <> nil) and
        (Objects['cymbals'].Integers['closed'] = LTopKeys[42]) and
        (Objects['cymbals'].Integers['open'] = LTopKeys[46]) and
        (Objects['cymbals'].Integers['ride'] = LTopKeys[51]) and
        (Objects['cymbals'].Integers['crash'] = LTopKeys[49]),
        'Cymbal breakdown differs from performed score');
    end;
    { [LIB-05] Physical modeling active=true + roles populated }
    LPhysObj := LXRay.Objects['physical_modeling'];
    Check(LPhysObj <> nil, '[LIB-05] physical_modeling object present in X-Ray');
    Check(LPhysObj.Booleans['enabled'], '[LIB-05] physical_modeling.enabled = true');
    Check(LPhysObj.Booleans['active'], '[LIB-05] physical_modeling.active = true on draft render');
    Check(LPhysObj.Strings['quality'] = 'draft', '[LIB-05] physical_modeling.quality = draft');
    Check(LPhysObj.Integers['sim_rate_hz'] = 48000, '[LIB-05] physical_modeling.sim_rate_hz = 48000');
    Check(LPhysObj.Arrays['roles'].Count >= 1, '[LIB-05] physical_modeling.roles populated');
    WriteLn('  [LIB-05] OK: active=true quality=draft roles=', LPhysObj.Arrays['roles'].Count);

    { [LIB-07] Real rendered mix levels instead of flat 100 }
    Check(LXRay.Arrays['levels'].Count = 6, '[LIB-07] X-Ray top-level levels has 6 entries');
    for I := 0 to 5 do
    begin
      LExpectedLv := Round(LCustomGains[I] * 100.0);
      Check(LXRay.Arrays['levels'].Integers[I] = LExpectedLv,
        Format('[LIB-07] X-Ray levels[%d] = %d (got %d)', [I, LExpectedLv, LXRay.Arrays['levels'].Integers[I]]));
      Check(LXRay.Arrays['parts'].Objects[I].Integers['level'] = LExpectedLv,
        Format('[LIB-07] X-Ray parts[%d].level = %d', [I, LExpectedLv]));
    end;
    WriteLn('  [LIB-07] OK: real X-Ray levels = [88, 72, 91, 85, 78, 62]');

    { [MCP-14] aux_percussion diagnostics }
    LAuxObj := LXRay.Objects['aux_percussion'];
    Check(LAuxObj <> nil, '[MCP-14] aux_percussion object present in X-Ray');
    Check(LAuxObj.Strings['configured'] = 'cowbell', '[MCP-14] aux_percussion.configured = cowbell');
    Check(LAuxObj.Booleans['active'], '[MCP-14] aux_percussion.active = true');
    Check(LAuxObj.Strings['stem_bus'] = 'hat', '[MCP-14] aux_percussion.stem_bus = hat');
    Check(LAuxObj.Integers['stem_index'] = 5, '[MCP-14] aux_percussion.stem_index = 5');
    Check(LAuxObj.Integers['active_bars'] > 0, '[MCP-14] aux_percussion.active_bars > 0');
    Check(LAuxObj.Integers['hits'] > 0, '[MCP-14] aux_percussion.hits > 0');
    Check(LAuxObj.Integers['cowbell_hits'] > 0, '[MCP-14] aux_percussion.cowbell_hits > 0');
    Check(LXRay.Objects['extraction'].Integers['aux_hits'] = LAuxObj.Integers['hits'],
      '[MCP-14] extraction.aux_hits matches aux_percussion.hits');
    WriteLn('  [MCP-14] OK: aux_percussion hits=', LAuxObj.Integers['hits'],
      ' cowbell=', LAuxObj.Integers['cowbell_hits'],
      ' active_bars=', LAuxObj.Integers['active_bars'], '/', LAuxObj.Integers['total_bars']);
  finally
    LXRay.Free;
  end;

  { === 3. [MCP-12] & [MCP-13] instrumental_reperform with boosted levels (>100%) + immediate variant_label === }
  WriteLn('--- 3. [MCP-12]/[MCP-13] Reperform with boosted levels (0..150) & immediate variant_label ---');
  LReperfLevels[0] := 135; LReperfLevels[1] := 85; LReperfLevels[2] := 145;
  LReperfLevels[3] := 115; LReperfLevels[4] := 125; LReperfLevels[5] := 70;
  LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
    'job_id', 'lf-reperf-levels', 'kind', 'instrumental_reperform',
    'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha,
    'parent_job_id', 'lf-seed-phys', 'parent_plan_sha256', LPhysPlan,
    'levels', TJSONArray.Create([135, 85, 145, 115, 125, 70]),
    'variant_label', 'Hot Lead Mix Check']);
  try
    LJob := EnqueueStudioJob(LCatalog, LReq);
    LJob.Free;
  finally
    LReq.Free;
  end;

  { [MCP-13] Check provenance & X-Ray IMMEDIATELY while job is still queued! }
  LProv := ReadStudioJobProvenance(LCatalog, 'lf-reperf-levels');
  try
    Check(LProv.Strings['variant_summary'] = 'Hot Lead Mix Check',
      '[MCP-13] Queued reperform provenance.variant_summary must expose custom variant_label immediately (got: ' +
      LProv.Strings['variant_summary'] + ')');
  finally
    LProv.Free;
  end;
  LXRay := ReadStudioJobXRay(LCatalog, 'lf-reperf-levels');
  try
    Check(LXRay.Strings['status'] = 'queued', '[MCP-13] Reperform is still queued');
    Check(LXRay.Get('variant_summary', '') = 'Hot Lead Mix Check',
      '[MCP-13] Queued reperform X-Ray variant_summary must expose custom variant_label immediately');
    Check(LXRay.Objects['provenance'].Strings['variant_summary'] = 'Hot Lead Mix Check',
      '[MCP-13] Queued reperform X-Ray provenance.variant_summary matches variant_label');
  finally
    LXRay.Free;
  end;
  WriteLn('  [MCP-13] OK: queued reperform provenance.variant_summary = "Hot Lead Mix Check"');

  { Run reperform worker with boosted levels (gain * level/100 > 1.0 on parts 0, 2, 3, 4!) }
  Check(RunStudioWorker(LCatalog, 'lf-reperf-levels', LLibrary),
    '[MCP-12] Reperform with boosted levels (>100%) completes cleanly without ValidateStemMixRecipe crash');
  { AC2: the ordinary retained-score worker must publish its own bounded shared
    runtime evidence, not merely inherit the source job's stream receipt. }
  LJob := ReadStudioJob(LCatalog, 'lf-reperf-levels');
  try
    with LJob.Objects['results'] do
    begin
      Check(Get('runtime', '') = 'retained_instrumental_score_replay',
        '[AC2] Reperform uses the retained-score runtime');
      Check((Get('replay_source_job_id', '') = 'lf-seed-phys') and
        (Get('replay_source_plan_sha256', '') = LPhysPlan),
        '[AC2] Reperform retains the authoritative source job and plan lineage');
      Check((Find('stream') <> nil) and (Find('stream').JSONType = jtObject),
        '[AC2] Reperform publishes its actual bounded shared-stream evidence');
      LMusicFrames := Objects['decisions'].Int64s['music_frames'];
      if (Find('performed_decisions') <> nil) and
         (Find('performed_decisions').JSONType = jtObject) then
      begin
        LReplaySegments := CountDecisionChunks(LCatalog, Objects['performed_decisions']);
        LReplayJournalSha := Objects['performed_decisions'].Strings['sha256'];
      end
      else
      begin
        LReplaySegments := CountDecisionChunks(LCatalog, Objects['decisions']);
        LReplayJournalSha := Objects['decisions'].Strings['sha256'];
      end;
      with Objects['stream'] do
      begin
        Check((Int64s['total_cells'] > 0) and (Int64s['frame_count'] > 0) and
          (Int64s['music_frames'] = LMusicFrames),
          '[AC2] Replay stream distinguishes output release from its retained score clock');
        Check((Int64s['planned_segments'] = LReplaySegments) and
          (Get('segment_source', '') = 'retained_journal') and
          (Get('journal_sha256', '') = LReplayJournalSha) and
          (Int64s['lookahead_cells'] = MaximumMusicDecisionCells) and
          (Int64s['maximum_queued_cells'] > 0) and
          (Int64s['maximum_queued_cells'] <=
            Min(Int64s['lookahead_cells'], Int64s['total_cells'])),
          '[AC2] Replay stream identifies its actual journal chunks and bounded read lookahead');
      end;
      Check((Arrays['parts'].Count = 6) and (Arrays['outputs'].Count = 1),
        '[AC2] Reperform publishes six core parts and one master');
      LReplayFrames := Arrays['outputs'].Objects[0].Int64s['frame_count'];
      Check(LReplayFrames = Objects['output_resources'].Int64s['frame_count'],
        '[AC2] Reperform master shares the bounded output-resource clock');
      Check(Objects['stream'].Int64s['frame_count'] = LReplayFrames,
        '[AC2] Replay stream frame count includes the rendered release');
      for I := 0 to 5 do
      begin
        Check(Arrays['parts'].Objects[I].Integers['part_index'] = I,
          Format('[AC2] Reperform part %d retains its bus identity', [I]));
        Check((Arrays['parts'].Objects[I].Int64s['frame_count'] = LReplayFrames) and
          (Arrays['parts'].Objects[I].Integers['sample_rate'] =
            Arrays['outputs'].Objects[0].Integers['sample_rate']) and
          (Arrays['parts'].Objects[I].Integers['channels'] =
            Arrays['outputs'].Objects[0].Integers['channels']),
          Format('[AC2] Reperform part %d shares the master clock and format', [I]));
        Check(Arrays['enabled_parts'].Booleans[I],
          Format('[AC2] Reperform control keeps requested part %d enabled', [I]));
      end;
    end;
  finally
    LJob.Free;
  end;
  LXRay := ReadStudioJobXRay(LCatalog, 'lf-reperf-levels');
  try
    Check(LXRay.Strings['status'] = 'completed', '[MCP-12] Reperform status completed');
    for I := 0 to 5 do
    begin
      LExpectedLv := Round(LCustomGains[I] * ToFloat64(LReperfLevels[I]));
      Check(LXRay.Arrays['levels'].Integers[I] = LExpectedLv,
        Format('[MCP-12]/[LIB-07] Reperformed X-Ray levels[%d] = %d (got %d)',
          [I, LExpectedLv, LXRay.Arrays['levels'].Integers[I]]));
    end;
    WriteLn('  [MCP-12] OK: boosted levels [135,85,145,115,125,70] rendered cleanly & reflected in X-Ray');
  finally
    LXRay.Free;
  end;

  { === 3a. Performed note-length gate edit: real retained-score worker, stems and lineage === }
  WriteLn('--- 3a. Reperform note_length_pct gates through retained performed score ---');
  LJob := ReadStudioJob(LCatalog, 'lf-reperf-levels');
  try
    Check((LJob.Objects['results'].Find('performed_decisions') is TJSONObject) and
      (LJob.Objects['results'].Objects['performed_decisions'].Get('status', '') = 'completed'),
      '[GATE] Parent fixture has a completed performed journal');
    LGateParentPerfSha := LJob.Objects['results'].Objects['performed_decisions'].Strings['sha256'];
    LGateParentPlan := LJob.Objects['results'].Strings['plan_sha256'];
    LGateControlPerfSha := LGateParentPerfSha;
    LGateControlDecisionSha := LJob.Objects['results'].Objects['decisions'].Strings['sha256'];
    for I := 0 to 5 do
      LGateControlPartSha[I] := LJob.Objects['results'].Arrays['parts'].Objects[I].Strings['wav_sha256'];
  finally
    LJob.Free;
  end;

  { The edit contains only note_length_pct in addition to required fields. }
  LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
    'job_id', 'lf-reperf-gate-edit', 'kind', 'instrumental_reperform',
    'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha,
    'parent_job_id', 'lf-reperf-levels', 'parent_plan_sha256', LGateParentPlan,
    'note_length_pct', TJSONArray.Create([100, 25, 100])]);
  try
    LJob := EnqueueStudioJob(LCatalog, LReq); LJob.Free;
  finally
    LReq.Free;
  end;
  Check(RunStudioWorker(LCatalog, 'lf-reperf-gate-edit', LLibrary),
    '[GATE] Harmony gate retained-score replay completes');
  LJob := ReadStudioJob(LCatalog, 'lf-reperf-gate-edit');
  try
    with LJob.Objects['results'] do
    begin
      Check(Objects['decisions'].Strings['sha256'] = LGateControlDecisionSha,
        '[GATE] Gate edit leaves the logical journal identical to control');
      Check((Get('replay_source_job_id', '') = 'lf-seed-phys') and
        (Get('replay_source_plan_sha256', '') = LPhysPlan),
        '[GATE] Gate edit retains authoritative source job and plan lineage');
      LGateEditPerfSha := Objects['performed_decisions'].Strings['sha256'];
      LGateEditPlan := Strings['plan_sha256'];
      Check(LGateEditPerfSha <> LGateParentPerfSha,
        '[GATE] Gate edit publishes a new performed journal');
      Check(LGateEditPerfSha <> LGateControlPerfSha,
        '[GATE] Gate edit differs from an unlimited replay');
      Check(Objects['note_length_edit'].Arrays['limits_pct'].AsJSON = '[100, 25, 100]',
        '[GATE] Receipt reports exact bass/harmony/lead limits');
      Check(Objects['note_length_edit'].Integers['shortened'] > 0,
        '[GATE] Fixture contains at least one actually shortened held attack');
      Check(Objects['note_length_edit'].Strings['parent_sha256'] = LGateParentPerfSha,
        '[GATE] Receipt identifies the parent performed journal');
      Check(Objects['note_length_edit'].Integers['peak_cells'] > 0,
        '[GATE] Receipt reports bounded peak cells');
      for I := 0 to 5 do LGateEditPartSha[I] := Arrays['parts'].Objects[I].Strings['wav_sha256'];
    end;
  finally
    LJob.Free;
  end;
  Check(LGateEditPartSha[1] <> LGateControlPartSha[1],
    '[GATE] Shortened harmony changes harmony PCM');
  for I := 0 to 5 do
    if I <> 1 then
      Check(LGateEditPartSha[I] = LGateControlPartSha[I],
        Format('[GATE] Gate edit leaves stem %d bit-identical', [I]));
  LXRay := ReadStudioJobXRay(LCatalog, 'lf-reperf-gate-edit');
  try
    Check(LXRay.Get('can_limit_note_length', False),
      '[GATE] X-Ray advertises note-length editing for the performed journal');
    Check(LXRay.Objects['note_length_edit'].Integers['shortened'] > 0,
      '[GATE] X-Ray exposes the applied note-length receipt');
    LPartsArr := LXRay.Objects['score'].Arrays['performed'];
    LBars := LXRay.Objects['score'].Arrays['bar_frames'];
    LMusicFrames := LBars.Int64s[LBars.Count - 1];
    LGateReleaseVisible := False;
    for I := 0 to LPartsArr.Count - 1 do
    begin
      LEntry := LPartsArr.Objects[I];
      if not (LEntry.Find('notes') is TJSONArray) then Continue;
      for J := 0 to LEntry.Arrays['notes'].Count - 1 do
      begin
        LItem := LEntry.Arrays['notes'].Objects[J];
        if (LItem.Get('role', -1) = 1) and LItem.Get('attack', False) and
           (LItem.Get('release_frame', Int64(0)) > LEntry.Get('start_frame', Int64(0))) and
           (LItem.Get('release_frame', Int64(0)) < LMusicFrames) then
          LGateReleaseVisible := True;
      end;
    end;
    Check(LGateReleaseVisible,
      '[GATE] An edited harmony attack exposes an absolute release inside the music clock');
  finally
    LXRay.Free;
  end;

  { A child with no new limit must inherit and replay the edited performance. }
  LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
    'job_id', 'lf-reperf-gate-child', 'kind', 'instrumental_reperform',
    'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha,
    'parent_job_id', 'lf-reperf-gate-edit', 'parent_plan_sha256', LGateEditPlan,
    'variant_label', 'Gate inheritance check']);
  try
    LJob := EnqueueStudioJob(LCatalog, LReq); LJob.Free;
  finally
    LReq.Free;
  end;
  Check(RunStudioWorker(LCatalog, 'lf-reperf-gate-child', LLibrary),
    '[GATE] Unlimited grandchild replays edited performance');
  LJob := ReadStudioJob(LCatalog, 'lf-reperf-gate-child');
  try
    LGateChildPlan := LJob.Objects['results'].Strings['plan_sha256'];
    Check(LJob.Objects['results'].Objects['performed_decisions'].Strings['sha256'] = LGateEditPerfSha,
      '[GATE] Grandchild retains edited performed journal without applying a new gate');
    for I := 0 to 5 do
      Check(LJob.Objects['results'].Arrays['parts'].Objects[I].Strings['wav_sha256'] = LGateEditPartSha[I],
        Format('[GATE] Grandchild replays edited stem %d bit-identically', [I]));
  finally
    LJob.Free;
  end;

  { Restore only the edited harmony onto the same unshortened control.
    Both nominal journals are identical. Only the performed release differs. }
  LRev := TJSONObject.Create(['source_job_id', 'lf-reperf-gate-edit',
    'mode', 'part_to_rev', 'start_frame', 0, 'end_frame', LMusicFrames,
    'parts', MakePartsArray(False, True, False, False, False, False)]);
  LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
    'job_id', 'lf-revert-gate', 'kind', 'instrumental_regenerate',
    'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha,
    'parent_job_id', 'lf-reperf-levels', 'parent_plan_sha256', LGateParentPlan,
    'revert_edit', LRev, 'variant_label', 'Restore performed harmony']);
  try
    LJob := EnqueueStudioJob(LCatalog, LReq); LJob.Free;
  finally
    LReq.Free;
  end;
  Check(RunStudioWorker(LCatalog, 'lf-revert-gate', LLibrary),
    '[GATE] Restore from a previously edited performance');
  LJob := ReadStudioJob(LCatalog, 'lf-revert-gate');
  try
    LEntry := LJob.Objects['results'];
    Check(LEntry.Get('notes_changed', False),
      '[GATE] A change to release alone counts as a performed edit');
    for I := 0 to 5 do
      Check(LEntry.Arrays['parts'].Objects[I].Strings['wav_sha256'] = LGateEditPartSha[I],
        Format('[GATE] Restoring harmony recovers the exact performance of stem %d', [I]));
  finally
    LJob.Free;
  end;

  { Physical identity is the set of players that actually rendered, not the
    selected recipe. It must survive both regeneration and an edited replay. }
  LJob := ReadStudioJob(LCatalog, 'lf-seed-phys');
  try
    LMeta := TJSONObject(LJob.Objects['results'].Clone);
  finally
    LJob.Free;
  end;
  LJob := ReadStudioJob(LCatalog, 'lf-reperf-levels');
  try
    LRev := TJSONObject(LJob.Objects['results'].Clone);
  finally
    LJob.Free;
  end;
  try
    CheckPlayedIdentityParity(LMeta, LRev, '[PLAYER] Generation to first reperform', False);
  finally
    LMeta.Free; LRev.Free;
  end;
  LJob := ReadStudioJob(LCatalog, 'lf-reperf-levels');
  try
    LMeta := TJSONObject(LJob.Objects['results'].Clone);
  finally
    LJob.Free;
  end;
  LJob := ReadStudioJob(LCatalog, 'lf-reperf-gate-child');
  try
    LRev := TJSONObject(LJob.Objects['results'].Clone);
  finally
    LJob.Free;
  end;
  try
    CheckPlayedIdentityParity(LMeta, LRev, '[PLAYER] Gate control to grandchild', True);
  finally
    LMeta.Free; LRev.Free;
  end;

  LGateRejected := False;
  LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
    'job_id', 'lf-reperf-gate-bad', 'kind', 'instrumental_reperform',
    'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha,
    'parent_job_id', 'lf-reperf-gate-child',
    'parent_plan_sha256', LGateChildPlan,
    'note_length_pct', TJSONArray.Create([100, 24, 100])]);
  try
    try
      LJob := EnqueueStudioJob(LCatalog, LReq); LJob.Free;
    except
      on E: EAudio do LGateRejected := True;
    end;
  finally
    LReq.Free;
  end;
  Check(LGateRejected, '[GATE] Out-of-range note_length_pct is rejected before worker execution');

  { This fixture resolves to the same nominal lead. Earlier regeneration
    erased its three performed picks and falsely reported an edit. }
  LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
    'job_id', 'lf-regen-phys-identity', 'kind', 'instrumental_regenerate',
    'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha,
    'parent_job_id', 'lf-reperf-gate-child', 'parent_plan_sha256', LGateChildPlan,
    'note_edit', TJSONObject.Create(['start_frame', Int64(0), 'end_frame', Int64(96000),
      'parts', MakePartsArray(False, False, True, False, False, False),
      'harmony', False, 'rhythm', False, 'seed', Int64(9917)]),
    'variant_label', 'Physical identity regenerate check']);
  try
    LJob := EnqueueStudioJob(LCatalog, LReq); LJob.Free;
  finally
    LReq.Free;
  end;
  Check(RunStudioWorker(LCatalog, 'lf-regen-phys-identity', LLibrary),
    '[PLAYER] Lead-only regenerate completes through the worker');
  LJob := ReadStudioJob(LCatalog, 'lf-reperf-gate-child');
  try
    LMeta := LJob.Objects['results'];
    LEntry := ReadStudioJob(LCatalog, 'lf-regen-phys-identity');
    try
      LRev := LEntry.Objects['results'];
      CheckPlayedIdentityParity(LMeta, LRev, '[PLAYER] Replay to regenerate', True, 'lead');
      Check((LMeta.Get('lead_pick_clock', '') = LeadPickFrameClock) and
        (LRev.Get('lead_pick_clock', '') = LeadPickFrameClock),
        'Lead-only regeneration keeps the original pick clock through replay');
      Check(LMeta.Objects['decisions'].Strings['sha256'] =
        LRev.Objects['decisions'].Strings['sha256'], '[PLAYER] WFC repeated the original score');
      Check(LMeta.Objects['performed_decisions'].Strings['sha256'] =
        LRev.Objects['performed_decisions'].Strings['sha256'],
        '[PLAYER] Repeating the score retains the exact played journal');
      Check(not LRev.Get('notes_changed', True) and
        (LRev.Objects['edit_report'].Get('lead_mapping', '') = 'played_attacks') and
        (LRev.Objects['edit_report'].Get('repitched_cells', -1) = 0),
        '[PLAYER] A repeated choice is reported without inventing a change');
      for I := 0 to 5 do
        Check(LMeta.Arrays['parts'].Objects[I].Strings['wav_sha256'] =
          LRev.Arrays['parts'].Objects[I].Strings['wav_sha256'],
          Format('[PLAYER] Repeated choice keeps part %d', [I]));
      Check(LMeta.Arrays['outputs'].Objects[0].Strings['wav_sha256'] =
        LRev.Arrays['outputs'].Objects[0].Strings['wav_sha256'], '[PLAYER] Repeated choice keeps the mix');
      Check(LMeta.Objects['output_resources'].Int64s['music_frames'] =
        LRev.Objects['output_resources'].Int64s['music_frames'],
        '[PLAYER] Regenerate inherits the music clock');
      Check(LMeta.Objects['output_resources'].Int64s['frame_count'] =
        LRev.Objects['output_resources'].Int64s['frame_count'],
        '[PLAYER] Regenerate inherits the release clock');
    finally
      LEntry.Free;
    end;
  finally
    LJob.Free;
  end;

  { === 3b. [LIB-03]/[LIB-09] Exact 600s (28,800,000f, 300 bars, 2400 cells > 2048) blame_spans,
            past-2048 splice/history, 24h Int64 DecodeStudioPassageEdit & legacy 64-bar fallback === }
  WriteLn('--- 3b. [LIB-03]/[LIB-09] Exact 600s (2400 cells, 300 bars) blame_spans, past-2048 splice & legacy 64-bar fallback ---');
  { Verify DecodeStudioPassageEdit handles 600s AND 24-hour (>High(Integer)) Int64 frames
    with compact 6-field MCP payload (no tonic, no controls) AND compact MCP controls }
  LEdit := TJSONObject.Create;
  try
    LEdit.Add('start_frame', Int64(2500000000));
    LEdit.Add('end_frame', Int64(2600000000));
    LEdit.Add('parts', MakePartsArray(False, False, True, False, False, False));
    LEdit.Add('harmony', False);
    LEdit.Add('rhythm', False);
    LEdit.Add('seed', Int64(1234));
    LPassEdit := DecodeStudioPassageEdit(LEdit, Int64(24) * 3600 * 48000);
    Check((LPassEdit.StartFrame = Int64(2500000000)) and (LPassEdit.EndFrame = Int64(2600000000)) and
      (LPassEdit.Tonic = 0) and (Length(LPassEdit.Controls) = 3),
      '[LIB-09] DecodeStudioPassageEdit accepts >High(Integer) Int64 frames & 6-field MCP payload');
  finally
    LEdit.Free;
  end;

  { Build exact 600.000s (28,800,000 frames @ 48 kHz = 2400 cells x 12000 frames = 300 bars @ 120 BPM)
    root job (lf-600s-v0) + spliced inpaint child (lf-600s-v1) touching Lead at Bars 260..265 (cells 2080..2127 > 2048!) }
  LWriter0 := TStudioDecisionWriter.Create(LCatalog, 'lf-600s-v0');
  LWriterOv := TStudioDecisionWriter.Create(LCatalog, 'lf-600s-ov');
  LPerformance := TStudioDecisionWriter.Create(LCatalog, 'lf-600s-v0', '.perf');
  SetLength(LPrev0, 6);
  SetLength(LPrevOv, 6);
  for LP := 0 to 5 do
  begin
    LPrev0[LP].Action := caRest; LPrev0[LP].Tones := nil;
    LPrevOv[LP].Action := caRest; LPrevOv[LP].Tones := nil;
  end;
  try
    for LChunkIdx := 0 to 149 do { 150 chunks x 16 cells = 2400 cells }
    begin
      LChunk := Default(TMusicDecisionChunk);
      LChunk.Version := MusicDecisionVersion;
      LChunk.FirstCell := LChunkIdx * 16;
      LChunk.StartFrame := Int64(LChunkIdx) * 16 * 12000;
      LChunk.Previous := CopyChordFrame(LPrev0);
      SetLength(LChunk.Cells, 16);
      for LCellIdx := 0 to 15 do
      begin
        LChunk.Cells[LCellIdx].FrameCount := 12000; { 0.25s = 8th note @ 120 BPM }
        SetLength(LChunk.Cells[LCellIdx].Parts, 6);
        for LP := 0 to 5 do
        begin
          LChunk.Cells[LCellIdx].Parts[LP].Action := caRest;
          LChunk.Cells[LCellIdx].Parts[LP].Tones := nil;
        end;
        { Bass steady attack/hold with velocity 92 on v0 }
        if (LCellIdx mod 2) = 0 then
          LChunk.Cells[LCellIdx].Parts[0].Action := caAttack
        else
          LChunk.Cells[LCellIdx].Parts[0].Action := caHold;
        SetLength(LChunk.Cells[LCellIdx].Parts[0].Tones, 1);
        LChunk.Cells[LCellIdx].Parts[0].Tones[0].Pitch := 40;
        LChunk.Cells[LCellIdx].Parts[0].Tones[0].Velocity := 92;
        { Lead pitch 64 on v0 }
        LChunk.Cells[LCellIdx].Parts[2].Action := caAttack;
        SetLength(LChunk.Cells[LCellIdx].Parts[2].Tones, 1);
        LChunk.Cells[LCellIdx].Parts[2].Tones[0].Pitch := 64;
        LChunk.Cells[LCellIdx].Parts[2].Tones[0].Velocity := 100;
      end;
      LWriter0.Append(LChunk);
      LPrev0 := CopyChordFrame(LChunk.Cells[15].Parts);

      { The performed track alone requests joins. Two fall beyond the preview. }
      if LChunkIdx in [0, 32, 149] then
      begin
        LPerfChunk := CopyMusicDecisionChunk(LChunk);
        if LChunkIdx = 149 then LPerfChunk.Version := MusicDecisionTimingVersion
        else if LChunkIdx = 32 then LPerfChunk.Version := MusicDecisionHeldToneVersion
        else LPerfChunk.Version := MusicDecisionPitchVersion;
        for LCellIdx := 0 to High(LPerfChunk.Cells) do
          with LPerfChunk.Cells[LCellIdx] do
          begin
            SetLength(Expression, 6);
            for LP := 0 to 5 do Expression[LP] := DefaultMusicalExpression;
            SetLength(Gates, 6);
            Gates[2].JoinPrevious := LCellIdx = 1;
            if (LChunkIdx = 32) and (LCellIdx = 8) then
            begin
              Parts[2].Action := caHold;
              Gates[2].ToneHz[1] := 730;
            end;
            if LCellIdx = 1 then
            begin
              if LChunkIdx = 149 then Gates[2].Timing.DelayFrames := 692;
              Gates[2].ToneHz[2] := 475;
              Gates[2].PitchCents[0] := -20;
              Gates[2].PitchCents[3] := 20;
            end;
            if (LChunkIdx = 149) and (LCellIdx = 6) then
            begin
              SetLength(Parts[2].Tones, 2);
              Parts[2].Tones[1].Pitch := 71;
              Parts[2].Tones[1].Velocity := 107;
            end;
            if LCellIdx in [2, 3, 4, 12, 13] then
            begin
              if LCellIdx in [2, 12] then Parts[1].Action := caAttack
              else Parts[1].Action := caHold;
              SetLength(Parts[1].Tones, 1);
              Parts[1].Tones[0].Pitch := 52;
              Parts[1].Tones[0].Velocity := 80;
            end;
            if LCellIdx in [0, 7, 10] then
            begin
              Parts[4].Action := caAttack;
              SetLength(Parts[4].Tones, 1);
              Parts[4].Tones[0].Pitch := 38;
              Parts[4].Tones[0].Velocity := 103;
            end;
          end;
        LPerformance.Append(LPerfChunk);
      end
      else
        LPerformance.Append(LChunk);

      { Overlay changes Lead to pitch 67 (and different bass velocity 104 to prove velocity-hold seam fix!) }
      LChunk.Previous := CopyChordFrame(LPrevOv);
      for LCellIdx := 0 to 15 do
      begin
        LChunk.Cells[LCellIdx].Parts[0].Tones[0].Velocity := 104;
        LChunk.Cells[LCellIdx].Parts[2].Tones[0].Pitch := 67;
      end;
      LWriterOv.Append(LChunk);
      LPrevOv := CopyChordFrame(LChunk.Cells[15].Parts);
    end;
    LRec0 := LWriter0.Finish(2400, Int64(28800000));
    LRec1 := LWriterOv.Finish(2400, Int64(28800000));
    LPerformed := LPerformance.Finish(2400, Int64(28800000));
  finally
    LPerformance.Free;
    LWriterOv.Free;
    LWriter0.Free;
  end;

  LBaseStream := OpenStudioDecisionJournal(LCatalog, LRec0);
  LOverStream := OpenStudioDecisionJournal(LCatalog, LRec1);
  try
    for LP := 0 to 5 do LSpliceParts[LP] := (LP = 2); { Lead only }
    FreeAndNil(LRec1);
    { Splice Bars 260..265 (cells 2080..2127 = frames 24,960,000..25,536,000, strictly PAST cell 2048!) }
    LRec1 := SpliceStudioDecisionJournal(LCatalog, 'lf-600s-v1', '',
      LBaseStream, LOverStream, LSpliceParts, Int64(2080) * 12000, Int64(2128) * 12000,
      False, False, LSpliceChg, LSpliceS, LSpliceE);
    Check(LSpliceChg = 48, Format('[LIB-09] 600s splice changed exact 48 cells past 2048 (got %d)', [LSpliceChg]));
  finally
    LOverStream.Free;
    LBaseStream.Free;
  end;

  { Persist legacy 64-bar Chapter-0-only 600s job (lf-600s-v0) + child inpaint (lf-600s-v1) }
  LTruncArr := TJSONArray.Create;
  for I := 0 to 63 do
    LTruncArr.Add(TJSONObject.Create(['bar', I, 'arc', 'arc_pulse', 'texture', 'tex_full', 'feel', 'feel_steady', 'fx', 'fx_clean']));
  LProd600 := TJSONObject.Create(['enabled', True, 'solved', True, 'bar_count', 64, 'bars', LTruncArr]);

  LReq0 := TJSONObject.Create(['format', StudioJobWriteFormat, 'job_id', 'lf-600s-v0',
    'kind', 'instrumental_style', 'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha, 'duration_ms', Int64(600000)]);
  LReq0.Add('request_sha256', StudioTextHash(LReq0.AsJSON));
  LEv0 := TJSONObject.Create(['format', StudioJobFormat, 'job_id', 'lf-600s-v0',
    'kind', 'instrumental_style', 'status', 'completed', 'stage', 'done',
    'done', Int64(1), 'total', Int64(1), 'cancel_requested', False,
    'event_revision', 1, 'request_sha256', LReq0.Strings['request_sha256'],
    'project_id', 'longform-proj',
    'results', TJSONObject.Create([
      'plan_sha256', StringOfChar('a', 64),
      'decisions', LRec0.Clone, 'performed_decisions', LPerformed.Clone,
      'outputs', TJSONArray.Create([TJSONObject.Create(['sample_rate', 48000,
        'frame_count', Int64(28800000)])]),
      'settings', TJSONObject.Create(['tempo_bpm', 120, 'tonic', 0,
        'instruments', TJSONArray.Create(['picked-rock-bass', 'fuzz-guitar', 'clean-guitar']),
        'levels', TJSONArray.Create([90, 80, 85, 85, 80, 70])]),
      'production_graph', LProd600.Clone])]);

  { The last phrase lies beyond the preview. The second example has
    three comparable attacks. Its last pitch is an octave higher. }
  LEv0.Objects['results'].Add('phrase_graph', TJSONObject.Create(['phrases',
    TJSONArray.Create([TJSONObject.Create(['phrase', 0, 'start_bar', 0, 'end_bar', 1, 'plays_hook', True]),
      TJSONObject.Create(['phrase', 1, 'start_bar', 294, 'end_bar', 295,
        'motif_slot', 0, 'theme_line', TJSONObject.Create(['example_index', 1])])])]));
  LEv0.Objects['results'].Add('learned_style', TJSONObject.Create(['motif_bank',
    TJSONObject.Create(['motifs', TJSONArray.Create([TJSONObject.Create(['examples',
      TJSONArray.Create([TJSONObject.Create, TJSONObject.Create(['lead_attacks',
        TJSONArray.Create([52, -1, 52, -1, -1, -1, -1, -1,
          -1, -1, -1, -1, -1, -1, -1, 64])])])])])])]));

  AddReturnExamples(LEv0.Objects['results']);
  LReq1 := TJSONObject.Create(['format', StudioJobWriteFormat, 'job_id', 'lf-600s-v1',
    'kind', 'instrumental_regenerate', 'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha, 'parent_job_id', 'lf-600s-v0',
    'variant_label', 'Bars 260-265 Lead']);
  LReq1.Add('request_sha256', StudioTextHash(LReq1.AsJSON));
  LEv1 := TJSONObject.Create(['format', StudioJobFormat, 'job_id', 'lf-600s-v1',
    'kind', 'instrumental_regenerate', 'status', 'completed', 'stage', 'done',
    'done', Int64(1), 'total', Int64(1), 'cancel_requested', False,
    'event_revision', 1, 'request_sha256', LReq1.Strings['request_sha256'],
    'project_id', 'longform-proj',
    'results', TJSONObject.Create([
      'plan_sha256', StringOfChar('b', 64),
      'parent_job_id', 'lf-600s-v0',
      'decisions', LRec1.Clone,
      'outputs', TJSONArray.Create([TJSONObject.Create(['sample_rate', 48000])]),
      'settings', TJSONObject.Create(['tempo_bpm', 120, 'tonic', 0,
        'instruments', TJSONArray.Create(['picked-rock-bass', 'fuzz-guitar', 'clean-guitar']),
        'levels', TJSONArray.Create([90, 80, 85, 85, 80, 70])]),
      'production_graph', LProd600.Clone,
      'inpaint_op', TJSONObject.Create([
        'op_kind', 'inpaint', 'label', 'Bars 260-265 Lead',
        'start_frame', Int64(2080) * 12000, 'end_frame', Int64(2128) * 12000,
        'start_bar', 260, 'end_bar', 265, 'seed', Int64(7777),
        'harmony', False, 'rhythm', False,
        'parts', MakePartsArray(False, False, True, False, False, False)])])]);
  try
    WriteStudioJSONNew(StudioJobDirectory(LCatalog, 'lf-600s-v0') + PathDelim + 'request.json', LReq0);
    WriteStudioJSONNew(StudioJobDirectory(LCatalog, 'lf-600s-v0') + PathDelim + '00000001.event.json', LEv0);
    WriteStudioJSONNew(StudioJobDirectory(LCatalog, 'lf-600s-v1') + PathDelim + 'request.json', LReq1);
    WriteStudioJSONNew(StudioJobDirectory(LCatalog, 'lf-600s-v1') + PathDelim + '00000001.event.json', LEv1);
  finally
    LEv1.Free; LReq1.Free; LEv0.Free; LReq0.Free; LProd600.Free; LRec1.Free; LRec0.Free;
    LPerformed.Free;
  end;

  LXRay := ReadStudioJobXRay(LCatalog, 'lf-600s-v0');
  try
    with LXRay.Objects['phrase_graph'].Arrays['phrases'] do
    begin
      Check(Objects[0].Objects['hook_comparison'].Objects['ending'].Arrays['reference'].Integers[0] = 60,
        'Original ending uses its own source offset');
      Check(Objects[0].Objects['hook_comparison'].Objects['ending'].Find('strike_groups') = nil,
        'Original ending does not inherit the variation subdivisions');
      Check((Objects[1].Find('hook_comparison') = nil) and (Objects[2].Find('hook_comparison') = nil),
        'A regular theme or stale source must have no hook comparison');
      with Objects[3].Objects['hook_comparison'] do
      begin
        Check((Arrays['planned_steps'].Count = 15) and (Arrays['played_steps'].Count = 16) and
          (Arrays['played_steps'].Integers[6] = 6) and (Objects['head'].Arrays['performed'].Integers[6] = -1),
          'Double stop has timing but no single lead pitch');
        with Objects['ending'] do
          Check((Integers['source_start_step'] = 2) and (Integers['first_frame'] = 48000) and
            (Arrays['reference'].Integers[0] = 65) and (Arrays['reference'].Integers[1] = 58) and
            (Arrays['performed'].Integers[0] = 64) and (Arrays['performed'].Integers[1] = 64) and
            (Integers['shared_steps'] = 2) and (Integers['matching_intervals'] = 0),
            'Changed ending uses measured alternative and actual pitches beyond the preview');
        Check(Objects['ending'].Integers['compared_intervals'] = 1,
          'One pair of adjacent pitched steps can be compared');
        with Objects['ending'].Arrays['strike_groups'].Objects[0] do
          Check((Integers['step'] = 15) and (Arrays['reference'].Count = 2) and
            (Arrays['reference'].Integers[0] = 58) and (Arrays['reference'].Integers[1] = 51) and
            (Arrays['performed'].Count = 1) and (Arrays['performed'].Integers[0] = 64),
            'A missing second strike retains the donor delta without inventing a performance');
        Check(Objects['head'].Integers['compared_intervals'] = 0,
          'Added attacks break adjacency between the matched steps');
      end;
    end;
    Check((LXRay.Find('take_seed') = nil) and (LXRay.Find('player_settings') = nil) and
      (LXRay.Find('lead_pick_clock') = nil),
      'Legacy fallback values are not recorded choices');
    with LXRay.Objects['score'] do
    begin
      Check((Arrays['theme_pitches'].Count = 2) and Arrays['theme_pitches'].Nulls[0],
        'Missing theme must have no pitch comparison');
      with Arrays['theme_pitches'].Objects[1] do
        Check((Integers['anchor_step'] = 0) and (Integers['shared_steps'] = 3) and
          (Integers['matching_intervals'] = 1) and (Arrays['reference'].Integers[0] = 52) and
          (Arrays['performed'].Integers[15] = 64), 'Signed theme intervals beyond the preview');
      Check((Arrays['lead_by_bar'].Objects[0].Arrays['entries'].Count = 8) and
        (Arrays['lead_by_bar'].Objects[0].Arrays['entries'].Arrays[0].Int64s[0] = 0) and
        (Arrays['lead_by_bar'].Objects[298].Arrays['entries'].Arrays[1].Int64s[0] = 2385 * 12000 + 692) and
        (Arrays['lead_by_bar'].Objects[298].Arrays['entries'].Arrays[1].Integers[1] = 100) and
        (Arrays['lead_by_bar'].Objects[299].Arrays['entries'].Arrays[7].Int64s[0] = 2399 * 12000),
        'Lead timing lost its frame clock or stopped at the preview');
      with Arrays['lead_by_bar'].Objects[298] do
        Check((Arrays['pitches'].Count = 8) and (Arrays['pitches'].Arrays[5].Count = 1) and
          (Arrays['pitches'].Arrays[6].Count = 2) and (Arrays['pitches'].Arrays[6].Integers[0] = 64) and
          (Arrays['pitches'].Arrays[6].Integers[1] = 71) and (Arrays['entries'].Arrays[6].Integers[1] = 107),
          'Double stop needs both played notes at one attack and the louder velocity');
      Check((Arrays['lead_by_bar'].Objects[298].Objects['pitch_cents'].Arrays['1'].Integers[0] = -20) and
        (Arrays['lead_by_bar'].Objects[1].Find('pitch_cents') = nil) and
        (Arrays['performed'].Objects[1].Arrays['notes'].Objects[1].Arrays['pitch_cents'].Integers[3] = 20),
        'Pitch motion lost its attack or stopped at the preview');
      Check((Arrays['lead_by_bar'].Objects[298].Objects['tone_hz'].Arrays['1'].Integers[2] = 475) and
        (Arrays['lead_by_bar'].Objects[298].Objects['tone_hz'].Arrays['1'].Integers[1] = 0) and
        (Arrays['lead_by_bar'].Objects[1].Find('tone_hz') = nil),
        'Sparse per-attack tone evidence lost a missing third or stopped at the preview');
      Check((Arrays['lead_by_bar'].Objects[298].Integers['tone_attacks'] = 1) and
        (Arrays['lead_by_bar'].Objects[1].Integers['tone_attacks'] = 0) and
        (Arrays['performed'].Objects[1].Arrays['notes'].Objects[1].Arrays['tone_hz'].Integers[2] = 475),
        'Tone measurements retained at the attack across the whole journal');
      Check((Arrays['lead_by_bar'].Objects[64].Objects['held_tone_hz'].Arrays['7'].Arrays[0].Int64s[0] = 520 * 12000) and
        (Arrays['lead_by_bar'].Objects[64].Objects['held_tone_hz'].Arrays['7'].Arrays[0].Integers[2] = 730) and
        (Arrays['lead_by_bar'].Objects[65].Integers['attacks'] = 7) and
        (Arrays['lead_by_bar'].Objects[65].Find('held_tone_hz') = nil),
        'A held tone belongs to the previous bar without a new attack');
      Check((Arrays['lead_by_bar'].Count = 300) and
        (Arrays['lead_by_bar'].Objects[0].Integers['attacks'] = 8) and
        (Arrays['lead_by_bar'].Objects[0].Integers['join_requests'] = 1) and
        (Arrays['lead_by_bar'].Objects[1].Integers['join_requests'] = 0) and
        (Arrays['lead_by_bar'].Objects[64].Integers['join_requests'] = 1) and
        (Arrays['lead_by_bar'].Objects[298].Integers['join_requests'] = 1) and
        (Arrays['lead_by_bar'].Objects[299].Integers['attacks'] = 8),
        'Lead attacks and join requests use the full performance clock');
      Check((Arrays['performed'].Count = 512) and (Integers['performed_count'] = 2400) and
        (Integers['lead_join_requests'] = 3), 'Join requests cover the entire performance');
      Check(Arrays['performed'].Objects[1].Arrays['notes'].Objects[1].Get('join_previous', False)
        and not Arrays['performed'].Objects[0].Arrays['notes'].Objects[1].Get('join_previous', False),
        'Preview marks only the attack that requests a join');
      Check((Arrays['played_chord_releases'].Count = 300) and
        (Arrays['played_chord_releases'].Arrays[0].Integers[4] = 100) and
        Arrays['played_chord_releases'].Nulls[2] and
        (Arrays['played_chord_releases'].Arrays[299].Integers[5] = 100),
        'End-of-step chord release lost its preceding step');
      Check((Arrays['bass_step_masks'].Count = 300) and
        (Arrays['bass_step_masks'].Arrays[0].Integers[0] = 85) and
        (Arrays['bass_step_masks'].Arrays[0].Integers[1] = 170) and
        (Arrays['bass_step_masks'].Arrays[299].Integers[0] = 85) and
        (Arrays['bass_step_masks'].Arrays[299].Integers[1] = 170),
        'Bass attacks and ties follow the performance through the final bar');
      Check((Arrays['chord_step_masks'].Count = 300) and
        (Arrays['chord_step_masks'].Arrays[0].Integers[0] = 4) and
        (Arrays['chord_step_masks'].Arrays[0].Integers[1] = 24) and
        (Arrays['chord_step_masks'].Arrays[2].Integers[0] = 0) and
        (Arrays['chord_step_masks'].Arrays[299].Integers[0] = 16) and
        (Arrays['chord_step_masks'].Arrays[299].Integers[1] = 32),
        'Chord attacks or ties lost the performed clock beyond the preview');
      Check((Arrays['drum_step_masks'].Count = 300) and
        (Arrays['drum_step_masks'].Arrays[0].Integers[1] = 129) and
        (Arrays['drum_step_masks'].Arrays[2].Integers[1] = 0) and
        (Arrays['drum_step_masks'].Arrays[64].Integers[1] = 129) and
        (Arrays['drum_step_masks'].Arrays[299].Integers[1] = 4) and
        (Arrays['drum_step_masks'].Arrays[299].Integers[2] = 0),
        'Drum steps use the full performance clock, including the last bar');
    end;
  finally
    LXRay.Free;
  end;

  CheckDelayedToneCue(LCatalog);
  LHist := BuildStudioInpaintHistory(LCatalog, 'lf-600s-v1');
  try
    Check(LHist.Integers['bar_count'] = 300,
      Format('[LIB-03] 600s legacy 64-bar track MUST compute true 300 musical bars (got %d)', [LHist.Integers['bar_count']]));
    Check(Abs((LHist.Arrays['bars'].Objects[0].Floats['end_sec'] -
               LHist.Arrays['bars'].Objects[0].Floats['start_sec']) - 2.0) < 0.01,
      '[LIB-03] 600s bar duration must be 2.0s @ 120 BPM (NOT 9.375s coarse macro-bar!)');
    Check(LHist.Integers['total_cells'] = 2400, '[LIB-03] 600s total_cells = 2400');
    Check(LHist.Integers['preview_cells'] = 2048, '[LIB-03] 600s preview_cells stays bounded at 2048');
    LSpans := LHist.Arrays['parts'].Objects[0].Arrays['blame_spans'];
    LLastSpan := LSpans.Objects[LSpans.Count - 1];
    Check((LSpans.Count = 1) and (LLastSpan.Integers['end_cell'] = 2399) and
      (LLastSpan.Int64s['end_frame'] = Int64(28800000)) and
      (Abs(LLastSpan.Floats['end_sec'] - 600.0) < 0.01) and
      (LLastSpan.Integers['end_bar'] = 299),
      Format('[LIB-03] 600s Bass blame_spans must span 0..2399 / 600.0s / bar 299 (got cell=%d sec=%.2f bar=%d)',
        [LLastSpan.Integers['end_cell'], LLastSpan.Floats['end_sec'], LLastSpan.Integers['end_bar']]));
    LSpans := LHist.Arrays['parts'].Objects[2].Arrays['blame_spans'];
    Check(LSpans.Count = 3,
      Format('[LIB-03] 600s Lead blame_spans must have 3 spans [v0, v1(bars 260-265), v0] (got %d)', [LSpans.Count]));
    Check((LSpans.Objects[1].Integers['rev_index'] = 1) and
      (LSpans.Objects[1].Integers['start_cell'] = 2080) and
      (LSpans.Objects[1].Integers['end_cell'] = 2127) and
      (LSpans.Objects[1].Integers['start_bar'] = 260) and
      (LSpans.Objects[1].Integers['end_bar'] = 265),
      '[LIB-03] 600s Lead blame_spans accurately attributes Bars 260-265 (cells 2080..2127 > 2048) to v1!');
    Check((LSpans.Objects[2].Integers['end_cell'] = 2399) and (LSpans.Objects[2].Integers['end_bar'] = 299),
      '[LIB-03] 600s Lead final span reaches end_cell=2399, end_bar=299');
    WriteLn('  [LIB-03] Exact 600s OK: bars=300 (2.0s/bar) total_cells=2400 blame_end_cell=2399 end_sec=600.0 end_bar=299 v1_span=2080..2127');
  finally
    LHist.Free;
  end;

  { === 4. Fast multi-chapter (>64 bars -> 72 bars, 2 chapters!) saved-style track + inpaint + revert === }
  WriteLn('--- 4. [LIB-03]/[LIB-09] Multi-chapter 72-bar (2 chapters) saved-style track + inpaint + revert ---');
  { Learn a lightweight dry-synth style from the same playlist so 2-chapter streaming &
    3 inpaint/revert replays run quickly even under Win64 -gh heaptrc! }
  LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
    'job_id', 'lf-seed-fast', 'kind', 'instrumental_generate',
    'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha,
    'duration_ms', Int64(10000),
    'seeds', TJSONArray.Create([708]),
    'instrumental', TJSONObject.Create([
      'tempo_bpm', 120, 'tonic', 4, 'cells', 40,
      'instruments', TJSONArray.Create(['saw', 'triangle', 'square']),
      'levels', TJSONArray.Create([90, 80, 85, 85, 80, 70])])]);
  try
    LJob := EnqueueStudioJob(LCatalog, LReq);
    LJob.Free;
  finally
    LReq.Free;
  end;
  Check(RunStudioWorker(LCatalog, 'lf-seed-fast', LLibrary), 'Fast seed style job completes');

  LStyleWrite := TJSONObject.Create(['format', 'pythian.studio.style.write.v1',
    'job_id', 'lf-seed-fast', 'name', 'LongForm Fast Style']);
  try
    LStyleRec := SaveStudioStyle(LCatalog, LStyleWrite);
    try
      LStyleId := LStyleRec.Strings['id'];
      Check(LStyleId <> '', 'Saved style id returned');
    finally
      LStyleRec.Free;
    end;
  finally
    LStyleWrite.Free;
  end;

  LJob := ReadStudioJob(LCatalog, 'lf-seed-fast');
  try
    I := LJob.Objects['results'].Objects['settings'].Get('tempo_bpm', 120);
  finally
    LJob.Free;
  end;
  { Compute exact duration_ms for 72 bars (2 chapters: Chapter 0 bars 0..63, Chapter 1 bars 64..71!) }
  LStartF := Round(72.0 * (240000.0 / ToFloat64(Max(60, I))));
  if LStartF > 600000 then LStartF := 600000;
  WriteLn('  Generating multi-chapter instrumental_style: tempo=', I, ' BPM, duration_ms=', LStartF);

  LMg := TJSONObject.Create;
  LMg.Add('physical_strings', False);
  LMg.Add('orchestration_mode', 'lock_trio');
  LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
    'job_id', 'lf-multichapter', 'kind', 'instrumental_style',
    'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha,
    'style_id', LStyleId,
    'duration_ms', LStartF,
    'seeds', TJSONArray.Create([1337]),
    'multi_graph', LMg]);
  try
    LJob := EnqueueStudioJob(LCatalog, LReq);
    LJob.Free;
  finally
    LReq.Free;
  end;
  Check(RunStudioWorker(LCatalog, 'lf-multichapter', LLibrary),
    '[LIB-03] Multi-chapter streaming instrumental_style job completes');

  LJob := ReadStudioJob(LCatalog, 'lf-multichapter');
  try
    Check(LJob.Strings['status'] = 'completed', 'Multi-chapter status completed');
    LLongPlan := LJob.Objects['results'].Strings['plan_sha256'];
    LMusicFrames := LJob.Objects['results'].Objects['decisions'].Int64s['music_frames'];
    LTotalCells := LJob.Objects['results'].Objects['decisions'].Int64s['cells'];
    Check(LTotalCells > 512,
      Format('[LIB-03] Multi-chapter persisted decision cells (%d) must exceed Chapter 0 (> 512)', [LTotalCells]));
    Check(LJob.Objects['results'].Objects['production_graph'].Integers['chapter_count'] >= 2,
      '[LIB-03] Multi-chapter production_graph stitched >= 2 chapters');
    Check(LJob.Objects['results'].Objects['production_graph'].Arrays['bars'].Count > 64,
      Format('[LIB-03] Stitched production_graph.bars count (%d) must cover all chapters (> 64!)',
        [LJob.Objects['results'].Objects['production_graph'].Arrays['bars'].Count]));
  finally
    LJob.Free;
  end;

  { Verify [LIB-03] BuildStudioInpaintHistory bar scaling & full-track blame_spans! }
  LHist := BuildStudioInpaintHistory(LCatalog, 'lf-multichapter');
  try
    LBarCount := LHist.Integers['bar_count'];
    LBars := LHist.Arrays['bars'];
    Check(LBarCount > 64,
      Format('[LIB-03] inpaint_history bar_count (%d) must reflect true multi-chapter bars (> 64!)', [LBarCount]));
    Check(LBars.Count = LBarCount, '[LIB-03] bars array length matches bar_count');
    Check(LBars.Objects[0].Int64s['start_frame'] = 0, '[LIB-03] bar 0 starts at frame 0');
    Check(LBars.Objects[LBarCount - 1].Int64s['end_frame'] = LMusicFrames,
      '[LIB-03] final bar ends at exact music_frames');
    Check((LBars.Objects[0].Floats['end_sec'] - LBars.Objects[0].Floats['start_sec']) < 4.5,
      '[LIB-03] musical bar duration must be ~2s (never coarse macro-bar!)');

    LPartsArr := LHist.Arrays['parts'];
    for I := 0 to 5 do
    begin
      LSpans := LPartsArr.Objects[I].Arrays['blame_spans'];
      Check(LSpans.Count >= 1, '[LIB-03] part has >= 1 blame_span');
      LFirstSpan := LSpans.Objects[0];
      LLastSpan := LSpans.Objects[LSpans.Count - 1];
      Check(LFirstSpan.Integers['start_cell'] = 0, '[LIB-03] blame_spans starts at cell 0');
      Check(LLastSpan.Integers['end_cell'] = LHist.Integers['total_cells'] - 1,
        Format('[LIB-03] blame_spans end_cell (%d) must reach full total_cells-1 (%d)',
          [LLastSpan.Integers['end_cell'], LHist.Integers['total_cells'] - 1]));
      Check(LLastSpan.Int64s['end_frame'] = LMusicFrames,
        '[LIB-03] blame_spans end_frame must cover exact full music_frames');
      Check(LLastSpan.Integers['end_bar'] = LBarCount - 1,
        Format('[LIB-03] blame_spans end_bar (%d) must reach last bar (%d)',
          [LLastSpan.Integers['end_bar'], LBarCount - 1]));
    end;
    WriteLn('  [LIB-03] OK: multi-chapter history bars=', LBarCount,
      ' total_cells=', LHist.Integers['total_cells'],
      ' blame_end_cell=', LLastSpan.Integers['end_cell'],
      ' blame_end_bar=', LLastSpan.Integers['end_bar']);

    LBarStartObj := LBars.Objects[20];
    LBarEndObj := LBars.Objects[27];
    LStartF := LBarStartObj.Int64s['start_frame'];
    LEndF := LBarEndObj.Int64s['end_frame'];
  finally
    LHist.Free;
  end;

  LV0Lead := ReadPartSignature(LCatalog, 'lf-multichapter', 2);
  LV0Bass := ReadPartSignature(LCatalog, 'lf-multichapter', 0);

  { === 5. [LIB-09] Guided Inpaint v1 with 6-field MCP payload (NO tonic, NO controls!) on Bars 20..27 === }
  WriteLn('--- 5. [LIB-09] Guided Inpaint v1 (compact 6-field MCP note_edit) on Bars 20..27 ---');
  LEdit := TJSONObject.Create;
  LEdit.Add('start_frame', LStartF);
  LEdit.Add('end_frame', LEndF);
  LEdit.Add('parts', MakePartsArray(False, False, True, False, False, False));
  LEdit.Add('harmony', False);
  LEdit.Add('rhythm', False);
  LEdit.Add('seed', Int64(9001));
  LMeta := TJSONObject.Create(['label', 'Bars 20-27 Lead Solo', 'start_bar', 20, 'end_bar', 27, 'mode', 'guided_inpaint']);
  LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
    'job_id', 'lf-inpaint-v1', 'kind', 'instrumental_regenerate',
    'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha,
    'parent_job_id', 'lf-multichapter', 'parent_plan_sha256', LLongPlan,
    'note_edit', LEdit, 'inpaint_meta', LMeta, 'variant_label', 'Bars 20-27 Lead Solo']);
  try
    LJob := EnqueueStudioJob(LCatalog, LReq);
    LJob.Free;
  finally
    LReq.Free;
  end;
  Check(RunStudioWorker(LCatalog, 'lf-inpaint-v1', LLibrary),
    '[LIB-09] Multi-chapter Guided Inpaint v1 (6-field MCP note_edit) completes cleanly');

  LJob := ReadStudioJob(LCatalog, 'lf-inpaint-v1');
  try
    Check(LJob.Strings['status'] = 'completed', '[LIB-09] v1 status completed');
    LV1Plan := LJob.Objects['results'].Strings['plan_sha256'];
  finally
    LJob.Free;
  end;

  LV1Lead := ReadPartSignature(LCatalog, 'lf-inpaint-v1', 2);
  Check(ReadPartSignature(LCatalog, 'lf-inpaint-v1', 0) = LV0Bass,
    '[LIB-09] v1 kept Bass bit-exact across entire multi-chapter track');
  LHist := BuildStudioInpaintHistory(LCatalog, 'lf-inpaint-v1');
  try
    Check(LHist.Integers['inpaint_depth'] = 1, '[LIB-09] v1 depth = 1');
    Check(PartHasBlameRev(LHist, 2, 1), '[LIB-09] v1 Lead blamed to rev 1');
    Check(not PartHasBlameRev(LHist, 0, 1), '[LIB-09] v1 Bass untouched (v0)');
    { Grab late-track bar range PAST cell 2048 for v2! }
    LBarCount := LHist.Integers['bar_count'];
    LBars := LHist.Arrays['bars'];
    LStartF := LBars.Objects[LBarCount - 8].Int64s['start_frame'];
    LEndF := LBars.Objects[LBarCount - 5].Int64s['end_frame'];
  finally
    LHist.Free;
  end;

  { === 6. [LIB-09]/[LIB-03] Guided Inpaint v2 (compact MCP controls) in Chapter 1 on Bass === }
  WriteLn('--- 6. [LIB-09]/[LIB-03] Guided Inpaint v2 (compact controls) in Chapter 1 (Bars 65..68) ---');
  LCtrls := TJSONObject.Create;
  LCtrls.Add('activity_bias', 0);
  LCtrls.Add('parts', TJSONArray.Create([
    TJSONObject.Create(['part', 0, 'min_pitch', 28, 'max_pitch', 64])]));
  LEdit := TJSONObject.Create;
  LEdit.Add('start_frame', LStartF);
  LEdit.Add('end_frame', LEndF);
  LEdit.Add('parts', MakePartsArray(True, False, False, False, False, False));
  LEdit.Add('harmony', False);
  LEdit.Add('rhythm', False);
  LEdit.Add('seed', Int64(4242));
  LEdit.Add('controls', LCtrls);
  LMeta := TJSONObject.Create(['label', 'Late Bass Outro', 'start_bar', LBarCount - 8, 'end_bar', LBarCount - 5, 'mode', 'guided_inpaint']);
  LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
    'job_id', 'lf-inpaint-v2', 'kind', 'instrumental_regenerate',
    'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha,
    'parent_job_id', 'lf-inpaint-v1', 'parent_plan_sha256', LV1Plan,
    'note_edit', LEdit, 'inpaint_meta', LMeta, 'variant_label', 'Late Bass Outro']);
  try
    LJob := EnqueueStudioJob(LCatalog, LReq);
    LJob.Free;
  finally
    LReq.Free;
  end;
  Check(RunStudioWorker(LCatalog, 'lf-inpaint-v2', LLibrary),
    '[LIB-09] Second-generation multi-chapter inpaint in Chapter 1 completes cleanly');

  LJob := ReadStudioJob(LCatalog, 'lf-inpaint-v2');
  try
    Check(LJob.Strings['status'] = 'completed', '[LIB-09] v2 status completed');
    LV2Plan := LJob.Objects['results'].Strings['plan_sha256'];
  finally
    LJob.Free;
  end;

  LV2Bass := ReadPartSignature(LCatalog, 'lf-inpaint-v2', 0);
  Check(ReadPartSignature(LCatalog, 'lf-inpaint-v2', 2) = LV1Lead,
    '[LIB-09] v2 preserved v1 Lead bit-exact');

  LHist := BuildStudioInpaintHistory(LCatalog, 'lf-inpaint-v2');
  try
    Check(LHist.Integers['inpaint_depth'] = 2, '[LIB-09] v2 depth = 2');
    Check(PartHasBlameRev(LHist, 2, 1), '[LIB-03] v2 still blames Lead bars 20-27 to v1');
    Check(PartHasBlameRev(LHist, 0, 2),
      '[LIB-03] Full-track blame_spans captures Bass edit v2 in Chapter 1!');
    { Re-read bars 20..27 frame bounds for surgical revert v3 }
    LBars := LHist.Arrays['bars'];
    LStartF := LBars.Objects[20].Int64s['start_frame'];
    LEndF := LBars.Objects[27].Int64s['end_frame'];
  finally
    LHist.Free;
  end;

  { === 7. [LIB-09] Non-Destructive Surgical Revert v3 on Multi-Chapter Track === }
  WriteLn('--- 7. [LIB-09] Surgical Revert v3 restoring Bars 20-27 Lead while keeping v2 Bass ---');
  LRev := TJSONObject.Create;
  LRev.Add('source_job_id', 'lf-multichapter');
  LRev.Add('reverted_job_id', 'lf-inpaint-v1');
  LRev.Add('mode', 'edit_part');
  LRev.Add('start_frame', LStartF);
  LRev.Add('end_frame', LEndF);
  LRev.Add('parts', MakePartsArray(False, False, True, False, False, False));
  LMeta := TJSONObject.Create(['label', 'Revert Bars 20-27 Lead', 'start_bar', 20, 'end_bar', 27, 'mode', 'edit_part']);
  LReq := TJSONObject.Create(['format', StudioJobWriteFormat,
    'job_id', 'lf-revert-v3', 'kind', 'instrumental_regenerate',
    'project_id', 'longform-proj', 'project_revision', 1,
    'project_snapshot_sha256', LSnapSha,
    'parent_job_id', 'lf-inpaint-v2', 'parent_plan_sha256', LV2Plan,
    'revert_edit', LRev, 'inpaint_meta', LMeta, 'variant_label', 'Revert Bars 20-27 Lead']);
  try
    LJob := EnqueueStudioJob(LCatalog, LReq);
    LJob.Free;
  finally
    LReq.Free;
  end;
  Check(RunStudioWorker(LCatalog, 'lf-revert-v3', LLibrary),
    '[LIB-09] Multi-chapter surgical revert v3 completes cleanly');

  LV3Lead := ReadPartSignature(LCatalog, 'lf-revert-v3', 2);
  LV3Bass := ReadPartSignature(LCatalog, 'lf-revert-v3', 0);
  Check(LV3Lead = LV0Lead, '[LIB-09] Revert restored Lead 100% bit-exact to root v0');
  Check(LV3Bass = LV2Bass, '[LIB-09] Revert preserved late-track v2 Bass 100% untouched');

  LHist := BuildStudioInpaintHistory(LCatalog, 'lf-revert-v3');
  try
    Check(LHist.Integers['inpaint_depth'] = 3, '[LIB-09] v3 depth = 3');
    Check(PartHasBlameRev(LHist, 0, 2), '[LIB-03] Bass late-track blame v2 survives revert');
    Check(PartHasBlameRev(LHist, 2, 3), '[LIB-03] Reverted Lead bars 20-27 blamed to v3');
  finally
    LHist.Free;
  end;

  finally
    SetCurrentDir(LOldCwd);
  end;
end;

begin
  try
    if ParamCount <> 1 then
      raise EAudio.Create('Usage: StudioLongFormInpaintRegression FRESH_ROOT');
    RunSuite(ExpandFileName(ParamStr(1)));
    WriteLn('PASS ', GChecks, ' Long-Form 600s Inpaint, Blame-Span, Physical-String & X-Ray checks');
  except
    on E: Exception do
    begin
      WriteLn('FAIL: ', E.ClassName, ': ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
