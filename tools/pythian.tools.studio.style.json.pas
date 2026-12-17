(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.tools.studio.style.json;

{$mode delphi}
{$H+}

interface

uses
  fpjson,
  pythian.music.blend,
  pythian.music.proposal,
  pythian.acoustic.profile, pythian.wfc.entrance,
  pythian.wfc.style.learner;

function EncodeChordAttacks(const AValues: array of TChordAttack): TJSONArray;
function DecodeChordAttacks(const AData: TJSONData; const ACount: Integer): TChordAttacks;
function EncodeLeadTouches(const AValues: TLeadTouches; const ACount: Integer): TJSONArray;
function DecodeLeadTouches(const AValue: TJSONData; const ACount: Integer): TLeadTouches;
function EncodePitchPairs(const ACells: array of TPitchPairCell): TJSONArray;
function DecodePitchPairs(const AValue: TJSONData; const ABreaks: TMusicalProposalFlags): TPitchPairCells;
function EncodeReplyLink(const ALink: TReplyLink): TJSONObject;
function DecodeReplyLink(const ARow: TJSONData; const ACells: Integer;
  const AFrames: Int64): TReplyLink;

procedure AddLearnedPitchedSteps(const ATo: TJSONObject; const APattern: TLearnedDrumPattern);
function EncodeLearnedProductionCorpus(const ACorpus: TLearnedProductionCorpus): TJSONObject;
function DecodeLearnedProductionCorpus(const AValue: TJSONData): TLearnedProductionCorpus;
function EncodeMotifExample(const AExample: TMotifExample): TJSONObject;
function EncodeLearnedMotifBank(const ABank: TLearnedMotifBank): TJSONObject;
function DecodeLearnedMotifBank(const AValue: TJSONData): TLearnedMotifBank;
function EncodeLearnedOrchestrationCorpus(const ACorpus: TLearnedOrchestrationCorpus): TJSONObject;
function DecodeLearnedOrchestrationCorpus(const AValue: TJSONData): TLearnedOrchestrationCorpus;
function EncodeLearnedStyleGraph(const AStyle: TLearnedStyleGraph): TJSONObject;
function DecodeLearnedStyleGraph(const AValue: TJSONData): TLearnedStyleGraph;
function BlendStoredStyleGraphs(const AStyles: array of TLearnedStyleGraph;
  const AWeights: array of Double; const ABlendAcoustics: Boolean): TLearnedStyleGraph;
function BlendStoredStyleGraphsDimensional(const ALeft, ARight: TLearnedStyleGraph;
  const APlan: TMusicBlendPlan; const ABlendAcoustics: Boolean): TLearnedStyleGraph;

{ Loads a completed Studio job's learned style graphs (ProductionCorpus,
  MotifBank & AcousticProfile) as a Style Graph Donor for cross-song style
  transfer and weighted blending. }
function LoadJobLearnedStyleGraph(const ACatalogRoot, AJobId: String;
  out ADonorLabel: String): TLearnedStyleGraph;

implementation

uses
  SysUtils,
  Math,
  pythian.audio,
  pythian.music.articulation,
  pythian.music.observations,
  pythian.instrument.fingerprint,
  pythian.percussion,
  pythian.tools.studio.jobs,
  pythian.tools.studio.style.evidence,
  pythian.tools.studio.sounds;

procedure AddWindowCounts(const AObject: TJSONObject; const ARows: TLearnedWindowCounts);
var
  Items: TJSONArray;
  I: Integer;
begin
  if Length(ARows) = 0 then Exit;
  Items := TJSONArray.Create;
  AObject.Add('window_counts_v1', Items);
  for I := 0 to High(ARows) do
    Items.Add(TJSONArray.Create([ARows[I].Id, ARows[I].Observations]));
end;

function ReadWindowCounts(const AObject: TJSONObject; const ATotal: Integer;
  const AWindows: Integer = -1): TLearnedWindowCounts;
var
  Value: TJSONData;
  Items, Row: TJSONArray;
  I, J, Count, Remaining: Integer;
  Id: String;
begin
  Result := nil;
  Value := AObject.Find('window_counts_v1');
  if Value = nil then Exit;
  if not (Value is TJSONArray) or (Value.Count < 1) or
     (Value.Count > MaximumLearnedWindowCounts) or
     ((AWindows >= 0) and (Value.Count <> AWindows)) then
    raise EAudio.Create('Invalid style window count');
  Items := TJSONArray(Value);
  SetLength(Result, Items.Count);
  Remaining := ATotal;
  for I := 0 to Items.Count - 1 do
  begin
    if not (Items[I] is TJSONArray) then
      raise EAudio.Create('Invalid style window row');
    Row := Items.Arrays[I];
    if (Row.Count <> 2) or (Row[0].JSONType <> jtString) or
       (Row[1].JSONType <> jtNumber) or (not TryStrToInt(Row[1].AsJSON, Count)) or
       (Count <= 0) or (Count > Remaining) then
      raise EAudio.Create('Invalid observation count for style window');
    Id := Row.Strings[0];
    if (Length(Id) <> 64) or ((I > 0) and (Id <= Result[I - 1].Id)) then
      raise EAudio.Create('Invalid or repeated style window');
    for J := 1 to 64 do
      if not (Id[J] in ['0'..'9', 'a'..'f']) then
        raise EAudio.Create('Invalid style window identity');
    Result[I].Id := Id;
    Result[I].Observations := Count;
    Dec(Remaining, Count);
  end;
  if Remaining <> 0 then raise EAudio.Create('Style window counts disagree with total');
end;

function EncodeChordAttacks(const AValues: array of TChordAttack): TJSONArray;
var
  I: Integer;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(AValues) do
    if AValues[I].Level > 0 then
      Result.Add(TJSONArray.Create([AValues[I].Level, AValues[I].SpreadMS]))
    else Result.Add(0);
end;

function DecodeChordAttacks(const AData: TJSONData; const ACount: Integer): TChordAttacks;
var
  I: Integer;
  Row: TJSONArray;
  Item: TJSONData;
begin
  Result := nil;
  if not (AData is TJSONArray) or (AData.Count <> ACount) then Exit;
  SetLength(Result, ACount);
  for I := 0 to ACount - 1 do
  begin
    Item := AData.Items[I];
    if (Item.JSONType = jtNumber) and (Item.AsFloat = 0) then Continue;
    if not (Item is TJSONArray) or (Item.Count <> 2) then Exit(nil);
    Row := TJSONArray(Item);
    if (Row[0].JSONType <> jtNumber) or (Row[0].AsFloat < 1) or
       (Row[0].AsFloat > 1000000) or (Frac(Row[0].AsFloat) <> 0) or
       (Row[1].JSONType <> jtNumber) or (Abs(Row[1].AsFloat) > 40) or
       (Frac(Row[1].AsFloat) <> 0) then Exit(nil);
    Result[I].Level := Row.Integers[0];
    Result[I].SpreadMS := Row.Integers[1];
  end;
end;

function EncodeLeadTouches(const AValues: TLeadTouches; const ACount: Integer): TJSONArray;
var
  I, J: Integer;
  LHasPitch: Boolean;
begin
  Result := nil;
  if (ACount < 0) or (ACount > 3) then raise EAudio.Create('Invalid lead touch count');
  if not ValidLeadEntries(AValues, ACount) then raise EAudio.Create('Invalid lead timing');
  LHasPitch := False;
  for I := 0 to ACount - 1 do
  begin
    ValidateMusicPitchMotion(AValues[I].PitchCents);
    if HasMusicPitchMotion(AValues[I].PitchCents) then LHasPitch := True;
  end;
  for I := 0 to ACount - 1 do
    if LHasPitch or HasMusicTone(AValues[I].ToneHz) or (AValues[I].EntryPermille <> 0) then
    begin
      Result := TJSONArray.Create;
      Break;
    end;
  if Result = nil then Exit;
  for I := 0 to ACount - 1 do
  begin
    for J := 0 to 2 do Result.Add(AValues[I].ToneHz[J]);
    Result.Add(AValues[I].AccentPercent);
  end;
  { A pitch tail always follows all the interior timing slots. Older
    rows without pitch retain their original length. }
  if LHasPitch or (AValues[1].EntryPermille <> 0) or (AValues[2].EntryPermille <> 0) then
    for I := 1 to ACount - 1 do Result.Add(AValues[I].EntryPermille);
  if LHasPitch then
    for I := 0 to ACount - 1 do
      for J := 0 to High(TMusicPitchCurve) do Result.Add(AValues[I].PitchCents[J]);
end;

function DecodeLeadTouches(const AValue: TJSONData; const ACount: Integer): TLeadTouches;
var
  I, J, N, LAccented: Integer;
  LRow: TJSONArray;
begin
  Result := Default(TLeadTouches);
  if (AValue = nil) or (AValue.JSONType = jtNull) then Exit;
  if (AValue.JSONType <> jtArray) or (ACount < 1) or (ACount > 3) or
     ((TJSONArray(AValue).Count <> ACount * 4) and
      (TJSONArray(AValue).Count <> ACount * 5 - 1) and
      (TJSONArray(AValue).Count <> ACount * (5 + Length(TMusicPitchCurve)) - 1)) then
    raise EAudio.Create('Invalid lead touch count');
  LRow := TJSONArray(AValue);
  LAccented := 0;
  for I := 0 to ACount - 1 do
  begin
    for J := 0 to 3 do
    begin
      N := I * 4 + J;
      if (LRow[N].JSONType <> jtNumber) or (LRow[N].AsFloat < 0) or
         (LRow[N].AsFloat > 3100) or (Frac(LRow[N].AsFloat) <> 0) then
        raise EAudio.Create('Invalid lead measurement');
      if J < 3 then Result[I].ToneHz[J] := LRow.Integers[N]
      else if LRow.Integers[N] <> 0 then
      begin
        if not HasMusicTone(Result[I].ToneHz) or (LRow.Integers[N] < 50) or
           (LRow.Integers[N] > 150) then raise EAudio.Create('Invalid lead accent');
        Result[I].AccentPercent := LRow.Integers[N];
        Inc(LAccented);
      end;
    end;
    ValidateMusicTone(Result[I].ToneHz);
  end;
  if (LAccented > 0) and ((LAccented <> ACount) or (ACount < 2)) then
    raise EAudio.Create('Incomplete lead accents');
  if LRow.Count > ACount * 4 then
    for I := 1 to ACount - 1 do
    begin
      N := ACount * 4 + I - 1;
      if (LRow[N].JSONType <> jtNumber) or (LRow[N].AsFloat < 0) or
         (LRow[N].AsFloat >= 1000) or (Frac(LRow[N].AsFloat) <> 0) then
        raise EAudio.Create('Invalid lead entry');
      Result[I].EntryPermille := LRow.Integers[N];
    end;
  if not ValidLeadEntries(Result, ACount) then raise EAudio.Create('Invalid lead timing');
  N := ACount * 5 - 1;
  if LRow.Count > N then
    for I := 0 to ACount - 1 do
    begin
      for J := 0 to High(TMusicPitchCurve) do
      begin
        if (LRow[N].JSONType <> jtNumber) or (LRow[N].AsFloat < -100) or
           (LRow[N].AsFloat > 100) or (Frac(LRow[N].AsFloat) <> 0) then
          raise EAudio.Create('Invalid lead pitch motion');
        Result[I].PitchCents[J] := LRow.Integers[N];
        Inc(N);
      end;
      ValidateMusicPitchMotion(Result[I].PitchCents);
    end;
end;

function R4(const V: Double): Double;
begin
  if IsNan(V) or IsInfinite(V) then Exit(0.0);
  Result := Round(V * 10000.0) / 10000.0;
end;

function R3(const V: Double): Double;
begin
  if IsNan(V) or IsInfinite(V) then Exit(0.0);
  Result := Round(V * 1000.0) / 1000.0;
end;

function EncodeVoiceTimbreVec(const AVec: TTimbreVector): TJSONArray;
begin
  Result := TJSONArray.Create;
  if not AVec.Valid then Exit;
  Result.Add(R3(AVec.Centroid01));
  Result.Add(R3(AVec.Spread01));
  Result.Add(R3(AVec.Flatness01));
  Result.Add(R3(AVec.OddHarmonic01));
  Result.Add(R3(AVec.HighHarmRoll01));
  Result.Add(R3(AVec.FormantF101));
  Result.Add(R3(AVec.FormantF201));
  Result.Add(R3(AVec.Inharmonicity01));
  Result.Add(R3(AVec.AttackSharp01));
  Result.Add(R3(AVec.SustainRatio01));
  Result.Add(R3(AVec.ModDepth01));
  Result.Add(R3(AVec.Grit01));
  Result.Add(R3(AVec.EnergyRms));
end;

function DecodeVoiceTimbreVec(const AData: TJSONData): TTimbreVector;
var
  LArr: TJSONArray;
begin
  Result := DefaultTimbreVector;
  if (AData = nil) or (AData.JSONType <> jtArray) then Exit;
  LArr := TJSONArray(AData);
  if LArr.Count < 12 then Exit;
  Result.Valid := True;
  Result.Centroid01 := LArr[0].AsFloat;
  Result.Spread01 := LArr[1].AsFloat;
  Result.Flatness01 := LArr[2].AsFloat;
  Result.OddHarmonic01 := LArr[3].AsFloat;
  Result.HighHarmRoll01 := LArr[4].AsFloat;
  Result.FormantF101 := LArr[5].AsFloat;
  Result.FormantF201 := LArr[6].AsFloat;
  Result.Inharmonicity01 := LArr[7].AsFloat;
  Result.AttackSharp01 := LArr[8].AsFloat;
  Result.SustainRatio01 := LArr[9].AsFloat;
  Result.ModDepth01 := LArr[10].AsFloat;
  Result.Grit01 := LArr[11].AsFloat;
  if LArr.Count >= 13 then Result.EnergyRms := LArr[12].AsFloat
  else Result.EnergyRms := 0.08;
  ValidateTimbreVector(Result);
end;

function EncodeDoubleVec(const AVec: array of Double): TJSONArray;
var
  I: Integer;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(AVec) do
    Result.Add(R4(AVec[I]));
end;

function EncodeDoubleMat(const AMat: array of Double; const ARows, ACols: Integer): TJSONArray;
var
  R, C: Integer;
  LRow: TJSONArray;
begin
  Result := TJSONArray.Create;
  for R := 0 to ARows - 1 do
  begin
    LRow := TJSONArray.Create;
    for C := 0 to ACols - 1 do
      LRow.Add(R4(AMat[R * ACols + C]));
    Result.Add(LRow);
  end;
end;

function ReadBarSource(const AValue: TJSONData): TLearnedBarSource;
var
  Obj: TJSONObject;
  Rate: Int64;
  function Number(const AKey: String): Int64;
  var
    Value: TJSONData;
  begin
    Value := Obj.Find(AKey);
    if (Value = nil) or (Value.JSONType <> jtNumber) or not TryStrToInt64(Value.AsJSON, Result) then
      raise EAudio.Create('Invalid groove source coordinate');
  end;
begin
  Result := Default(TLearnedBarSource);
  if AValue = nil then Exit;
  if not (AValue is TJSONObject) then raise EAudio.Create('Expected a groove source object');
  Obj := TJSONObject(AValue);
  Result.SourceId := Obj.Get('source_id', '');
  Rate := Number('sample_rate');
  if (Rate < 1) or (Rate > High(Integer)) then raise EAudio.Create('Invalid groove source rate');
  Result.SampleRate := Rate;
  Result.FirstFrame := Number('first_frame');
  Result.EndFrame := Number('end_frame');
  if not ValidLearnedBarSource(Result) then raise EAudio.Create('Invalid groove source');
end;

procedure AddLearnedPitchedSteps(const ATo: TJSONObject; const APattern: TLearnedDrumPattern);
var
  LSteps: TJSONArray;
  I, C: Integer;
begin
  if APattern.Example.SourceId <> '' then
  begin
    if not ValidLearnedBarSource(APattern.Example) then raise EAudio.Create('Invalid groove source');
    with APattern.Example do
      ATo.Add('bar_source_v1', TJSONObject.Create(['source_id', SourceId, 'sample_rate', SampleRate,
        'first_frame', FirstFrame, 'end_frame', EndFrame]));
  end;
  if APattern.KitUnknown then ATo.Add('kit_unknown', True);
  for C := 0 to 7 do
    if APattern.ChordSteps[C] <> 0 then
    begin
      LSteps := TJSONArray.Create;
      ATo.Add('chord_steps', LSteps);
      for I := 0 to 7 do LSteps.Add(APattern.ChordSteps[I]);
      Break;
    end;
  if APattern.ChordRestMask <> 0 then
    ATo.Add('chord_rest_mask', Integer(APattern.ChordRestMask));
  for C := 0 to 7 do
    if APattern.ChordReleases[C] <> 0 then
    begin
      LSteps := TJSONArray.Create;
      ATo.Add('chord_releases', LSteps);
      for I := 0 to 7 do LSteps.Add(APattern.ChordReleases[I]);
      Break;
    end;
  for C := 0 to 7 do
    if APattern.ChordAttacks[C].Level > 0 then
    begin
      ATo.Add('chord_attacks_v1', EncodeChordAttacks(APattern.ChordAttacks));
      Break;
    end;
  if not APattern.HasBassPocket then Exit;
  LSteps := TJSONArray.Create;
  ATo.Add('bass_steps', LSteps);
  for C := 0 to 7 do LSteps.Add(APattern.BassSteps[C]);
  if APattern.BassCarryMask <> 0 then
    ATo.Add('bass_carry_mask', Integer(APattern.BassCarryMask));
  if APattern.BassOptionalMask <> 0 then
    ATo.Add('bass_optional_mask', Integer(APattern.BassOptionalMask));
end;

function EncodeLearnedDrumPatternObject(const APattern: TLearnedDrumPattern): TJSONObject;
var
  LStepsArr, LStepRow, LEvArr, LConfArr, LOffArr: TJSONArray;
  R, C: Integer;
  LHasEv, LHasConf, LHasOff: Boolean;
begin
  Result := TJSONObject.Create;
  LStepsArr := TJSONArray.Create;
  LHasEv := False; LHasConf := False; LHasOff := False;
  for R := 0 to 2 do
  begin
    LStepRow := TJSONArray.Create;
    for C := 0 to 7 do
    begin
      LStepRow.Add(APattern.Steps[R, C]);
      if APattern.StepEvidence[R, C] <> 0 then LHasEv := True;
      if APattern.StepConfidence[R, C] <> 0 then LHasConf := True;
      if APattern.StepOffsetMs[R, C] <> 0 then LHasOff := True;
    end;
    LStepsArr.Add(LStepRow);
  end;
  Result.Add('steps', LStepsArr);
  if LHasEv then
  begin
    LEvArr := TJSONArray.Create;
    for R := 0 to 2 do
    begin
      LStepRow := TJSONArray.Create;
      for C := 0 to 7 do LStepRow.Add(APattern.StepEvidence[R, C]);
      LEvArr.Add(LStepRow);
    end;
    Result.Add('step_evidence', LEvArr);
  end;
  if LHasConf then
  begin
    LConfArr := TJSONArray.Create;
    for R := 0 to 2 do
    begin
      LStepRow := TJSONArray.Create;
      for C := 0 to 7 do LStepRow.Add(APattern.StepConfidence[R, C]);
      LConfArr.Add(LStepRow);
    end;
    Result.Add('step_confidence', LConfArr);
  end;
  if LHasOff then
  begin
    LOffArr := TJSONArray.Create;
    for R := 0 to 2 do
    begin
      LStepRow := TJSONArray.Create;
      for C := 0 to 7 do LStepRow.Add(APattern.StepOffsetMs[R, C]);
      LOffArr.Add(LStepRow);
    end;
    Result.Add('step_offset_ms', LOffArr);
  end;
  if APattern.UnknownSteps <> 0 then
    Result.Add('unknown_steps', Integer(APattern.UnknownSteps));
  if APattern.SilentSteps <> 0 then
    Result.Add('silent_steps', Integer(APattern.SilentSteps));
  AddLearnedPitchedSteps(Result, APattern);
  Result.Add('is_fill', APattern.IsFill);
  Result.Add('energy', R4(APattern.Energy01));
  Result.Add('weight', R4(APattern.Weight));
  Result.Add('hit_count', APattern.HitCount);
end;

function DecodeLearnedDrumPatternObject(const LPatObj: TJSONObject): TLearnedDrumPattern;
var
  LStepsArr, LStepRow: TJSONArray;
  R, C: Integer;
  LAttacks: TChordAttacks;
begin
  Result := Default(TLearnedDrumPattern);
  if LPatObj = nil then Exit;
  Result.Example := ReadBarSource(LPatObj.Find('bar_source_v1'));
  if (LPatObj.Find('steps') <> nil) and (LPatObj.Find('steps').JSONType = jtArray) then
  begin
    LStepsArr := LPatObj.Arrays['steps'];
    for R := 0 to Min(2, LStepsArr.Count - 1) do
      if LStepsArr[R].JSONType = jtArray then
      begin
        LStepRow := TJSONArray(LStepsArr[R]);
        for C := 0 to Min(7, LStepRow.Count - 1) do
          Result.Steps[R, C] := Byte(Max(0, Min(127, LStepRow.Integers[C])));
      end;
  end;
  if (LPatObj.Find('step_evidence') <> nil) and (LPatObj.Find('step_evidence').JSONType = jtArray) then
  begin
    LStepsArr := LPatObj.Arrays['step_evidence'];
    for R := 0 to Min(2, LStepsArr.Count - 1) do
      if LStepsArr[R].JSONType = jtArray then
      begin
        LStepRow := TJSONArray(LStepsArr[R]);
        for C := 0 to Min(7, LStepRow.Count - 1) do
          Result.StepEvidence[R, C] := Byte(Max(0, Min(3, LStepRow.Integers[C])));
      end;
  end;
  if (LPatObj.Find('step_confidence') <> nil) and (LPatObj.Find('step_confidence').JSONType = jtArray) then
  begin
    LStepsArr := LPatObj.Arrays['step_confidence'];
    for R := 0 to Min(2, LStepsArr.Count - 1) do
      if LStepsArr[R].JSONType = jtArray then
      begin
        LStepRow := TJSONArray(LStepsArr[R]);
        for C := 0 to Min(7, LStepRow.Count - 1) do
          Result.StepConfidence[R, C] := Byte(Max(0, Min(100, LStepRow.Integers[C])));
      end;
  end;
  if (LPatObj.Find('step_offset_ms') <> nil) and (LPatObj.Find('step_offset_ms').JSONType = jtArray) then
  begin
    LStepsArr := LPatObj.Arrays['step_offset_ms'];
    for R := 0 to Min(2, LStepsArr.Count - 1) do
      if LStepsArr[R].JSONType = jtArray then
      begin
        LStepRow := TJSONArray(LStepsArr[R]);
        for C := 0 to Min(7, LStepRow.Count - 1) do
          Result.StepOffsetMs[R, C] := SmallInt(Max(-250, Min(250, LStepRow.Integers[C])));
      end;
  end;
  if LPatObj.Find('chord_steps') <> nil then
  begin
    if LPatObj.Find('chord_steps').JSONType <> jtArray then
      raise EAudio.Create('Expected chord steps');
    LStepRow := LPatObj.Arrays['chord_steps'];
    if LStepRow.Count <> 8 then raise EAudio.Create('Expected eight chord steps');
    for C := 0 to 7 do
    begin
      if (LStepRow[C].JSONType <> jtNumber) or (LStepRow[C].AsFloat < 0) or
         (LStepRow[C].AsFloat > 128) or (Frac(LStepRow[C].AsFloat) <> 0) then
        raise EAudio.Create('Invalid chord step');
      Result.ChordSteps[C] := Byte(LStepRow.Integers[C]);
    end;
  end;
  if LPatObj.Find('chord_releases') <> nil then
  begin
    if not (LPatObj.Find('chord_releases') is TJSONArray) then
      raise EAudio.Create('Expected chord releases');
    LStepRow := LPatObj.Arrays['chord_releases'];
    if LStepRow.Count <> 8 then raise EAudio.Create('Expected eight chord releases');
    for C := 0 to 7 do
    begin
      if (LStepRow[C].JSONType <> jtNumber) or (LStepRow[C].AsFloat < 0) or
         (LStepRow[C].AsFloat > 100) or (Frac(LStepRow[C].AsFloat) <> 0) or
         ((LStepRow[C].AsFloat > 0) and (Result.ChordSteps[C] = 0)) then
        raise EAudio.Create('Invalid chord release');
      Result.ChordReleases[C] := Byte(LStepRow.Integers[C]);
    end;
  end;
  if LPatObj.Find('chord_attacks_v1') <> nil then
  begin
    LAttacks := DecodeChordAttacks(LPatObj.Find('chord_attacks_v1'), 8);
    if Length(LAttacks) <> 8 then raise EAudio.Create('Invalid chord attack data');
    for C := 0 to 7 do
    begin
      if (LAttacks[C].Level > 0) and not (Result.ChordSteps[C] in [1..127]) then
        raise EAudio.Create('Unexpected chord attack on an unplayed step');
      Result.ChordAttacks[C] := LAttacks[C];
    end;
  end;
  if (LPatObj.Find('bass_steps') <> nil) and (LPatObj.Find('bass_steps').JSONType = jtArray) then
  begin
    LStepRow := LPatObj.Arrays['bass_steps'];
    Result.HasBassPocket := True;
    for C := 0 to Min(7, LStepRow.Count - 1) do
      Result.BassSteps[C] := Byte(Max(0, Min(254, LStepRow.Integers[C])));
  end;
  C := LPatObj.Get('bass_carry_mask', 0);
  if (C < 0) or (C > 254) or Odd(C) then raise EAudio.Create('Invalid bass carry mask');
  Result.BassCarryMask := Byte(C);
  for C := 1 to 7 do
    if ((Result.BassCarryMask and (1 shl C)) <> 0) and
      ((Result.BassSteps[C - 1] = 0) or
       not (Result.BassSteps[C] in [1..127])) then
      raise EAudio.Create('Bass carry requires adjacent notes and a proposed attack');
  C := LPatObj.Get('silent_steps', 0);
  if (C < 0) or (C > 255) then raise EAudio.Create('Invalid silence mask');
  Result.SilentSteps := Byte(C);
  if LPatObj.Find('unknown_steps') <> nil then
  begin
    if (LPatObj.Find('unknown_steps').JSONType <> jtNumber) or
       (LPatObj.Floats['unknown_steps'] < 0) or (LPatObj.Floats['unknown_steps'] > 255) or
       (Frac(LPatObj.Floats['unknown_steps']) <> 0) then raise EAudio.Create('Invalid missing step mask');
    Result.UnknownSteps := Byte(LPatObj.Integers['unknown_steps']);
    if (Result.UnknownSteps and (Result.SilentSteps or Result.BassCarryMask)) <> 0 then
      raise EAudio.Create('Unknown step cannot claim silence or carry');
    for C := 0 to 7 do
      if (Result.UnknownSteps and (1 shl C)) <> 0 then
      begin
        if (Result.BassSteps[C] <> 0) or (Result.ChordSteps[C] <> 0) then
          raise EAudio.Create('Unknown step cannot claim a pitched note');
      end;
  end;
  for C := 0 to 7 do
    if (Result.SilentSteps and (1 shl C)) <> 0 then
    begin
      if Result.ChordSteps[C] <> 0 then
        raise EAudio.Create('A chord contradicts measured silence');
      for R := 0 to 2 do
        if Result.Steps[R, C] > 0 then
          raise EAudio.Create('A drum hit contradicts measured silence');
    end;
  if LPatObj.Find('chord_rest_mask') <> nil then
  begin
    if (LPatObj.Find('chord_rest_mask').JSONType <> jtNumber) or
       (LPatObj.Floats['chord_rest_mask'] < 0) or (LPatObj.Floats['chord_rest_mask'] > 255) or
       (Frac(LPatObj.Floats['chord_rest_mask']) <> 0) then
      raise EAudio.Create('Invalid chord rest mask');
    Result.ChordRestMask := Byte(LPatObj.Integers['chord_rest_mask']);
    if (Result.ChordRestMask and (Result.UnknownSteps or Result.SilentSteps)) <> 0 then
      raise EAudio.Create('Chord rest contradicts unknown or silent step');
    for C := 0 to 7 do
      if ((Result.ChordRestMask and (1 shl C)) <> 0) and (Result.ChordSteps[C] <> 0) then
        raise EAudio.Create('Chord rest cannot coincide with chord step');
  end;
  if LPatObj.Find('bass_optional_mask') <> nil then
  begin
    if (LPatObj.Find('bass_optional_mask').JSONType <> jtNumber) or
       (LPatObj.Floats['bass_optional_mask'] < 0) or (LPatObj.Floats['bass_optional_mask'] > 255) or
       (Frac(LPatObj.Floats['bass_optional_mask']) <> 0) then
      raise EAudio.Create('Invalid optional bass mask');
    Result.BassOptionalMask := Byte(LPatObj.Integers['bass_optional_mask']);
    for C := 0 to 7 do
      if ((Result.BassOptionalMask and (1 shl C)) <> 0) and
         ((Result.BassSteps[C] = 0) or (Result.Steps[0, C] <> 0) or
          (((Result.UnknownSteps or Result.SilentSteps) and (1 shl C)) <> 0)) then
        raise EAudio.Create('Optional bass needs a pitch proposal without a kick or silence');
  end;
  Result.IsFill := LPatObj.Get('is_fill', False);
  Result.Energy01 := Max(0.0, Min(1.0, LPatObj.Get('energy', 0.5)));
  Result.Weight := Max(0.0, LPatObj.Get('weight', 0.0));
  Result.HitCount := Byte(Max(0, Min(24, LPatObj.Get('hit_count', 0))));
  if LPatObj.Find('kit_unknown') <> nil then
  begin
    if LPatObj.Find('kit_unknown').JSONType <> jtBoolean then
      raise EAudio.Create('Expected a boolean for kit_unknown');
    Result.KitUnknown := LPatObj.Get('kit_unknown', False);
    if Result.KitUnknown then
    begin
      if Result.IsFill or (Result.HitCount <> 0) or (Result.SilentSteps <> 0) then
        raise EAudio.Create('Unknown percussion cannot assert fills, hits or silence');
      for R := 0 to 2 do
        for C := 0 to 7 do
          if Result.Steps[R, C] <> 0 then
            raise EAudio.Create('Unknown percussion cannot assert drum steps');
    end;
  end;
end;

function EncodeLearnedProductionCorpus(const ACorpus: TLearnedProductionCorpus): TJSONObject;
var
  R, C: Integer;
  LFlatArcTrans: array[0..StyleArcCount * StyleArcCount - 1] of Double;
  LFlatArcTex: array[0..StyleArcCount * StyleTexCount - 1] of Double;
  LFlatTexTrans: array[0..StyleTexCount * StyleTexCount - 1] of Double;
  LFlatFeelTrans: array[0..StyleFeelCount * StyleFeelCount - 1] of Double;
  LFlatArcFeel: array[0..StyleArcCount * StyleFeelCount - 1] of Double;
  LFlatTexFeel: array[0..StyleTexCount * StyleFeelCount - 1] of Double;
  LFlatFxTrans: array[0..StyleFxCount * StyleFxCount - 1] of Double;
  LFlatArcFx: array[0..StyleArcCount * StyleFxCount - 1] of Double;
  LFlatTexFx: array[0..StyleTexCount * StyleFxCount - 1] of Double;
  LFlatDrumProb, LSuggestions: array[0..23] of Double;
  LFlatDrumVel: array[0..23] of Double;
  LFlatDrumGhost: array[0..23] of Double;
  LFlatBeatPhase: array[0..35] of Double;
  LFlatGrooveTrans: array[0..MaximumLearnedDrumPatterns * MaximumLearnedDrumPatterns - 1] of Double;
  LPatsArr, LPocketsArr, LStepRow: TJSONArray;
  Role: TEntryRole;
  Cues: TJSONObject;
  LPocketObj: TJSONObject;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('format', 'pythian.wfc.learned-production.v1');
  Cues := nil;
  for Role := Low(Role) to High(Role) do
    with ACorpus.EntryCues[Role] do
      if Support > 0 then
      begin
        if Cues = nil then
        begin
          Cues := TJSONObject.Create;
          Result.Add('entry_cues_v1', Cues);
        end;
        Cues.Add(EntryNames[Role], TJSONObject.Create(['position', Position,
          'support', Min(1.0, Support), 'level', Level]));
      end;
  Result.Add('valid', ACorpus.Valid);
  Result.Add('version', ACorpus.Version);
  Result.Add('policy', ACorpus.Policy);
  Result.Add('source_bar_count', ACorpus.SourceBarCount);
  Result.Add('source_clip_count', ACorpus.SourceClipCount);
  AddWindowCounts(Result, ACorpus.WindowCounts);
  Result.Add('origin_summary', ACorpus.OriginSummary);
  Result.Add('summary', SummarizeLearnedProductionCorpus(ACorpus));
  if not ACorpus.Valid then Exit;

  Result.Add('arc_weights', EncodeDoubleVec(ACorpus.ArcWeights));
  Result.Add('tex_weights', EncodeDoubleVec(ACorpus.TexWeights));
  for R := 0 to StyleArcCount - 1 do
  begin
    for C := 0 to StyleArcCount - 1 do
      LFlatArcTrans[R * StyleArcCount + C] := ACorpus.ArcTrans[R, C];
    for C := 0 to StyleTexCount - 1 do
      LFlatArcTex[R * StyleTexCount + C] := ACorpus.ArcTexCooccur[R, C];
  end;
  for R := 0 to StyleTexCount - 1 do
    for C := 0 to StyleTexCount - 1 do
      LFlatTexTrans[R * StyleTexCount + C] := ACorpus.TexTrans[R, C];

  Result.Add('arc_trans', EncodeDoubleMat(LFlatArcTrans, StyleArcCount, StyleArcCount));
  Result.Add('arc_tex_cooccur', EncodeDoubleMat(LFlatArcTex, StyleArcCount, StyleTexCount));
  Result.Add('tex_trans', EncodeDoubleMat(LFlatTexTrans, StyleTexCount, StyleTexCount));
  Result.Add('avg_bass_attacks', R4(ACorpus.AvgBassAttacks));
  Result.Add('avg_chord_attacks', R4(ACorpus.AvgChordAttacks));
  Result.Add('avg_chord_polyphony', R4(ACorpus.AvgChordPolyphony));
  Result.Add('avg_lead_attacks', R4(ACorpus.AvgLeadAttacks));
  Result.Add('avg_drum_hits', R4(ACorpus.AvgDrumHits));
  Result.Add('avg_dynamic_spread', R4(ACorpus.AvgDynamicSpread));
  Result.Add('has_learned_tempo_feel', ACorpus.HasLearnedTempoFeel);
  if ACorpus.HasLearnedTempoFeel then
  begin
    Result.Add('feel_weights', EncodeDoubleVec(ACorpus.FeelWeights));
    for R := 0 to StyleFeelCount - 1 do
      for C := 0 to StyleFeelCount - 1 do
        LFlatFeelTrans[R * StyleFeelCount + C] := ACorpus.FeelTrans[R, C];
    for R := 0 to StyleArcCount - 1 do
      for C := 0 to StyleFeelCount - 1 do
        LFlatArcFeel[R * StyleFeelCount + C] := ACorpus.ArcFeelCooccur[R, C];
    for R := 0 to StyleTexCount - 1 do
      for C := 0 to StyleFeelCount - 1 do
        LFlatTexFeel[R * StyleFeelCount + C] := ACorpus.TexFeelCooccur[R, C];
    Result.Add('feel_trans', EncodeDoubleMat(LFlatFeelTrans, StyleFeelCount, StyleFeelCount));
    Result.Add('arc_feel_cooccur', EncodeDoubleMat(LFlatArcFeel, StyleArcCount, StyleFeelCount));
    Result.Add('tex_feel_cooccur', EncodeDoubleMat(LFlatTexFeel, StyleTexCount, StyleFeelCount));
    Result.Add('tempo_spread_ratio', R4(ACorpus.TempoSpreadRatio));
    Result.Add('within_song_tempo_spread', R4(ACorpus.WithinSongTempoSpread));
    Result.Add('feel_dwell_bars', R4(ACorpus.FeelDwellBars));
    Result.Add('observed_min_tempo_ratio', R4(ACorpus.ObservedMinTempoRatio));
    Result.Add('observed_max_tempo_ratio', R4(ACorpus.ObservedMaxTempoRatio));
  end;
  Result.Add('chord_extension_ratio', R4(ACorpus.ChordExtensionRatio01));
  Result.Add('sidechain_pump', R4(ACorpus.SidechainPump01));
  Result.Add('has_learned_groove', ACorpus.HasLearnedGroove);
  if ACorpus.HasLearnedGroove then
  begin
    for R := 0 to 2 do
      for C := 0 to 7 do
      begin
        LSuggestions[R * 8 + C] := ACorpus.DrumSuggestions[R, C];
        LFlatDrumProb[R * 8 + C] := ACorpus.DrumStepProb[R, C];
        LFlatDrumVel[R * 8 + C] := ACorpus.DrumStepVel[R, C];
        LFlatDrumGhost[R * 8 + C] := ACorpus.DrumGhostProb[R, C];
      end;
    Result.Add('drum_suggestions', EncodeDoubleMat(LSuggestions, 3, 8));
    Result.Add('drum_step_prob', EncodeDoubleMat(LFlatDrumProb, 3, 8));
    Result.Add('drum_step_vel', EncodeDoubleMat(LFlatDrumVel, 3, 8));
    for C := 0 to 7 do
      if ACorpus.HatDecayProb[C] > 0 then
      begin
        Result.Add('hat_decay_prob', EncodeDoubleVec(ACorpus.HatDecayProb));
        Result.Add('hat_ring_prob', EncodeDoubleVec(ACorpus.HatRingProb));
        Break;
      end;
    Result.Add('drum_ghost_prob', EncodeDoubleMat(LFlatDrumGhost, 3, 8));
    Result.Add('drum_bar_density', EncodeDoubleVec(ACorpus.DrumBarDensity));
    if ACorpus.HasStepCoverage then
    begin
      LStepRow := TJSONArray.Create;
      Result.Add('step_coverage', LStepRow);
      for C := 0 to 7 do LStepRow.Add(ACorpus.StepCoverage[C]);
    end;
    Result.Add('bass_step_prob', EncodeDoubleVec(ACorpus.BassStepProb));
    Result.Add('chord_step_prob', EncodeDoubleVec(ACorpus.ChordStepProb));
    if Length(ACorpus.DrumPatterns) > 0 then
    begin
      LPatsArr := TJSONArray.Create;
      for I := 0 to High(ACorpus.DrumPatterns) do
        LPatsArr.Add(EncodeLearnedDrumPatternObject(ACorpus.DrumPatterns[I]));
      Result.Add('drum_patterns', LPatsArr);
    end;
    if ACorpus.HasTwoBarPockets and (Length(ACorpus.TwoBarPockets) > 0) then
    begin
      LPocketsArr := TJSONArray.Create;
      for I := 0 to High(ACorpus.TwoBarPockets) do
      begin
        if not ValidLearnedTwoBarPocket(ACorpus.TwoBarPockets[I]) then
          raise EAudio.Create('Invalid two-bar pocket');
        LPocketObj := TJSONObject.Create;
        LPocketObj.Add('source_id', ACorpus.TwoBarPockets[I].SourceId);
        LPocketObj.Add('sample_rate', ACorpus.TwoBarPockets[I].SampleRate);
        LPocketObj.Add('first_frame', ACorpus.TwoBarPockets[I].FirstFrame);
        LPocketObj.Add('split_frame', ACorpus.TwoBarPockets[I].SplitFrame);
        LPocketObj.Add('end_frame', ACorpus.TwoBarPockets[I].EndFrame);
        LPocketObj.Add('bar_a', EncodeLearnedDrumPatternObject(ACorpus.TwoBarPockets[I].BarA));
        LPocketObj.Add('bar_b', EncodeLearnedDrumPatternObject(ACorpus.TwoBarPockets[I].BarB));
        LPocketObj.Add('from_groove_idx', Integer(ACorpus.TwoBarPockets[I].FromGrooveIdx));
        LPocketObj.Add('to_groove_idx', Integer(ACorpus.TwoBarPockets[I].ToGrooveIdx));
        LPocketObj.Add('chord_moved', ACorpus.TwoBarPockets[I].ChordMoved);
        LPocketObj.Add('chord_movement_known', ACorpus.TwoBarPockets[I].ChordMovementKnown);
        LPocketObj.Add('lead_active_a', Integer(ACorpus.TwoBarPockets[I].LeadActiveA));
        LPocketObj.Add('lead_active_b', Integer(ACorpus.TwoBarPockets[I].LeadActiveB));
        LPocketObj.Add('energy_delta', R4(ACorpus.TwoBarPockets[I].EnergyDelta));
        LPocketObj.Add('weight', R4(ACorpus.TwoBarPockets[I].Weight));
        LPocketsArr.Add(LPocketObj);
      end;
      Result.Add('has_two_bar_pockets', True);
      Result.Add('two_bar_pockets_v1', LPocketsArr);
    end;
    if ACorpus.HasGrooveTrans then
    begin
      for R := 0 to MaximumLearnedDrumPatterns - 1 do
        for C := 0 to MaximumLearnedDrumPatterns - 1 do
          LFlatGrooveTrans[R * MaximumLearnedDrumPatterns + C] := ACorpus.GrooveTrans[R, C];
      Result.Add('has_groove_trans', True);
      Result.Add('groove_trans', EncodeDoubleMat(LFlatGrooveTrans,
        MaximumLearnedDrumPatterns, MaximumLearnedDrumPatterns));
    end;
  end;
  Result.Add('has_learned_fx_space', ACorpus.HasLearnedFxSpace);
  if ACorpus.HasLearnedFxSpace then
  begin
    Result.Add('fx_weights', EncodeDoubleVec(ACorpus.FxWeights));
    for R := 0 to StyleFxCount - 1 do
      for C := 0 to StyleFxCount - 1 do
        LFlatFxTrans[R * StyleFxCount + C] := ACorpus.FxTrans[R, C];
    for R := 0 to StyleArcCount - 1 do
      for C := 0 to StyleFxCount - 1 do
        LFlatArcFx[R * StyleFxCount + C] := ACorpus.ArcFxCooccur[R, C];
    for R := 0 to StyleTexCount - 1 do
      for C := 0 to StyleFxCount - 1 do
        LFlatTexFx[R * StyleFxCount + C] := ACorpus.TexFxCooccur[R, C];
    Result.Add('fx_trans', EncodeDoubleMat(LFlatFxTrans, StyleFxCount, StyleFxCount));
    Result.Add('arc_fx_cooccur', EncodeDoubleMat(LFlatArcFx, StyleArcCount, StyleFxCount));
    Result.Add('tex_fx_cooccur', EncodeDoubleMat(LFlatTexFx, StyleTexCount, StyleFxCount));
    Result.Add('observed_echo_beat_ratio', R4(ACorpus.ObservedEchoBeatRatio));
    Result.Add('observed_key_bloom', R4(ACorpus.ObservedKeyBloom01));
    Result.Add('observed_mod_depth', R4(ACorpus.ObservedModDepth01));
  end;
  Result.Add('has_beat_phase', ACorpus.HasBeatPhase);
  if ACorpus.HasBeatPhase then
  begin
    for R := 0 to 2 do
      for C := 0 to 11 do
        LFlatBeatPhase[R * 12 + C] := ACorpus.BeatPhaseProb[R, C];
    Result.Add('beat_phase_prob', EncodeDoubleMat(LFlatBeatPhase, 3, 12));
    Result.Add('learned_pulse_subdiv', ACorpus.LearnedPulseSubdiv);
    Result.Add('learned_triplet_feel', R4(ACorpus.LearnedTripletFeel01));
    Result.Add('learned_syncopation', R4(ACorpus.LearnedSyncopation01));
    Result.Add('learned_gallop_feel', R4(ACorpus.LearnedGallopFeel01));
    Result.Add('learned_rhythmic_rest', R4(ACorpus.LearnedRhythmicRest01));
    Result.Add('learned_meter_numerator', ACorpus.LearnedMeterNumerator);
    Result.Add('learned_meter_confidence', R4(ACorpus.LearnedMeterConfidence01));
  end;
  if ACorpus.FormTendencies.Valid then
  begin
    LPocketObj := TJSONObject.Create;
    LPocketObj.Add('observed_bars', ACorpus.FormTendencies.ObservedBars);
    LPocketObj.Add('observed_transitions', ACorpus.FormTendencies.ObservedTransitions);
    LPocketObj.Add('opening_sparsity', R4(ACorpus.FormTendencies.OpeningSparsity01));
    LPocketObj.Add('contrast_cadence_bars', R4(ACorpus.FormTendencies.ContrastCadenceBars));
    LPocketObj.Add('dynamic_spread', R4(ACorpus.FormTendencies.DynamicSpread01));
    LPocketObj.Add('drop_rate', R4(ACorpus.FormTendencies.DropRate01));
    LPocketObj.Add('lift_rate', R4(ACorpus.FormTendencies.LiftRate01));
    LPocketObj.Add('chord_change_rate', R4(ACorpus.FormTendencies.ChordChangeRate01));
    LPocketObj.Add('bass_hold_ratio', R4(ACorpus.FormTendencies.BassHoldRatio01));
    LPocketObj.Add('bass_kit_offset_ms', R3(ACorpus.FormTendencies.BassKitOffsetMs));
    Result.Add('form_tendencies_v1', LPocketObj);
  end;
end;

function DecodeLearnedProductionCorpus(const AValue: TJSONData): TLearnedProductionCorpus;
  function Fraction(const AData: TJSONObject; const AKey: String): Double;
  begin
    if (AData.Find(AKey) = nil) or (AData.Find(AKey).JSONType <> jtNumber) then
      raise EAudio.Create('Missing entry cue fraction');
    Result := AData.Floats[AKey];
    if IsNan(Result) or (Result <= 0) or (Result > 1) then
      raise EAudio.Create('Invalid entry cue fraction');
  end;
var
  Role: TEntryRole;
  Cues, Cue: TJSONObject;
  LObj, LPatObj, LPocketObj: TJSONObject;
  LArr, LRow: TJSONArray;
  R, C, I, LPatCount, LPocketCount: Integer;
  LDensSum: Double;
  LPocketVal: TJSONData;
  LFrameNum: Int64;
begin
  Result := DefaultLearnedProductionCorpus;
  if (AValue = nil) or (AValue.JSONType <> jtObject) then Exit;
  LObj := TJSONObject(AValue);
  if not LObj.Get('valid', False) then Exit;

  Result.Valid := True;
  Result.Version := LObj.Get('version', StyleLearnerVersion);
  Result.Policy := LObj.Get('policy', StyleLearnerPolicy);
  Result.SourceBarCount := Max(0, LObj.Get('source_bar_count', 0));
  Result.SourceClipCount := Max(1, LObj.Get('source_clip_count', 1));
  Result.WindowCounts := ReadWindowCounts(LObj, Result.SourceBarCount, Result.SourceClipCount);
  Result.OriginSummary := LObj.Get('origin_summary', '');

  if (LObj.Find('arc_weights') <> nil) and (LObj.Find('arc_weights').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['arc_weights'];
    for R := 0 to Min(StyleArcCount - 1, LArr.Count - 1) do
      Result.ArcWeights[R] := Max(0.0, LArr[R].AsFloat);
  end;
  if (LObj.Find('tex_weights') <> nil) and (LObj.Find('tex_weights').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['tex_weights'];
    for R := 0 to Min(StyleTexCount - 1, LArr.Count - 1) do
      Result.TexWeights[R] := Max(0.0, LArr[R].AsFloat);
  end;
  if (LObj.Find('arc_trans') <> nil) and (LObj.Find('arc_trans').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['arc_trans'];
    for R := 0 to Min(StyleArcCount - 1, LArr.Count - 1) do
      if LArr[R].JSONType = jtArray then
      begin
        LRow := TJSONArray(LArr[R]);
        for C := 0 to Min(StyleArcCount - 1, LRow.Count - 1) do
          Result.ArcTrans[R, C] := Max(0.0, LRow[C].AsFloat);
      end;
  end;
  if (LObj.Find('arc_tex_cooccur') <> nil) and (LObj.Find('arc_tex_cooccur').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['arc_tex_cooccur'];
    for R := 0 to Min(StyleArcCount - 1, LArr.Count - 1) do
      if LArr[R].JSONType = jtArray then
      begin
        LRow := TJSONArray(LArr[R]);
        for C := 0 to Min(StyleTexCount - 1, LRow.Count - 1) do
          Result.ArcTexCooccur[R, C] := Max(0.0, LRow[C].AsFloat);
      end;
  end;
  if (LObj.Find('tex_trans') <> nil) and (LObj.Find('tex_trans').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['tex_trans'];
    for R := 0 to Min(StyleTexCount - 1, LArr.Count - 1) do
      if LArr[R].JSONType = jtArray then
      begin
        LRow := TJSONArray(LArr[R]);
        for C := 0 to Min(StyleTexCount - 1, LRow.Count - 1) do
          Result.TexTrans[R, C] := Max(0.0, LRow[C].AsFloat);
      end;
  end;

  Result.AvgBassAttacks := Max(0.0, LObj.Get('avg_bass_attacks', 0.0));
  Result.AvgChordAttacks := Max(0.0, LObj.Get('avg_chord_attacks', 0.0));
  Result.AvgChordPolyphony := Max(0.0, LObj.Get('avg_chord_polyphony', 0.0));
  Result.AvgLeadAttacks := Max(0.0, LObj.Get('avg_lead_attacks', 0.0));
  Result.AvgDrumHits := Max(0.0, LObj.Get('avg_drum_hits', 0.0));
  Result.AvgDynamicSpread := Max(0.0, LObj.Get('avg_dynamic_spread', 0.0));
  Result.HasLearnedTempoFeel := LObj.Get('has_learned_tempo_feel', False);
  if Result.HasLearnedTempoFeel then
  begin
    if (LObj.Find('feel_weights') <> nil) and (LObj.Find('feel_weights').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['feel_weights'];
      for R := 0 to Min(StyleFeelCount - 1, LArr.Count - 1) do
        Result.FeelWeights[R] := Max(0.0, LArr[R].AsFloat);
    end;
    if (LObj.Find('feel_trans') <> nil) and (LObj.Find('feel_trans').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['feel_trans'];
      for R := 0 to Min(StyleFeelCount - 1, LArr.Count - 1) do
        if LArr[R].JSONType = jtArray then
        begin
          LRow := TJSONArray(LArr[R]);
          for C := 0 to Min(StyleFeelCount - 1, LRow.Count - 1) do
            Result.FeelTrans[R, C] := Max(0.0, LRow[C].AsFloat);
        end;
    end;
    if (LObj.Find('arc_feel_cooccur') <> nil) and (LObj.Find('arc_feel_cooccur').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['arc_feel_cooccur'];
      for R := 0 to Min(StyleArcCount - 1, LArr.Count - 1) do
        if LArr[R].JSONType = jtArray then
        begin
          LRow := TJSONArray(LArr[R]);
          for C := 0 to Min(StyleFeelCount - 1, LRow.Count - 1) do
            Result.ArcFeelCooccur[R, C] := Max(0.0, LRow[C].AsFloat);
        end;
    end;
    if (LObj.Find('tex_feel_cooccur') <> nil) and (LObj.Find('tex_feel_cooccur').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['tex_feel_cooccur'];
      for R := 0 to Min(StyleTexCount - 1, LArr.Count - 1) do
        if LArr[R].JSONType = jtArray then
        begin
          LRow := TJSONArray(LArr[R]);
          for C := 0 to Min(StyleFeelCount - 1, LRow.Count - 1) do
            Result.TexFeelCooccur[R, C] := Max(0.0, LRow[C].AsFloat);
        end;
    end;
    Result.TempoSpreadRatio := Max(0.0, Min(0.25, LObj.Get('tempo_spread_ratio', 0.0)));
    Result.WithinSongTempoSpread := Max(0.0, Min(0.25, LObj.Get('within_song_tempo_spread', Result.TempoSpreadRatio)));
    Result.FeelDwellBars := Max(1.0, Min(128.0, LObj.Get('feel_dwell_bars', 4.0)));
    Result.ObservedMinTempoRatio := Max(0.78, Min(1.0, LObj.Get('observed_min_tempo_ratio', 1.0)));
    Result.ObservedMaxTempoRatio := Max(1.0, Min(1.22, LObj.Get('observed_max_tempo_ratio', 1.0)));
  end;
  Result.ChordExtensionRatio01 := Max(0.0, Min(1.0, LObj.Get('chord_extension_ratio', 0.0)));
  Result.SidechainPump01 := Max(0.0, Min(1.0, LObj.Get('sidechain_pump', 0.0)));
  Result.HasLearnedGroove := LObj.Get('has_learned_groove', False);
  if LObj.Find('entry_cues_v1') <> nil then
  begin
    if not (LObj.Find('entry_cues_v1') is TJSONObject) then raise EAudio.Create('Invalid entry cues');
    Cues := LObj.Objects['entry_cues_v1'];
    for Role := Low(Role) to High(Role) do
      if Cues.Find(EntryNames[Role]) <> nil then
      begin
        if not (Cues.Find(EntryNames[Role]) is TJSONObject) then raise EAudio.Create('Invalid role cue');
        Cue := Cues.Objects[EntryNames[Role]];
        Result.EntryCues[Role].Position := Fraction(Cue, 'position');
        Result.EntryCues[Role].Support := Fraction(Cue, 'support');
        Result.EntryCues[Role].Level := Fraction(Cue, 'level');
        if Result.EntryCues[Role].Position >= 1 then raise EAudio.Create('Entry must precede the end');
      end;
  end;
  if Result.HasLearnedGroove then
  begin
    if LObj.Find('step_coverage') <> nil then
    begin
      if not (LObj.Find('step_coverage') is TJSONArray) or
         (LObj.Arrays['step_coverage'].Count <> 8) then raise EAudio.Create('Expected eight coverage fractions');
      LArr := LObj.Arrays['step_coverage'];
      for C := 0 to 7 do
      begin
        if (LArr[C].JSONType <> jtNumber) or IsNan(LArr[C].AsFloat) or
          (LArr[C].AsFloat < 0) or (LArr[C].AsFloat > 1) then raise EAudio.Create('Invalid step coverage');
        Result.StepCoverage[C] := LArr[C].AsFloat;
      end;
      Result.HasStepCoverage := True;
    end;
    if LObj.Find('drum_suggestions') <> nil then
    begin
      if (LObj.Find('drum_suggestions').JSONType <> jtArray) or
         (LObj.Arrays['drum_suggestions'].Count <> 3) then
        raise EAudio.Create('Invalid drum suggestion lanes');
      LArr := LObj.Arrays['drum_suggestions'];
      for R := 0 to 2 do
      begin
        if (LArr[R].JSONType <> jtArray) or (LArr.Arrays[R].Count <> 8) then
          raise EAudio.Create('Invalid drum suggestion steps');
        LRow := LArr.Arrays[R];
        for C := 0 to 7 do
        begin
          if (LRow[C].JSONType <> jtNumber) or (LRow[C].AsFloat < 0) or
             (LRow[C].AsFloat > 1) then raise EAudio.Create('Invalid drum suggestion');
          Result.DrumSuggestions[R, C] := LRow[C].AsFloat;
        end;
      end;
    end;
    if (LObj.Find('drum_step_prob') <> nil) and (LObj.Find('drum_step_prob').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['drum_step_prob'];
      for R := 0 to Min(2, LArr.Count - 1) do
        if LArr[R].JSONType = jtArray then
        begin
          LRow := TJSONArray(LArr[R]);
          for C := 0 to Min(7, LRow.Count - 1) do
            Result.DrumStepProb[R, C] := Max(0.0, Min(1.0, LRow[C].AsFloat));
        end;
    end;
    if (LObj.Find('drum_step_vel') <> nil) and (LObj.Find('drum_step_vel').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['drum_step_vel'];
      for R := 0 to Min(2, LArr.Count - 1) do
        if LArr[R].JSONType = jtArray then
        begin
          LRow := TJSONArray(LArr[R]);
          for C := 0 to Min(7, LRow.Count - 1) do
            Result.DrumStepVel[R, C] := Max(0.0, Min(1.0, LRow[C].AsFloat));
        end;
    end;
    if (LObj.Find('hat_decay_prob') is TJSONArray) and (LObj.Find('hat_ring_prob') is TJSONArray) then
    begin
      LArr := LObj.Arrays['hat_decay_prob'];
      LRow := LObj.Arrays['hat_ring_prob'];
      if (LArr.Count = 8) and (LRow.Count = 8) then
        for C := 0 to 7 do
          if (LArr[C].JSONType = jtNumber) and (LRow[C].JSONType = jtNumber) and
             (LRow[C].AsFloat >= 0) and (LRow[C].AsFloat <= LArr[C].AsFloat) and
             (LArr[C].AsFloat <= Result.DrumStepProb[2, C]) then
          begin
            Result.HatDecayProb[C] := LArr[C].AsFloat;
            Result.HatRingProb[C] := LRow[C].AsFloat;
          end;
    end;
    if (LObj.Find('bass_step_prob') <> nil) and (LObj.Find('bass_step_prob').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['bass_step_prob'];
      for C := 0 to Min(7, LArr.Count - 1) do
        Result.BassStepProb[C] := Max(0.0, Min(1.0, LArr[C].AsFloat));
    end;
    if (LObj.Find('chord_step_prob') <> nil) and (LObj.Find('chord_step_prob').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['chord_step_prob'];
      for C := 0 to Min(7, LArr.Count - 1) do
        Result.ChordStepProb[C] := Max(0.0, Min(1.0, LArr[C].AsFloat));
    end;
    if (LObj.Find('drum_ghost_prob') <> nil) and (LObj.Find('drum_ghost_prob').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['drum_ghost_prob'];
      for R := 0 to Min(2, LArr.Count - 1) do
        if LArr[R].JSONType = jtArray then
        begin
          LRow := TJSONArray(LArr[R]);
          for C := 0 to Min(7, LRow.Count - 1) do
            Result.DrumGhostProb[R, C] := Max(0.0, Min(1.0, LRow[C].AsFloat));
        end;
    end;
    if (LObj.Find('drum_bar_density') <> nil) and (LObj.Find('drum_bar_density').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['drum_bar_density'];
      for R := 0 to Min(2, LArr.Count - 1) do
        Result.DrumBarDensity[R] := Max(0.0, Min(8.0, LArr[R].AsFloat));
    end
    else
    begin
      { Legacy .pysg backward compatibility: derive exact DrumBarDensity from DrumStepProb }
      for R := 0 to 2 do
      begin
        LDensSum := 0.0;
        for C := 0 to 7 do
          LDensSum := LDensSum + Result.DrumStepProb[R, C];
        Result.DrumBarDensity[R] := Max(0.0, Min(8.0, LDensSum));
      end;
    end;
    if (LObj.Find('drum_patterns') <> nil) and (LObj.Find('drum_patterns').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['drum_patterns'];
      LPatCount := Min(MaximumLearnedDrumPatterns, LArr.Count);
      SetLength(Result.DrumPatterns, LPatCount);
      for I := 0 to LPatCount - 1 do
      begin
        Result.DrumPatterns[I] := Default(TLearnedDrumPattern);
        if LArr[I].JSONType <> jtObject then Continue;
        LPatObj := LArr.Objects[I];
        Result.DrumPatterns[I] := DecodeLearnedDrumPatternObject(LPatObj);
      end;
    end;
    if LObj.Find('two_bar_pockets_v1') <> nil then
    begin
      if LObj.Find('two_bar_pockets_v1').JSONType <> jtArray then
        raise EAudio.Create('Expected an array for two_bar_pockets_v1');
      LArr := LObj.Arrays['two_bar_pockets_v1'];
      LPocketCount := Min(MaximumLearnedTwoBarPockets, LArr.Count);
      SetLength(Result.TwoBarPockets, LPocketCount);
      for I := 0 to LPocketCount - 1 do
      begin
        Result.TwoBarPockets[I] := Default(TLearnedTwoBarPocket);
        if LArr[I].JSONType <> jtObject then
          raise EAudio.Create('Expected an object in two_bar_pockets_v1');
        LPocketObj := LArr.Objects[I];
        Result.TwoBarPockets[I].SourceId := LPocketObj.Get('source_id', '');
        LPocketVal := LPocketObj.Find('sample_rate');
        if (LPocketVal = nil) or (LPocketVal.JSONType <> jtNumber) or
           (not TryStrToInt64(LPocketVal.AsJSON, LFrameNum)) or
           (LFrameNum < 1) or (LFrameNum > High(Integer)) then
          raise EAudio.Create('Invalid two-bar pocket sample rate');
        Result.TwoBarPockets[I].SampleRate := Integer(LFrameNum);
        LPocketVal := LPocketObj.Find('first_frame');
        if (LPocketVal = nil) or (LPocketVal.JSONType <> jtNumber) or
           (not TryStrToInt64(LPocketVal.AsJSON, Result.TwoBarPockets[I].FirstFrame)) then
          raise EAudio.Create('Invalid two-bar pocket first_frame');
        LPocketVal := LPocketObj.Find('split_frame');
        if (LPocketVal = nil) or (LPocketVal.JSONType <> jtNumber) or
           (not TryStrToInt64(LPocketVal.AsJSON, Result.TwoBarPockets[I].SplitFrame)) then
          raise EAudio.Create('Invalid two-bar pocket split_frame');
        LPocketVal := LPocketObj.Find('end_frame');
        if (LPocketVal = nil) or (LPocketVal.JSONType <> jtNumber) or
           (not TryStrToInt64(LPocketVal.AsJSON, Result.TwoBarPockets[I].EndFrame)) then
          raise EAudio.Create('Invalid two-bar pocket end_frame');
        if (LPocketObj.Find('bar_a') = nil) or (LPocketObj.Find('bar_a').JSONType <> jtObject) or
           (LPocketObj.Find('bar_b') = nil) or (LPocketObj.Find('bar_b').JSONType <> jtObject) then
          raise EAudio.Create('Two-bar pocket requires bar_a and bar_b objects');
        Result.TwoBarPockets[I].BarA := DecodeLearnedDrumPatternObject(LPocketObj.Objects['bar_a']);
        Result.TwoBarPockets[I].BarB := DecodeLearnedDrumPatternObject(LPocketObj.Objects['bar_b']);
        Result.TwoBarPockets[I].FromGrooveIdx := SmallInt(Max(-1, Min(MaximumLearnedDrumPatterns - 1, LPocketObj.Get('from_groove_idx', -1))));
        Result.TwoBarPockets[I].ToGrooveIdx := SmallInt(Max(-1, Min(MaximumLearnedDrumPatterns - 1, LPocketObj.Get('to_groove_idx', -1))));
        Result.TwoBarPockets[I].ChordMoved := LPocketObj.Get('chord_moved', False);
        Result.TwoBarPockets[I].ChordMovementKnown := LPocketObj.Get('chord_movement_known', False);
        Result.TwoBarPockets[I].LeadActiveA := Byte(Max(0, Min(8, LPocketObj.Get('lead_active_a', 0))));
        Result.TwoBarPockets[I].LeadActiveB := Byte(Max(0, Min(8, LPocketObj.Get('lead_active_b', 0))));
        Result.TwoBarPockets[I].EnergyDelta := Max(-1.0, Min(1.0, LPocketObj.Get('energy_delta', 0.0)));
        Result.TwoBarPockets[I].Weight := Max(0.0, LPocketObj.Get('weight', 0.0));
        if not ValidLearnedTwoBarPocket(Result.TwoBarPockets[I]) then
          raise EAudio.Create('Invalid two-bar pocket coordinates or adjacency');
      end;
      if LPocketCount > 0 then
        RebuildGrooveTransitionsFromPockets(Result);
    end;
    if (not Result.HasGrooveTrans) and LObj.Get('has_groove_trans', False) and
       (LObj.Find('groove_trans') <> nil) and (LObj.Find('groove_trans').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['groove_trans'];
      for R := 0 to Min(MaximumLearnedDrumPatterns - 1, LArr.Count - 1) do
        if LArr[R].JSONType = jtArray then
        begin
          LRow := TJSONArray(LArr[R]);
          for C := 0 to Min(MaximumLearnedDrumPatterns - 1, LRow.Count - 1) do
            Result.GrooveTrans[R, C] := Max(0.0, LRow[C].AsFloat);
        end;
      Result.HasGrooveTrans := True;
    end;
  end;
  Result.HasLearnedFxSpace := LObj.Get('has_learned_fx_space', False);
  if Result.HasLearnedFxSpace then
  begin
    if (LObj.Find('fx_weights') <> nil) and (LObj.Find('fx_weights').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['fx_weights'];
      for R := 0 to Min(StyleFxCount - 1, LArr.Count - 1) do
        Result.FxWeights[R] := Max(0.0, LArr[R].AsFloat);
    end;
    if (LObj.Find('fx_trans') <> nil) and (LObj.Find('fx_trans').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['fx_trans'];
      for R := 0 to Min(StyleFxCount - 1, LArr.Count - 1) do
        if LArr[R].JSONType = jtArray then
        begin
          LRow := TJSONArray(LArr[R]);
          for C := 0 to Min(StyleFxCount - 1, LRow.Count - 1) do
            Result.FxTrans[R, C] := Max(0.0, LRow[C].AsFloat);
        end;
    end;
    if (LObj.Find('arc_fx_cooccur') <> nil) and (LObj.Find('arc_fx_cooccur').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['arc_fx_cooccur'];
      for R := 0 to Min(StyleArcCount - 1, LArr.Count - 1) do
        if LArr[R].JSONType = jtArray then
        begin
          LRow := TJSONArray(LArr[R]);
          for C := 0 to Min(StyleFxCount - 1, LRow.Count - 1) do
            Result.ArcFxCooccur[R, C] := Max(0.0, LRow[C].AsFloat);
        end;
    end;
    if (LObj.Find('tex_fx_cooccur') <> nil) and (LObj.Find('tex_fx_cooccur').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['tex_fx_cooccur'];
      for R := 0 to Min(StyleTexCount - 1, LArr.Count - 1) do
        if LArr[R].JSONType = jtArray then
        begin
          LRow := TJSONArray(LArr[R]);
          for C := 0 to Min(StyleFxCount - 1, LRow.Count - 1) do
            Result.TexFxCooccur[R, C] := Max(0.0, LRow[C].AsFloat);
        end;
    end;
    Result.ObservedEchoBeatRatio := Max(0.25, Min(2.0, LObj.Get('observed_echo_beat_ratio', 0.75)));
    Result.ObservedKeyBloom01 := Max(0.0, Min(1.0, LObj.Get('observed_key_bloom', 0.0)));
    Result.ObservedModDepth01 := Max(0.0, Min(1.0, LObj.Get('observed_mod_depth', 0.0)));
  end;
  Result.HasBeatPhase := LObj.Get('has_beat_phase', False);
  if Result.HasBeatPhase then
  begin
    if (LObj.Find('beat_phase_prob') <> nil) and (LObj.Find('beat_phase_prob').JSONType = jtArray) then
    begin
      LArr := LObj.Arrays['beat_phase_prob'];
      for R := 0 to Min(2, LArr.Count - 1) do
        if LArr[R].JSONType = jtArray then
        begin
          LRow := TJSONArray(LArr[R]);
          for C := 0 to Min(11, LRow.Count - 1) do
            Result.BeatPhaseProb[R, C] := Max(0.0, Min(1.0, LRow[C].AsFloat));
        end;
    end;
    R := LObj.Get('learned_pulse_subdiv', 2);
    if R in [1, 2, 3, 4, 6] then Result.LearnedPulseSubdiv := R else Result.LearnedPulseSubdiv := 2;
    Result.LearnedTripletFeel01 := Max(0.0, Min(1.0, LObj.Get('learned_triplet_feel', 0.0)));
    Result.LearnedSyncopation01 := Max(0.0, Min(1.0, LObj.Get('learned_syncopation', 0.18)));
    Result.LearnedGallopFeel01 := Max(0.0, Min(1.0, LObj.Get('learned_gallop_feel', 0.0)));
    Result.LearnedRhythmicRest01 := Max(0.0, Min(1.0, LObj.Get('learned_rhythmic_rest', 0.15)));
    Result.LearnedMeterNumerator := Max(2, Min(7, LObj.Get('learned_meter_numerator', 4)));
    Result.LearnedMeterConfidence01 := Max(0.0, Min(1.0, LObj.Get('learned_meter_confidence', 0.0)));
  end;
  if (LObj.Find('form_tendencies_v1') <> nil) and (LObj.Find('form_tendencies_v1').JSONType = jtObject) then
  begin
    LPatObj := LObj.Objects['form_tendencies_v1'];
    Result.FormTendencies.Valid := True;
    Result.FormTendencies.ObservedBars := Max(0, LPatObj.Get('observed_bars', 0));
    Result.FormTendencies.ObservedTransitions := Max(0, LPatObj.Get('observed_transitions', 0));
    Result.FormTendencies.OpeningSparsity01 := Max(0.0, Min(1.0, LPatObj.Get('opening_sparsity', 0.0)));
    Result.FormTendencies.ContrastCadenceBars := Max(1.0, Min(16.0, LPatObj.Get('contrast_cadence_bars', 4.0)));
    Result.FormTendencies.DynamicSpread01 := Max(0.0, Min(1.0, LPatObj.Get('dynamic_spread', 0.0)));
    Result.FormTendencies.DropRate01 := Max(0.0, Min(1.0, LPatObj.Get('drop_rate', 0.0)));
    Result.FormTendencies.LiftRate01 := Max(0.0, Min(1.0, LPatObj.Get('lift_rate', 0.0)));
    Result.FormTendencies.ChordChangeRate01 := Max(0.0, Min(1.0, LPatObj.Get('chord_change_rate', 0.0)));
    Result.FormTendencies.BassHoldRatio01 := Max(0.0, Min(1.0, LPatObj.Get('bass_hold_ratio', 0.0)));
    Result.FormTendencies.BassKitOffsetMs := Max(-250.0, Min(250.0, LPatObj.Get('bass_kit_offset_ms', 0.0)));
  end;
end;

procedure AddSharedRiff(const ATarget: TJSONObject; const ARiff: TSharedRiff);
var
  LRows: TJSONArray;
  LStep: Integer;
begin
  LRows := nil;
  for LStep := 0 to High(ARiff) do
    if ARiff[LStep].Partners <> 0 then
    begin
      if LRows = nil then
      begin
        LRows := TJSONArray.Create;
        ATarget.Add('shared_riff', LRows);
      end;
      LRows.Add(TJSONObject.Create(['step', LStep, 'semitones', ARiff[LStep].Semitones,
        'partners', ARiff[LStep].Partners, 'attacks', ARiff[LStep].Attacks]));
    end;
end;

function DecodeSharedRiff(const AValue: TJSONData): TSharedRiff;
var
  LRows: TJSONArray;
  LRow: TJSONObject;
  LStep: Integer;
  LPrevious: Integer;
  I: Integer;

  function Field(const AKey: String; const ALow, AHigh: Integer): Integer;
  var
    LValue: TJSONData;
  begin
    LValue := LRow.Find(AKey);
    if (LValue = nil) or (LValue.JSONType <> jtNumber) or
       (LValue.AsFloat < ALow) or (LValue.AsFloat > AHigh) or
       (Frac(LValue.AsFloat) <> 0) then
      raise EAudio.Create('Invalid shared riff ' + AKey);
    Result := LValue.AsInteger;
  end;

begin
  Result := Default(TSharedRiff);
  if AValue = nil then
    Exit;
  if (AValue.JSONType <> jtArray) or (AValue.Count > Length(Result)) then
    raise EAudio.Create('Invalid shared riff steps');
  LRows := TJSONArray(AValue);
  LPrevious := -1;
  for I := 0 to LRows.Count - 1 do
  begin
    if LRows[I].JSONType <> jtObject then
      raise EAudio.Create('Invalid shared riff row');
    LRow := LRows.Objects[I];
    LStep := Field('step', LPrevious + 1, High(Result));
    LPrevious := LStep;
    Result[LStep].Semitones := Field('semitones', -11, 11);
    Result[LStep].Partners := Field('partners', 1, RiffHarmony or RiffLead);
    Result[LStep].Attacks := Field('attacks', 0, RiffHarmony or RiffLead);
    if (Result[LStep].Attacks and Result[LStep].Partners) <> Result[LStep].Attacks then
      raise EAudio.Create('Shared riff attack has no matching partner');
  end;
end;

function EncodePitchPairs(const ACells: array of TPitchPairCell): TJSONArray;
var
  I, H: Integer;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(ACells) do
    for H := 0 to 1 do
      with ACells[I][H] do
        if Approach <> 0 then
          Result.Add(TJSONArray.Create([I, H, Lower, Upper, ResolveTo, Approach]))
        else if ResolveTo <> 0 then
          Result.Add(TJSONArray.Create([I, H, Lower, Upper, ResolveTo]))
        else if Lower <> 0 then Result.Add(TJSONArray.Create([I, H, Lower, Upper]));
end;

function DecodePitchPairs(const AValue: TJSONData; const ABreaks: TMusicalProposalFlags): TPitchPairCells;
var
  I, H, K, LPrevious: Integer;
  LRow: TJSONData;
  function Number(const AIndex, ALimit: Integer): Integer;
  var
    V: TJSONData;
  begin
    V := TJSONArray(LRow)[AIndex];
    if (V.JSONType <> jtNumber) or (V.AsFloat < 0) or
      (V.AsFloat > ALimit) or (Frac(V.AsFloat) <> 0) then
      raise EAudio.Create('Invalid observed pitch pair value');
    Result := V.AsInteger;
  end;
begin
  Result := nil;
  if (AValue.JSONType <> jtArray) or (AValue.Count > 2 * Length(ABreaks)) then
    raise EAudio.Create('Invalid observed pitch pairs');
  SetLength(Result, Length(ABreaks));
  LPrevious := -1;
  for K := 0 to AValue.Count - 1 do
  begin
    LRow := TJSONArray(AValue)[K];
    if (LRow.JSONType <> jtArray) or not (LRow.Count in [4, 5, 6]) then
      raise EAudio.Create('Expected step, half, two pitches and optional resolution and approach');
    I := Number(0, High(ABreaks));
    H := Number(1, 1);
    Result[I][H].Lower := Number(2, 127);
    Result[I][H].Upper := Number(3, 127);
    if LRow.Count = 6 then
    begin
      Result[I][H].Approach := Number(5, 127);
      if (Result[I][H].Approach = 0) or (I = 0) or not ABreaks[I - 1] then
        raise EAudio.Create('Unsupported pitch pair approach');
    end;
    if LRow.Count >= 5 then
    begin
      Result[I][H].ResolveTo := Number(4, 127);
      if (LRow.Count = 5) and (Result[I][H].ResolveTo = 0) then
        raise EAudio.Create('Empty pitch pair resolution');
    end;
    if (2 * I + H <= LPrevious) or (Result[I][H].Lower = 0) or
      not ValidPitchPairCell(Result[I], ABreaks[I]) then
      raise EAudio.Create('Invalid or unsupported observed pitch pair');
    LPrevious := 2 * I + H;
  end;
end;

function EncodeReplyLink(const ALink: TReplyLink): TJSONObject;
begin
  Result := TJSONObject.Create(['first_step', ALink.First, 'second_step', ALink.Second,
    'steps', ALink.Span, 'lag_frames', ALink.LagFrames, 'similarity_1000', ALink.Similarity1000]);
end;

function DecodeReplyLink(const ARow: TJSONData; const ACells: Integer;
  const AFrames: Int64): TReplyLink;
  function Number(const AName: String): Integer;
  var
    V: TJSONData;
  begin
    V := TJSONObject(ARow).Find(AName);
    if (V = nil) or (V.JSONType <> jtNumber) or (V.AsFloat < 0) or
      (V.AsFloat > High(Integer)) or (Frac(V.AsFloat) <> 0) then
      raise EAudio.Create('Invalid reply link field ' + AName);
    Result := V.AsInteger;
  end;
begin
  if (ARow = nil) or (ARow.JSONType <> jtObject) then
    raise EAudio.Create('Expected a reply link object');
  Result.First := Number('first_step');
  Result.Second := Number('second_step');
  Result.Span := Number('steps');
  Result.LagFrames := Number('lag_frames');
  Result.Similarity1000 := Number('similarity_1000');
  if not ValidReplyLink(Result, ACells, AFrames) then
    raise EAudio.Create('Invalid reply link range or evidence');
end;

{ Sparse rows [step, action, count, offset, delta1, delta2, touches].
  An empty list records a passage without usable measurements. }
function EncodeExampleTouches(const ASteps: TExampleTouchSteps): TJSONArray;
var
  I: Integer;
  LRow, LTouches: TJSONArray;
begin
  if Length(ASteps) <> 16 then raise EAudio.Create('Invalid source touch span');
  Result := TJSONArray.Create;
  try
    for I := 0 to 15 do
      with ASteps[I] do
      begin
        if Action = lmsRest then Continue;
        LTouches := EncodeLeadTouches(Touches, SubCount);
        if LTouches = nil then Continue;
        LRow := TJSONArray.Create([I, Ord(Action), Integer(SubCount), Integer(SubOffsetQ),
          Integer(SubDelta1), Integer(SubDelta2)]);
        Result.Add(LRow);
        LRow.Add(LTouches);
      end;
  except
    Result.Free;
    raise;
  end;
end;

function DecodeExampleTouches(const AData: TJSONData; const ALead: TLeadContour): TExampleTouchSteps;
var
  I, S, LLast: Integer;
  LRow: TJSONArray;
  function ReadInt(const N, AMin, AMax: Integer): Integer;
  begin
    if (LRow[N].JSONType <> jtNumber) or (LRow[N].AsFloat < AMin) or
       (LRow[N].AsFloat > AMax) or (Frac(LRow[N].AsFloat) <> 0) then
      raise EAudio.Create('Invalid source touch field');
    Result := LRow.Integers[N];
  end;
begin
  Result := nil;
  if AData = nil then Exit;
  if (AData.JSONType <> jtArray) or (TJSONArray(AData).Count > 16) then
    raise EAudio.Create('Invalid source touch steps');
  SetLength(Result, 16);
  LLast := -1;
  for I := 0 to TJSONArray(AData).Count - 1 do
  begin
    if TJSONArray(AData)[I].JSONType <> jtArray then raise EAudio.Create('Invalid source touch row');
    LRow := TJSONArray(AData).Arrays[I];
    if (LRow.Count <> 7) or (LRow[6].JSONType <> jtArray) then
      raise EAudio.Create('Invalid source touch shape');
    S := ReadInt(0, LLast + 1, 15);
    LLast := S;
    with Result[S] do
    begin
      Action := TLearnedMotifStepAction(ReadInt(1, Ord(lmsAttack), Ord(lmsHold)));
      if (Action = lmsAttack) <> (S in ALead.Known) then raise EAudio.Create('Unmatched source attack');
      SubCount := ReadInt(2, 1, 3);
      SubOffsetQ := ReadInt(3, 0, 3);
      SubDelta1 := ReadInt(4, -12, 12);
      SubDelta2 := ReadInt(5, -12, 12);
      Touches := DecodeLeadTouches(LRow[6], SubCount);
    end;
  end;
end;

function EncodeMotifExample(const AExample: TMotifExample): TJSONObject;
var
  LNotes: TJSONArray;
  LBacking: TJSONObject;
  I: Integer;
begin
  if ((AExample.Backing.SplitFrame <> 0) or (AExample.Backing.Known <> 0) or
      (AExample.Backing.Silent <> 0) or (AExample.Backing.BassAttack <> 0) or
      (AExample.Backing.BassHold <> 0) or (AExample.Backing.Kit[0] <> 0) or
      (AExample.Backing.Kit[1] <> 0) or (AExample.Backing.Kit[2] <> 0)) and
     not ValidMotifBacking(AExample) then
    raise EAudio.Create('Invalid motif backing observation');
  Result := TJSONObject.Create(['source_id', AExample.SourceId, 'sample_rate', AExample.SampleRate,
    'first_frame', AExample.FirstFrame, 'end_frame', AExample.EndFrame]);
  try
    if AExample.Backing.SplitFrame <> 0 then
    begin
      LBacking := TJSONObject.Create(['split_frame', AExample.Backing.SplitFrame,
        'known', Integer(AExample.Backing.Known),
        'silent', Integer(AExample.Backing.Silent),
        'bass_attack', Integer(AExample.Backing.BassAttack),
        'bass_hold', Integer(AExample.Backing.BassHold)]);
      LBacking.Add('kit', TJSONArray.Create([Integer(AExample.Backing.Kit[0]),
        Integer(AExample.Backing.Kit[1]), Integer(AExample.Backing.Kit[2])]));
      Result.Add('backing_v1', LBacking);
    end;
    if Length(AExample.TouchSteps) > 0 then
      Result.Add('lead_touch_steps', EncodeExampleTouches(AExample.TouchSteps));
    if AExample.Lead.Known <> [] then
    begin
      LNotes := TJSONArray.Create;
      Result.Add('lead_attacks', LNotes);
      for I := 0 to 15 do
        if I in AExample.Lead.Known then LNotes.Add(AExample.Lead.Pitch[I])
        else LNotes.Add(-1);
    end;
    if AExample.Lead.BassMatches <> [] then
    begin
      LNotes := TJSONArray.Create;
      Result.Add('lead_bass_steps', LNotes);
      for I := 0 to 15 do
        if I in AExample.Lead.BassMatches then LNotes.Add(I);
    end;
    if AExample.Lead.BackingBreaks <> [] then
    begin
      LNotes := TJSONArray.Create;
      Result.Add('backing_break_steps', LNotes);
      for I := 0 to 15 do
        if I in AExample.Lead.BackingBreaks then LNotes.Add(I);
      LNotes := EncodePitchPairs(AExample.Lead.Pairs);
      if LNotes.Count > 0 then Result.Add('lead_pairs', LNotes)
      else LNotes.Free;
    end;
    if AExample.ReplyLink.Span > 0 then
      Result.Add('reply_link', EncodeReplyLink(AExample.ReplyLink));
    if AExample.ReplyLowPercent > 0 then
      Result.Add('reply_low_rms_pct', AExample.ReplyLowPercent);
    with AExample.Recurrence do
      if Lag > 0 then
        Result.Add('recurrence', TJSONObject.Create(['lag_phrases', Lag,
          'role', Role, 'shift', Shift, 'matches', Matches, 'lead_matches', LeadMatches,
          'first_frame', FirstFrame, 'end_frame', EndFrame]));
  except
    Result.Free;
    raise;
  end;
end;

function EncodeLearnedMotifBank(const ABank: TLearnedMotifBank): TJSONObject;
var
  LMotifsArr, LPrevArr, LActArr, LRelArr, LAccArr: TJSONArray;
  LSubCntArr, LSubOffArr, LSubD1Arr, LSubD2Arr, LExprArr, LTouch: TJSONArray;
  LMObj: TJSONObject;
  I, S, R, C: Integer;
  LHasSub: Boolean;
  LFlatRoleTrans: array[0..StyleRoleCount * StyleRoleCount - 1] of Double;
begin
  Result := TJSONObject.Create;
  try
    Result.Add('format', 'pythian.wfc.learned-motifs.v1');
    Result.Add('valid', ABank.Valid);
    Result.Add('version', ABank.Version);
    Result.Add('policy', ABank.Policy);
    Result.Add('source_phrase_count', ABank.SourcePhraseCount);
    AddWindowCounts(Result, ABank.WindowCounts);
    if Length(ABank.Entrances) > 0 then
    begin
      LPrevArr := TJSONArray.Create;
      Result.Add('kept_entrances', LPrevArr);
      for I := 0 to High(ABank.Entrances) do
        LPrevArr.Add(TJSONObject.Create(['job_id', ABank.Entrances[I].JobId,
          'end_step', ABank.Entrances[I].EndStep, 'locked', ABank.Entrances[I].Locked]));
    end;
    Result.Add('motif_count', Length(ABank.Motifs));
    Result.Add('origin_summary', ABank.OriginSummary);
    Result.Add('summary', SummarizeLearnedMotifBank(ABank));
    if not ABank.Valid then Exit;

    if ABank.MeanPhraseSteps > 0.0 then Result.Add('mean_phrase_steps', R4(ABank.MeanPhraseSteps));
    if ABank.MeanBreathSteps > 0.0 then Result.Add('mean_breath_steps', R4(ABank.MeanBreathSteps));
    if ABank.StrongBeatOnsetRatio > 0.0 then Result.Add('strong_beat_onset_ratio', R4(ABank.StrongBeatOnsetRatio));
    if ABank.CadenceToneRatio > 0.0 then Result.Add('cadence_tone_ratio', R4(ABank.CadenceToneRatio));
    if ABank.SubBeatRunRatio > 0.0 then Result.Add('sub_beat_run_ratio', R4(ABank.SubBeatRunRatio));
    if ABank.OffBeatEntryRatio > 0.0 then Result.Add('off_beat_entry_ratio', R4(ABank.OffBeatEntryRatio));
    if ABank.DynamicContourSpan > 0.0 then Result.Add('dynamic_contour_span', R4(ABank.DynamicContourSpan));
    Result.Add('unison_riff_ratio', R4(ABank.UnisonRiffRatio01));
    Result.Add('role_weights', EncodeDoubleVec(ABank.RoleWeights));
    Result.Add('density_weights', EncodeDoubleVec(ABank.DensityWeights));
    for R := 0 to StyleRoleCount - 1 do
      for C := 0 to StyleRoleCount - 1 do
        LFlatRoleTrans[R * StyleRoleCount + C] := ABank.RoleTrans[R, C];
    Result.Add('role_trans', EncodeDoubleMat(LFlatRoleTrans, StyleRoleCount, StyleRoleCount));

    LMotifsArr := TJSONArray.Create;
    Result.Add('motifs', LMotifsArr);
    LPrevArr := TJSONArray.Create;
    Result.Add('motifs_preview', LPrevArr);
    for I := 0 to High(ABank.Motifs) do
    begin
      LMObj := TJSONObject.Create;
      LMotifsArr.Add(LMObj);
      LActArr := TJSONArray.Create;
      LRelArr := TJSONArray.Create;
      LAccArr := TJSONArray.Create;
      for S := 0 to 15 do
      begin
        LActArr.Add(Ord(ABank.Motifs[I].Action[S]));
        LRelArr.Add(ABank.Motifs[I].RelSemitone[S]);
        LAccArr.Add(ABank.Motifs[I].Accent[S]);
      end;
      LMObj.Add('actions', LActArr);
      LMObj.Add('rel_semitones', LRelArr);
      LMObj.Add('accents', LAccArr);
      AddSharedRiff(LMObj, ABank.Motifs[I].SharedRiff);
      LHasSub := False;
      for S := 0 to 15 do
        if (ABank.Motifs[I].SubCount[S] >= 1) or (ABank.Motifs[I].SubOffsetQ[S] > 0) or
           (ABank.Motifs[I].ExprFlags[S] <> 0) then
        begin
          LHasSub := True;
          Break;
        end;
      if LHasSub then
      begin
        { Validate touches before allocating parallel arrays; keep original key order. }
        for S := 0 to 15 do
        begin
          LTouch := EncodeLeadTouches(ABank.Motifs[I].Touches[S], ABank.Motifs[I].SubCount[S]);
          if LTouch <> nil then
          begin
            if LMObj.Find('lead_touches') = nil then LMObj.Add('lead_touches', TJSONArray.Create);
            while LMObj.Arrays['lead_touches'].Count < S do LMObj.Arrays['lead_touches'].Add;
            LMObj.Arrays['lead_touches'].Add(LTouch);
          end;
        end;
        LSubCntArr := TJSONArray.Create;
        LSubOffArr := TJSONArray.Create;
        LSubD1Arr := TJSONArray.Create;
        LSubD2Arr := TJSONArray.Create;
        LExprArr := TJSONArray.Create;
        for S := 0 to 15 do
        begin
          LSubCntArr.Add(ABank.Motifs[I].SubCount[S]);
          LSubOffArr.Add(ABank.Motifs[I].SubOffsetQ[S]);
          LSubD1Arr.Add(ABank.Motifs[I].SubDelta1[S]);
          LSubD2Arr.Add(ABank.Motifs[I].SubDelta2[S]);
          LExprArr.Add(ABank.Motifs[I].ExprFlags[S]);
        end;
        LMObj.Add('sub_counts', LSubCntArr);
        LMObj.Add('sub_offsets', LSubOffArr);
        LMObj.Add('sub_delta1', LSubD1Arr);
        LMObj.Add('sub_delta2', LSubD2Arr);
        LMObj.Add('expr_flags', LExprArr);
      end;
      LMObj.Add('active_steps', ABank.Motifs[I].ActiveSteps);
      LMObj.Add('rest_steps', ABank.Motifs[I].RestSteps);
      LMObj.Add('distinct_pitches', ABank.Motifs[I].DistinctPitches);
      LMObj.Add('mean_interval', R4(ABank.Motifs[I].MeanInterval));
      LMObj.Add('weight', R4(ABank.Motifs[I].Weight));
      LMObj.Add('source_tag', ABank.Motifs[I].SourceTag);
      if ABank.Motifs[I].ExampleCount > 0 then
      begin
        LMObj.Add('examples', TJSONArray.Create);
        for S := 0 to ABank.Motifs[I].ExampleCount - 1 do
          LMObj.Arrays['examples'].Add(EncodeMotifExample(ABank.Motifs[I].Examples[S]));
      end;
      LMObj.Add('preview', SummarizeMotifItem(ABank.Motifs[I]));
      LPrevArr.Add(SummarizeMotifItem(ABank.Motifs[I]));
    end;
  except
    Result.Free;
    raise;
  end;
end;

function DecodeLeadAttacks(const AValue, ABreaks, APairs, ABass: TJSONData): TLeadContour;
var
  LBreaks: TMusicalProposalFlags;
  LPairs: TPitchPairCells;
  I: Integer;
begin
  Result := Default(TLeadContour);
  if (APairs <> nil) and (ABreaks = nil) then raise EAudio.Create('Pitch pairs require measured breaks');
  if (AValue = nil) and (ABreaks = nil) and (ABass = nil) then Exit;
  if AValue = nil then raise EAudio.Create('Backing evidence requires observed lead attacks');
  Result.Known := ReadObservedAttacks(AValue);
  for I in Result.Known do Result.Pitch[I] := TJSONArray(AValue).Integers[I];
  Result.BassMatches := ReadLinkedSteps(ABass, Result.Known, 'bass match');
  Result.BackingBreaks := ReadLinkedSteps(ABreaks, Result.Known, 'backing break');
  if APairs <> nil then
  begin
    SetLength(LBreaks, 16);
    for I := 0 to 15 do LBreaks[I] := I in Result.BackingBreaks;
    LPairs := DecodePitchPairs(APairs, LBreaks);
    for I := 0 to 15 do Result.Pairs[I] := LPairs[I];
  end;
end;

function DecodeLearnedMotifBank(const AValue: TJSONData): TLearnedMotifBank;
var
  LExample: TMotifExample;
  LKept: TKeptEntrance;
  LExampleObj, LReturn: TJSONObject;
  LContrast, LBackingValue, LField: TJSONData;
  LObj, LMObj: TJSONObject;
  LArr, LRow, LActArr, LRelArr, LAccArr: TJSONArray;
  I, S, R, C, LCount: Integer;
  LBackingNumber: Int64;
  function BackingNumber(const AObject: TJSONObject; const AName: String;
    const AMaximum: Int64): Int64;
  begin
    LField := AObject.Find(AName);
    if (LField = nil) or (LField.JSONType <> jtNumber) or
       not TryStrToInt64(LField.AsJSON, LBackingNumber) or
       (LBackingNumber < 0) or (LBackingNumber > AMaximum) then
      raise EAudio.Create('Invalid motif backing field ' + AName);
    Result := LBackingNumber;
  end;
begin
  Result := DefaultLearnedMotifBank;
  if (AValue = nil) or (AValue.JSONType <> jtObject) then Exit;
  LObj := TJSONObject(AValue);
  if not LObj.Get('valid', False) then Exit;

  Result.Valid := True;
  Result.Version := LObj.Get('version', StyleLearnerVersion);
  Result.Policy := LObj.Get('policy', StyleLearnerPolicy);
  Result.SourcePhraseCount := Max(0, LObj.Get('source_phrase_count', 0));
  Result.WindowCounts := ReadWindowCounts(LObj, Result.SourcePhraseCount);
  if LObj.Find('kept_entrances') <> nil then
  begin
    if (LObj.Find('kept_entrances').JSONType <> jtArray) or
       (LObj.Arrays['kept_entrances'].Count > 64) then
      raise EAudio.Create('Invalid saved entrances');
    LArr := LObj.Arrays['kept_entrances'];
    for I := 0 to LArr.Count - 1 do
    begin
      if LArr[I].JSONType <> jtObject then raise EAudio.Create('Invalid entrance');
      LMObj := LArr.Objects[I];
      if (LMObj.Find('locked') = nil) or (LMObj.Find('locked').JSONType <> jtBoolean) or
         (LMObj.Find('end_step') = nil) or (LMObj.Find('end_step').JSONType <> jtNumber) or
         (LMObj.Floats['end_step'] <> LMObj.Integers['end_step']) then
        raise EAudio.Create('Invalid saved entrance lock or step');
      LKept.JobId := LMObj.Get('job_id', '');
      LKept.EndStep := LMObj.Integers['end_step'];
      LKept.Locked := LMObj.Booleans['locked'];
      KeepEntrance(Result, LKept);
    end;
  end;
  Result.OriginSummary := LObj.Get('origin_summary', '');
  Result.MeanPhraseSteps := Max(0.0, Min(16.0, LObj.Get('mean_phrase_steps', 0.0)));
  Result.MeanBreathSteps := Max(0.0, Min(16.0, LObj.Get('mean_breath_steps', 0.0)));
  Result.StrongBeatOnsetRatio := Max(0.0, Min(1.0, LObj.Get('strong_beat_onset_ratio', 0.0)));
  Result.CadenceToneRatio := Max(0.0, Min(1.0, LObj.Get('cadence_tone_ratio', 0.0)));
  Result.SubBeatRunRatio := Max(0.0, Min(1.0, LObj.Get('sub_beat_run_ratio', 0.0)));
  Result.OffBeatEntryRatio := Max(0.0, Min(1.0, LObj.Get('off_beat_entry_ratio', 0.0)));
  Result.DynamicContourSpan := Max(0.0, Min(1.0, LObj.Get('dynamic_contour_span', 0.0)));
  Result.UnisonRiffRatio01 := Max(0.0, Min(1.0, LObj.Get('unison_riff_ratio', 0.0)));

  if (LObj.Find('role_weights') <> nil) and (LObj.Find('role_weights').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['role_weights'];
    for R := 0 to Min(StyleRoleCount - 1, LArr.Count - 1) do
      Result.RoleWeights[R] := Max(0.0, LArr[R].AsFloat);
  end;
  if (LObj.Find('density_weights') <> nil) and (LObj.Find('density_weights').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['density_weights'];
    for R := 0 to Min(StyleDensCount - 1, LArr.Count - 1) do
      Result.DensityWeights[R] := Max(0.0, LArr[R].AsFloat);
  end;
  if (LObj.Find('role_trans') <> nil) and (LObj.Find('role_trans').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['role_trans'];
    for R := 0 to Min(StyleRoleCount - 1, LArr.Count - 1) do
      if LArr[R].JSONType = jtArray then
      begin
        LRow := TJSONArray(LArr[R]);
        for C := 0 to Min(StyleRoleCount - 1, LRow.Count - 1) do
          Result.RoleTrans[R, C] := Max(0.0, LRow[C].AsFloat);
      end;
  end;

  if (LObj.Find('motifs') <> nil) and (LObj.Find('motifs').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['motifs'];
    LCount := Min(MaximumLearnedMotifs, LArr.Count);
    SetLength(Result.Motifs, LCount);
    for I := 0 to LCount - 1 do
    begin
      Result.Motifs[I] := Default(TLearnedMotifItem);
      if LArr[I].JSONType <> jtObject then Continue;
      LMObj := LArr.Objects[I];
      Result.Motifs[I].SharedRiff := DecodeSharedRiff(LMObj.Find('shared_riff'));
      if (LMObj.Find('actions') <> nil) and (LMObj.Find('actions').JSONType = jtArray) then
      begin
        LActArr := LMObj.Arrays['actions'];
        for S := 0 to Min(15, LActArr.Count - 1) do
          Result.Motifs[I].Action[S] := TLearnedMotifStepAction(Max(0, Min(2, LActArr.Integers[S])));
      end;
      if (LMObj.Find('rel_semitones') <> nil) and (LMObj.Find('rel_semitones').JSONType = jtArray) then
      begin
        LRelArr := LMObj.Arrays['rel_semitones'];
        for S := 0 to Min(15, LRelArr.Count - 1) do
          Result.Motifs[I].RelSemitone[S] := Max(-12, Min(24, LRelArr.Integers[S]));
      end;
      if (LMObj.Find('accents') <> nil) and (LMObj.Find('accents').JSONType = jtArray) then
      begin
        LAccArr := LMObj.Arrays['accents'];
        for S := 0 to Min(15, LAccArr.Count - 1) do
          Result.Motifs[I].Accent[S] := Byte(Max(0, Min(127, LAccArr.Integers[S])));
      end;
      if (LMObj.Find('sub_counts') <> nil) and (LMObj.Find('sub_counts').JSONType = jtArray) then
      begin
        LAccArr := LMObj.Arrays['sub_counts'];
        for S := 0 to Min(15, LAccArr.Count - 1) do
          Result.Motifs[I].SubCount[S] := Byte(Max(0, Min(3, LAccArr.Integers[S])));
      end;
      if (LMObj.Find('sub_offsets') <> nil) and (LMObj.Find('sub_offsets').JSONType = jtArray) then
      begin
        LAccArr := LMObj.Arrays['sub_offsets'];
        for S := 0 to Min(15, LAccArr.Count - 1) do
          Result.Motifs[I].SubOffsetQ[S] := Byte(Max(0, Min(3, LAccArr.Integers[S])));
      end;
      if (LMObj.Find('sub_delta1') <> nil) and (LMObj.Find('sub_delta1').JSONType = jtArray) then
      begin
        LAccArr := LMObj.Arrays['sub_delta1'];
        for S := 0 to Min(15, LAccArr.Count - 1) do
          Result.Motifs[I].SubDelta1[S] := ShortInt(Max(-12, Min(12, LAccArr.Integers[S])));
      end;
      if (LMObj.Find('sub_delta2') <> nil) and (LMObj.Find('sub_delta2').JSONType = jtArray) then
      begin
        LAccArr := LMObj.Arrays['sub_delta2'];
        for S := 0 to Min(15, LAccArr.Count - 1) do
          Result.Motifs[I].SubDelta2[S] := ShortInt(Max(-12, Min(12, LAccArr.Integers[S])));
      end;
      if (LMObj.Find('expr_flags') <> nil) and (LMObj.Find('expr_flags').JSONType = jtArray) then
      begin
        LAccArr := LMObj.Arrays['expr_flags'];
        for S := 0 to Min(15, LAccArr.Count - 1) do
          Result.Motifs[I].ExprFlags[S] := Byte(Max(0, Min(255, LAccArr.Integers[S])));
      end;
      if LMObj.Find('lead_touches') <> nil then
      begin
        if (LMObj.Find('lead_touches').JSONType <> jtArray) or
           (LMObj.Arrays['lead_touches'].Count > 16) then raise EAudio.Create('Invalid lead steps');
        LAccArr := LMObj.Arrays['lead_touches'];
        for S := 0 to LAccArr.Count - 1 do
          Result.Motifs[I].Touches[S] := DecodeLeadTouches(LAccArr[S], Result.Motifs[I].SubCount[S]);
      end;
      Result.Motifs[I].ActiveSteps := Byte(Max(0, Min(16, LMObj.Get('active_steps', 0))));
      Result.Motifs[I].RestSteps := Byte(Max(0, Min(16, LMObj.Get('rest_steps', 0))));
      Result.Motifs[I].DistinctPitches := Byte(Max(0, Min(16, LMObj.Get('distinct_pitches', 0))));
      Result.Motifs[I].MeanInterval := Max(0.0, LMObj.Get('mean_interval', 0.0));
      Result.Motifs[I].Weight := Max(0.001, LMObj.Get('weight', 0.1));
      Result.Motifs[I].SourceTag := LMObj.Get('source_tag', Result.OriginSummary);
      if LMObj.Find('examples') <> nil then
      begin
        LRow := LMObj.Arrays['examples'];
        if LRow.Count > MaximumMotifExamples then
          raise EAudio.Create('Too many source examples for a motif');
        for S := 0 to LRow.Count - 1 do
        begin
          LExampleObj := LRow.Objects[S];
          LExample := Default(TMotifExample);
          LExample.SourceId := LExampleObj.Get('source_id', '');
          LExample.SampleRate := LExampleObj.Get('sample_rate', 0);
          LExample.FirstFrame := LExampleObj.Get('first_frame', Int64(-1));
          LExample.EndFrame := LExampleObj.Get('end_frame', Int64(-1));
          LBackingValue := LExampleObj.Find('backing_v1');
          if LBackingValue <> nil then
          begin
            if LBackingValue.JSONType <> jtObject then
              raise EAudio.Create('Invalid motif backing observation');
            LReturn := TJSONObject(LBackingValue);
            LExample.Backing.SplitFrame := BackingNumber(LReturn, 'split_frame', High(Int64));
            LExample.Backing.Known := Word(BackingNumber(LReturn, 'known', High(Word)));
            LExample.Backing.Silent := Word(BackingNumber(LReturn, 'silent', High(Word)));
            LExample.Backing.BassAttack := Word(BackingNumber(LReturn, 'bass_attack', High(Word)));
            LExample.Backing.BassHold := Word(BackingNumber(LReturn, 'bass_hold', High(Word)));
            LField := LReturn.Find('kit');
            if (LField = nil) or (LField.JSONType <> jtArray) or (LField.Count <> 3) then
              raise EAudio.Create('Invalid motif backing kit');
            for C := 0 to 2 do
            begin
              LField := TJSONArray(LReturn.Find('kit'))[C];
              if (LField.JSONType <> jtNumber) or not TryStrToInt64(LField.AsJSON, LBackingNumber) or
                 (LBackingNumber < 0) or (LBackingNumber > High(Word)) then
                raise EAudio.Create('Invalid motif backing kit mask');
              LExample.Backing.Kit[C] := Word(LBackingNumber);
            end;
            if (LExample.Backing.SplitFrame <= 0) or not ValidMotifBacking(LExample) then
              raise EAudio.Create('Invalid motif backing observation');
          end;
          LExample.Lead := DecodeLeadAttacks(LExampleObj.Find('lead_attacks'),
            LExampleObj.Find('backing_break_steps'), LExampleObj.Find('lead_pairs'),
            LExampleObj.Find('lead_bass_steps'));
          LExample.TouchSteps := DecodeExampleTouches(LExampleObj.Find('lead_touch_steps'), LExample.Lead);
          if LExampleObj.Find('reply_link') <> nil then
          begin
            if (LExample.FirstFrame < 0) or (LExample.EndFrame <= LExample.FirstFrame) then
              raise EAudio.Create('Missing source clock for a reply link');
            LExample.ReplyLink := DecodeReplyLink(LExampleObj.Find('reply_link'), 16,
              LExample.EndFrame - LExample.FirstFrame);
          end;
          LContrast := LExampleObj.Find('reply_low_rms_pct');
          if LContrast <> nil then
          begin
            if (LExample.ReplyLink.Span = 0) or (LContrast.JSONType <> jtNumber) or
               (LContrast.AsFloat < 1) or (LContrast.AsFloat > 50) or (Frac(LContrast.AsFloat) <> 0) then
              raise EAudio.Create('Invalid reply low-band level');
            LExample.ReplyLowPercent := LContrast.AsInteger;
          end;
          if LExampleObj.Find('recurrence') <> nil then
          begin
            if LExampleObj.Find('recurrence').JSONType <> jtObject then
              raise EAudio.Create('Invalid motif recurrence');
            LReturn := LExampleObj.Objects['recurrence'];
            with LExample.Recurrence do
            begin
              Lag := LReturn.Get('lag_phrases', -1);
              if Lag < 1 then raise EAudio.Create('Invalid motif return interval');
              Role := LReturn.Get('role', -1);
              Shift := LReturn.Get('shift', -1);
              Matches := LReturn.Get('matches', -1);
              LeadMatches := LReturn.Get('lead_matches', -1);
              FirstFrame := LReturn.Get('first_frame', Int64(-1));
              EndFrame := LReturn.Get('end_frame', Int64(-1));
            end;
          end;
          if not AddMotifExample(Result.Motifs[I], LExample) then
            raise EAudio.Create('Invalid or duplicate motif source example');
        end;
      end;
    end;
  end;
end;

function EncodeLearnedOrchestrationCorpus(const ACorpus: TLearnedOrchestrationCorpus): TJSONObject;
var
  LVoicesArr, LArcAuxArr, LTexAuxArr, LKitTransArr, LAuxTransArr, LRow: TJSONArray;
  LVObj: TJSONObject;
  I, J, N: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('format', 'pythian.wfc.learned-orchestration.v1');
  Result.Add('valid', ACorpus.Valid);
  Result.Add('version', ACorpus.Version);
  Result.Add('source_window_count', ACorpus.SourceWindowCount);
  AddWindowCounts(Result, ACorpus.WindowCounts);
  Result.Add('origin_summary', ACorpus.OriginSummary);
  Result.Add('summary', SummarizeLearnedOrchestrationCorpus(ACorpus));
  N := Length(ACorpus.Voices);
  if (not ACorpus.Valid) or (N = 0) then Exit;

  LVoicesArr := TJSONArray.Create;
  for I := 0 to N - 1 do
  begin
    LVObj := TJSONObject.Create;
    LVObj.Add('id', ACorpus.Voices[I].InstrumentId);
    LVObj.Add('weight', R4(ACorpus.Voices[I].ObservedWeight));
    LVObj.Add('authored', ACorpus.Voices[I].AuthoredBoost);
    if ACorpus.Voices[I].BassTimbre.Valid then
      LVObj.Add('bass_timbre', EncodeVoiceTimbreVec(ACorpus.Voices[I].BassTimbre));
    if ACorpus.Voices[I].HarmTimbre.Valid then
      LVObj.Add('harm_timbre', EncodeVoiceTimbreVec(ACorpus.Voices[I].HarmTimbre));
    if ACorpus.Voices[I].LeadTimbre.Valid then
      LVObj.Add('lead_timbre', EncodeVoiceTimbreVec(ACorpus.Voices[I].LeadTimbre));
    LVoicesArr.Add(LVObj);
  end;
  Result.Add('voices', LVoicesArr);
  Result.Add('bass_weights', EncodeDoubleVec(ACorpus.BassWeights));
  Result.Add('harm_weights', EncodeDoubleVec(ACorpus.HarmWeights));
  Result.Add('lead_weights', EncodeDoubleVec(ACorpus.LeadWeights));
  Result.Add('kit_weights', EncodeDoubleVec(ACorpus.KitWeights));
  Result.Add('aux_weights', EncodeDoubleVec(ACorpus.AuxWeights));
  Result.Add('bass_harm_cooccur', EncodeDoubleMat(ACorpus.BassHarmCooccur, N, N));
  Result.Add('harm_lead_cooccur', EncodeDoubleMat(ACorpus.HarmLeadCooccur, N, N));
  Result.Add('harm_kit_cooccur', EncodeDoubleMat(ACorpus.HarmKitCooccur, N, OrchestrationKitCount));
  Result.Add('arc_lead_cooccur', EncodeDoubleMat(ACorpus.ArcLeadCooccur, StyleArcCount, N));
  Result.Add('bass_trans', EncodeDoubleMat(ACorpus.BassTrans, N, N));
  Result.Add('harm_trans', EncodeDoubleMat(ACorpus.HarmTrans, N, N));
  Result.Add('lead_trans', EncodeDoubleMat(ACorpus.LeadTrans, N, N));

  LArcAuxArr := TJSONArray.Create;
  for I := 0 to StyleArcCount - 1 do
  begin
    LRow := TJSONArray.Create;
    for J := 0 to OrchestrationAuxCount - 1 do LRow.Add(R4(ACorpus.ArcAuxCooccur[I, J]));
    LArcAuxArr.Add(LRow);
  end;
  Result.Add('arc_aux_cooccur', LArcAuxArr);

  LTexAuxArr := TJSONArray.Create;
  for I := 0 to StyleTexCount - 1 do
  begin
    LRow := TJSONArray.Create;
    for J := 0 to OrchestrationAuxCount - 1 do LRow.Add(R4(ACorpus.TexAuxCooccur[I, J]));
    LTexAuxArr.Add(LRow);
  end;
  Result.Add('tex_aux_cooccur', LTexAuxArr);

  LKitTransArr := TJSONArray.Create;
  for I := 0 to OrchestrationKitCount - 1 do
  begin
    LRow := TJSONArray.Create;
    for J := 0 to OrchestrationKitCount - 1 do LRow.Add(R4(ACorpus.KitTrans[I, J]));
    LKitTransArr.Add(LRow);
  end;
  Result.Add('kit_trans', LKitTransArr);

  LAuxTransArr := TJSONArray.Create;
  for I := 0 to OrchestrationAuxCount - 1 do
  begin
    LRow := TJSONArray.Create;
    for J := 0 to OrchestrationAuxCount - 1 do LRow.Add(R4(ACorpus.AuxTrans[I, J]));
    LAuxTransArr.Add(LRow);
  end;
  Result.Add('aux_trans', LAuxTransArr);
end;

function DecodeLearnedOrchestrationCorpus(const AValue: TJSONData): TLearnedOrchestrationCorpus;
var
  LObj, LVObj: TJSONObject;
  LArr, LRow: TJSONArray;
  I, J, N: Integer;
  procedure ReadFlat(const AKey: String; var ADest: array of Double; const ARows, ACols: Integer);
  var
    LA, LR: TJSONArray;
    R, C: Integer;
  begin
    if (LObj.Find(AKey) = nil) or (LObj.Find(AKey).JSONType <> jtArray) then Exit;
    LA := LObj.Arrays[AKey];
    for R := 0 to Min(ARows - 1, LA.Count - 1) do
      if LA[R].JSONType = jtArray then
      begin
        LR := TJSONArray(LA[R]);
        for C := 0 to Min(ACols - 1, LR.Count - 1) do
          ADest[R * ACols + C] := Max(0.0, LR[C].AsFloat);
      end;
  end;
  procedure ReadVec(const AKey: String; var ADest: array of Double);
  var
    LA: TJSONArray;
    X: Integer;
  begin
    if (LObj.Find(AKey) = nil) or (LObj.Find(AKey).JSONType <> jtArray) then Exit;
    LA := LObj.Arrays[AKey];
    for X := 0 to Min(High(ADest), LA.Count - 1) do
      ADest[X] := Max(0.0, LA[X].AsFloat);
  end;
begin
  Result := DefaultLearnedOrchestrationCorpus;
  if (AValue = nil) or (AValue.JSONType <> jtObject) then Exit;
  LObj := TJSONObject(AValue);
  if not LObj.Get('valid', False) then Exit;
  if (LObj.Find('voices') = nil) or (LObj.Find('voices').JSONType <> jtArray) then Exit;
  LArr := LObj.Arrays['voices'];
  N := Min(MaximumOrchestrationVoices, LArr.Count);
  if N <= 0 then Exit;

  Result.Valid := True;
  Result.Version := LObj.Get('version', OrchestrationCorpusVersion);
  Result.SourceWindowCount := Max(1, LObj.Get('source_window_count', 1));
  Result.WindowCounts := ReadWindowCounts(LObj, Result.SourceWindowCount, Result.SourceWindowCount);
  Result.OriginSummary := LObj.Get('origin_summary', '');

  SetLength(Result.Voices, N);
  SetLength(Result.BassWeights, N);
  SetLength(Result.HarmWeights, N);
  SetLength(Result.LeadWeights, N);
  SetLength(Result.BassHarmCooccur, N * N);
  SetLength(Result.HarmLeadCooccur, N * N);
  SetLength(Result.HarmKitCooccur, N * OrchestrationKitCount);
  SetLength(Result.ArcLeadCooccur, StyleArcCount * N);
  SetLength(Result.BassTrans, N * N);
  SetLength(Result.HarmTrans, N * N);
  SetLength(Result.LeadTrans, N * N);

  for I := 0 to N - 1 do
  begin
    Result.Voices[I] := Default(TOrchestrationVoiceEntry);
    Result.Voices[I].BassTimbre := DefaultTimbreVector;
    Result.Voices[I].HarmTimbre := DefaultTimbreVector;
    Result.Voices[I].LeadTimbre := DefaultTimbreVector;
    if LArr[I].JSONType = jtObject then
    begin
      LVObj := LArr.Objects[I];
      Result.Voices[I].InstrumentId := Trim(LVObj.Get('id', ''));
      Result.Voices[I].ObservedWeight := Max(0.0, LVObj.Get('weight', 0.0));
      Result.Voices[I].AuthoredBoost := LVObj.Get('authored', False);
      if LVObj.Find('bass_timbre') <> nil then
        Result.Voices[I].BassTimbre := DecodeVoiceTimbreVec(LVObj.Find('bass_timbre'));
      if LVObj.Find('harm_timbre') <> nil then
        Result.Voices[I].HarmTimbre := DecodeVoiceTimbreVec(LVObj.Find('harm_timbre'));
      if LVObj.Find('lead_timbre') <> nil then
        Result.Voices[I].LeadTimbre := DecodeVoiceTimbreVec(LVObj.Find('lead_timbre'));
    end;
  end;

  ReadVec('bass_weights', Result.BassWeights);
  ReadVec('harm_weights', Result.HarmWeights);
  ReadVec('lead_weights', Result.LeadWeights);
  ReadVec('kit_weights', Result.KitWeights);
  ReadVec('aux_weights', Result.AuxWeights);
  ReadFlat('bass_harm_cooccur', Result.BassHarmCooccur, N, N);
  ReadFlat('harm_lead_cooccur', Result.HarmLeadCooccur, N, N);
  ReadFlat('harm_kit_cooccur', Result.HarmKitCooccur, N, OrchestrationKitCount);
  ReadFlat('arc_lead_cooccur', Result.ArcLeadCooccur, StyleArcCount, N);
  ReadFlat('bass_trans', Result.BassTrans, N, N);
  ReadFlat('harm_trans', Result.HarmTrans, N, N);
  ReadFlat('lead_trans', Result.LeadTrans, N, N);

  if (LObj.Find('arc_aux_cooccur') <> nil) and (LObj.Find('arc_aux_cooccur').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['arc_aux_cooccur'];
    for I := 0 to Min(StyleArcCount - 1, LArr.Count - 1) do
      if LArr[I].JSONType = jtArray then
      begin
        LRow := TJSONArray(LArr[I]);
        for J := 0 to Min(OrchestrationAuxCount - 1, LRow.Count - 1) do
          Result.ArcAuxCooccur[I, J] := Max(0.0, LRow[J].AsFloat);
      end;
  end;
  if (LObj.Find('tex_aux_cooccur') <> nil) and (LObj.Find('tex_aux_cooccur').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['tex_aux_cooccur'];
    for I := 0 to Min(StyleTexCount - 1, LArr.Count - 1) do
      if LArr[I].JSONType = jtArray then
      begin
        LRow := TJSONArray(LArr[I]);
        for J := 0 to Min(OrchestrationAuxCount - 1, LRow.Count - 1) do
          Result.TexAuxCooccur[I, J] := Max(0.0, LRow[J].AsFloat);
      end;
  end;
  if (LObj.Find('kit_trans') <> nil) and (LObj.Find('kit_trans').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['kit_trans'];
    for I := 0 to Min(OrchestrationKitCount - 1, LArr.Count - 1) do
      if LArr[I].JSONType = jtArray then
      begin
        LRow := TJSONArray(LArr[I]);
        for J := 0 to Min(OrchestrationKitCount - 1, LRow.Count - 1) do
          Result.KitTrans[I, J] := Max(0.0, LRow[J].AsFloat);
      end;
  end;
  if (LObj.Find('aux_trans') <> nil) and (LObj.Find('aux_trans').JSONType = jtArray) then
  begin
    LArr := LObj.Arrays['aux_trans'];
    for I := 0 to Min(OrchestrationAuxCount - 1, LArr.Count - 1) do
      if LArr[I].JSONType = jtArray then
      begin
        LRow := TJSONArray(LArr[I]);
        for J := 0 to Min(OrchestrationAuxCount - 1, LRow.Count - 1) do
          Result.AuxTrans[I, J] := Max(0.0, LRow[J].AsFloat);
      end;
  end;
end;

function EncodeLearnedStyleGraph(const AStyle: TLearnedStyleGraph): TJSONObject;
var
  I: Integer;
  LArchArr: TJSONArray;
  LArchObj: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('format', 'pythian.wfc.learned-style-graph.v1');
  Result.Add('valid', AStyle.Valid);
  Result.Add('donor_label', AStyle.DonorLabel);
  if AStyle.SelectedArchetypeId <> '' then
    Result.Add('selected_archetype_id', AStyle.SelectedArchetypeId);
  if AStyle.SelectedArchetypeTempoUs > 0 then
    Result.Add('selected_archetype_tempo_us', AStyle.SelectedArchetypeTempoUs);
  if AStyle.Profile.Valid then
    Result.Add('acoustic_profile', EncodeStudioAcousticProfile(AStyle.Profile));
  Result.Add('production_corpus', EncodeLearnedProductionCorpus(AStyle.ProductionCorpus));
  Result.Add('motif_bank', EncodeLearnedMotifBank(AStyle.MotifBank));
  if AStyle.OrchestrationCorpus.Valid then
    Result.Add('orchestration_corpus', EncodeLearnedOrchestrationCorpus(AStyle.OrchestrationCorpus));
  if (AStyle.VocalMode <> vmInclude) or AStyle.HasVocalTrack or AStyle.VocalMotifBank.Valid then
  begin
    Result.Add('vocal_mode', VocalModeToString(AStyle.VocalMode));
    Result.Add('has_vocal_track', AStyle.HasVocalTrack);
    Result.Add('vocal_mono_fallback', AStyle.VocalMonoFallback);
    Result.Add('vocal_presence', R4(AStyle.VocalPresence01));
    if AStyle.VocalMotifBank.Valid then
      Result.Add('vocal_motif_bank', EncodeLearnedMotifBank(AStyle.VocalMotifBank));
  end;
  if Length(AStyle.Archetypes) > 0 then
  begin
    LArchArr := TJSONArray.Create;
    for I := 0 to High(AStyle.Archetypes) do
    begin
      LArchObj := TJSONObject.Create;
      LArchObj.Add('archetype_id', AStyle.Archetypes[I].ArchetypeId);
      LArchObj.Add('label', AStyle.Archetypes[I].LabelText);
      LArchObj.Add('weight', R4(AStyle.Archetypes[I].Weight));
      LArchObj.Add('segment_count', AStyle.Archetypes[I].SegmentCount);
      LArchObj.Add('bar_count', AStyle.Archetypes[I].BarCount);
      LArchObj.Add('median_tempo_us', AStyle.Archetypes[I].MedianTempoUs);
      LArchObj.Add('within_song_tempo_spread', R4(AStyle.Archetypes[I].WithinSongTempoSpread));
      if AStyle.Archetypes[I].Profile.Valid then
        LArchObj.Add('acoustic_profile', EncodeStudioAcousticProfile(AStyle.Archetypes[I].Profile));
      LArchObj.Add('production_corpus', EncodeLearnedProductionCorpus(AStyle.Archetypes[I].ProductionCorpus));
      LArchObj.Add('motif_bank', EncodeLearnedMotifBank(AStyle.Archetypes[I].MotifBank));
      if AStyle.Archetypes[I].OrchestrationCorpus.Valid then
        LArchObj.Add('orchestration_corpus', EncodeLearnedOrchestrationCorpus(AStyle.Archetypes[I].OrchestrationCorpus));
      LArchArr.Add(LArchObj);
    end;
    Result.Add('archetypes', LArchArr);
  end;
end;

function BlendStoredStyleGraphs(const AStyles: array of TLearnedStyleGraph;
  const AWeights: array of Double; const ABlendAcoustics: Boolean): TLearnedStyleGraph;
var
  Saved: TJSONObject;
begin
  { The saved graph gives the performance its precision. Playing the
    intermediate arithmetic directly can move attacks on the next open. }
  Saved := EncodeLearnedStyleGraph(BlendStyleGraphs(AStyles, AWeights, ABlendAcoustics));
  try
    Result := DecodeLearnedStyleGraph(Saved);
  finally
    Saved.Free;
  end;
end;

function BlendStoredStyleGraphsDimensional(const ALeft, ARight: TLearnedStyleGraph;
  const APlan: TMusicBlendPlan; const ABlendAcoustics: Boolean): TLearnedStyleGraph;
var
  LProv: TMusicBlendDimensionProvenances;
  LSaved: TJSONObject;
  LRhyL, LRhyR, LMelL, LMelR, LInstL, LInstR, LSoundL, LSoundR, LFormL, LFormR: Double;
begin
  LProv := SummarizeMusicBlendDimensions(APlan);
  LRhyL := 1.0 * LProv[mbdRhythm].LeftWeight;
  LRhyR := 1.0 * LProv[mbdRhythm].RightWeight;
  LMelL := 1.0 * LProv[mbdMelody].LeftWeight;
  LMelR := 1.0 * LProv[mbdMelody].RightWeight;
  LInstL := 1.0 * LProv[mbdInstruments].LeftWeight;
  LInstR := 1.0 * LProv[mbdInstruments].RightWeight;
  LSoundL := 1.0 * LProv[mbdSound].LeftWeight;
  LSoundR := 1.0 * LProv[mbdSound].RightWeight;
  LFormL := 1.0 * LProv[mbdForm].LeftWeight;
  LFormR := 1.0 * LProv[mbdForm].RightWeight;
  LSaved := EncodeLearnedStyleGraph(BlendStyleGraphsDimensional(
    ALeft, ARight,
    LRhyL, LRhyR, LMelL, LMelR, LInstL, LInstR, LSoundL, LSoundR, LFormL, LFormR,
    ABlendAcoustics,
    LProv[mbdRhythm].DonorOnlyScale01, LProv[mbdMelody].DonorOnlyScale01,
    LProv[mbdRhythm].PrimaryParent, LProv[mbdMelody].PrimaryParent));
  try
    Result := DecodeLearnedStyleGraph(LSaved);
  finally
    LSaved.Free;
  end;
end;

function DecodeLearnedStyleGraph(const AValue: TJSONData): TLearnedStyleGraph;
var
  LObj, LArchObj: TJSONObject;
  LArchArr: TJSONArray;
  I, LArchCnt: Integer;
begin
  Result := DefaultLearnedStyleGraph;
  if (AValue = nil) or (AValue.JSONType <> jtObject) then Exit;
  LObj := TJSONObject(AValue);
  Result.DonorLabel := LObj.Get('donor_label', '');
  Result.SelectedArchetypeId := LObj.Get('selected_archetype_id', '');
  Result.SelectedArchetypeTempoUs := Max(0, LObj.Get('selected_archetype_tempo_us', 0));
  if LObj.Find('acoustic_profile') <> nil then
    Result.Profile := DecodeStudioAcousticProfile(LObj.Find('acoustic_profile'));
  if LObj.Find('production_corpus') <> nil then
    Result.ProductionCorpus := DecodeLearnedProductionCorpus(LObj.Find('production_corpus'));
  if LObj.Find('motif_bank') <> nil then
    Result.MotifBank := DecodeLearnedMotifBank(LObj.Find('motif_bank'));
  if LObj.Find('orchestration_corpus') <> nil then
    Result.OrchestrationCorpus := DecodeLearnedOrchestrationCorpus(LObj.Find('orchestration_corpus'));
  if LObj.Find('vocal_mode') <> nil then
    Result.VocalMode := StringToVocalMode(LObj.Get('vocal_mode', 'include'));
  Result.HasVocalTrack := LObj.Get('has_vocal_track', False);
  Result.VocalMonoFallback := LObj.Get('vocal_mono_fallback', False);
  Result.VocalPresence01 := Max(0.0, Min(1.0, LObj.Get('vocal_presence', 0.0)));
  if LObj.Find('vocal_motif_bank') <> nil then
    Result.VocalMotifBank := DecodeLearnedMotifBank(LObj.Find('vocal_motif_bank'));
  if Result.VocalMotifBank.Valid then
    Result.HasVocalTrack := True;
  if (LObj.Find('archetypes') <> nil) and (LObj.Find('archetypes').JSONType = jtArray) then
  begin
    LArchArr := LObj.Arrays['archetypes'];
    LArchCnt := Min(MaximumSongArchetypes, LArchArr.Count);
    SetLength(Result.Archetypes, LArchCnt);
    for I := 0 to LArchCnt - 1 do
    begin
      Result.Archetypes[I] := DefaultLearnedSongArchetype;
      if LArchArr[I].JSONType <> jtObject then Continue;
      LArchObj := LArchArr.Objects[I];
      Result.Archetypes[I].ArchetypeId := LArchObj.Get('archetype_id', 'arch-' + IntToStr(I + 1));
      Result.Archetypes[I].LabelText := LArchObj.Get('label', '');
      Result.Archetypes[I].Weight := Max(0.0, Min(1.0, LArchObj.Get('weight', 1.0)));
      Result.Archetypes[I].SegmentCount := Max(0, LArchObj.Get('segment_count', 1));
      Result.Archetypes[I].BarCount := Max(0, LArchObj.Get('bar_count', 0));
      Result.Archetypes[I].MedianTempoUs := Max(100000, Min(2000000, LArchObj.Get('median_tempo_us', 500000)));
      Result.Archetypes[I].WithinSongTempoSpread := Max(0.0, Min(0.25, LArchObj.Get('within_song_tempo_spread', 0.0)));
      if LArchObj.Find('acoustic_profile') <> nil then
        Result.Archetypes[I].Profile := DecodeStudioAcousticProfile(LArchObj.Find('acoustic_profile'));
      if LArchObj.Find('production_corpus') <> nil then
        Result.Archetypes[I].ProductionCorpus := DecodeLearnedProductionCorpus(LArchObj.Find('production_corpus'));
      if LArchObj.Find('motif_bank') <> nil then
        Result.Archetypes[I].MotifBank := DecodeLearnedMotifBank(LArchObj.Find('motif_bank'));
      if LArchObj.Find('orchestration_corpus') <> nil then
        Result.Archetypes[I].OrchestrationCorpus := DecodeLearnedOrchestrationCorpus(LArchObj.Find('orchestration_corpus'));
    end;
  end;
  Result.Valid := Result.ProductionCorpus.Valid or Result.MotifBank.Valid or
    Result.OrchestrationCorpus.Valid or Result.Profile.Valid;
end;

function LoadJobLearnedStyleGraph(const ACatalogRoot, AJobId: String;
  out ADonorLabel: String): TLearnedStyleGraph;
var
  LJob, LRes, LPl: TJSONObject;
  LTag, LTitle: String;
  LAud: TJSONArray;
begin
  Result := DefaultLearnedStyleGraph;
  ADonorLabel := AJobId;
  LJob := ReadStudioJob(ACatalogRoot, AJobId);
  try
    if (LJob = nil) or (LJob.Find('results') = nil) or (LJob.Find('results').JSONType <> jtObject) then
      raise EAudio.Create('Style donor job has no completed results: ' + AJobId);
    LRes := LJob.Objects['results'];

    // Derive clean donor display label from playlist source title & tag
    LTag := '';
    LTitle := '';
    if (LRes.Find('playlist_learning') <> nil) and (LRes.Find('playlist_learning').JSONType = jtObject) then
    begin
      LPl := LRes.Objects['playlist_learning'];
      if (LPl.Find('audio_sources') <> nil) and (LPl.Find('audio_sources').JSONType = jtArray) then
      begin
        LAud := LPl.Arrays['audio_sources'];
        if (LAud.Count > 0) and (LAud[0].JSONType = jtObject) and
           (LAud.Objects[0].Find('playlist_item') <> nil) and
           (LAud.Objects[0].Find('playlist_item').JSONType = jtObject) then
        begin
          LTitle := Trim(LAud.Objects[0].Objects['playlist_item'].Get('title', ''));
          if (LAud.Objects[0].Objects['playlist_item'].Find('classifications') <> nil) and
             (LAud.Objects[0].Objects['playlist_item'].Arrays['classifications'].Count > 0) then
            LTag := Trim(LAud.Objects[0].Objects['playlist_item'].Arrays['classifications'].Strings[0]);
        end;
      end;
    end;
    if (LTag <> '') and (LTitle <> '') then
      ADonorLabel := LTag + ' (' + ExtractFileName(StringReplace(LTitle, '/', PathDelim, [rfReplaceAll])) + ')'
    else if LTag <> '' then
      ADonorLabel := LTag
    else if LTitle <> '' then
      ADonorLabel := ExtractFileName(StringReplace(LTitle, '/', PathDelim, [rfReplaceAll]))
    else
      ADonorLabel := Copy(AJobId, 1, 14);

    // 1. Primary path: load saved learned_style directly
    if (LRes.Find('learned_style') <> nil) and (LRes.Find('learned_style').JSONType = jtObject) then
      Result := DecodeLearnedStyleGraph(LRes.Find('learned_style'))
    else if (LRes.Find('playlist_learning') <> nil) and
            (LRes.Objects['playlist_learning'].Find('learned_style') <> nil) then
      Result := DecodeLearnedStyleGraph(LRes.Objects['playlist_learning'].Find('learned_style'));

    // 2. Load acoustic_profile if not already inside learned_style
    if not Result.Profile.Valid then
    begin
      if LRes.Find('acoustic_profile') <> nil then
        Result.Profile := DecodeStudioAcousticProfile(LRes.Find('acoustic_profile'))
      else if (LRes.Find('playlist_learning') <> nil) and
              (LRes.Objects['playlist_learning'].Find('acoustic_profile') <> nil) then
        Result.Profile := DecodeStudioAcousticProfile(LRes.Objects['playlist_learning'].Find('acoustic_profile'));
    end;

    if Result.DonorLabel = '' then Result.DonorLabel := ADonorLabel;
    if Result.ProductionCorpus.Valid and (Result.ProductionCorpus.OriginSummary = '') then
      Result.ProductionCorpus.OriginSummary := ADonorLabel;
    if Result.MotifBank.Valid and (Result.MotifBank.OriginSummary = '') then
      Result.MotifBank.OriginSummary := ADonorLabel;
    if Result.OrchestrationCorpus.Valid and (Result.OrchestrationCorpus.OriginSummary = '') then
      Result.OrchestrationCorpus.OriginSummary := ADonorLabel;

    // 3. Backward-compatible bootstrap for legacy saved jobs lacking orchestration_corpus
    if not Result.OrchestrationCorpus.Valid then
    begin
      if (LRes.Find('sound_recipes') <> nil) and (LRes.Find('sound_recipes').JSONType = jtArray) and
         (LRes.Arrays['sound_recipes'].Count >= 3) then
      begin
        Result.OrchestrationCorpus := MakeAuthoredOrchestrationCorpus(
          LRes.Arrays['sound_recipes'].Objects[0].Get('id', 'sub-bass'),
          LRes.Arrays['sound_recipes'].Objects[1].Get('id', 'electric-piano'),
          LRes.Arrays['sound_recipes'].Objects[2].Get('id', 'soft-lead'),
          pcRichStudio, oakNone, ADonorLabel);
      end
      else if Result.Profile.Valid then
        Result.OrchestrationCorpus := LearnOrchestrationCorpusFromWindows(
          [Result.Profile], [Result.ProductionCorpus], [1.0], [0], ADonorLabel);
    end;

    Result.Valid := Result.ProductionCorpus.Valid or Result.MotifBank.Valid or
      Result.OrchestrationCorpus.Valid or Result.Profile.Valid;
    if not Result.Valid then
      raise EAudio.Create('Style donor job has no usable style graph or acoustic profile: ' + AJobId);
  finally
    LJob.Free;
  end;
end;

end.
