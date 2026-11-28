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
unit pythian.tools.studio.lattice;

{$mode delphi}
{$H+}

interface

uses
  fpjson,
  pythian.wfc.lattice.music;

{ Parse a Studio JSON payload into a validated TLatticeMusicConfig. }
function ParseStudioLatticeConfig(const ABody: TJSONObject): TLatticeMusicConfig;

{ Solve the 3D WFC musical lattice and serialize wfc_inspect topology,
  3D cell arrays, chords, and decoded note events into JSON. }
function SolveStudioLatticeJSON(const ABody: TJSONObject): TJSONObject;

{ Solve and render the 3D WFC musical lattice through TPythianSynthEngine
  into stereo 44.1 kHz 16-bit PCM WAV bytes. }
procedure RenderStudioLatticeWav(const ABody: TJSONObject;
  out AWavBytes: RawByteString; out ASha256: String);

{ Solve and export the 3D WFC musical lattice into Standard MIDI File bytes. }
procedure ExportStudioLatticeMidi(const ABody: TJSONObject;
  out AMidiBytes: RawByteString);

implementation

uses
  SysUtils,
  wfc,
  wfc_inspect,
  pythian.audio,
  pythian.time,
  pythian.music,
  pythian.wave,
  pythian.hash,
  pythian.percussion,
  pythian.midi.smf,
  pythian.midi.export;

const
  CMaxStudioLatticeLocks = 64;

function ParseScale(const AName: String): TLatticeMusicScale;
var
  LName: String;
begin
  LName := LowerCase(Trim(AName));
  if LName = 'major' then Exit(lmsMajor);
  if LName = 'dorian' then Exit(lmsDorian);
  if LName = 'mixolydian' then Exit(lmsMixolydian);
  if LName = 'pentatonic' then Exit(lmsPentatonic);
  Result := lmsMinor;
end;

function DrumKindName(const AKind: TPercussionKind): String;
begin
  case AKind of
    pkKick: Result := 'kick';
    pkSnare: Result := 'snare';
    pkClosedHat: Result := 'closed-hat';
    pkOpenHat: Result := 'open-hat';
    pkClap: Result := 'clap';
    pkTom: Result := 'tom';
    pkRim: Result := 'rim';
    pkRide: Result := 'ride';
  else
    Result := 'kick';
  end;
end;

function ParseStudioLatticeConfig(const ABody: TJSONObject): TLatticeMusicConfig;
var
  LNode: TJSONData;
  LLocks: TJSONArray;
  LItem: TJSONObject;
  I: Integer;
begin
  Result := DefaultLatticeMusicConfig;
  if ABody = nil then Exit;

  LNode := ABody.Find('steps');
  if (LNode <> nil) and (LNode.JSONType in [jtNumber]) then
    Result.Steps := LNode.AsInteger;
  if Result.Steps < 8 then Result.Steps := 8;
  if Result.Steps > 64 then Result.Steps := 64;

  LNode := ABody.Find('tempo_bpm');
  if (LNode <> nil) and (LNode.JSONType in [jtNumber]) then
    Result.TempoBpm := LNode.AsInteger;
  if Result.TempoBpm < 60 then Result.TempoBpm := 60;
  if Result.TempoBpm > 200 then Result.TempoBpm := 200;

  LNode := ABody.Find('tonic');
  if (LNode <> nil) and (LNode.JSONType in [jtNumber]) then
    Result.Tonic := ((LNode.AsInteger mod 12) + 12) mod 12;

  LNode := ABody.Find('scale');
  if (LNode <> nil) and (LNode.JSONType = jtString) then
    Result.Scale := ParseScale(LNode.AsString);

  LNode := ABody.Find('cyclic_loop');
  if (LNode <> nil) and (LNode.JSONType = jtBoolean) then
    Result.CyclicLoop := LNode.AsBoolean;

  LNode := ABody.Find('seed');
  if (LNode <> nil) and (LNode.JSONType in [jtNumber]) then
    Result.Seed := TGraphSeed(LNode.AsInt64);

  LNode := ABody.Find('density');
  if (LNode <> nil) and (LNode.JSONType in [jtNumber]) then
    Result.Density := LNode.AsInteger;
  if Result.Density < 0 then Result.Density := 0;
  if Result.Density > 100 then Result.Density := 100;

  LNode := ABody.Find('bass_patch');
  if (LNode <> nil) and (LNode.JSONType = jtString) and (Trim(LNode.AsString) <> '') then
    Result.BassPatch := Trim(LNode.AsString);

  LNode := ABody.Find('harmony_patch');
  if (LNode <> nil) and (LNode.JSONType = jtString) and (Trim(LNode.AsString) <> '') then
    Result.HarmonyPatch := Trim(LNode.AsString);

  LNode := ABody.Find('lead_patch');
  if (LNode <> nil) and (LNode.JSONType = jtString) and (Trim(LNode.AsString) <> '') then
    Result.LeadPatch := Trim(LNode.AsString);

  LNode := ABody.Find('locks');
  if (LNode <> nil) and (LNode.JSONType = jtArray) then
  begin
    LLocks := TJSONArray(LNode);
    if LLocks.Count > CMaxStudioLatticeLocks then
      raise Exception.Create('Too many WFC cell locks (max 64)');
    SetLength(Result.Locks, LLocks.Count);
    for I := 0 to LLocks.Count - 1 do
    begin
      if LLocks.Items[I].JSONType <> jtObject then
        raise Exception.Create('Lock item must be an object');
      LItem := LLocks.Objects[I];
      Result.Locks[I].PassIndex := LItem.Get('pass', 1);
      Result.Locks[I].X := LItem.Get('x', 0);
      Result.Locks[I].Y := LItem.Get('y', 0);
      Result.Locks[I].Z := LItem.Get('z', 0);
      Result.Locks[I].Token := LItem.Get('token', '');
    end;
  end;
end;

function CellsToJson(const ACells: TWfcInspectCells): TJSONArray;
var
  I: Integer;
  LObj: TJSONObject;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(ACells) do
  begin
    LObj := TJSONObject.Create;
    LObj.Add('x', ACells[I].X);
    LObj.Add('y', ACells[I].Y);
    LObj.Add('z', ACells[I].Z);
    LObj.Add('value', ACells[I].Value);
    LObj.Add('locked', ACells[I].Locked);
    LObj.Add('empty', ACells[I].Empty);
    Result.Add(LObj);
  end;
end;

function SolveStudioLatticeJSON(const ABody: TJSONObject): TJSONObject;
var
  LConfig: TLatticeMusicConfig;
  LSolved: TLatticeSolveResult;
  LTopo, LPassObj, LEvObj: TJSONObject;
  LPasses, LDeps, LVals, LChords, LEvents: TJSONArray;
  I, J: Integer;
begin
  LConfig := ParseStudioLatticeConfig(ABody);
  LSolved := SolveMusicLattice(LConfig);

  Result := TJSONObject.Create;
  Result.Add('version', WfcMusicLatticeVersion);
  Result.Add('solved', LSolved.Solved);
  Result.Add('failure_detail', LSolved.FailureDetail);
  Result.Add('steps', LSolved.Steps);
  Result.Add('tempo_bpm', LSolved.TempoBpm);
  Result.Add('tonic', LSolved.Tonic);
  Result.Add('scale', LatticeScaleName(LSolved.Scale));
  Result.Add('cyclic_loop', LSolved.CyclicLoop);
  Result.Add('seed', Int64(LSolved.Seed));
  Result.Add('density', LConfig.Density);
  Result.Add('bass_patch', LConfig.BassPatch);
  Result.Add('harmony_patch', LConfig.HarmonyPatch);
  Result.Add('lead_patch', LConfig.LeadPatch);

  LTopo := TJSONObject.Create;
  LTopo.Add('pass_count', LSolved.Topology.PassCount);
  LPasses := TJSONArray.Create;
  for I := 0 to High(LSolved.Topology.Passes) do
  begin
    LPassObj := TJSONObject.Create;
    with LSolved.Topology.Passes[I] do
    begin
      LPassObj.Add('index', PassIndex);
      LPassObj.Add('label', LabelText);
      LPassObj.Add('width', Width);
      LPassObj.Add('height', Height);
      LPassObj.Add('depth', Depth);
      LPassObj.Add('axis_x', AxisX);
      LPassObj.Add('axis_y', AxisY);
      LPassObj.Add('axis_z', AxisZ);
      LPassObj.Add('wrap_x', WrapX);
      LPassObj.Add('wrap_y', WrapY);
      LPassObj.Add('wrap_z', WrapZ);
      LPassObj.Add('total_cells', CellCount);
      LPassObj.Add('locked_cells', LockedCount);
      LPassObj.Add('generated_cells', GeneratedCount);
      LPassObj.Add('empty_cells', EmptyCount);
      LDeps := TJSONArray.Create;
      for J := 0 to High(Dependencies) do
        LDeps.Add(Dependencies[J]);
      LPassObj.Add('dependencies', LDeps);
      LVals := TJSONArray.Create;
      for J := 0 to High(Values) do
        LVals.Add(Values[J].Value);
      LPassObj.Add('values', LVals);
    end;
    LPasses.Add(LPassObj);
  end;
  LTopo.Add('passes', LPasses);
  Result.Add('topology', LTopo);

  LChords := TJSONArray.Create;
  for I := 0 to High(LSolved.Chords) do
    LChords.Add(LSolved.Chords[I]);
  Result.Add('chords', LChords);

  Result.Add('harmony_cells', CellsToJson(LSolved.HarmonyCells));
  Result.Add('lattice_cells', CellsToJson(LSolved.LatticeCells));

  LEvents := TJSONArray.Create;
  for I := 0 to High(LSolved.Events) do
  begin
    LEvObj := TJSONObject.Create;
    LEvObj.Add('step', LSolved.Events[I].Step);
    LEvObj.Add('duration_steps', LSolved.Events[I].DurationSteps);
    LEvObj.Add('role', LSolved.Events[I].Role);
    LEvObj.Add('role_name', LatticeRoleName(LSolved.Events[I].Role));
    LEvObj.Add('midi_note', LSolved.Events[I].MidiNote);
    LEvObj.Add('velocity', LSolved.Events[I].Velocity);
    LEvObj.Add('effect', LSolved.Events[I].EffectTag);
    LEvObj.Add('space', LSolved.Events[I].SpaceTag);
    LEvObj.Add('is_drum', LSolved.Events[I].IsDrum);
    if LSolved.Events[I].IsDrum then
      LEvObj.Add('drum_kind', DrumKindName(LSolved.Events[I].DrumKind));
    LEvents.Add(LEvObj);
  end;
  Result.Add('events', LEvents);
end;

procedure RenderStudioLatticeWav(const ABody: TJSONObject;
  out AWavBytes: RawByteString; out ASha256: String);
var
  LConfig: TLatticeMusicConfig;
  LSolved: TLatticeSolveResult;
  LClip: TAudioClip;
  LBytes: TAudioBytes;
begin
  LConfig := ParseStudioLatticeConfig(ABody);
  LSolved := SolveMusicLattice(LConfig);
  if not LSolved.Solved then
    raise Exception.Create('WFC lattice could not solve: ' + LSolved.FailureDetail);
  LClip := RenderMusicLattice(LSolved, LConfig, 44100);
  try
    LBytes := EncodeWavePcm16(LClip);
  finally
    LClip.Free;
  end;
  ASha256 := Sha256Bytes(LBytes);
  SetLength(AWavBytes, Length(LBytes));
  if Length(LBytes) > 0 then
    Move(LBytes[0], AWavBytes[1], Length(LBytes));
end;

procedure ExportStudioLatticeMidi(const ABody: TJSONObject;
  out AMidiBytes: RawByteString);
const
  CPPQ = 480;
  CStepTicks = 240; // 1 eighth note = PPQ / 2
var
  LConfig: TLatticeMusicConfig;
  LSolved: TLatticeSolveResult;
  LTempos: TTempoChanges;
  LGates: TNoteGates;
  LSeq: TNoteSequence;
  LBytes: TMidiBytes;
  I, LCount, LEndTick, LTotalTicks, LChan: Integer;
begin
  LConfig := ParseStudioLatticeConfig(ABody);
  LSolved := SolveMusicLattice(LConfig);
  if not LSolved.Solved then
    raise Exception.Create('WFC lattice could not solve: ' + LSolved.FailureDetail);

  SetLength(LTempos, 1);
  LTempos[0].Tick := 0;
  LTempos[0].MicrosecondsPerQuarter := Round(60000000.0 / LSolved.TempoBpm);

  LTotalTicks := LSolved.Steps * CStepTicks + CStepTicks;
  SetLength(LGates, Length(LSolved.Events));
  LCount := 0;
  for I := 0 to High(LSolved.Events) do
  begin
    if LSolved.Events[I].IsDrum then
      LChan := 9
    else
      LChan := LSolved.Events[I].Role;
    LGates[LCount].StartTick := LSolved.Events[I].Step * CStepTicks;
    LEndTick := LGates[LCount].StartTick + LSolved.Events[I].DurationSteps * CStepTicks - 12;
    if LEndTick <= LGates[LCount].StartTick then
      LEndTick := LGates[LCount].StartTick + 60;
    if LEndTick > LTotalTicks then
      LTotalTicks := LEndTick;
    LGates[LCount].EndTick := LEndTick;
    LGates[LCount].Pitch := LSolved.Events[I].MidiNote;
    LGates[LCount].Velocity := LSolved.Events[I].Velocity;
    LGates[LCount].Track := LSolved.Events[I].Role;
    LGates[LCount].Voice := LSolved.Events[I].Role;
    LGates[LCount].Channel := LChan;
    Inc(LCount);
  end;
  SetLength(LGates, LCount);

  LSeq := TNoteSequence.Create(CPPQ, LTotalTicks, LTempos, LGates);
  try
    LBytes := EncodeMidiNotes(LSeq, []);
  finally
    LSeq.Free;
  end;
  SetLength(AMidiBytes, Length(LBytes));
  if Length(LBytes) > 0 then
    Move(LBytes[0], AMidiBytes[1], Length(LBytes));
end;

end.
