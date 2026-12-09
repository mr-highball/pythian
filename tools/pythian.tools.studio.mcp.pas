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
unit pythian.tools.studio.mcp;

{$mode delphi}
{$H+}

interface

uses
  Classes,
  SysUtils,
  fpjson,
  pythian.tools.studio.mcp.client;

type
  { Comprehensive, token-conserving, Multi-Collaborator-aware MCP Engine for
    Pythian Studio. Speaks JSON-RPC 2.0 / MCP 2025-03-26 cleanly across both
    STDIO and Streamable HTTP transports. }
  TStudioMcpEngine = class
  private
    FClient: TStudioHttpClient;
    FOwnsClient: Boolean;
    FAgentId: String;
    FAgentRole: String;
    FSeq: Int64;

    function NextId(const APrefix: String): String;
    function RandomSeed: Integer;
    function SplitTags(const S: String): TJSONArray;
    function JsonStr(const AObj: TJSONObject; const AKey, ADef: String): String;
    function JsonInt(const AObj: TJSONObject; const AKey: String; const ADef: Integer): Integer;
    function JsonInt64(const AObj: TJSONObject; const AKey: String; const ADef: Int64): Int64;
    function JsonNum(const AObj: TJSONObject; const AKey: String; const ADef: Double): Double;
    function JsonBool(const AObj: TJSONObject; const AKey: String; const ADef: Boolean): Boolean;
    function ParsePartsMask(const ANode: TJSONData; const ADefaultAll: Boolean): TJSONArray;
    function ResolveToneRigJson(const ANode: TJSONData): TJSONObject;

    function FindLibraryEntry(const AEntryId: String; out ARev: Integer): TJSONObject;
    function FindSavedClip(const AClipId: String): TJSONObject;
    function CreateSessionProject(const AName, AStyleIntent: String;
      const APlaylist: TJSONObject = nil): TJSONObject;
    function AppendJobsToAlbum(const AAlbumId: String; const AJobIds: TStringList): TJSONObject;
    function WaitForJobsInternal(const AJobIds: TStringList; const AMode: String;
      const ATimeoutSec, APollMs: Integer; const AAutoAlbumId: String): TJSONObject;
    function WaitForMasterTaskInternal(const AStartResp: TJSONObject;
      const ATimeoutSec: Integer): TJSONObject;

    function IsCollabOperationGated(const AOperation: String; out AStatusObj: TJSONObject): Boolean;
    function AwaitCollabReleaseInternal(const AReviewId: String;
      const AMaxWaitSec, APollMs: Integer): TJSONObject;
    function MaybeGateOutputForCollab(const AOperation, ATitle: String;
      const AArtifactSummary, AOutput: TJSONObject;
      const AWaitForReview: Boolean; const AMaxWaitSec: Integer = 300): TJSONObject;

    { Compact projections for token conservation }
    function ProjectCompactJob(const AJ: TJSONObject): TJSONObject;
    function ProjectCompactJobXRay(const AX: TJSONObject): TJSONObject;
    function ProjectCompactClipXRay(const AX: TJSONObject): TJSONObject;
    function ProjectCompactInpaintHistory(const AH: TJSONObject): TJSONObject;

    { Tool category dispatchers }
    function ToolOverview: TJSONObject;
    function ToolCatalogInstruments(const AArgs: TJSONObject): TJSONObject;
    function ToolToneRigPresets(const AArgs: TJSONObject): TJSONObject;
    function ToolPreflight(const AArgs: TJSONObject): TJSONObject;

    function ToolLibraryList(const AArgs: TJSONObject): TJSONObject;
    function ToolLibraryScan(const AArgs: TJSONObject): TJSONObject;
    function ToolLibraryImportFile(const AArgs: TJSONObject): TJSONObject;
    function ToolLibraryImportUrl(const AArgs: TJSONObject): TJSONObject;
    function ToolLibraryWaveform(const AArgs: TJSONObject): TJSONObject;
    function ToolLibraryDelete(const AArgs: TJSONObject): TJSONObject;
    function ToolClipXRay(const AArgs: TJSONObject): TJSONObject;

    function ToolClipsList(const AArgs: TJSONObject): TJSONObject;
    function ToolClipSave(const AArgs: TJSONObject): TJSONObject;
    function ToolClipDelete(const AArgs: TJSONObject): TJSONObject;

    function ToolStylesList(const AArgs: TJSONObject): TJSONObject;
    function ToolStyleSave(const AArgs: TJSONObject): TJSONObject;
    function ToolStyleRename(const AArgs: TJSONObject): TJSONObject;
    function ToolStyleDelete(const AArgs: TJSONObject): TJSONObject;
    function BuildLearnPlaylistItem(const ASpec: TJSONObject; const ADiscRev: Integer;
      const ADiscEntries, ASavedClips: TJSONArray; out AFirstTags: String): TJSONObject;
    function SubmitPlaylistLearnJob(const APlaylist: TJSONObject; const AStyleIntent: String;
      const AArgs: TJSONObject; const AOperationName: String): TJSONObject;
    function ToolLearnClip(const AArgs: TJSONObject): TJSONObject;
    function ToolLearnBulkStyle(const AArgs: TJSONObject): TJSONObject;

    function SubmitStyleGenOne(const AStyleId: String; const ABlendObj: TJSONObject;
      const ADurSec, ASeed: Integer; const AArgs: TJSONObject): TJSONObject;
    function ToolGenerateFromStyle(const AArgs: TJSONObject): TJSONObject;
    function ToolBlendStyles(const AArgs: TJSONObject): TJSONObject;
    function ToolBatchGenerate(const AArgs: TJSONObject): TJSONObject;
    function SubmitReperformOne(const AParentId: String; const AVariant: TJSONObject;
      const AParentXRayCache: TJSONObject = nil): TJSONObject;
    function ToolReperform(const AArgs: TJSONObject): TJSONObject;
    function ToolBatchReperform(const AArgs: TJSONObject): TJSONObject;
    function ToolTonePreview(const AArgs: TJSONObject): TJSONObject;
    function ToolResolveMultigraph(const AArgs: TJSONObject): TJSONObject;

    function ToolInpaintHistory(const AArgs: TJSONObject): TJSONObject;
    function ToolInpaint(const AArgs: TJSONObject): TJSONObject;
    function ToolRevert(const AArgs: TJSONObject): TJSONObject;
    function ToolInpaintCompare(const AArgs: TJSONObject): TJSONObject;

    function ToolMastersList(const AArgs: TJSONObject): TJSONObject;
    function BuildMasterPayload(const AJobId: String; const AArgs: TJSONObject): TJSONObject;
    function ToolMasterCreate(const AArgs: TJSONObject): TJSONObject;
    function ToolBatchMaster(const AArgs: TJSONObject): TJSONObject;
    function ToolMasterManage(const AArgs: TJSONObject): TJSONObject;
    function ToolAudioMetrics(const AArgs: TJSONObject): TJSONObject;

    function ToolJobsList(const AArgs: TJSONObject): TJSONObject;
    function ToolJobGet(const AArgs: TJSONObject): TJSONObject;
    function ToolWaitJobs(const AArgs: TJSONObject): TJSONObject;
    function ToolJobCancel(const AArgs: TJSONObject): TJSONObject;
    function ToolJobXRay(const AArgs: TJSONObject): TJSONObject;
    function ToolJobRate(const AArgs: TJSONObject): TJSONObject;
    function ToolJobDelete(const AArgs: TJSONObject): TJSONObject;
    function ToolAlbumsList(const AArgs: TJSONObject): TJSONObject;
    function ToolAlbumManage(const AArgs: TJSONObject): TJSONObject;

    function ToolProjectGet(const AArgs: TJSONObject): TJSONObject;
    function ToolProjectSave(const AArgs: TJSONObject): TJSONObject;
    function ToolListenQueue(const AArgs: TJSONObject): TJSONObject;

    function ToolCollabStatus: TJSONObject;
    function ToolCollabConfigure(const AArgs: TJSONObject): TJSONObject;
    function ToolCollabListReviews(const AArgs: TJSONObject): TJSONObject;
    function ToolCollabPullPending(const AArgs: TJSONObject): TJSONObject;
    function ToolCollabComment(const AArgs: TJSONObject): TJSONObject;
    function ToolCollabCloseReview(const AArgs: TJSONObject): TJSONObject;
    function ToolCollabAwaitRelease(const AArgs: TJSONObject): TJSONObject;
    function ToolCollabReleaseLock(const AArgs: TJSONObject): TJSONObject;

    function ReadResourceUri(const AUri: String): TJSONObject;
    function DispatchTool(const AName: String; const AArgs: TJSONObject): TJSONObject;
    function MakeJsonRpcResult(const AId: TJSONData; const AResult: TJSONObject): TJSONObject;
    function MakeJsonRpcError(const AId: TJSONData; const ACode: Integer;
      const AMessage: String): TJSONObject;
  public
    constructor Create(const AClient: TStudioHttpClient; const AOwnsClient: Boolean;
      const AAgentId: String = 'studio-agent'; const AAgentRole: String = 'producer');
    destructor Destroy; override;

    { Dispatches one JSON-RPC 2.0 MCP request. Returns nil for JSON-RPC
      notifications (messages with no "id" or "notifications/*" methods). }
    function HandleJsonRpc(const AReqObj: TJSONObject): TJSONObject;
    { Convenience helper that parses raw JSON text and returns single-line JSON
      response text (empty string if notification). }
    function HandleJsonRpcText(const ARawText: String): String;

    property AgentId: String read FAgentId write FAgentId;
    property AgentRole: String read FAgentRole write FAgentRole;
    property Client: TStudioHttpClient read FClient;
  end;

implementation

uses
  Math,
  StrUtils,
  jsonparser,
  pythian.audio,
  pythian.tone.rig,
  pythian.tools.json,
  pythian.tools.studio.mcp.schema;

const
  CMaxMcpJsonBytes = 8 * 1024 * 1024;

function EncodeToneRigJson(const ARig: TRoleToneRig): TJSONObject;
var
  R: TRoleToneRig;
begin
  R := ARig;
  NormalizeRoleToneRig(R);
  Result := TJSONObject.Create([
    'enabled', R.Enabled,
    'preset_id', R.PresetId,
    'preset_label', R.PresetLabel,
    'drive_enabled', R.DriveEnabled,
    'drive_amount', R.DriveAmount,
    'fuzz_amount', R.FuzzAmount,
    'drive_tone', R.DriveTone,
    'tone_enabled', R.ToneEnabled,
    'bass', R.Bass,
    'mid', R.Mid,
    'treble', R.Treble,
    'presence', R.Presence,
    'cabinet_index', R.CabinetIndex,
    'pickup_index', R.PickupIndex,
    'mod_enabled', R.ModEnabled,
    'mod_kind', ToneModKindToKey(R.ModKind),
    'mod_rate', R.ModRate,
    'mod_depth', R.ModDepth,
    'mod_mix', R.ModMix,
    'delay_enabled', R.DelayEnabled,
    'delay_time', R.DelayTime,
    'delay_feedback', R.DelayFeedback,
    'delay_mix', R.DelayMix,
    'reverb_enabled', R.ReverbEnabled,
    'reverb_decay', R.ReverbDecay,
    'reverb_shimmer', R.ReverbShimmer,
    'reverb_mix', R.ReverbMix,
    'warmth_enabled', R.WarmthEnabled,
    'comp_punch', R.CompPunch,
    'tape_warmth', R.TapeWarmth,
    'stereo_width', R.StereoWidth
  ]);
end;

procedure Need(const ACond: Boolean; const AMsg: String);
begin
  if not ACond then
    raise EAudio.Create(AMsg);
end;

procedure AppendQueryParam(var AUrl: String; const AKey, AVal: String);
var
  V, LEnc: String;
  I: Integer;
begin
  V := Trim(AVal);
  if V = '' then Exit;
  LEnc := '';
  for I := 1 to Length(V) do
    if V[I] in ['A'..'Z', 'a'..'z', '0'..'9', '-', '_', '.', '~'] then
      LEnc := LEnc + V[I]
    else if V[I] = ' ' then
      LEnc := LEnc + '+';
  if LEnc = '' then Exit;
  if Pos('?', AUrl) > 0 then AUrl := AUrl + '&' + AKey + '=' + LEnc
  else AUrl := AUrl + '?' + AKey + '=' + LEnc;
end;

function ContainsCI(const AHaystack, ANeedle: String): Boolean;
begin
  if ANeedle = '' then Exit(True);
  Result := Pos(LowerCase(ANeedle), LowerCase(AHaystack)) > 0;
end;

function SanitizeSlug(const S: String): String;
var
  I: Integer;
  C: Char;
begin
  Result := '';
  for I := 1 to Length(S) do
  begin
    C := S[I];
    if C in ['A'..'Z'] then C := Chr(Ord(C) + 32);
    if C in ['a'..'z', '0'..'9'] then
      Result := Result + C
    else if (Length(Result) > 0) and (Result[Length(Result)] <> '-') then
      Result := Result + '-';
    if Length(Result) >= 32 then Break;
  end;
  while (Length(Result) > 0) and (Result[Length(Result)] = '-') do
    Delete(Result, Length(Result), 1);
  if Result = '' then Result := 'album';
end;

constructor TStudioMcpEngine.Create(const AClient: TStudioHttpClient;
  const AOwnsClient: Boolean; const AAgentId, AAgentRole: String);
begin
  inherited Create;
  Need(AClient <> nil, 'TStudioMcpEngine requires a TStudioHttpClient');
  FClient := AClient;
  FOwnsClient := AOwnsClient;
  FAgentId := Trim(AAgentId);
  if FAgentId = '' then FAgentId := 'studio-agent';
  FAgentRole := LowerCase(Trim(AAgentRole));
  if (FAgentRole <> 'producer') and (FAgentRole <> 'collaborator') and (FAgentRole <> 'operator') then
    FAgentRole := 'producer';
  FSeq := 0;
  Randomize;
end;

destructor TStudioMcpEngine.Destroy;
begin
  if FOwnsClient then
    FClient.Free;
  inherited Destroy;
end;

function TStudioMcpEngine.NextId(const APrefix: String): String;
begin
  Inc(FSeq);
  Result := APrefix + '-' + IntToStr(GetTickCount64) + '-' +
    IntToStr(GetProcessID mod 100000) + '-' + IntToStr(FSeq);
end;

function TStudioMcpEngine.RandomSeed: Integer;
begin
  Inc(FSeq);
  Result := 1 + Integer((QWord(GetTickCount64) xor (QWord(FSeq) * 2654435761) xor QWord(Random(10000000))) mod 2000000000);
end;

function TStudioMcpEngine.SplitTags(const S: String): TJSONArray;
var
  LParts: TStringArray;
  I: Integer;
  T: String;
begin
  Result := TJSONArray.Create;
  if Trim(S) = '' then Exit;
  LParts := SplitString(S, ',');
  for I := 0 to High(LParts) do
  begin
    T := Trim(LParts[I]);
    if (T <> '') and (Length(T) <= 64) and (Result.Count < 16) then
      Result.Add(T);
  end;
end;

function TStudioMcpEngine.JsonStr(const AObj: TJSONObject; const AKey, ADef: String): String;
var
  D: TJSONData;
begin
  Result := ADef;
  if AObj = nil then Exit;
  D := AObj.Find(AKey);
  if D = nil then Exit;
  if D.JSONType = jtString then
    Result := D.AsString
  else if D.JSONType = jtNumber then
    Result := D.AsString;
end;

function TStudioMcpEngine.JsonInt(const AObj: TJSONObject; const AKey: String; const ADef: Integer): Integer;
var
  D: TJSONData;
begin
  Result := ADef;
  if AObj = nil then Exit;
  D := AObj.Find(AKey);
  if (D <> nil) and (D.JSONType = jtNumber) then
    Result := D.AsInteger;
end;

function TStudioMcpEngine.JsonInt64(const AObj: TJSONObject; const AKey: String; const ADef: Int64): Int64;
var
  D: TJSONData;
begin
  Result := ADef;
  if AObj = nil then Exit;
  D := AObj.Find(AKey);
  if (D <> nil) and (D.JSONType = jtNumber) then
    Result := D.AsInt64;
end;

function TStudioMcpEngine.JsonNum(const AObj: TJSONObject; const AKey: String; const ADef: Double): Double;
var
  D: TJSONData;
begin
  Result := ADef;
  if AObj = nil then Exit;
  D := AObj.Find(AKey);
  if (D <> nil) and (D.JSONType = jtNumber) then
    Result := D.AsFloat;
end;

function TStudioMcpEngine.JsonBool(const AObj: TJSONObject; const AKey: String; const ADef: Boolean): Boolean;
var
  D: TJSONData;
begin
  Result := ADef;
  if AObj = nil then Exit;
  D := AObj.Find(AKey);
  if (D <> nil) and (D.JSONType = jtBoolean) then
    Result := D.AsBoolean;
end;

function TStudioMcpEngine.ParsePartsMask(const ANode: TJSONData;
  const ADefaultAll: Boolean): TJSONArray;
var
  LMask: array[0..5] of Boolean;
  LArr: TJSONArray;
  I: Integer;
  S: String;
begin
  for I := 0 to 5 do LMask[I] := ADefaultAll;
  if (ANode <> nil) and (ANode.JSONType = jtArray) then
  begin
    LArr := TJSONArray(ANode);
    if (LArr.Count = 6) and (LArr[0].JSONType = jtBoolean) then
    begin
      for I := 0 to 5 do
        if LArr[I].JSONType = jtBoolean then LMask[I] := LArr.Booleans[I]
        else LMask[I] := False;
    end
    else if LArr.Count > 0 then
    begin
      for I := 0 to 5 do LMask[I] := False;
      for I := 0 to LArr.Count - 1 do
      begin
        if LArr[I].JSONType = jtString then
        begin
          S := LowerCase(Trim(LArr.Strings[I]));
          if (S = 'bass') or (S = '0') then LMask[0] := True
          else if (S = 'chords') or (S = 'harmony') or (S = '1') then LMask[1] := True
          else if (S = 'lead') or (S = 'melody') or (S = '2') then LMask[2] := True
          else if (S = 'kick') or (S = '3') then LMask[3] := True
          else if (S = 'snare') or (S = '4') then LMask[4] := True
          else if (S = 'hat') or (S = 'hihat') or (S = '5') then LMask[5] := True
          else if (S = 'drums') or (S = 'percussion') then
          begin
            LMask[3] := True; LMask[4] := True; LMask[5] := True;
          end
          else if S = 'all' then
          begin
            LMask[0] := True; LMask[1] := True; LMask[2] := True;
            LMask[3] := True; LMask[4] := True; LMask[5] := True;
          end;
        end
        else if LArr[I].JSONType = jtNumber then
        begin
          if (LArr[I].AsInteger >= 0) and (LArr[I].AsInteger <= 5) then
            LMask[LArr[I].AsInteger] := True;
        end;
      end;
    end;
  end;
  Result := TJSONArray.Create;
  for I := 0 to 5 do Result.Add(LMask[I]);
end;

function TStudioMcpEngine.ResolveToneRigJson(const ANode: TJSONData): TJSONObject;
var
  LRig: TRoleToneRig;
  LPreset: TToneRigPreset;
  LFam: TToneRigFamily;
  LPresetId: String;
  O: TJSONObject;
  LMod: TToneModKind;
  LFound: Boolean;
  function LookupPresetAnyFamily(const AId: String; out AOut: TToneRigPreset): Boolean;
  var F: TToneRigFamily;
  begin
    Result := False;
    if Trim(AId) = '' then Exit;
    for F := Low(TToneRigFamily) to High(TToneRigFamily) do
      if FindToneRigPreset(F, AId, AOut) then Exit(True);
  end;
begin
  if (ANode = nil) or (ANode.JSONType = jtNull) then
    Exit(nil);
  LRig := DefaultRoleToneRig;
  if ANode.JSONType = jtString then
  begin
    LPresetId := Trim(ANode.AsString);
    if (LPresetId = '') or SameText(LPresetId, 'stock') or SameText(LPresetId, 'default') then
      Exit(EncodeToneRigJson(LRig));
    Need(LookupPresetAnyFamily(LPresetId, LPreset),
      'Unknown tone rig preset_id "' + LPresetId + '". Call studio_tone_rig_presets to list valid preset IDs.');
    Exit(EncodeToneRigJson(LPreset.Rig));
  end;
  Need(ANode.JSONType = jtObject, 'tone_rig entry must be null, a preset_id string, or a rig object');
  O := TJSONObject(ANode);
  LPresetId := Trim(JsonStr(O, 'preset', JsonStr(O, 'preset_id', '')));
  LFound := False;
  if (LPresetId <> '') and (not SameText(LPresetId, 'stock')) then
  begin
    LFound := LookupPresetAnyFamily(LPresetId, LPreset);
    if LFound then
      LRig := LPreset.Rig
    else if O.Count = 1 then
      raise EAudio.Create('Unknown tone rig preset_id "' + LPresetId + '"');
  end;
  if (not LFound) and (O.Find('enabled') = nil) then
    LRig.Enabled := True;
  if O.Find('enabled') <> nil then LRig.Enabled := JsonBool(O, 'enabled', LRig.Enabled);
  if O.Find('preset_label') <> nil then LRig.PresetLabel := JsonStr(O, 'preset_label', LRig.PresetLabel);

  if (O.Find('drive_amount') <> nil) or (O.Find('fuzz_amount') <> nil) or (O.Find('drive_tone') <> nil) then
    LRig.DriveEnabled := True;
  if O.Find('drive_enabled') <> nil then LRig.DriveEnabled := JsonBool(O, 'drive_enabled', LRig.DriveEnabled);
  if O.Find('drive_amount') <> nil then LRig.DriveAmount := JsonNum(O, 'drive_amount', LRig.DriveAmount);
  if O.Find('fuzz_amount') <> nil then LRig.FuzzAmount := JsonNum(O, 'fuzz_amount', LRig.FuzzAmount);
  if O.Find('drive_tone') <> nil then LRig.DriveTone := JsonNum(O, 'drive_tone', LRig.DriveTone);

  if (O.Find('bass') <> nil) or (O.Find('mid') <> nil) or (O.Find('treble') <> nil) or
     (O.Find('presence') <> nil) or (O.Find('cabinet_index') <> nil) or (O.Find('pickup_index') <> nil) then
    LRig.ToneEnabled := True;
  if O.Find('tone_enabled') <> nil then LRig.ToneEnabled := JsonBool(O, 'tone_enabled', LRig.ToneEnabled);
  if O.Find('bass') <> nil then LRig.Bass := JsonNum(O, 'bass', LRig.Bass);
  if O.Find('mid') <> nil then LRig.Mid := JsonNum(O, 'mid', LRig.Mid);
  if O.Find('treble') <> nil then LRig.Treble := JsonNum(O, 'treble', LRig.Treble);
  if O.Find('presence') <> nil then LRig.Presence := JsonNum(O, 'presence', LRig.Presence);
  if O.Find('cabinet_index') <> nil then LRig.CabinetIndex := JsonInt(O, 'cabinet_index', LRig.CabinetIndex);
  if O.Find('pickup_index') <> nil then LRig.PickupIndex := JsonInt(O, 'pickup_index', LRig.PickupIndex);

  if (O.Find('mod_kind') <> nil) or (O.Find('mod_rate') <> nil) or
     (O.Find('mod_depth') <> nil) or (O.Find('mod_mix') <> nil) then
    LRig.ModEnabled := True;
  if O.Find('mod_enabled') <> nil then LRig.ModEnabled := JsonBool(O, 'mod_enabled', LRig.ModEnabled);
  if (O.Find('mod_kind') <> nil) and TryParseToneModKind(JsonStr(O, 'mod_kind', 'chorus'), LMod) then
    LRig.ModKind := LMod;
  if O.Find('mod_rate') <> nil then LRig.ModRate := JsonNum(O, 'mod_rate', LRig.ModRate);
  if O.Find('mod_depth') <> nil then LRig.ModDepth := JsonNum(O, 'mod_depth', LRig.ModDepth);
  if O.Find('mod_mix') <> nil then LRig.ModMix := JsonNum(O, 'mod_mix', LRig.ModMix);

  if (O.Find('delay_time') <> nil) or (O.Find('delay_feedback') <> nil) or (O.Find('delay_mix') <> nil) then
    LRig.DelayEnabled := True;
  if O.Find('delay_enabled') <> nil then LRig.DelayEnabled := JsonBool(O, 'delay_enabled', LRig.DelayEnabled);
  if O.Find('delay_time') <> nil then LRig.DelayTime := JsonNum(O, 'delay_time', LRig.DelayTime);
  if O.Find('delay_feedback') <> nil then LRig.DelayFeedback := JsonNum(O, 'delay_feedback', LRig.DelayFeedback);
  if O.Find('delay_mix') <> nil then LRig.DelayMix := JsonNum(O, 'delay_mix', LRig.DelayMix);

  if (O.Find('reverb_decay') <> nil) or (O.Find('reverb_shimmer') <> nil) or (O.Find('reverb_mix') <> nil) then
    LRig.ReverbEnabled := True;
  if O.Find('reverb_enabled') <> nil then LRig.ReverbEnabled := JsonBool(O, 'reverb_enabled', LRig.ReverbEnabled);
  if O.Find('reverb_decay') <> nil then LRig.ReverbDecay := JsonNum(O, 'reverb_decay', LRig.ReverbDecay);
  if O.Find('reverb_shimmer') <> nil then LRig.ReverbShimmer := JsonNum(O, 'reverb_shimmer', LRig.ReverbShimmer);
  if O.Find('reverb_mix') <> nil then LRig.ReverbMix := JsonNum(O, 'reverb_mix', LRig.ReverbMix);

  if (O.Find('comp_punch') <> nil) or (O.Find('tape_warmth') <> nil) or (O.Find('stereo_width') <> nil) then
    LRig.WarmthEnabled := True;
  if O.Find('warmth_enabled') <> nil then LRig.WarmthEnabled := JsonBool(O, 'warmth_enabled', LRig.WarmthEnabled);
  if O.Find('comp_punch') <> nil then LRig.CompPunch := JsonNum(O, 'comp_punch', LRig.CompPunch);
  if O.Find('tape_warmth') <> nil then LRig.TapeWarmth := JsonNum(O, 'tape_warmth', LRig.TapeWarmth);
  if O.Find('stereo_width') <> nil then LRig.StereoWidth := JsonNum(O, 'stereo_width', LRig.StereoWidth);

  if LRig.PresetLabel = '' then
    LRig.PresetLabel := 'Custom MCP Rig';
  LFam := trfElectricGuitar; { keep compiler warning-free }
  if Ord(LFam) >= 0 then
    Result := EncodeToneRigJson(LRig);
end;

function TStudioMcpEngine.FindLibraryEntry(const AEntryId: String;
  out ARev: Integer): TJSONObject;
var
  LDisc: TJSONObject;
  LArr: TJSONArray;
  I: Integer;
begin
  Result := nil;
  ARev := 0;
  Need(Trim(AEntryId) <> '', 'entry_id is required');
  LDisc := FClient.GetJson('/api/studio/library-discovery');
  try
    ARev := LDisc.Get('revision', 0);
    if (LDisc.Find('entries') <> nil) and (LDisc.Find('entries').JSONType = jtArray) then
    begin
      LArr := LDisc.Arrays['entries'];
      for I := 0 to LArr.Count - 1 do
        if (LArr[I].JSONType = jtObject) and
           (LArr.Objects[I].Get('entry_id', '') = AEntryId) then
          Exit(TJSONObject(LArr.Objects[I].Clone));
    end;
  finally
    LDisc.Free;
  end;
  raise EAudio.Create('Library entry not found: ' + AEntryId);
end;

function TStudioMcpEngine.FindSavedClip(const AClipId: String): TJSONObject;
var
  LAll: TJSONObject;
  LArr: TJSONArray;
  I: Integer;
begin
  Result := nil;
  Need(Trim(AClipId) <> '', 'clip_id is required');
  LAll := FClient.GetJson('/api/studio/saved-clips');
  try
    if (LAll.Find('clips') <> nil) and (LAll.Find('clips').JSONType = jtArray) then
    begin
      LArr := LAll.Arrays['clips'];
      for I := 0 to LArr.Count - 1 do
        if (LArr[I].JSONType = jtObject) and
           (LArr.Objects[I].Get('clip_id', '') = AClipId) then
          Exit(TJSONObject(LArr.Objects[I].Clone));
    end;
  finally
    LAll.Free;
  end;
  raise EAudio.Create('Saved clip not found: ' + AClipId);
end;

function TStudioMcpEngine.CreateSessionProject(const AName, AStyleIntent: String;
  const APlaylist: TJSONObject): TJSONObject;
var
  LProj: TJSONObject;
begin
  LProj := TJSONObject.Create;
  try
    LProj.Add('format', 'pythian.studio.project.write.v1');
    LProj.Add('project_id', NextId('mcp-proj'));
    LProj.Add('expected_revision', 0);
    if Trim(AName) <> '' then
      LProj.Add('name', Copy(Trim(AName), 1, 120))
    else
      LProj.Add('name', 'MCP Studio Session');
    LProj.Add('style_intent', Copy(Trim(AStyleIntent), 1, 120));
    LProj.Add('learning_mode', 'instrumental');
    LProj.Add('sources', TJSONArray.Create);
    if APlaylist <> nil then
      LProj.Add('playlist', APlaylist.Clone);
    Result := FClient.PostJson('/api/studio/project', LProj);
  finally
    LProj.Free;
  end;
end;

function TStudioMcpEngine.AppendJobsToAlbum(const AAlbumId: String;
  const AJobIds: TStringList): TJSONObject;
var
  LDoc, LAlb, LReq: TJSONObject;
  LArr, LJobs: TJSONArray;
  I, J, K: Integer;
  LFound, LExists: Boolean;
begin
  Result := nil;
  if (Trim(AAlbumId) = '') or (AJobIds = nil) or (AJobIds.Count = 0) then Exit;
  LDoc := FClient.GetJson('/api/studio/albums');
  try
    LArr := LDoc.Arrays['albums'];
    LFound := False;
    for I := 0 to LArr.Count - 1 do
    begin
      if (LArr[I].JSONType = jtObject) and (LArr.Objects[I].Get('id', '') = AAlbumId) then
      begin
        LAlb := LArr.Objects[I];
        LJobs := LAlb.Arrays['job_ids'];
        for J := 0 to AJobIds.Count - 1 do
        begin
          LExists := False;
          for K := 0 to LJobs.Count - 1 do
            if LJobs.Strings[K] = AJobIds[J] then begin LExists := True; Break; end;
          if not LExists then LJobs.Add(AJobIds[J]);
        end;
        LFound := True;
        Break;
      end;
    end;
    Need(LFound, 'Target album_id not found: ' + AAlbumId);
    LReq := TJSONObject.Create;
    try
      LReq.Add('albums', LArr.Clone);
      Result := FClient.PostJson('/api/studio/albums', LReq);
    finally
      LReq.Free;
    end;
  finally
    LDoc.Free;
  end;
end;

function TStudioMcpEngine.WaitForJobsInternal(const AJobIds: TStringList;
  const AMode: String; const ATimeoutSec, APollMs: Integer;
  const AAutoAlbumId: String): TJSONObject;
var
  LStartMs, LDeadlineMs: QWord;
  LPoll: Integer;
  LMode: String;
  I: Integer;
  LJob, LRow: TJSONObject;
  LStatus: String;
  LCompleted, LFailed, LCancelled, LActive: TStringList;
  LCompArr, LFailArr, LCancArr, LActArr, LRowsArr: TJSONArray;
  LDone: Boolean;
  LAlbRes: TJSONObject;
begin
  LMode := LowerCase(Trim(AMode));
  if (LMode <> 'any') then LMode := 'all';
  LPoll := Max(250, Min(10000, APollMs));
  LStartMs := GetTickCount64;
  LDeadlineMs := LStartMs + QWord(Max(1, Min(7200, ATimeoutSec))) * 1000;

  LCompleted := TStringList.Create;
  LFailed := TStringList.Create;
  LCancelled := TStringList.Create;
  LActive := TStringList.Create;
  LRowsArr := nil;
  try
    repeat
      LCompleted.Clear;
      LFailed.Clear;
      LCancelled.Clear;
      LActive.Clear;
      FreeAndNil(LRowsArr);
      LRowsArr := TJSONArray.Create;

      for I := 0 to AJobIds.Count - 1 do
      begin
        LJob := FClient.GetJson('/api/studio/job?id=' + UrlEncodeParam(AJobIds[I]));
        try
          LStatus := LJob.Get('status', '');
          if LStatus = 'completed' then LCompleted.Add(AJobIds[I])
          else if LStatus = 'failed' then LFailed.Add(AJobIds[I])
          else if LStatus = 'cancelled' then LCancelled.Add(AJobIds[I])
          else LActive.Add(AJobIds[I]);

          LRow := TJSONObject.Create;
          LRow.Add('job_id', AJobIds[I]);
          LRow.Add('kind', LJob.Get('kind', ''));
          LRow.Add('status', LStatus);
          if LJob.Get('error_message', '') <> '' then
            LRow.Add('error_message', LJob.Get('error_message', ''));
          if (LJob.Find('results') <> nil) and (LJob.Find('results').JSONType = jtObject) then
          begin
            if LJob.Objects['results'].Get('auto_saved_style_id', '') <> '' then
              LRow.Add('auto_saved_style_id', LJob.Objects['results'].Get('auto_saved_style_id', ''));
            if LJob.Objects['results'].Get('variant_summary', '') <> '' then
              LRow.Add('variant_summary', LJob.Objects['results'].Get('variant_summary', ''));
          end;
          LRowsArr.Add(LRow);
        finally
          LJob.Free;
        end;
      end;

      if LMode = 'any' then
        LDone := (LCompleted.Count + LFailed.Count + LCancelled.Count > 0) or (AJobIds.Count = 0)
      else
        LDone := (LActive.Count = 0);

      if LDone or (GetTickCount64 >= LDeadlineMs) then Break;
      Sleep(LPoll);
    until False;

    if (Trim(AAutoAlbumId) <> '') and (LCompleted.Count > 0) then
    begin
      LAlbRes := AppendJobsToAlbum(AAutoAlbumId, LCompleted);
      LAlbRes.Free;
    end;

    LCompArr := TJSONArray.Create; for I := 0 to LCompleted.Count - 1 do LCompArr.Add(LCompleted[I]);
    LFailArr := TJSONArray.Create; for I := 0 to LFailed.Count - 1 do LFailArr.Add(LFailed[I]);
    LCancArr := TJSONArray.Create; for I := 0 to LCancelled.Count - 1 do LCancArr.Add(LCancelled[I]);
    LActArr := TJSONArray.Create; for I := 0 to LActive.Count - 1 do LActArr.Add(LActive[I]);

    Result := TJSONObject.Create;
    Result.Add('done', LDone);
    Result.Add('timed_out', not LDone);
    Result.Add('elapsed_sec', Round((Double(GetTickCount64 - LStartMs) / 1000.0) * 100.0) / 100.0);
    Result.Add('total', AJobIds.Count);
    Result.Add('completed_count', LCompleted.Count);
    Result.Add('failed_count', LFailed.Count);
    Result.Add('cancelled_count', LCancelled.Count);
    Result.Add('active_count', LActive.Count);
    Result.Add('completed', LCompArr);
    Result.Add('failed', LFailArr);
    Result.Add('cancelled', LCancArr);
    Result.Add('active', LActArr);
    if Trim(AAutoAlbumId) <> '' then
      Result.Add('album_id', AAutoAlbumId);
    Result.Add('jobs', LRowsArr);
    LRowsArr := nil;
  finally
    LRowsArr.Free;
    LActive.Free;
    LCancelled.Free;
    LFailed.Free;
    LCompleted.Free;
  end;
end;

function TStudioMcpEngine.WaitForMasterTaskInternal(const AStartResp: TJSONObject;
  const ATimeoutSec: Integer): TJSONObject;
var
  LTaskId, LStatus: String;
  LDeadline: QWord;
  LCur: TJSONObject;
begin
  LStatus := AStartResp.Get('status', '');
  if (LStatus = 'completed') or (LStatus = 'failed') then
    Exit(TJSONObject(AStartResp.Clone));
  LTaskId := AStartResp.Get('task_id', '');
  Need(LTaskId <> '', 'Mastering start response missing task_id');
  LDeadline := GetTickCount64 + QWord(Max(5, Min(1800, ATimeoutSec))) * 1000;
  repeat
    Sleep(350);
    LCur := FClient.GetJson('/api/studio/master-status?task=' + UrlEncodeParam(LTaskId));
    LStatus := LCur.Get('status', '');
    if (LStatus = 'completed') or (LStatus = 'failed') or (GetTickCount64 >= LDeadline) then
      Exit(LCur);
    LCur.Free;
  until False;
end;

function TStudioMcpEngine.IsCollabOperationGated(const AOperation: String;
  out AStatusObj: TJSONObject): Boolean;
var
  LOp: String;
  LGated: TJSONArray;
  I: Integer;
begin
  Result := False;
  AStatusObj := FClient.GetJson('/api/studio/collab/status');
  if not AStatusObj.Get('enabled', False) then Exit(False);
  LOp := LowerCase(Trim(AOperation));
  LGated := nil;
  if (AStatusObj.Find('gated_operations') <> nil) and
     (AStatusObj.Find('gated_operations').JSONType = jtArray) then
    LGated := AStatusObj.Arrays['gated_operations']
  else if (AStatusObj.Find('config') <> nil) and (AStatusObj.Find('config').JSONType = jtObject) and
     (AStatusObj.Objects['config'].Find('gated_operations') <> nil) and
     (AStatusObj.Objects['config'].Find('gated_operations').JSONType = jtArray) then
    LGated := AStatusObj.Objects['config'].Arrays['gated_operations'];
  if LGated <> nil then
  begin
    for I := 0 to LGated.Count - 1 do
      if (LGated[I].JSONType = jtString) and
         ((LowerCase(Trim(LGated.Strings[I])) = '*') or
          (LowerCase(Trim(LGated.Strings[I])) = LOp)) then
        Exit(True);
  end;
end;

function TStudioMcpEngine.AwaitCollabReleaseInternal(const AReviewId: String;
  const AMaxWaitSec, APollMs: Integer): TJSONObject;
var
  LDeadline: QWord;
  LPoll: Integer;
  LRev: TJSONObject;
  LState: String;
  LReleased: Boolean;
begin
  Need(Trim(AReviewId) <> '', 'review_id is required');
  LPoll := Max(200, Min(5000, APollMs));
  LDeadline := GetTickCount64 + QWord(Max(0, Min(3600, AMaxWaitSec))) * 1000;
  repeat
    LRev := FClient.GetJson('/api/studio/collab/review?id=' + UrlEncodeParam(AReviewId) +
      '&agent_id=' + UrlEncodeParam(FAgentId) + '&role=producer');
    LReleased := LRev.Get('lock_released', False);
    LState := LRev.Get('state', '');
    if LReleased or (AMaxWaitSec <= 0) or (GetTickCount64 >= LDeadline) then
    begin
      try
        Result := TJSONObject.Create;
        Result.Add('review_id', AReviewId);
        Result.Add('released', LReleased);
        Result.Add('locked', not LReleased);
        Result.Add('state', LState);
        Result.Add('timed_out', LState = 'timed_out');
        Result.Add('producer_agent_id', LRev.Get('producer_agent_id', ''));
        Result.Add('reviewer_agent_id', LRev.Get('reviewer_agent_id', LRev.Get('claimed_by', '')));
        Result.Add('operation', LRev.Get('operation', ''));
        Result.Add('title', LRev.Get('title', ''));
        if LReleased then
        begin
          if (LRev.Find('review') <> nil) and (LRev.Find('review').JSONType = jtObject) then
          begin
            Result.Add('verdict', LRev.Objects['review'].Get('verdict', LRev.Get('verdict', '')));
            Result.Add('closing_summary', LRev.Objects['review'].Get('closing_summary', ''));
            Result.Add('reviewed_by', LRev.Objects['review'].Get('reviewed_by', ''));
            if LRev.Objects['review'].Find('suggested_actions') <> nil then
              Result.Add('suggested_actions', LRev.Objects['review'].Find('suggested_actions').Clone);
            if LRev.Objects['review'].Find('comments') <> nil then
              Result.Add('comments', LRev.Objects['review'].Find('comments').Clone);
            Result.Add('review', LRev.Objects['review'].Clone);
          end
          else
          begin
            Result.Add('verdict', LRev.Get('verdict', ''));
            Result.Add('closing_summary', LRev.Get('closing_summary', ''));
            if LRev.Find('comments') <> nil then
              Result.Add('comments', LRev.Find('comments').Clone);
          end;
          if LRev.Find('output') <> nil then
            Result.Add('output', LRev.Find('output').Clone)
          else
            Result.Add('output', TJSONNull.Create);
        end
        else
        begin
          Result.Add('remaining_ms', LRev.Get('remaining_ms', Int64(0)));
          Result.Add('expires_at_ms', LRev.Get('expires_at_ms', Int64(0)));
          Result.Add('comment_count', LRev.Get('comment_count', 0));
          Result.Add('message', 'Output remains locked pending Collaborator review or timeout expiration.');
        end;
      finally
        LRev.Free;
      end;
      Exit;
    end;
    LRev.Free;
    Sleep(LPoll);
  until False;
end;

function TStudioMcpEngine.MaybeGateOutputForCollab(const AOperation, ATitle: String;
  const AArtifactSummary, AOutput: TJSONObject;
  const AWaitForReview: Boolean; const AMaxWaitSec: Integer): TJSONObject;
var
  LStatus, LReq, LGate, LAwait: TJSONObject;
  LReviewId: String;
begin
  LStatus := nil;
  try
    if not IsCollabOperationGated(AOperation, LStatus) then
    begin
      AArtifactSummary.Free;
      Exit(AOutput);
    end;

    LReq := TJSONObject.Create;
    try
      LReq.Add('producer_agent_id', FAgentId);
      LReq.Add('operation', AOperation);
      LReq.Add('title', ATitle);
      if AArtifactSummary <> nil then
        LReq.Add('artifact_summary', AArtifactSummary)
      else
        LReq.Add('artifact_summary', TJSONObject.Create);
      if AOutput <> nil then
        LReq.Add('locked_output', AOutput)
      else
        LReq.Add('locked_output', TJSONObject.Create);
      { LReq now owns AArtifactSummary and AOutput }
      LGate := FClient.PostJson('/api/studio/collab/submit', LReq);
    finally
      LReq.Free;
    end;

    try
      LReviewId := LGate.Get('review_id', '');
      if AWaitForReview and (LReviewId <> '') then
      begin
        LAwait := AwaitCollabReleaseInternal(LReviewId, AMaxWaitSec, 500);
        LAwait.Add('collab_gated', True);
        Result := LAwait;
      end
      else
      begin
        Result := TJSONObject.Create;
        Result.Add('collab_gated', True);
        Result.Add('locked', True);
        Result.Add('lock_released', False);
        Result.Add('review_id', LReviewId);
        Result.Add('state', LGate.Get('state', 'pending_review'));
        Result.Add('operation', AOperation);
        Result.Add('title', ATitle);
        Result.Add('producer_agent_id', FAgentId);
        Result.Add('timeout_minutes', LGate.Get('timeout_minutes', 15.0));
        Result.Add('expires_at_ms', LGate.Get('expires_at_ms', Int64(0)));
        Result.Add('remaining_ms', LGate.Get('remaining_ms', Int64(0)));
        Result.Add('message',
          'Multi-Collaborator Mode is ON: output is held behind review lock "' + LReviewId +
          '". Collaborator Agent must call collab_pull_pending -> review/comment -> collab_close_review, ' +
          'or wait until timeout_minutes expires. Call collab_await_release(review_id="' + LReviewId +
          '") to receive both the unlocked output and collaborator review.');
      end;
    finally
      LGate.Free;
    end;
  finally
    LStatus.Free;
  end;
end;

function TStudioMcpEngine.ProjectCompactJob(const AJ: TJSONObject): TJSONObject;
var
  LProv: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('job_id', AJ.Get('job_id', ''));
  Result.Add('kind', AJ.Get('kind', ''));
  Result.Add('status', AJ.Get('status', ''));
  if AJ.Get('duration_ms', Int64(0)) > 0 then
    Result.Add('duration_sec', Round((Double(AJ.Get('duration_ms', Int64(0))) / 1000.0) * 10.0) / 10.0);
  if AJ.Get('created_at_ms', Int64(0)) > 0 then
    Result.Add('created_at_ms', AJ.Get('created_at_ms', Int64(0)));
  if AJ.Get('error_message', '') <> '' then
    Result.Add('error_message', AJ.Get('error_message', ''));
  if (AJ.Find('provenance') <> nil) and (AJ.Find('provenance').JSONType = jtObject) then
  begin
    LProv := AJ.Objects['provenance'];
    if LProv.Get('source_title', '') <> '' then Result.Add('title', LProv.Get('source_title', ''));
    if LProv.Get('style_name', '') <> '' then Result.Add('style_name', LProv.Get('style_name', ''));
    if LProv.Get('fit_rating', '') <> '' then Result.Add('fit_rating', LProv.Get('fit_rating', ''));
    if LProv.Get('tempo_bpm', 0) > 0 then Result.Add('tempo_bpm', LProv.Get('tempo_bpm', 0));
    if LProv.Get('parent_job_id', '') <> '' then Result.Add('parent_job_id', LProv.Get('parent_job_id', ''));
    if LProv.Get('replay_source_job_id', '') <> '' then Result.Add('root_job_id', LProv.Get('replay_source_job_id', ''));
    if LProv.Get('variant_summary', '') <> '' then Result.Add('variant_summary', LProv.Get('variant_summary', ''));
    if LProv.Get('master_count', 0) > 0 then Result.Add('master_count', LProv.Get('master_count', 0));
    if LProv.Get('default_master_id', '') <> '' then Result.Add('default_master_id', LProv.Get('default_master_id', ''));
  end;
end;

function TStudioMcpEngine.ProjectCompactJobXRay(const AX: TJSONObject): TJSONObject;
var
  LG, LExt, LOutProvs: TJSONObject;
  LPIn, LPOut: TJSONArray;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('job_id', AX.Get('job_id', ''));
  Result.Add('kind', AX.Get('kind', ''));
  Result.Add('status', AX.Get('status', ''));
  Result.Add('tempo_bpm', AX.Get('tempo_bpm', 0));
  Result.Add('tonic', AX.Get('tonic', 0));
  Result.Add('duration_ms', AX.Get('duration_ms', Int64(0)));
  Result.Add('seed', AX.Get('seed', Int64(0)));
  Result.Add('plan_sha256', AX.Get('plan_sha256', ''));
  Result.Add('project_id', AX.Get('project_id', ''));
  if AX.Find('instruments') <> nil then Result.Add('instruments', AX.Find('instruments').Clone);
  if AX.Get('variant_summary', '') <> '' then Result.Add('variant_summary', AX.Get('variant_summary', ''));
  if AX.Get('parent_job_id', '') <> '' then Result.Add('parent_job_id', AX.Get('parent_job_id', ''));
  if AX.Find('harmonic_clash_guard') <> nil then Result.Add('harmonic_clash_guard', AX.Get('harmonic_clash_guard', False));
  if AX.Find('physical_modeling') <> nil then Result.Add('physical_modeling', AX.Find('physical_modeling').Clone);
  if AX.Find('adaptive_timbre') <> nil then Result.Add('adaptive_timbre', AX.Find('adaptive_timbre').Clone);
  if AX.Find('acoustic_profile') <> nil then Result.Add('acoustic_profile', AX.Find('acoustic_profile').Clone);
  if AX.Find('tone_rigs') <> nil then Result.Add('tone_rigs', AX.Find('tone_rigs').Clone);
  if AX.Find('extraction') <> nil then
  begin
    LExt := AX.Objects['extraction'];
    LOutProvs := TJSONObject.Create;
    LOutProvs.Add('health', LExt.Get('health', ''));
    LOutProvs.Add('diagnosis', LExt.Get('diagnosis', ''));
    LOutProvs.Add('bass_attacks', LExt.Get('bass_attacks', 0));
    LOutProvs.Add('harmony_attacks', LExt.Get('harmony_attacks', 0));
    LOutProvs.Add('lead_attacks', LExt.Get('lead_attacks', 0));
    LOutProvs.Add('kick_hits', LExt.Get('kick_hits', 0));
    LOutProvs.Add('snare_hits', LExt.Get('snare_hits', 0));
    LOutProvs.Add('hat_hits', LExt.Get('hat_hits', 0));
    Result.Add('extraction', LOutProvs);
  end;
  if (AX.Find('graph') <> nil) and (AX.Find('graph').JSONType = jtObject) then
  begin
    LG := AX.Objects['graph'];
    LOutProvs := TJSONObject.Create;
    LOutProvs.Add('provider_count', LG.Get('provider_count', 0));
    LOutProvs.Add('total_tokens', LG.Get('total_tokens', 0));
    LOutProvs.Add('total_states', LG.Get('total_states', 0));
    LOutProvs.Add('health', LG.Get('health', ''));
    LOutProvs.Add('diagnosis', LG.Get('diagnosis', ''));
    if (LG.Find('providers') <> nil) and (LG.Find('providers').JSONType = jtArray) then
    begin
      LPIn := LG.Arrays['providers'];
      LPOut := TJSONArray.Create;
      for I := 0 to LPIn.Count - 1 do
        if LPIn[I].JSONType = jtObject then
          LPOut.Add(TJSONObject.Create([
            'key', LPIn.Objects[I].Get('key', ''),
            'tokens', LPIn.Objects[I].Get('tokens', 0),
            'states', LPIn.Objects[I].Get('states', 0),
            'health', LPIn.Objects[I].Get('health', '')
          ]));
      LOutProvs.Add('providers', LPOut);
    end;
    Result.Add('graph', LOutProvs);
  end;
  if AX.Find('parts') <> nil then Result.Add('parts', AX.Find('parts').Clone);
  if AX.Find('masters') <> nil then Result.Add('masters', AX.Find('masters').Clone);
end;

function TStudioMcpEngine.ProjectCompactClipXRay(const AX: TJSONObject): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('title', AX.Get('title', ''));
  Result.Add('duration_sec', AX.Get('duration_sec', 0.0));
  if AX.Find('summary') <> nil then Result.Add('summary', AX.Find('summary').Clone);
  if AX.Find('acoustic_profile') <> nil then Result.Add('acoustic_profile', AX.Find('acoustic_profile').Clone);
  if AX.Find('warnings') <> nil then Result.Add('warnings', AX.Find('warnings').Clone);
  if (AX.Find('bars') <> nil) and (AX.Find('bars').JSONType = jtArray) then
    Result.Add('bar_count', AX.Arrays['bars'].Count);
  if (AX.Find('mined_patterns') <> nil) and (AX.Find('mined_patterns').JSONType = jtArray) then
    Result.Add('mined_pattern_count', AX.Arrays['mined_patterns'].Count);
end;

function TStudioMcpEngine.ProjectCompactInpaintHistory(const AH: TJSONObject): TJSONObject;
var
  LPartsIn, LPartsOut, LSpans: TJSONArray;
  LP, LPO: TJSONObject;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('job_id', AH.Get('job_id', ''));
  Result.Add('root_job_id', AH.Get('root_job_id', ''));
  Result.Add('plan_sha256', AH.Get('plan_sha256', ''));
  Result.Add('tempo_bpm', AH.Get('tempo_bpm', 0));
  Result.Add('duration_sec', AH.Get('duration_sec', 0.0));
  Result.Add('bar_count', AH.Get('bar_count', 0));
  Result.Add('depth', AH.Get('depth', 0));
  Result.Add('max_depth', AH.Get('max_depth', 24));
  Result.Add('remaining_depth', AH.Get('remaining_depth', 24));
  if AH.Find('commits') <> nil then Result.Add('commits', AH.Find('commits').Clone);
  if AH.Find('branches') <> nil then Result.Add('branches', AH.Find('branches').Clone);
  if AH.Find('bars') <> nil then Result.Add('bars', AH.Find('bars').Clone);
  if (AH.Find('parts') <> nil) and (AH.Find('parts').JSONType = jtArray) then
  begin
    LPartsIn := AH.Arrays['parts'];
    LPartsOut := TJSONArray.Create;
    for I := 0 to LPartsIn.Count - 1 do
      if LPartsIn[I].JSONType = jtObject then
      begin
        LP := LPartsIn.Objects[I];
        LPO := TJSONObject.Create;
        LPO.Add('index', LP.Get('index', I));
        LPO.Add('name', LP.Get('name', ''));
        LPO.Add('patch', LP.Get('patch', ''));
        if (LP.Find('blame_spans') <> nil) and (LP.Find('blame_spans').JSONType = jtArray) then
        begin
          LSpans := LP.Arrays['blame_spans'];
          LPO.Add('blame_spans', LSpans.Clone);
        end;
        LPartsOut.Add(LPO);
      end;
    Result.Add('parts', LPartsOut);
  end;
end;

{ ==== 1. ORIENTATION & CATALOG DISCOVERY ==== }

function TStudioMcpEngine.ToolOverview: TJSONObject;
var
  LLib, LClips, LStyles, LJobs, LAlbums, LCollab: TJSONObject;
  LArr: TJSONArray;
  I, LCompleted, LRunning, LQueued, LFailed: Integer;
  LSt: String;
  LRecent: TJSONArray;
begin
  LLib := FClient.GetJson('/api/studio/library-discovery');
  LClips := FClient.GetJson('/api/studio/saved-clips');
  LStyles := FClient.GetJson('/api/studio/styles');
  LJobs := FClient.GetJson('/api/studio/jobs');
  LAlbums := FClient.GetJson('/api/studio/albums');
  LCollab := FClient.GetJson('/api/studio/collab/status');
  try
    LCompleted := 0; LRunning := 0; LQueued := 0; LFailed := 0;
    LRecent := TJSONArray.Create;
    if (LJobs.Find('jobs') <> nil) and (LJobs.Find('jobs').JSONType = jtArray) then
    begin
      LArr := LJobs.Arrays['jobs'];
      for I := 0 to LArr.Count - 1 do
      begin
        if LArr[I].JSONType <> jtObject then Continue;
        LSt := LArr.Objects[I].Get('status', '');
        if LSt = 'completed' then Inc(LCompleted)
        else if LSt = 'running' then Inc(LRunning)
        else if LSt = 'queued' then Inc(LQueued)
        else if LSt = 'failed' then Inc(LFailed);
        if LRecent.Count < 8 then
          LRecent.Add(ProjectCompactJob(LArr.Objects[I]));
      end;
    end;

    Result := TJSONObject.Create;
    Result.Add('server_url', FClient.BaseUrl);
    Result.Add('mcp_version', StudioMcpServerVersion);
    Result.Add('agent_id', FAgentId);
    Result.Add('agent_role', FAgentRole);
    Result.Add('worker_available', LJobs.Get('worker_available', False));
    Result.Add('worker_slots', LJobs.Get('worker_slots', 0));
    Result.Add('active_workers', LJobs.Get('active_workers', 0));
    Result.Add('counts', TJSONObject.Create([
      'library_recordings', IfThen((LLib.Find('entries') <> nil) and (LLib.Find('entries').JSONType = jtArray), LLib.Arrays['entries'].Count, 0),
      'saved_clips', IfThen((LClips.Find('clips') <> nil) and (LClips.Find('clips').JSONType = jtArray), LClips.Arrays['clips'].Count, 0),
      'saved_styles', IfThen((LStyles.Find('styles') <> nil) and (LStyles.Find('styles').JSONType = jtArray), LStyles.Arrays['styles'].Count, 0),
      'custom_albums', IfThen((LAlbums.Find('albums') <> nil) and (LAlbums.Find('albums').JSONType = jtArray), LAlbums.Arrays['albums'].Count, 0),
      'tracks_completed', LCompleted,
      'jobs_running', LRunning,
      'jobs_queued', LQueued,
      'jobs_failed', LFailed
    ]));
    Result.Add('collaborator_mode', LCollab.Clone);
    Result.Add('recent_jobs', LRecent);
  finally
    LCollab.Free;
    LAlbums.Free;
    LJobs.Free;
    LStyles.Free;
    LClips.Free;
    LLib.Free;
  end;
end;

function TStudioMcpEngine.ToolCatalogInstruments(const AArgs: TJSONObject): TJSONObject;
var
  LRole, LQ, LUrl: String;
  LPhys, LIncPresets: Boolean;
begin
  LRole := Trim(JsonStr(AArgs, 'role', ''));
  if SameText(LRole, 'all') then LRole := '';
  LQ := Trim(JsonStr(AArgs, 'query', ''));
  LPhys := JsonBool(AArgs, 'physical_only', False);
  LIncPresets := JsonBool(AArgs, 'include_presets', True);
  LUrl := '/api/studio/instruments';
  AppendQueryParam(LUrl, 'role', LRole);
  AppendQueryParam(LUrl, 'q', LQ);
  if LPhys then AppendQueryParam(LUrl, 'physical', '1');
  Result := FClient.GetJson(LUrl);
  if (not LIncPresets) and (Result.Find('tone_rig_presets') <> nil) then
    Result.Delete('tone_rig_presets');
end;

function TStudioMcpEngine.ToolToneRigPresets(const AArgs: TJSONObject): TJSONObject;
var
  LAll, LRow: TJSONObject;
  LIn, LOut: TJSONArray;
  LFam, LFamMatch, LRowFam, LQ: String;
  I: Integer;
begin
  LFam := LowerCase(Trim(JsonStr(AArgs, 'family', 'all')));
  if LFam = 'electric_guitar' then LFamMatch := 'electric guitar'
  else if LFam = 'bass' then LFamMatch := 'bass'
  else if LFam = 'synth' then LFamMatch := 'synth'
  else if LFam = 'acoustic' then LFamMatch := 'acoustic'
  else LFamMatch := LFam;
  LQ := Trim(JsonStr(AArgs, 'query', ''));
  LAll := FClient.GetJson('/api/studio/instruments');
  try
    LOut := TJSONArray.Create;
    if (LAll.Find('tone_rig_presets') <> nil) and (LAll.Find('tone_rig_presets').JSONType = jtArray) then
    begin
      LIn := LAll.Arrays['tone_rig_presets'];
      for I := 0 to LIn.Count - 1 do
      begin
        if LIn[I].JSONType <> jtObject then Continue;
        LRow := LIn.Objects[I];
        LRowFam := LowerCase(LRow.Get('family', ''));
        if (LFamMatch <> '') and (LFamMatch <> 'all') and (Pos(LFamMatch, LRowFam) = 0) then Continue;
        if (LQ <> '') and (not ContainsCI(LRow.Get('id', '') + ' ' + LRow.Get('preset_id', '') + ' ' + LRow.Get('caption', '') + ' ' + LRow.Get('tagline', ''), LQ)) then Continue;
        LOut.Add(LRow.Clone);
      end;
    end;
    Result := TJSONObject.Create;
    Result.Add('preset_count', LOut.Count);
    Result.Add('presets', LOut);
  finally
    LAll.Free;
  end;
end;

function TStudioMcpEngine.ToolPreflight(const AArgs: TJSONObject): TJSONObject;
var
  LReq: TJSONData;
begin
  LReq := AArgs.Find('job_request');
  Need((LReq <> nil) and (LReq.JSONType = jtObject), 'job_request object is required');
  Result := FClient.PostJson('/api/studio/preflight', TJSONObject(LReq));
end;

{ ==== 2. SOURCE LIBRARY & ZERO-TOKEN AUDIO INGESTION ==== }

function TStudioMcpEngine.ToolLibraryList(const AArgs: TJSONObject): TJSONObject;
var
  LDisc, LE, LRow: TJSONObject;
  LArr, LOut: TJSONArray;
  LCol, LSearch: String;
  LLimit, LOffset, I, LTotal: Integer;
  LSr: Integer;
  LFrames: Int64;
begin
  LCol := Trim(JsonStr(AArgs, 'collection', ''));
  LSearch := Trim(JsonStr(AArgs, 'search', ''));
  LLimit := Max(1, Min(200, JsonInt(AArgs, 'limit', 25)));
  LOffset := Max(0, JsonInt(AArgs, 'offset', 0));
  LDisc := FClient.GetJson('/api/studio/library-discovery');
  try
    LOut := TJSONArray.Create;
    LTotal := 0;
    if (LDisc.Find('entries') <> nil) and (LDisc.Find('entries').JSONType = jtArray) then
    begin
      LArr := LDisc.Arrays['entries'];
      for I := 0 to LArr.Count - 1 do
      begin
        if LArr[I].JSONType <> jtObject then Continue;
        LE := LArr.Objects[I];
        if LE.Get('status', '') <> 'available' then Continue;
        if (LCol <> '') and (not SameText(LE.Get('collection_name', ''), LCol)) then Continue;
        if (LSearch <> '') and (not ContainsCI(
          LE.Get('title', '') + ' ' + LE.Get('original_name', '') + ' ' +
          LE.Get('artist', '') + ' ' + LE.Get('tags', '') + ' ' + LE.Get('collection_name', ''), LSearch)) then
          Continue;
        Inc(LTotal);
        if (LTotal - 1 >= LOffset) and (LOut.Count < LLimit) then
        begin
          LSr := Max(1, LE.Get('sample_rate', 48000));
          LFrames := LE.Get('frame_count', Int64(0));
          LRow := TJSONObject.Create;
          LRow.Add('entry_id', LE.Get('entry_id', ''));
          LRow.Add('collection', LE.Get('collection_name', ''));
          LRow.Add('filename', LE.Get('original_name', ''));
          LRow.Add('title', LE.Get('title', LE.Get('original_name', '')));
          if LE.Get('artist', '') <> '' then LRow.Add('artist', LE.Get('artist', ''));
          if LE.Get('tags', '') <> '' then LRow.Add('tags', LE.Get('tags', ''));
          LRow.Add('sample_rate', LSr);
          LRow.Add('channels', LE.Get('channels', 2));
          LRow.Add('duration_sec', Round((Double(LFrames) / Double(LSr)) * 10.0) / 10.0);
          LOut.Add(LRow);
        end;
      end;
    end;
    Result := TJSONObject.Create;
    Result.Add('discovery_revision', LDisc.Get('revision', 0));
    Result.Add('total', LTotal);
    Result.Add('offset', LOffset);
    Result.Add('limit', LLimit);
    Result.Add('entries', LOut);
  finally
    LDisc.Free;
  end;
end;

function TStudioMcpEngine.ToolLibraryScan(const AArgs: TJSONObject): TJSONObject;
var
  LReq, LEnq, LWait: TJSONObject;
  LIds: TStringList;
  LJobId: String;
begin
  LJobId := NextId('mcp-discover');
  LReq := TJSONObject.Create([
    'format', 'pythian.studio.job.write.v1',
    'job_id', LJobId,
    'kind', 'library_discover'
  ]);
  try
    LEnq := FClient.PostJson('/api/studio/job', LReq);
  finally
    LReq.Free;
  end;
  if not JsonBool(AArgs, 'wait', True) then
    Exit(LEnq);
  try
    LIds := TStringList.Create;
    try
      LIds.Add(LEnq.Get('job_id', LJobId));
      LWait := WaitForJobsInternal(LIds, 'all', 120, 400, '');
      Result := LWait;
    finally
      LIds.Free;
    end;
  finally
    LEnq.Free;
  end;
end;

function TStudioMcpEngine.ToolLibraryImportFile(const AArgs: TJSONObject): TJSONObject;
begin
  Result := FClient.ImportLocalAudioFile(
    JsonStr(AArgs, 'local_path', ''),
    JsonStr(AArgs, 'title', ''),
    JsonStr(AArgs, 'collection', 'mcp-uploads'),
    JsonStr(AArgs, 'artist', ''),
    JsonStr(AArgs, 'tags', ''),
    JsonStr(AArgs, 'license', ''),
    JsonStr(AArgs, 'notes', ''));
end;

function TStudioMcpEngine.ToolLibraryImportUrl(const AArgs: TJSONObject): TJSONObject;
begin
  Result := FClient.ImportAudioFromUrl(
    JsonStr(AArgs, 'url', ''),
    JsonStr(AArgs, 'title', ''),
    JsonStr(AArgs, 'collection', 'mcp-downloads'),
    JsonStr(AArgs, 'artist', ''),
    JsonStr(AArgs, 'tags', ''),
    JsonStr(AArgs, 'license', ''),
    JsonStr(AArgs, 'notes', ''),
    JsonInt(AArgs, 'max_size_mb', 64));
end;

function TStudioMcpEngine.ToolLibraryWaveform(const AArgs: TJSONObject): TJSONObject;
var
  LEntry: TJSONObject;
  LRev, LSr, LBins: Integer;
  LFrames, LStartF, LEndF: Int64;
  LStartSec, LEndSec: Double;
begin
  LEntry := FindLibraryEntry(JsonStr(AArgs, 'entry_id', ''), LRev);
  try
    LSr := Max(1, LEntry.Get('sample_rate', 48000));
    LFrames := LEntry.Get('frame_count', Int64(0));
    LStartSec := Max(0.0, JsonNum(AArgs, 'start_sec', 0.0));
    LEndSec := JsonNum(AArgs, 'end_sec', Double(LFrames) / Double(LSr));
    LStartF := Max(Int64(0), Min(LFrames - 1, Round(LStartSec * LSr)));
    LEndF := Max(LStartF + 1, Min(LFrames, Round(LEndSec * LSr)));
    LBins := Max(8, Min(256, JsonInt(AArgs, 'bins', 64)));
    Result := FClient.GetJson('/api/studio/library-waveform?revision=' + IntToStr(LRev) +
      '&entry=' + UrlEncodeParam(LEntry.Get('entry_id', '')) +
      '&snapshot=' + UrlEncodeParam(LEntry.Get('snapshot_sha256', '')) +
      '&start=' + IntToStr(LStartF) +
      '&end=' + IntToStr(LEndF) +
      '&bins=' + IntToStr(LBins));
  finally
    LEntry.Free;
  end;
end;

function TStudioMcpEngine.ToolLibraryDelete(const AArgs: TJSONObject): TJSONObject;
var
  LReq: TJSONObject;
begin
  Need(JsonBool(AArgs, 'confirm', False), 'Deletion requires confirm=true');
  LReq := TJSONObject.Create(['entry_id', JsonStr(AArgs, 'entry_id', '')]);
  try
    Result := FClient.PostJson('/api/studio/library-delete', LReq);
  finally
    LReq.Free;
  end;
end;

function TStudioMcpEngine.ToolClipXRay(const AArgs: TJSONObject): TJSONObject;
var
  LEntry, LReq, LRaw: TJSONObject;
  LRev, LSr: Integer;
  LFrames, LStartF, LEndF: Int64;
  LStartSec, LEndSec, LProbeBpm: Double;
  LDetail: String;
begin
  LEntry := FindLibraryEntry(JsonStr(AArgs, 'entry_id', ''), LRev);
  try
    LSr := Max(1, LEntry.Get('sample_rate', 48000));
    LFrames := LEntry.Get('frame_count', Int64(0));
    LStartSec := Max(0.0, JsonNum(AArgs, 'start_sec', 0.0));
    LEndSec := JsonNum(AArgs, 'end_sec', LStartSec + 30.0);
    LStartF := Max(Int64(0), Min(LFrames - 1, Round(LStartSec * LSr)));
    LEndF := Max(LStartF + LSr, Min(LFrames, Round(LEndSec * LSr)));
    if (LEndF - LStartF) > Int64(LSr) * 120 then
      LEndF := LStartF + Int64(LSr) * 120;
    LReq := TJSONObject.Create;
    try
      LReq.Add('revision', LRev);
      LReq.Add('entry', LEntry.Get('entry_id', ''));
      LReq.Add('snapshot', LEntry.Get('snapshot_sha256', ''));
      LReq.Add('start_frame', LStartF);
      LReq.Add('end_frame', LEndF);
      LReq.Add('waveform_bins', 64);
      LReq.Add('include_hpss_audio', False);
      LProbeBpm := JsonNum(AArgs, 'probe_bpm', 0.0);
      if (LProbeBpm >= 40.0) and (LProbeBpm <= 240.0) then
        LReq.Add('forced_tempo_bpm', Round(LProbeBpm));
      LRaw := FClient.PostJson('/api/studio/clip-xray', LReq);
    finally
      LReq.Free;
    end;
    LDetail := LowerCase(Trim(JsonStr(AArgs, 'detail', 'compact')));
    if LDetail = 'full' then
      Result := LRaw
    else
    begin
      try
        Result := ProjectCompactClipXRay(LRaw);
      finally
        LRaw.Free;
      end;
    end;
  finally
    LEntry.Free;
  end;
end;

{ ==== 3. SAVED CLIPS ==== }

function TStudioMcpEngine.ToolClipsList(const AArgs: TJSONObject): TJSONObject;
var
  LAll, LC, LRec, LRow: TJSONObject;
  LArr, LOut, LCls: TJSONArray;
  LSrcFilter, LTagFilter, LSearch: String;
  LLimit, LOffset, I, J, LTotal, LSr: Integer;
  LHasTag: Boolean;
begin
  LSrcFilter := Trim(JsonStr(AArgs, 'source_id', ''));
  LTagFilter := Trim(JsonStr(AArgs, 'tag', ''));
  LSearch := Trim(JsonStr(AArgs, 'search', ''));
  LLimit := Max(1, Min(200, JsonInt(AArgs, 'limit', 30)));
  LOffset := Max(0, JsonInt(AArgs, 'offset', 0));
  LAll := FClient.GetJson('/api/studio/saved-clips');
  try
    LOut := TJSONArray.Create;
    LTotal := 0;
    if (LAll.Find('clips') <> nil) and (LAll.Find('clips').JSONType = jtArray) then
    begin
      LArr := LAll.Arrays['clips'];
      for I := 0 to LArr.Count - 1 do
      begin
        if LArr[I].JSONType <> jtObject then Continue;
        LC := LArr.Objects[I];
        LRec := nil;
        if (LC.Find('recipe') <> nil) and (LC.Find('recipe').JSONType = jtObject) then
          LRec := LC.Objects['recipe'];
        if (LSrcFilter <> '') and ((LRec = nil) or (LRec.Get('parent_id', '') <> LSrcFilter)) then
          Continue;
        if LTagFilter <> '' then
        begin
          LHasTag := False;
          if (LC.Find('classifications') <> nil) and (LC.Find('classifications').JSONType = jtArray) then
          begin
            LCls := LC.Arrays['classifications'];
            for J := 0 to LCls.Count - 1 do
              if SameText(LCls.Strings[J], LTagFilter) then begin LHasTag := True; Break; end;
          end;
          if not LHasTag then Continue;
        end;
        if (LSearch <> '') and (not ContainsCI(LC.Get('label', '') + ' ' + LC.Get('clip_id', ''), LSearch)) then
          Continue;
        Inc(LTotal);
        if (LTotal - 1 >= LOffset) and (LOut.Count < LLimit) then
        begin
          LRow := TJSONObject.Create;
          LRow.Add('clip_id', LC.Get('clip_id', ''));
          if LC.Get('label', '') <> '' then LRow.Add('label', LC.Get('label', ''));
          if LRec <> nil then
          begin
            LSr := Max(1, LRec.Get('sample_rate', 48000));
            LRow.Add('parent_id', LRec.Get('parent_id', ''));
            LRow.Add('start_sec', Round((Double(LRec.Get('start_frame', Int64(0))) / Double(LSr)) * 10.0) / 10.0);
            LRow.Add('end_sec', Round((Double(LRec.Get('end_frame', Int64(0))) / Double(LSr)) * 10.0) / 10.0);
          end;
          if LC.Find('classifications') <> nil then
            LRow.Add('tags', LC.Find('classifications').Clone);
          LOut.Add(LRow);
        end;
      end;
    end;
    Result := TJSONObject.Create;
    Result.Add('total', LTotal);
    Result.Add('offset', LOffset);
    Result.Add('limit', LLimit);
    Result.Add('clips', LOut);
  finally
    LAll.Free;
  end;
end;

function TStudioMcpEngine.ToolClipSave(const AArgs: TJSONObject): TJSONObject;
var
  LEntry, LReq: TJSONObject;
  LRev, LSr: Integer;
  LFrames, LStartF, LEndF: Int64;
  LTitle: String;
begin
  LEntry := FindLibraryEntry(JsonStr(AArgs, 'entry_id', ''), LRev);
  try
    LSr := Max(1, LEntry.Get('sample_rate', 48000));
    LFrames := LEntry.Get('frame_count', Int64(0));
    LStartF := Max(Int64(0), Min(LFrames - 1, Round(JsonNum(AArgs, 'start_sec', 0.0) * LSr)));
    LEndF := Max(LStartF + 1, Min(LFrames, Round(JsonNum(AArgs, 'end_sec', 30.0) * LSr)));
    LTitle := LEntry.Get('title', '');
    if LTitle = '' then LTitle := LEntry.Get('original_name', 'recording');
    LReq := TJSONObject.Create;
    try
      LReq.Add('kind', 'library');
      LReq.Add('id', LEntry.Get('entry_id', ''));
      LReq.Add('snapshot_sha256', LEntry.Get('snapshot_sha256', ''));
      LReq.Add('discovery_revision', LRev);
      LReq.Add('title', LTitle);
      LReq.Add('sample_rate', LSr);
      LReq.Add('frame_count', LFrames);
      LReq.Add('start_frame', LStartF);
      LReq.Add('end_frame', LEndF);
      LReq.Add('label', JsonStr(AArgs, 'label', ''));
      LReq.Add('classifications', SplitTags(JsonStr(AArgs, 'tags', '')));
      Result := FClient.PostJson('/api/studio/clip-save', LReq);
    finally
      LReq.Free;
    end;
  finally
    LEntry.Free;
  end;
end;

function TStudioMcpEngine.ToolClipDelete(const AArgs: TJSONObject): TJSONObject;
var
  LIds: TJSONData;
  LReq: TJSONObject;
begin
  LIds := AArgs.Find('clip_ids');
  Need((LIds <> nil) and (LIds.JSONType = jtArray), 'clip_ids array is required');
  LReq := TJSONObject.Create;
  try
    LReq.Add('clip_ids', LIds.Clone);
    Result := FClient.PostJson('/api/studio/clip-delete', LReq);
  finally
    LReq.Free;
  end;
end;

{ ==== 4. SAVED STYLES & BULK LEARNING ==== }

function TStudioMcpEngine.ToolStylesList(const AArgs: TJSONObject): TJSONObject;
var
  LAll, LS, LRow: TJSONObject;
  LArr, LOut: TJSONArray;
  LSearch: String;
  LLimit, I: Integer;
begin
  LSearch := Trim(JsonStr(AArgs, 'search', ''));
  LLimit := Max(1, Min(128, JsonInt(AArgs, 'limit', 50)));
  LAll := FClient.GetJson('/api/studio/styles');
  try
    LOut := TJSONArray.Create;
    if (LAll.Find('styles') <> nil) and (LAll.Find('styles').JSONType = jtArray) then
    begin
      LArr := LAll.Arrays['styles'];
      for I := 0 to LArr.Count - 1 do
      begin
        if LArr[I].JSONType <> jtObject then Continue;
        LS := LArr.Objects[I];
        if (LSearch <> '') and (not ContainsCI(LS.Get('name', '') + ' ' + LS.Get('id', ''), LSearch)) then Continue;
        if LOut.Count >= LLimit then Break;
        LRow := TJSONObject.Create;
        LRow.Add('id', LS.Get('id', ''));
        LRow.Add('name', LS.Get('name', ''));
        LRow.Add('source_count', LS.Get('source_count', 0));
        LRow.Add('learned_bar_count', LS.Get('learned_bar_count', 0));
        LRow.Add('mined_motif_count', LS.Get('mined_motif_count', 0));
        LRow.Add('preferred_duration_sec', Round((Double(LS.Get('preferred_duration_ms', Int64(0))) / 1000.0) * 10.0) / 10.0);
        LRow.Add('has_form', LS.Get('has_form', False));
        LRow.Add('source_job_id', LS.Get('source_job_id', ''));
        LRow.Add('adaptive_timbre_pct', LS.Get('adaptive_timbre_pct', 0));
        LOut.Add(LRow);
      end;
    end;
    Result := TJSONObject.Create;
    Result.Add('count', LOut.Count);
    Result.Add('styles', LOut);
  finally
    LAll.Free;
  end;
end;

function TStudioMcpEngine.ToolStyleSave(const AArgs: TJSONObject): TJSONObject;
var
  LReq: TJSONObject;
begin
  LReq := TJSONObject.Create([
    'format', 'pythian.studio.style.write.v1',
    'job_id', JsonStr(AArgs, 'job_id', ''),
    'name', JsonStr(AArgs, 'name', '')
  ]);
  try
    Result := FClient.PostJson('/api/studio/style', LReq);
  finally
    LReq.Free;
  end;
end;

function TStudioMcpEngine.ToolStyleRename(const AArgs: TJSONObject): TJSONObject;
var
  LReq: TJSONObject;
begin
  LReq := TJSONObject.Create([
    'style_id', JsonStr(AArgs, 'style_id', ''),
    'name', JsonStr(AArgs, 'name', '')
  ]);
  try
    Result := FClient.PostJson('/api/studio/style-rename', LReq);
  finally
    LReq.Free;
  end;
end;

function TStudioMcpEngine.ToolStyleDelete(const AArgs: TJSONObject): TJSONObject;
var
  LReq: TJSONObject;
begin
  Need(JsonBool(AArgs, 'confirm', False), 'Style deletion requires confirm=true');
  LReq := TJSONObject.Create(['style_id', JsonStr(AArgs, 'style_id', '')]);
  try
    Result := FClient.PostJson('/api/studio/style-delete', LReq);
  finally
    LReq.Free;
  end;
end;

function TStudioMcpEngine.BuildLearnPlaylistItem(const ASpec: TJSONObject;
  const ADiscRev: Integer; const ADiscEntries, ASavedClips: TJSONArray;
  out AFirstTags: String): TJSONObject;
var
  LEntryId, LClipId, LSnap, LTitle, LTagsStr: String;
  I, LSr, LRev, LInfl: Integer;
  LFrames, LStartF, LEndF: Int64;
  LWhole: Boolean;
  LEntry, LClip, LRec, LClipItem: TJSONObject;
  LClipsArr, LCls: TJSONArray;
begin
  AFirstTags := '';
  LEntryId := Trim(JsonStr(ASpec, 'entry_id', ''));
  LClipId := Trim(JsonStr(ASpec, 'clip_id', ''));
  LTagsStr := Trim(JsonStr(ASpec, 'tags', ''));
  LInfl := Max(1, Min(16, JsonInt(ASpec, 'influence', 4)));
  LWhole := JsonBool(ASpec, 'whole_track', False);
  LRev := ADiscRev;
  LStartF := 0;
  LEndF := 0;
  LSr := 48000;
  LFrames := 0;
  LSnap := '';
  LTitle := '';

  if LClipId <> '' then
  begin
    LClip := nil;
    for I := 0 to ASavedClips.Count - 1 do
      if (ASavedClips[I].JSONType = jtObject) and (ASavedClips.Objects[I].Get('clip_id', '') = LClipId) then
      begin
        LClip := ASavedClips.Objects[I];
        Break;
      end;
    Need(LClip <> nil, 'Saved clip not found: ' + LClipId);
    LRec := LClip.Objects['recipe'];
    LEntryId := LRec.Get('parent_id', '');
    LSnap := LRec.Get('parent_snapshot_sha256', '');
    LRev := LRec.Get('discovery_revision', ADiscRev);
    LSr := LRec.Get('sample_rate', 48000);
    LFrames := LRec.Get('parent_frame_count', Int64(0));
    LStartF := LRec.Get('start_frame', Int64(0));
    LEndF := LRec.Get('end_frame', Int64(0));
    LTitle := LClip.Get('label', LClipId);
    LWhole := False;
    if (LTagsStr = '') and (LClip.Find('classifications') <> nil) and (LClip.Find('classifications').JSONType = jtArray) then
    begin
      for I := 0 to LClip.Arrays['classifications'].Count - 1 do
      begin
        if LTagsStr <> '' then LTagsStr := LTagsStr + ', ';
        LTagsStr := LTagsStr + LClip.Arrays['classifications'].Strings[I];
      end;
    end;
  end
  else
  begin
    Need(LEntryId <> '', 'Each learn item needs entry_id or clip_id');
    LEntry := nil;
    for I := 0 to ADiscEntries.Count - 1 do
      if (ADiscEntries[I].JSONType = jtObject) and (ADiscEntries.Objects[I].Get('entry_id', '') = LEntryId) then
      begin
        LEntry := ADiscEntries.Objects[I];
        Break;
      end;
    Need(LEntry <> nil, 'Library entry not found: ' + LEntryId);
    LSnap := LEntry.Get('snapshot_sha256', '');
    LSr := Max(1, LEntry.Get('sample_rate', 48000));
    LFrames := LEntry.Get('frame_count', Int64(0));
    LTitle := LEntry.Get('title', LEntry.Get('original_name', LEntryId));
    if LTagsStr = '' then LTagsStr := LEntry.Get('tags', LEntry.Get('collection_name', ''));
    if (not LWhole) and ((ASpec.Find('start_sec') <> nil) or (ASpec.Find('end_sec') <> nil)) then
    begin
      LStartF := Max(Int64(0), Min(LFrames - 1, Round(JsonNum(ASpec, 'start_sec', 0.0) * LSr)));
      LEndF := Max(LStartF + LSr, Min(LFrames, Round(JsonNum(ASpec, 'end_sec', Double(LStartF) / LSr + 45.0) * LSr)));
    end
    else
      LWhole := True;
  end;

  AFirstTags := LTagsStr;
  LCls := SplitTags(LTagsStr);
  Result := TJSONObject.Create;
  Result.Add('kind', 'library');
  Result.Add('id', LEntryId);
  Result.Add('snapshot_sha256', LSnap);
  Result.Add('discovery_revision', LRev);
  Result.Add('title', LTitle);
  Result.Add('sample_rate', LSr);
  Result.Add('frame_count', LFrames);
  Result.Add('influence', LInfl);
  if LWhole then Result.Add('extent', 'whole') else Result.Add('extent', 'clips');
  if LCls.Count > 0 then Result.Add('classifications', LCls) else LCls.Free;
  LClipsArr := TJSONArray.Create;
  if not LWhole then
  begin
    LClipItem := TJSONObject.Create;
    LClipItem.Add('start_frame', LStartF);
    LClipItem.Add('end_frame', LEndF);
    LClipItem.Add('included', True);
    LClipItem.Add('classifications', SplitTags(LTagsStr));
    LClipsArr.Add(LClipItem);
  end;
  Result.Add('clips', LClipsArr);
end;

function TStudioMcpEngine.SubmitPlaylistLearnJob(const APlaylist: TJSONObject;
  const AStyleIntent: String; const AArgs: TJSONObject;
  const AOperationName: String): TJSONObject;
var
  LProj, LWrite, LInst, LMg, LEnq, LWait, LSummary: TJSONObject;
  LInsts, LLevels, LSeeds: TJSONArray;
  LJobId, LAutoStyle, LBaseStyle, LPerc, LPhysQual, LAlbumId: String;
  LDurSec, LSeed, LEvo, LAdapt, LBaseW, I: Integer;
  LPhysOn, LWaitFlag, LWaitRev: Boolean;
  LIds: TStringList;
begin
  LProj := CreateSessionProject(IfThen(AStyleIntent <> '', AStyleIntent + ' learn', 'MCP Learn'),
    AStyleIntent, APlaylist);
  try
    LJobId := NextId('music');
    LDurSec := Max(8, Min(86400, JsonInt(AArgs, 'duration_seconds', 32)));
    LSeed := JsonInt(AArgs, 'seed', 0);
    if LSeed <= 0 then LSeed := RandomSeed;
    LEvo := Max(0, Min(10, JsonInt(AArgs, 'evolution_steps', 0)));
    LAdapt := Max(0, Min(100, JsonInt(AArgs, 'adaptive_timbre_pct', 0)));
    LPerc := LowerCase(Trim(JsonStr(AArgs, 'percussion_kit', 'auto')));
    LPhysOn := JsonBool(AArgs, 'physical_strings', True);
    LPhysQual := LowerCase(Trim(JsonStr(AArgs, 'physical_quality', 'studio')));
    LAutoStyle := Trim(JsonStr(AArgs, 'auto_save_style_name', ''));
    LBaseStyle := Trim(JsonStr(AArgs, 'base_style_id', ''));
    LBaseW := Max(10, Min(90, JsonInt(AArgs, 'base_style_weight', 50)));
    LAlbumId := Trim(JsonStr(AArgs, 'album_id', ''));

    LInsts := TJSONArray.Create;
    if (AArgs.Find('instruments') <> nil) and (AArgs.Find('instruments').JSONType = jtArray) and
       (AArgs.Arrays['instruments'].Count = 3) then
    begin
      for I := 0 to 2 do LInsts.Add(AArgs.Arrays['instruments'].Strings[I]);
    end
    else
    begin
      LInsts.Add('auto'); LInsts.Add('auto'); LInsts.Add('auto');
    end;
    LLevels := TJSONArray.Create([76, 74, 58, 64, 54, 42]);
    LInst := TJSONObject.Create;
    LInst.Add('tempo_bpm', 116);
    LInst.Add('tonic', 0);
    LInst.Add('cells', 16);
    LInst.Add('instruments', LInsts);
    LInst.Add('levels', LLevels);

    LMg := TJSONObject.Create;
    if LEvo > 0 then LMg.Add('evolution_steps', LEvo);
    if (LPerc <> '') and (LPerc <> 'auto') then LMg.Add('percussion_kit', LPerc);
    if LAdapt > 0 then
    begin
      LMg.Add('adaptive_timbre_enabled', True);
      LMg.Add('adaptive_timbre_pct', LAdapt);
    end;
    if not LPhysOn then
      LMg.Add('physical_strings', False)
    else if (LPhysQual = 'draft') or (LPhysQual = 'luthiery') then
    begin
      LMg.Add('physical_strings', True);
      LMg.Add('physical_quality', LPhysQual);
    end;
    if LMg.Count > 0 then LInst.Add('multi_graph', LMg) else LMg.Free;

    LSeeds := TJSONArray.Create([LSeed]);
    LWrite := TJSONObject.Create;
    try
      LWrite.Add('format', 'pythian.studio.job.write.v1');
      LWrite.Add('job_id', LJobId);
      LWrite.Add('kind', 'instrumental_generate');
      LWrite.Add('project_id', LProj.Get('project_id', ''));
      LWrite.Add('project_revision', LProj.Get('revision', 1));
      LWrite.Add('project_snapshot_sha256', LProj.Get('snapshot_sha256', ''));
      LWrite.Add('duration_ms', Int64(LDurSec) * 1000);
      LWrite.Add('seeds', LSeeds);
      LWrite.Add('instrumental', LInst);
      if LAutoStyle <> '' then LWrite.Add('auto_save_style_name', LAutoStyle);
      if LBaseStyle <> '' then
      begin
        LWrite.Add('base_style_id', LBaseStyle);
        LWrite.Add('base_style_weight', LBaseW);
        LWrite.Add('base_style_sound', JsonBool(AArgs, 'base_style_sound', True));
      end;
      LEnq := FClient.PostJson('/api/studio/job', LWrite);
    finally
      LWrite.Free;
    end;
  finally
    LProj.Free;
  end;

  LWaitFlag := JsonBool(AArgs, 'wait', True);
  LWaitRev := JsonBool(AArgs, 'wait_for_review', False);
  LJobId := LEnq.Get('job_id', LJobId);

  if LWaitFlag then
  begin
    LIds := TStringList.Create;
    try
      LIds.Add(LJobId);
      LWait := WaitForJobsInternal(LIds, 'all', 1200, 1000, LAlbumId);
    finally
      LIds.Free;
      LEnq.Free;
    end;
    LWait.Add('job_id', LJobId);
    if LAutoStyle <> '' then LWait.Add('auto_save_style_name', LAutoStyle);
    LSummary := TJSONObject.Create([
      'job_id', LJobId, 'operation', AOperationName,
      'duration_seconds', LDurSec, 'auto_save_style_name', LAutoStyle
    ]);
    Result := MaybeGateOutputForCollab(AOperationName,
      'Learn ' + IfThen(LAutoStyle <> '', '"' + LAutoStyle + '"', LJobId),
      LSummary, LWait, LWaitRev);
  end
  else
  begin
    LSummary := TJSONObject.Create(['job_id', LJobId, 'operation', AOperationName, 'queued', True]);
    Result := MaybeGateOutputForCollab(AOperationName, 'Queued ' + AOperationName + ' ' + LJobId,
      LSummary, LEnq, LWaitRev);
  end;
end;

function TStudioMcpEngine.ToolLearnClip(const AArgs: TJSONObject): TJSONObject;
var
  LDisc, LClips, LItem, LPlaylist: TJSONObject;
  LItemsArr: TJSONArray;
  LTags: String;
begin
  LDisc := FClient.GetJson('/api/studio/library-discovery');
  LClips := FClient.GetJson('/api/studio/saved-clips');
  try
    LItem := BuildLearnPlaylistItem(AArgs, LDisc.Get('revision', 0),
      LDisc.Arrays['entries'], LClips.Arrays['clips'], LTags);
    LItemsArr := TJSONArray.Create;
    LItemsArr.Add(LItem);
    LPlaylist := TJSONObject.Create([
      'format', 'pythian.studio.playlist.v1',
      'items', LItemsArr
    ]);
    try
      Result := SubmitPlaylistLearnJob(LPlaylist, LTags, AArgs, 'learn_clip');
    finally
      LPlaylist.Free;
    end;
  finally
    LClips.Free;
    LDisc.Free;
  end;
end;

function TStudioMcpEngine.ToolLearnBulkStyle(const AArgs: TJSONObject): TJSONObject;
var
  LDisc, LClips, LPlaylist, LItem: TJSONObject;
  LInItems, LOutItems: TJSONArray;
  I: Integer;
  LTags, LFirstTags, LFilterLbl: String;
begin
  Need((AArgs.Find('items') <> nil) and (AArgs.Find('items').JSONType = jtArray) and
    (AArgs.Arrays['items'].Count > 0), 'items array with at least one source/clip is required');
  LInItems := AArgs.Arrays['items'];
  LDisc := FClient.GetJson('/api/studio/library-discovery');
  LClips := FClient.GetJson('/api/studio/saved-clips');
  try
    LOutItems := TJSONArray.Create;
    LFirstTags := '';
    for I := 0 to LInItems.Count - 1 do
    begin
      Need(LInItems[I].JSONType = jtObject, 'Each bulk learn item must be an object');
      LItem := BuildLearnPlaylistItem(LInItems.Objects[I], LDisc.Get('revision', 0),
        LDisc.Arrays['entries'], LClips.Arrays['clips'], LTags);
      if LFirstTags = '' then LFirstTags := LTags;
      LOutItems.Add(LItem);
    end;
    LPlaylist := TJSONObject.Create([
      'format', 'pythian.studio.playlist.v1',
      'items', LOutItems
    ]);
    LFilterLbl := Trim(JsonStr(AArgs, 'filter_label', ''));
    if LFilterLbl <> '' then LPlaylist.Add('learning_label', LFilterLbl);
    try
      Result := SubmitPlaylistLearnJob(LPlaylist, LFirstTags, AArgs, 'bulk_style');
    finally
      LPlaylist.Free;
    end;
  finally
    LClips.Free;
    LDisc.Free;
  end;
end;

{ ==== 5. GENERATION, BATCH PRODUCTION, PEDALBOARDS & MULTI-GRAPH ==== }

function TStudioMcpEngine.SubmitStyleGenOne(const AStyleId: String;
  const ABlendObj: TJSONObject; const ADurSec, ASeed: Integer;
  const AArgs: TJSONObject): TJSONObject;
var
  LProj, LWrite, LMg: TJSONObject;
  LJobId, LOrch, LAux, LPhysQual: String;
  LEvo, LAdapt: Integer;
  LPhysOn: Boolean;
begin
  LProj := CreateSessionProject('MCP Style Generation', '');
  try
    LJobId := NextId('music');
    LEvo := Max(0, Min(10, JsonInt(AArgs, 'evolution_steps', 0)));
    LOrch := LowerCase(Trim(JsonStr(AArgs, 'orchestration_mode', 'auto')));
    LAux := LowerCase(Trim(JsonStr(AArgs, 'aux_percussion', 'auto')));
    LAdapt := Max(0, Min(100, JsonInt(AArgs, 'adaptive_timbre_pct', 0)));
    LPhysOn := JsonBool(AArgs, 'physical_strings', True);
    LPhysQual := LowerCase(Trim(JsonStr(AArgs, 'physical_quality', 'studio')));

    LWrite := TJSONObject.Create;
    try
      LWrite.Add('format', 'pythian.studio.job.write.v1');
      LWrite.Add('job_id', LJobId);
      LWrite.Add('kind', 'instrumental_style');
      LWrite.Add('project_id', LProj.Get('project_id', ''));
      LWrite.Add('project_revision', LProj.Get('revision', 1));
      LWrite.Add('project_snapshot_sha256', LProj.Get('snapshot_sha256', ''));
      LWrite.Add('style_id', AStyleId);
      if ABlendObj <> nil then
        LWrite.Add('style_blend', ABlendObj.Clone);
      LWrite.Add('duration_ms', Int64(Max(8, Min(86400, ADurSec))) * 1000);
      LWrite.Add('seeds', TJSONArray.Create([ASeed]));

      LMg := TJSONObject.Create;
      if LEvo > 0 then LMg.Add('evolution_steps', LEvo);
      if (LOrch <> '') and (LOrch <> 'auto') then LMg.Add('orchestration_mode', LOrch);
      if (LAux <> '') and (LAux <> 'auto') then LMg.Add('aux_percussion', LAux);
      if LAdapt > 0 then
      begin
        LMg.Add('adaptive_timbre_enabled', True);
        LMg.Add('adaptive_timbre_pct', LAdapt);
      end;
      if not LPhysOn then
        LMg.Add('physical_strings', False)
      else if (LPhysQual = 'draft') or (LPhysQual = 'luthiery') then
      begin
        LMg.Add('physical_strings', True);
        LMg.Add('physical_quality', LPhysQual);
      end;
      if LMg.Count > 0 then LWrite.Add('multi_graph', LMg) else LMg.Free;

      Result := FClient.PostJson('/api/studio/job', LWrite);
    finally
      LWrite.Free;
    end;
  finally
    LProj.Free;
  end;
end;

function TStudioMcpEngine.ToolGenerateFromStyle(const AArgs: TJSONObject): TJSONObject;
var
  LStyleId, LAlbumId, LJobId: String;
  LDurSec, LSeed: Integer;
  LEnq, LWait, LSummary: TJSONObject;
  LIds: TStringList;
begin
  LStyleId := Trim(JsonStr(AArgs, 'style_id', ''));
  Need(LStyleId <> '', 'style_id is required');
  LDurSec := Max(8, Min(86400, JsonInt(AArgs, 'duration_seconds', 60)));
  LSeed := JsonInt(AArgs, 'seed', 0);
  if LSeed <= 0 then LSeed := RandomSeed;
  LAlbumId := Trim(JsonStr(AArgs, 'album_id', ''));
  LEnq := SubmitStyleGenOne(LStyleId, nil, LDurSec, LSeed, AArgs);
  LJobId := LEnq.Get('job_id', '');

  if JsonBool(AArgs, 'wait', True) then
  begin
    LIds := TStringList.Create;
    try
      LIds.Add(LJobId);
      LWait := WaitForJobsInternal(LIds, 'all', Max(300, LDurSec * 3), 1000, LAlbumId);
    finally
      LIds.Free;
      LEnq.Free;
    end;
    LWait.Add('job_id', LJobId);
    LWait.Add('seed', LSeed);
    LSummary := TJSONObject.Create(['job_id', LJobId, 'style_id', LStyleId, 'duration_seconds', LDurSec, 'seed', LSeed]);
    Result := MaybeGateOutputForCollab('generate', 'Generate ' + LJobId + ' (' + IntToStr(LDurSec) + 's)',
      LSummary, LWait, JsonBool(AArgs, 'wait_for_review', False));
  end
  else
  begin
    LSummary := TJSONObject.Create(['job_id', LJobId, 'style_id', LStyleId, 'queued', True]);
    Result := MaybeGateOutputForCollab('generate', 'Queued generate ' + LJobId,
      LSummary, LEnq, JsonBool(AArgs, 'wait_for_review', False));
  end;
end;

function TStudioMcpEngine.ToolBlendStyles(const AArgs: TJSONObject): TJSONObject;
var
  LLeftId, LRightId, LAlbumId, LJobId: String;
  LMix, LRightW, LLeftW, LSoundP, LDurSec, LSeed, I: Integer;
  LBlend, LEnq, LWait, LSummary: TJSONObject;
  LProvs, LParts: TJSONArray;
  LIds: TStringList;
begin
  LLeftId := Trim(JsonStr(AArgs, 'left_style_id', ''));
  LRightId := Trim(JsonStr(AArgs, 'right_style_id', ''));
  Need((LLeftId <> '') and (LRightId <> ''), 'left_style_id and right_style_id are required');
  LMix := Max(10, Min(90, JsonInt(AArgs, 'mix_percent', 50)));
  LSoundP := Max(0, Min(1, JsonInt(AArgs, 'sound_parent', 0)));
  LDurSec := Max(8, Min(86400, JsonInt(AArgs, 'duration_seconds', 60)));
  LSeed := JsonInt(AArgs, 'seed', 0);
  if LSeed <= 0 then LSeed := RandomSeed;
  LAlbumId := Trim(JsonStr(AArgs, 'album_id', ''));

  LRightW := Max(1, Round(LMix / 10.0));
  LLeftW := Max(1, 10 - LRightW);
  LProvs := TJSONArray.Create;
  for I := 0 to 8 do
    LProvs.Add(TJSONObject.Create(['left_weight', LLeftW, 'right_weight', LRightW, 'control_parent', LSoundP]));
  LParts := TJSONArray.Create;
  for I := 0 to 5 do
    LParts.Add(TJSONObject.Create(['instrument_parent', LSoundP, 'effects_parent', LSoundP, 'expression_parent', LSoundP]));

  LBlend := TJSONObject.Create([
    'format', 'pythian.studio.blend.v1',
    'right_style_id', LRightId,
    'base_parent', LSoundP,
    'master_parent', LSoundP,
    'form_parent', LSoundP,
    'context', 0,
    'union_pitch_ranges', True,
    'providers', LProvs,
    'parts', LParts
  ]);
  try
    LEnq := SubmitStyleGenOne(LLeftId, LBlend, LDurSec, LSeed, AArgs);
  finally
    LBlend.Free;
  end;
  LJobId := LEnq.Get('job_id', '');

  if JsonBool(AArgs, 'wait', True) then
  begin
    LIds := TStringList.Create;
    try
      LIds.Add(LJobId);
      LWait := WaitForJobsInternal(LIds, 'all', Max(300, LDurSec * 3), 1000, LAlbumId);
    finally
      LIds.Free;
      LEnq.Free;
    end;
    LWait.Add('job_id', LJobId);
    LSummary := TJSONObject.Create(['job_id', LJobId, 'left_style_id', LLeftId, 'right_style_id', LRightId, 'mix_percent', LMix]);
    Result := MaybeGateOutputForCollab('generate', 'Blend styles -> ' + LJobId,
      LSummary, LWait, JsonBool(AArgs, 'wait_for_review', False));
  end
  else
  begin
    LSummary := TJSONObject.Create(['job_id', LJobId, 'queued', True]);
    Result := MaybeGateOutputForCollab('generate', 'Queued style blend ' + LJobId,
      LSummary, LEnq, JsonBool(AArgs, 'wait_for_review', False));
  end;
end;

function TStudioMcpEngine.ToolBatchGenerate(const AArgs: TJSONObject): TJSONObject;
var
  LStyleId, LAlbumId, LJobId: String;
  LCount, LDurSec, LSeedStart, LSeedStep, LSeed, I: Integer;
  LEnq, LOut, LWait, LSummary: TJSONObject;
  LQueuedArr: TJSONArray;
  LIds: TStringList;
begin
  LStyleId := Trim(JsonStr(AArgs, 'style_id', ''));
  Need(LStyleId <> '', 'style_id is required');
  LCount := Max(1, Min(200, JsonInt(AArgs, 'count', 1)));
  LDurSec := Max(8, Min(86400, JsonInt(AArgs, 'duration_seconds', 60)));
  LSeedStart := JsonInt(AArgs, 'seed_start', 0);
  if LSeedStart <= 0 then LSeedStart := RandomSeed;
  LSeedStep := Max(1, JsonInt(AArgs, 'seed_step', 17));
  LAlbumId := Trim(JsonStr(AArgs, 'album_id', ''));

  LIds := TStringList.Create;
  LQueuedArr := TJSONArray.Create;
  try
    for I := 0 to LCount - 1 do
    begin
      LSeed := LSeedStart + I * LSeedStep;
      LEnq := SubmitStyleGenOne(LStyleId, nil, LDurSec, LSeed, AArgs);
      try
        LJobId := LEnq.Get('job_id', '');
        LIds.Add(LJobId);
        LQueuedArr.Add(TJSONObject.Create(['job_id', LJobId, 'seed', LSeed]));
      finally
        LEnq.Free;
      end;
    end;

    if JsonBool(AArgs, 'wait', False) then
    begin
      LWait := WaitForJobsInternal(LIds, 'all', JsonInt(AArgs, 'wait_timeout_sec', 1800), 1500, LAlbumId);
      LWait.Add('style_id', LStyleId);
      LWait.Add('requested_count', LCount);
      LWait.Add('duration_seconds', LDurSec);
      LQueuedArr.Free;
      LOut := LWait;
    end
    else
    begin
      LOut := TJSONObject.Create;
      LOut.Add('style_id', LStyleId);
      LOut.Add('queued_count', LIds.Count);
      LOut.Add('duration_seconds', LDurSec);
      if LAlbumId <> '' then LOut.Add('album_id', LAlbumId);
      LOut.Add('job_ids', TJSONArray.Create);
      for I := 0 to LIds.Count - 1 do LOut.Arrays['job_ids'].Add(LIds[I]);
      LOut.Add('items', LQueuedArr);
      LOut.Add('hint', 'Call studio_wait_jobs(job_ids=..., auto_album_id=...) to wait natively without LLM polling turns.');
    end;
    LSummary := TJSONObject.Create(['style_id', LStyleId, 'count', LCount, 'duration_seconds', LDurSec, 'album_id', LAlbumId]);
    Result := MaybeGateOutputForCollab('batch',
      'Batch generate ' + IntToStr(LCount) + ' tracks (' + IntToStr(LDurSec) + 's)',
      LSummary, LOut, JsonBool(AArgs, 'wait_for_review', False));
  finally
    LIds.Free;
  end;
end;

function TStudioMcpEngine.SubmitReperformOne(const AParentId: String;
  const AVariant: TJSONObject; const AParentXRayCache: TJSONObject): TJSONObject;
var
  LXRay, LWrite, LRigObj: TJSONObject;
  LOwnsXRay, LAnyRig: Boolean;
  LJobId, LPhysQual, LPerc, LLabel: String;
  LInsts, LRigsOut: TJSONArray;
  LAdapt, I: Integer;
begin
  if AParentXRayCache <> nil then
  begin
    LXRay := AParentXRayCache;
    LOwnsXRay := False;
  end
  else
  begin
    LXRay := FClient.GetJson('/api/studio/job-xray?id=' + UrlEncodeParam(AParentId));
    LOwnsXRay := True;
  end;
  try
    Need(LXRay.Get('plan_sha256', '') <> '', 'Parent track has no replayable plan_sha256: ' + AParentId);
    LJobId := NextId('reperf');
    LWrite := TJSONObject.Create;
    try
      LWrite.Add('format', 'pythian.studio.job.write.v1');
      LWrite.Add('job_id', LJobId);
      LWrite.Add('kind', 'instrumental_reperform');
      LWrite.Add('project_id', LXRay.Get('project_id', ''));
      LWrite.Add('project_revision', LXRay.Get('project_revision', 1));
      LWrite.Add('project_snapshot_sha256', LXRay.Get('project_snapshot_sha256', ''));
      LWrite.Add('parent_job_id', AParentId);
      LWrite.Add('parent_plan_sha256', LXRay.Get('plan_sha256', ''));

      if (AVariant.Find('instruments') <> nil) and (AVariant.Find('instruments').JSONType = jtArray) and
         (AVariant.Arrays['instruments'].Count = 3) then
      begin
        LInsts := TJSONArray.Create;
        for I := 0 to 2 do LInsts.Add(AVariant.Arrays['instruments'].Strings[I]);
        LWrite.Add('instruments', LInsts);
      end;

      LPerc := LowerCase(Trim(JsonStr(AVariant, 'percussion_kit', '')));
      if (LPerc <> '') and (LPerc <> 'auto') then
        LWrite.Add('percussion_kit', LPerc);

      LPhysQual := LowerCase(Trim(JsonStr(AVariant, 'physical_quality', '')));
      if (LPhysQual = 'off') or ((AVariant.Find('physical_strings') <> nil) and (not JsonBool(AVariant, 'physical_strings', True))) then
        LWrite.Add('physical_strings', False)
      else if (AVariant.Find('physical_strings') <> nil) or (LPhysQual <> '') then
      begin
        LWrite.Add('physical_strings', True);
        if (LPhysQual = 'draft') or (LPhysQual = 'studio') or (LPhysQual = 'luthiery') then
          LWrite.Add('physical_quality', LPhysQual);
      end;

      if AVariant.Find('harmonic_clash_guard') <> nil then
        LWrite.Add('harmonic_clash_guard', JsonBool(AVariant, 'harmonic_clash_guard', True));

      if AVariant.Find('adaptive_timbre_pct') <> nil then
      begin
        LAdapt := Max(0, Min(100, JsonInt(AVariant, 'adaptive_timbre_pct', 0)));
        LWrite.Add('adaptive_timbre_enabled', LAdapt > 0);
        LWrite.Add('adaptive_timbre_pct', LAdapt);
      end;

      if AVariant.Find('enabled_parts') <> nil then
        LWrite.Add('enabled_parts', ParsePartsMask(AVariant.Find('enabled_parts'), True));

      if (AVariant.Find('tone_rigs') <> nil) and (AVariant.Find('tone_rigs').JSONType = jtArray) then
      begin
        LRigsOut := TJSONArray.Create;
        LAnyRig := False;
        for I := 0 to 2 do
        begin
          if I < AVariant.Arrays['tone_rigs'].Count then
            LRigObj := ResolveToneRigJson(AVariant.Arrays['tone_rigs'][I])
          else
            LRigObj := nil;
          if LRigObj <> nil then
          begin
            LAnyRig := True;
            LRigsOut.Add(LRigObj);
          end
          else
            LRigsOut.Add(EncodeToneRigJson(DefaultRoleToneRig));
        end;
        if LAnyRig then
          LWrite.Add('tone_rigs', LRigsOut)
        else
          LRigsOut.Free;
      end;

      LLabel := Copy(Trim(JsonStr(AVariant, 'variant_label', '')), 1, 80);
      if LLabel <> '' then
        LWrite.Add('variant_label', LLabel);

      { Guarantee at least one explicit change flag if caller sent an empty reperform }
      if (LWrite.Find('instruments') = nil) and (LWrite.Find('percussion_kit') = nil) and
         (LWrite.Find('physical_strings') = nil) and (LWrite.Find('harmonic_clash_guard') = nil) and
         (LWrite.Find('adaptive_timbre_enabled') = nil) and (LWrite.Find('enabled_parts') = nil) and
         (LWrite.Find('tone_rigs') = nil) then
        LWrite.Add('harmonic_clash_guard', True);

      Result := FClient.PostJson('/api/studio/job', LWrite);
    finally
      LWrite.Free;
    end;
  finally
    if LOwnsXRay then LXRay.Free;
  end;
end;

function TStudioMcpEngine.ToolReperform(const AArgs: TJSONObject): TJSONObject;
var
  LParentId, LAlbumId, LJobId, LLabel: String;
  LEnq, LWait, LSummary: TJSONObject;
  LIds: TStringList;
begin
  LParentId := Trim(JsonStr(AArgs, 'parent_job_id', ''));
  Need(LParentId <> '', 'parent_job_id is required');
  LAlbumId := Trim(JsonStr(AArgs, 'album_id', ''));
  LLabel := Trim(JsonStr(AArgs, 'variant_label', ''));
  LEnq := SubmitReperformOne(LParentId, AArgs, nil);
  LJobId := LEnq.Get('job_id', '');

  if JsonBool(AArgs, 'wait', True) then
  begin
    LIds := TStringList.Create;
    try
      LIds.Add(LJobId);
      LWait := WaitForJobsInternal(LIds, 'all', 900, 800, LAlbumId);
    finally
      LIds.Free;
      LEnq.Free;
    end;
    LWait.Add('job_id', LJobId);
    LWait.Add('parent_job_id', LParentId);
    LSummary := TJSONObject.Create(['job_id', LJobId, 'parent_job_id', LParentId, 'variant_label', LLabel]);
    Result := MaybeGateOutputForCollab('reperform',
      'Reperform ' + LParentId + IfThen(LLabel <> '', ' [' + LLabel + ']', ''),
      LSummary, LWait, JsonBool(AArgs, 'wait_for_review', False));
  end
  else
  begin
    LSummary := TJSONObject.Create(['job_id', LJobId, 'parent_job_id', LParentId, 'queued', True]);
    Result := MaybeGateOutputForCollab('reperform', 'Queued reperform ' + LJobId,
      LSummary, LEnq, JsonBool(AArgs, 'wait_for_review', False));
  end;
end;

function TStudioMcpEngine.ToolBatchReperform(const AArgs: TJSONObject): TJSONObject;
var
  LParents, LVariants, LQueuedArr: TJSONArray;
  LAlbumId, LParentId, LJobId: String;
  LXRay, LEnq, LOut, LWait, LSummary: TJSONObject;
  P, V, I: Integer;
  LIds: TStringList;
begin
  Need((AArgs.Find('parent_job_ids') <> nil) and (AArgs.Find('parent_job_ids').JSONType = jtArray) and
    (AArgs.Arrays['parent_job_ids'].Count > 0), 'parent_job_ids array is required');
  Need((AArgs.Find('variants') <> nil) and (AArgs.Find('variants').JSONType = jtArray) and
    (AArgs.Arrays['variants'].Count > 0), 'variants array (1..32) is required');
  LParents := AArgs.Arrays['parent_job_ids'];
  LVariants := AArgs.Arrays['variants'];
  Need(LVariants.Count <= 32, 'variants supports up to 32 rigs per batch call');
  Need(LParents.Count * LVariants.Count <= 512, 'Batch reperform capped at 512 total takes per call');
  LAlbumId := Trim(JsonStr(AArgs, 'album_id', ''));

  LIds := TStringList.Create;
  LQueuedArr := TJSONArray.Create;
  try
    for P := 0 to LParents.Count - 1 do
    begin
      LParentId := Trim(LParents.Strings[P]);
      LXRay := FClient.GetJson('/api/studio/job-xray?id=' + UrlEncodeParam(LParentId));
      try
        for V := 0 to LVariants.Count - 1 do
        begin
          Need(LVariants[V].JSONType = jtObject, 'Each variant must be an object');
          LEnq := SubmitReperformOne(LParentId, LVariants.Objects[V], LXRay);
          try
            LJobId := LEnq.Get('job_id', '');
            LIds.Add(LJobId);
            LQueuedArr.Add(TJSONObject.Create([
              'job_id', LJobId,
              'parent_job_id', LParentId,
              'variant_label', JsonStr(LVariants.Objects[V], 'variant_label', 'variant-' + IntToStr(V + 1))
            ]));
          finally
            LEnq.Free;
          end;
        end;
      finally
        LXRay.Free;
      end;
    end;

    if JsonBool(AArgs, 'wait', False) then
    begin
      LWait := WaitForJobsInternal(LIds, 'all', JsonInt(AArgs, 'wait_timeout_sec', 1800), 1500, LAlbumId);
      LWait.Add('parents_count', LParents.Count);
      LWait.Add('variants_per_parent', LVariants.Count);
      LQueuedArr.Free;
      LOut := LWait;
    end
    else
    begin
      LOut := TJSONObject.Create;
      LOut.Add('queued_count', LIds.Count);
      LOut.Add('parents_count', LParents.Count);
      LOut.Add('variants_per_parent', LVariants.Count);
      if LAlbumId <> '' then LOut.Add('album_id', LAlbumId);
      LOut.Add('job_ids', TJSONArray.Create);
      for I := 0 to LIds.Count - 1 do LOut.Arrays['job_ids'].Add(LIds[I]);
      LOut.Add('takes', LQueuedArr);
    end;
    LSummary := TJSONObject.Create(['parents', LParents.Count, 'variants', LVariants.Count, 'total_takes', LIds.Count]);
    Result := MaybeGateOutputForCollab('batch',
      'Batch pedalboard sweep (' + IntToStr(LIds.Count) + ' takes)',
      LSummary, LOut, JsonBool(AArgs, 'wait_for_review', False));
  finally
    LIds.Free;
  end;
end;

function TStudioMcpEngine.ToolTonePreview(const AArgs: TJSONObject): TJSONObject;
var
  LReq, LRigObj: TJSONObject;
begin
  LReq := TJSONObject.Create;
  try
    LReq.Add('job_id', JsonStr(AArgs, 'job_id', ''));
    LReq.Add('role', Max(0, Min(2, JsonInt(AArgs, 'role', 1))));
    LReq.Add('instrument_id', JsonStr(AArgs, 'instrument_id', 'fuzz-guitar'));
    LReq.Add('source_mode', JsonStr(AArgs, 'source_mode', IfThen(JsonStr(AArgs, 'job_id', '') <> '', 'song', 'riff')));
    LReq.Add('physical_strings', JsonBool(AArgs, 'physical_strings', True));
    LReq.Add('dry_bypass', JsonBool(AArgs, 'dry_bypass', False));
    LRigObj := ResolveToneRigJson(AArgs.Find('tone_rig'));
    if LRigObj <> nil then
      LReq.Add('tone_rig', LRigObj);
    Result := FClient.PostTonePreviewMetrics(LReq);
  finally
    LReq.Free;
  end;
end;

function TStudioMcpEngine.ToolResolveMultigraph(const AArgs: TJSONObject): TJSONObject;
var
  LParentId, LJobId, LStyleId, LOrch, LAux: String;
  LXRay, LMg, LWrite, LInst, LProj, LEnq, LWait, LSummary: TJSONObject;
  LSeed, LEvo: Integer;
  LDurMs: Int64;
  LIds: TStringList;
begin
  LParentId := Trim(JsonStr(AArgs, 'parent_job_id', ''));
  Need(LParentId <> '', 'parent_job_id is required');
  LXRay := FClient.GetJson('/api/studio/job-xray?id=' + UrlEncodeParam(LParentId));
  try
    LSeed := JsonInt(AArgs, 'seed', 0);
    if LSeed <= 0 then LSeed := RandomSeed;
    LDurMs := Max(Int64(8000), LXRay.Get('duration_ms', Int64(32000)));
    LEvo := Max(0, Min(10, JsonInt(AArgs, 'evolution_steps', 0)));
    LOrch := LowerCase(Trim(JsonStr(AArgs, 'orchestration_mode', '')));
    LAux := LowerCase(Trim(JsonStr(AArgs, 'aux_percussion', '')));

    LMg := TJSONObject.Create;
    if (AArgs.Find('bar_pins') <> nil) and (AArgs.Find('bar_pins').JSONType = jtObject) then
      LMg.Add('bar_pins', AArgs.Find('bar_pins').Clone);
    if (AArgs.Find('phrase_pins') <> nil) and (AArgs.Find('phrase_pins').JSONType = jtObject) then
      LMg.Add('phrase_pins', AArgs.Find('phrase_pins').Clone);
    if (AArgs.Find('acoustic_overrides') <> nil) and (AArgs.Find('acoustic_overrides').JSONType = jtObject) then
      LMg.Add('acoustic_overrides', AArgs.Find('acoustic_overrides').Clone);
    if (AArgs.Find('style_blend') <> nil) and (AArgs.Find('style_blend').JSONType = jtObject) then
      LMg.Add('style_blend', AArgs.Find('style_blend').Clone);
    if LEvo > 0 then LMg.Add('evolution_steps', LEvo);
    if (LOrch <> '') and (LOrch <> 'auto') then LMg.Add('orchestration_mode', LOrch);
    if (LAux <> '') and (LAux <> 'auto') then LMg.Add('aux_percussion', LAux);

    LStyleId := '';
    if (LXRay.Find('style_source') <> nil) and (LXRay.Find('style_source').JSONType = jtObject) then
      LStyleId := LXRay.Objects['style_source'].Get('id', '');

    LJobId := NextId('mg');
    LWrite := TJSONObject.Create;
    try
      LWrite.Add('format', 'pythian.studio.job.write.v1');
      LWrite.Add('job_id', LJobId);
      if LStyleId <> '' then
      begin
        LProj := CreateSessionProject('MCP Multi-Graph Re-Solve', '');
        try
          LWrite.Add('kind', 'instrumental_style');
          LWrite.Add('project_id', LProj.Get('project_id', ''));
          LWrite.Add('project_revision', LProj.Get('revision', 1));
          LWrite.Add('project_snapshot_sha256', LProj.Get('snapshot_sha256', ''));
          LWrite.Add('style_id', LStyleId);
          LWrite.Add('duration_ms', LDurMs);
          LWrite.Add('seeds', TJSONArray.Create([LSeed]));
          if LMg.Count > 0 then LWrite.Add('multi_graph', LMg) else LMg.Free;
        finally
          LProj.Free;
        end;
      end
      else
      begin
        LInst := TJSONObject.Create;
        LInst.Add('tempo_bpm', Max(60, Min(200, LXRay.Get('tempo_bpm', 116))));
        LInst.Add('tonic', Max(0, Min(11, LXRay.Get('tonic', 0))));
        LInst.Add('cells', 16);
        if (LXRay.Find('instruments') <> nil) and (LXRay.Find('instruments').JSONType = jtArray) then
          LInst.Add('instruments', LXRay.Find('instruments').Clone)
        else
          LInst.Add('instruments', TJSONArray.Create(['auto', 'auto', 'auto']));
        LInst.Add('levels', TJSONArray.Create([76, 74, 58, 64, 54, 42]));
        LInst.Add('multi_graph', LMg);
        LWrite.Add('kind', 'instrumental_generate');
        LWrite.Add('project_id', LXRay.Get('project_id', ''));
        LWrite.Add('project_revision', LXRay.Get('project_revision', 1));
        LWrite.Add('project_snapshot_sha256', LXRay.Get('project_snapshot_sha256', ''));
        LWrite.Add('duration_ms', LDurMs);
        LWrite.Add('seeds', TJSONArray.Create([LSeed]));
        LWrite.Add('instrumental', LInst);
      end;
      LEnq := FClient.PostJson('/api/studio/job', LWrite);
    finally
      LWrite.Free;
    end;
  finally
    LXRay.Free;
  end;

  LJobId := LEnq.Get('job_id', LJobId);
  if JsonBool(AArgs, 'wait', True) then
  begin
    LIds := TStringList.Create;
    try
      LIds.Add(LJobId);
      LWait := WaitForJobsInternal(LIds, 'all', 900, 1000, '');
    finally
      LIds.Free;
      LEnq.Free;
    end;
    LWait.Add('job_id', LJobId);
    LWait.Add('parent_job_id', LParentId);
    LSummary := TJSONObject.Create(['job_id', LJobId, 'parent_job_id', LParentId, 'seed', LSeed]);
    Result := MaybeGateOutputForCollab('multigraph', 'Multi-Graph re-solve ' + LJobId,
      LSummary, LWait, JsonBool(AArgs, 'wait_for_review', False));
  end
  else
  begin
    LSummary := TJSONObject.Create(['job_id', LJobId, 'parent_job_id', LParentId, 'queued', True]);
    Result := MaybeGateOutputForCollab('multigraph', 'Queued Multi-Graph ' + LJobId,
      LSummary, LEnq, JsonBool(AArgs, 'wait_for_review', False));
  end;
end;

{ ==== 6. MULTI-TRACK GUIDED INPAINT, GIT-BLAME & SURGICAL REVERT ==== }

function TStudioMcpEngine.ToolInpaintHistory(const AArgs: TJSONObject): TJSONObject;
var
  LJobId, LDetail: String;
  LRaw: TJSONObject;
begin
  LJobId := Trim(JsonStr(AArgs, 'job_id', ''));
  Need(LJobId <> '', 'job_id is required');
  LRaw := FClient.GetJson('/api/studio/inpaint-history?job=' + UrlEncodeParam(LJobId));
  LDetail := LowerCase(Trim(JsonStr(AArgs, 'detail', 'compact')));
  if LDetail = 'full' then
    Exit(LRaw);
  try
    Result := ProjectCompactInpaintHistory(LRaw);
  finally
    LRaw.Free;
  end;
end;

function TStudioMcpEngine.ToolInpaint(const AArgs: TJSONObject): TJSONObject;
var
  LParentId, LJobId, LLabel, LEng: String;
  LHist, LEdit, LCtrl, LMeta, LWrite, LEnq, LWait, LSummary: TJSONObject;
  LBars, LPartsMask, LCtrlParts: TJSONArray;
  LB0, LB1, LSeed, LActBias, LTonBias, LMinP, LMaxP, I: Integer;
  LStartF, LEndF, LMusicF: Int64;
  LHarm, LRhy: Boolean;
  LIds: TStringList;
begin
  LParentId := Trim(JsonStr(AArgs, 'parent_job_id', ''));
  Need(LParentId <> '', 'parent_job_id is required');
  LHist := FClient.GetJson('/api/studio/inpaint-history?job=' + UrlEncodeParam(LParentId));
  try
    Need((LHist.Find('bars') <> nil) and (LHist.Find('bars').JSONType = jtArray) and
      (LHist.Arrays['bars'].Count > 0), 'Parent track has no bar map for Guided Inpaint');
    LBars := LHist.Arrays['bars'];
    LMusicF := LHist.Get('music_frames', Int64(0));
    LB0 := Max(0, Min(LBars.Count - 1, JsonInt(AArgs, 'start_bar', 0)));
    LB1 := Max(LB0, Min(LBars.Count - 1, JsonInt(AArgs, 'end_bar', LB0)));
    LStartF := LBars.Objects[LB0].Get('start_frame', Int64(0));
    LEndF := LBars.Objects[LB1].Get('end_frame', LMusicF);
    if LEndF <= LStartF then LEndF := LMusicF;

    LPartsMask := ParsePartsMask(AArgs.Find('parts'), False);
    LSeed := JsonInt(AArgs, 'seed', 0);
    if LSeed <= 0 then LSeed := RandomSeed;
    LHarm := JsonBool(AArgs, 'harmony', False);
    LRhy := JsonBool(AArgs, 'rhythm', False);
    LActBias := Max(-100, Min(100, JsonInt(AArgs, 'activity_bias', 0)));
    LTonBias := Max(-100, Min(100, JsonInt(AArgs, 'tonic_bias', 0)));
    LMinP := JsonInt(AArgs, 'min_pitch', -1);
    LMaxP := JsonInt(AArgs, 'max_pitch', -1);
    LLabel := Copy(Trim(JsonStr(AArgs, 'commit_label',
      'Inpaint Bars ' + IntToStr(LB0 + 1) + '-' + IntToStr(LB1 + 1))), 1, 80);

    LEdit := TJSONObject.Create;
    LEdit.Add('start_frame', LStartF);
    LEdit.Add('end_frame', LEndF);
    LEdit.Add('parts', LPartsMask);
    LEdit.Add('harmony', LHarm);
    LEdit.Add('rhythm', LRhy);
    LEdit.Add('seed', LSeed);

    if (LActBias <> 0) or (LTonBias <> 0) or (LMinP >= 0) or (LMaxP >= 0) then
    begin
      LCtrl := TJSONObject.Create;
      if (LActBias <> 0) and LRhy then LCtrl.Add('activity_bias', LActBias);
      if (LTonBias <> 0) and LHarm then LCtrl.Add('tonic_bias', LTonBias);
      if (LMinP >= 0) or (LMaxP >= 0) then
      begin
        LCtrlParts := TJSONArray.Create;
        for I := 0 to 2 do
          if LPartsMask.Booleans[I] then
          begin
            LCtrlParts.Add(TJSONObject.Create([
              'part', I,
              'min_pitch', IfThen(LMinP >= 0, Max(0, Min(127, LMinP)), 24),
              'max_pitch', IfThen(LMaxP >= 0, Max(0, Min(127, LMaxP)), 108)
            ]));
          end;
        if LCtrlParts.Count > 0 then LCtrl.Add('parts', LCtrlParts) else LCtrlParts.Free;
      end;
      if LCtrl.Count > 0 then LEdit.Add('controls', LCtrl) else LCtrl.Free;
    end;

    LMeta := TJSONObject.Create([
      'label', LLabel,
      'start_bar', LB0,
      'end_bar', LB1,
      'mode', 'guided_inpaint'
    ]);

    LJobId := NextId('inpaint');
    LWrite := TJSONObject.Create;
    try
      LWrite.Add('format', 'pythian.studio.job.write.v1');
      LWrite.Add('job_id', LJobId);
      LWrite.Add('kind', 'instrumental_regenerate');
      LWrite.Add('project_id', LHist.Get('project_id', ''));
      LWrite.Add('project_revision', LHist.Get('project_revision', 1));
      LWrite.Add('project_snapshot_sha256', LHist.Get('project_snapshot_sha256', ''));
      LWrite.Add('parent_job_id', LParentId);
      LWrite.Add('parent_plan_sha256', LHist.Get('plan_sha256', ''));
      LWrite.Add('note_edit', LEdit);
      LWrite.Add('inpaint_meta', LMeta);
      LWrite.Add('variant_label', LLabel);
      LEng := LowerCase(Trim(JsonStr(AArgs, 'engine', 'inherit')));
      if LEng = 'studio' then
      begin
        LWrite.Add('physical_strings', True);
        LWrite.Add('physical_quality', 'studio');
      end
      else if LEng = 'draft' then
      begin
        LWrite.Add('physical_strings', True);
        LWrite.Add('physical_quality', 'draft');
      end
      else if LEng = 'off' then
        LWrite.Add('physical_strings', False);
      if AArgs.Find('harmonic_clash_guard') <> nil then
        LWrite.Add('harmonic_clash_guard', JsonBool(AArgs, 'harmonic_clash_guard', True));

      LEnq := FClient.PostJson('/api/studio/job', LWrite);
    finally
      LWrite.Free;
    end;
  finally
    LHist.Free;
  end;

  LJobId := LEnq.Get('job_id', LJobId);
  if JsonBool(AArgs, 'wait', True) then
  begin
    LIds := TStringList.Create;
    try
      LIds.Add(LJobId);
      LWait := WaitForJobsInternal(LIds, 'all', 900, 800, '');
    finally
      LIds.Free;
      LEnq.Free;
    end;
    LWait.Add('job_id', LJobId);
    LWait.Add('parent_job_id', LParentId);
    LWait.Add('start_bar', LB0);
    LWait.Add('end_bar', LB1);
    LSummary := TJSONObject.Create(['job_id', LJobId, 'parent_job_id', LParentId, 'label', LLabel, 'bars', IntToStr(LB0 + 1) + '-' + IntToStr(LB1 + 1)]);
    Result := MaybeGateOutputForCollab('inpaint', LLabel, LSummary, LWait, JsonBool(AArgs, 'wait_for_review', False));
  end
  else
  begin
    LSummary := TJSONObject.Create(['job_id', LJobId, 'parent_job_id', LParentId, 'queued', True]);
    Result := MaybeGateOutputForCollab('inpaint', 'Queued ' + LLabel, LSummary, LEnq, JsonBool(AArgs, 'wait_for_review', False));
  end;
end;

function TStudioMcpEngine.ToolRevert(const AArgs: TJSONObject): TJSONObject;
var
  LParentId, LSourceId, LRevertedId, LMode, LLabel, LJobId: String;
  LHist, LRevObj, LMeta, LWrite, LEnq, LWait, LSummary: TJSONObject;
  LBars, LPartsMask: TJSONArray;
  LB0, LB1: Integer;
  LStartF, LEndF, LMusicF: Int64;
  LIds: TStringList;
begin
  LParentId := Trim(JsonStr(AArgs, 'parent_job_id', ''));
  LSourceId := Trim(JsonStr(AArgs, 'source_job_id', ''));
  Need((LParentId <> '') and (LSourceId <> ''), 'parent_job_id and source_job_id are required');
  LRevertedId := Trim(JsonStr(AArgs, 'reverted_job_id', ''));
  LMode := LowerCase(Trim(JsonStr(AArgs, 'mode', 'edit_part')));
  if (LMode <> 'edit_part') and (LMode <> 'edit_all') and (LMode <> 'full_snapshot') then
    LMode := 'edit_part';

  LHist := FClient.GetJson('/api/studio/inpaint-history?job=' + UrlEncodeParam(LParentId));
  try
    LBars := LHist.Arrays['bars'];
    LMusicF := LHist.Get('music_frames', Int64(0));
    if (LMode = 'full_snapshot') and (AArgs.Find('start_bar') = nil) then
    begin
      LB0 := 0;
      LB1 := Max(0, LBars.Count - 1);
      LStartF := 0;
      LEndF := LMusicF;
    end
    else
    begin
      LB0 := Max(0, Min(LBars.Count - 1, JsonInt(AArgs, 'start_bar', 0)));
      LB1 := Max(LB0, Min(LBars.Count - 1, JsonInt(AArgs, 'end_bar', LBars.Count - 1)));
      LStartF := LBars.Objects[LB0].Get('start_frame', Int64(0));
      LEndF := LBars.Objects[LB1].Get('end_frame', LMusicF);
    end;
    LPartsMask := ParsePartsMask(AArgs.Find('parts'), LMode <> 'edit_part');
    LLabel := Copy(Trim(JsonStr(AArgs, 'commit_label', 'Revert from ' + Copy(LSourceId, 1, 20))), 1, 80);

    LRevObj := TJSONObject.Create;
    LRevObj.Add('source_job_id', LSourceId);
    LRevObj.Add('start_frame', LStartF);
    LRevObj.Add('end_frame', LEndF);
    LRevObj.Add('parts', LPartsMask);
    if LRevertedId <> '' then LRevObj.Add('reverted_job_id', LRevertedId);
    LRevObj.Add('mode', LMode);

    LMeta := TJSONObject.Create([
      'label', LLabel,
      'start_bar', LB0,
      'end_bar', LB1,
      'mode', LMode
    ]);

    LJobId := NextId('revert');
    LWrite := TJSONObject.Create;
    try
      LWrite.Add('format', 'pythian.studio.job.write.v1');
      LWrite.Add('job_id', LJobId);
      LWrite.Add('kind', 'instrumental_regenerate');
      LWrite.Add('project_id', LHist.Get('project_id', ''));
      LWrite.Add('project_revision', LHist.Get('project_revision', 1));
      LWrite.Add('project_snapshot_sha256', LHist.Get('project_snapshot_sha256', ''));
      LWrite.Add('parent_job_id', LParentId);
      LWrite.Add('parent_plan_sha256', LHist.Get('plan_sha256', ''));
      LWrite.Add('revert_edit', LRevObj);
      LWrite.Add('inpaint_meta', LMeta);
      LWrite.Add('variant_label', LLabel);
      LEnq := FClient.PostJson('/api/studio/job', LWrite);
    finally
      LWrite.Free;
    end;
  finally
    LHist.Free;
  end;

  LJobId := LEnq.Get('job_id', LJobId);
  if JsonBool(AArgs, 'wait', True) then
  begin
    LIds := TStringList.Create;
    try
      LIds.Add(LJobId);
      LWait := WaitForJobsInternal(LIds, 'all', 900, 800, '');
    finally
      LIds.Free;
      LEnq.Free;
    end;
    LWait.Add('job_id', LJobId);
    LWait.Add('source_job_id', LSourceId);
    LSummary := TJSONObject.Create(['job_id', LJobId, 'source_job_id', LSourceId, 'mode', LMode, 'label', LLabel]);
    Result := MaybeGateOutputForCollab('revert', LLabel, LSummary, LWait, JsonBool(AArgs, 'wait_for_review', False));
  end
  else
  begin
    LSummary := TJSONObject.Create(['job_id', LJobId, 'source_job_id', LSourceId, 'queued', True]);
    Result := MaybeGateOutputForCollab('revert', 'Queued ' + LLabel, LSummary, LEnq, JsonBool(AArgs, 'wait_for_review', False));
  end;
end;

function TStudioMcpEngine.ToolInpaintCompare(const AArgs: TJSONObject): TJSONObject;
begin
  Result := FClient.GetJson('/api/studio/inpaint-compare?a=' +
    UrlEncodeParam(JsonStr(AArgs, 'job_a', '')) +
    '&b=' + UrlEncodeParam(JsonStr(AArgs, 'job_b', '')));
end;

{ ==== 7. MASTERING & OBJECTIVE DSP AUDIO CRITIQUE ==== }

function TStudioMcpEngine.ToolMastersList(const AArgs: TJSONObject): TJSONObject;
begin
  Result := FClient.GetJson('/api/studio/masters?job=' +
    UrlEncodeParam(JsonStr(AArgs, 'job_id', '')));
end;

function TStudioMcpEngine.BuildMasterPayload(const AJobId: String;
  const AArgs: TJSONObject): TJSONObject;
var
  LPreset: String;
  LHasCustom: Boolean;
begin
  LPreset := LowerCase(Trim(JsonStr(AArgs, 'preset', 'auto')));
  LHasCustom := (LPreset = 'custom');
  Result := TJSONObject.Create;
  Result.Add('job_id', AJobId);
  Result.Add('preset', LPreset);
  if Trim(JsonStr(AArgs, 'label', '')) <> '' then
    Result.Add('label', Copy(Trim(JsonStr(AArgs, 'label', '')), 1, 80));
  if AArgs.Find('target_lufs') <> nil then begin Result.Add('target_lufs', JsonNum(AArgs, 'target_lufs', -14.0)); LHasCustom := True; end;
  if AArgs.Find('ceiling_dbtp') <> nil then begin Result.Add('ceiling_dbtp', JsonNum(AArgs, 'ceiling_dbtp', -1.0)); LHasCustom := True; end;
  if AArgs.Find('hpf_hz') <> nil then begin Result.Add('high_pass_hz', JsonNum(AArgs, 'hpf_hz', 25.0)); LHasCustom := True; end;
  if AArgs.Find('low_db') <> nil then begin Result.Add('low_shelf_db', JsonNum(AArgs, 'low_db', 0.0)); LHasCustom := True; end;
  if AArgs.Find('lowmid_db') <> nil then begin Result.Add('low_mid_db', JsonNum(AArgs, 'lowmid_db', 0.0)); LHasCustom := True; end;
  if AArgs.Find('presence_db') <> nil then begin Result.Add('presence_db', JsonNum(AArgs, 'presence_db', 0.0)); LHasCustom := True; end;
  if AArgs.Find('air_db') <> nil then begin Result.Add('high_air_db', JsonNum(AArgs, 'air_db', 0.0)); LHasCustom := True; end;
  if AArgs.Find('glue_pct') <> nil then begin Result.Add('glue_amount', Max(0.0, Min(1.0, JsonNum(AArgs, 'glue_pct', 30.0) / 100.0))); LHasCustom := True; end;
  if AArgs.Find('warmth_pct') <> nil then begin Result.Add('warmth', Max(0.0, Min(1.0, JsonNum(AArgs, 'warmth_pct', 20.0) / 100.0))); LHasCustom := True; end;
  if AArgs.Find('width_pct') <> nil then begin Result.Add('stereo_width', Max(0.8, Min(1.35, JsonNum(AArgs, 'width_pct', 100.0) / 100.0))); LHasCustom := True; end;
  if AArgs.Find('mono_below_hz') <> nil then begin Result.Add('mono_below_hz', JsonNum(AArgs, 'mono_below_hz', 100.0)); LHasCustom := True; end;
  if AArgs.Find('dither') <> nil then Result.Add('dither', JsonBool(AArgs, 'dither', True));
  if LHasCustom then Result.Add('use_custom', True);
end;

function TStudioMcpEngine.ToolMasterCreate(const AArgs: TJSONObject): TJSONObject;
var
  LJobId, LMasterId: String;
  LReq, LStart, LFinal, LDefReq, LDefRes, LSummary: TJSONObject;
begin
  LJobId := Trim(JsonStr(AArgs, 'job_id', ''));
  Need(LJobId <> '', 'job_id is required');
  LReq := BuildMasterPayload(LJobId, AArgs);
  try
    LStart := FClient.PostJson('/api/studio/master', LReq);
  finally
    LReq.Free;
  end;

  if JsonBool(AArgs, 'wait', True) then
  begin
    try
      LFinal := WaitForMasterTaskInternal(LStart, 600);
    finally
      LStart.Free;
    end;
    LMasterId := LFinal.Get('master_id', '');
    if (LFinal.Get('status', '') = 'completed') and JsonBool(AArgs, 'set_default', False) and (LMasterId <> '') then
    begin
      LDefReq := TJSONObject.Create(['job_id', LJobId, 'master_id', LMasterId]);
      try
        LDefRes := FClient.PostJson('/api/studio/master-default', LDefReq);
        LDefRes.Free;
        LFinal.Add('set_as_default', True);
      finally
        LDefReq.Free;
      end;
    end;
    LSummary := TJSONObject.Create(['job_id', LJobId, 'master_id', LMasterId, 'preset', JsonStr(AArgs, 'preset', 'auto')]);
    Result := MaybeGateOutputForCollab('master', 'Master ' + LJobId + ' (' + JsonStr(AArgs, 'preset', 'auto') + ')',
      LSummary, LFinal, JsonBool(AArgs, 'wait_for_review', False));
  end
  else
  begin
    LSummary := TJSONObject.Create(['job_id', LJobId, 'task_id', LStart.Get('task_id', '')]);
    Result := MaybeGateOutputForCollab('master', 'Queued master ' + LJobId,
      LSummary, LStart, JsonBool(AArgs, 'wait_for_review', False));
  end;
end;

function TStudioMcpEngine.ToolBatchMaster(const AArgs: TJSONObject): TJSONObject;
var
  LIds: TStringList;
  LAlbumId, LJobId, LMasterId: String;
  LAlbums, LReq, LStart, LFinal, LDefReq, LDefRes, LOut, LSummary: TJSONObject;
  LArr, LResArr: TJSONArray;
  I, J, LOk, LFail: Integer;
  LSetDef: Boolean;
begin
  LIds := TStringList.Create;
  LIds.Duplicates := dupIgnore;
  try
    if (AArgs.Find('job_ids') <> nil) and (AArgs.Find('job_ids').JSONType = jtArray) then
      for I := 0 to AArgs.Arrays['job_ids'].Count - 1 do
        if Trim(AArgs.Arrays['job_ids'].Strings[I]) <> '' then
          LIds.Add(Trim(AArgs.Arrays['job_ids'].Strings[I]));
    LAlbumId := Trim(JsonStr(AArgs, 'album_id', ''));
    if LAlbumId <> '' then
    begin
      LAlbums := FClient.GetJson('/api/studio/albums');
      try
        LArr := LAlbums.Arrays['albums'];
        for I := 0 to LArr.Count - 1 do
          if (LArr[I].JSONType = jtObject) and (LArr.Objects[I].Get('id', '') = LAlbumId) then
          begin
            for J := 0 to LArr.Objects[I].Arrays['job_ids'].Count - 1 do
              LIds.Add(LArr.Objects[I].Arrays['job_ids'].Strings[J]);
            Break;
          end;
      finally
        LAlbums.Free;
      end;
    end;
    Need(LIds.Count > 0, 'Provide job_ids or an album_id with at least one track');

    LSetDef := JsonBool(AArgs, 'set_default', True);
    LResArr := TJSONArray.Create;
    LOk := 0; LFail := 0;
    for I := 0 to LIds.Count - 1 do
    begin
      LJobId := LIds[I];
      try
        LReq := BuildMasterPayload(LJobId, AArgs);
        try
          LStart := FClient.PostJson('/api/studio/master', LReq);
        finally
          LReq.Free;
        end;
        try
          LFinal := WaitForMasterTaskInternal(LStart, 600);
        finally
          LStart.Free;
        end;
        try
          LMasterId := LFinal.Get('master_id', '');
          if LFinal.Get('status', '') = 'completed' then
          begin
            Inc(LOk);
            if LSetDef and (LMasterId <> '') then
            begin
              LDefReq := TJSONObject.Create(['job_id', LJobId, 'master_id', LMasterId]);
              try
                LDefRes := FClient.PostJson('/api/studio/master-default', LDefReq);
                LDefRes.Free;
              finally
                LDefReq.Free;
              end;
            end;
            LResArr.Add(TJSONObject.Create(['job_id', LJobId, 'status', 'completed', 'master_id', LMasterId]));
          end
          else
          begin
            Inc(LFail);
            LResArr.Add(TJSONObject.Create(['job_id', LJobId, 'status', 'failed', 'error', LFinal.Get('error_message', 'Mastering failed')]));
          end;
        finally
          LFinal.Free;
        end;
      except
        on E: Exception do
        begin
          Inc(LFail);
          LResArr.Add(TJSONObject.Create(['job_id', LJobId, 'status', 'failed', 'error', E.Message]));
        end;
      end;
    end;

    LOut := TJSONObject.Create;
    LOut.Add('total', LIds.Count);
    LOut.Add('completed_count', LOk);
    LOut.Add('failed_count', LFail);
    LOut.Add('preset', JsonStr(AArgs, 'preset', 'auto'));
    if LAlbumId <> '' then LOut.Add('album_id', LAlbumId);
    LOut.Add('results', LResArr);
    LSummary := TJSONObject.Create(['total', LIds.Count, 'completed', LOk, 'failed', LFail, 'album_id', LAlbumId]);
    Result := MaybeGateOutputForCollab('batch', 'Batch master (' + IntToStr(LOk) + '/' + IntToStr(LIds.Count) + ')',
      LSummary, LOut, JsonBool(AArgs, 'wait_for_review', False));
  finally
    LIds.Free;
  end;
end;

function TStudioMcpEngine.ToolMasterManage(const AArgs: TJSONObject): TJSONObject;
var
  LAction: String;
  LReq: TJSONObject;
begin
  LAction := LowerCase(Trim(JsonStr(AArgs, 'action', '')));
  LReq := TJSONObject.Create([
    'job_id', JsonStr(AArgs, 'job_id', ''),
    'master_id', JsonStr(AArgs, 'master_id', '')
  ]);
  try
    if LAction = 'set_default' then
      Result := FClient.PostJson('/api/studio/master-default', LReq)
    else if LAction = 'delete' then
      Result := FClient.PostJson('/api/studio/master-delete', LReq)
    else
      raise EAudio.Create('action must be set_default or delete');
  finally
    LReq.Free;
  end;
end;

function TStudioMcpEngine.ToolAudioMetrics(const AArgs: TJSONObject): TJSONObject;
var
  LUrl, LMasterId: String;
  LStart, LEnd: Double;
begin
  LUrl := '/api/studio/audio-metrics?job=' + UrlEncodeParam(JsonStr(AArgs, 'job_id', '')) +
    '&part=' + IntToStr(JsonInt(AArgs, 'part', 6));
  LStart := JsonNum(AArgs, 'start_sec', 0.0);
  LEnd := JsonNum(AArgs, 'end_sec', 0.0);
  if LStart > 0.0 then LUrl := LUrl + '&start=' + FloatToStr(LStart);
  if LEnd > 0.0 then LUrl := LUrl + '&end=' + FloatToStr(LEnd);
  LMasterId := Trim(JsonStr(AArgs, 'master_id', ''));
  if LMasterId <> '' then LUrl := LUrl + '&master=' + UrlEncodeParam(LMasterId);
  Result := FClient.GetJson(LUrl);
end;

{ ==== 8. JOBS, BLOCKING WAITER, X-RAY, FIT RATINGS & STAGE ALBUMS ==== }

function TStudioMcpEngine.ToolJobsList(const AArgs: TJSONObject): TJSONObject;
var
  LAll, LJ, LProv: TJSONObject;
  LArr, LOut: TJSONArray;
  LStatusF, LKindF, LStyleF, LFitF, LParentF, LSearch, LDetail: String;
  LLimit, LOffset, I, LTotal: Integer;
  LSt, LFitVal, LTitleText: String;
begin
  LStatusF := LowerCase(Trim(JsonStr(AArgs, 'status', 'all')));
  LKindF := LowerCase(Trim(JsonStr(AArgs, 'kind', '')));
  LStyleF := Trim(JsonStr(AArgs, 'style', ''));
  LFitF := LowerCase(Trim(JsonStr(AArgs, 'fit', 'all')));
  LParentF := Trim(JsonStr(AArgs, 'parent_job_id', ''));
  LSearch := Trim(JsonStr(AArgs, 'search', ''));
  LLimit := Max(1, Min(200, JsonInt(AArgs, 'limit', 25)));
  LOffset := Max(0, JsonInt(AArgs, 'offset', 0));
  LDetail := LowerCase(Trim(JsonStr(AArgs, 'detail', 'compact')));

  LAll := FClient.GetJson('/api/studio/jobs');
  try
    LOut := TJSONArray.Create;
    LTotal := 0;
    if (LAll.Find('jobs') <> nil) and (LAll.Find('jobs').JSONType = jtArray) then
    begin
      LArr := LAll.Arrays['jobs'];
      for I := 0 to LArr.Count - 1 do
      begin
        if LArr[I].JSONType <> jtObject then Continue;
        LJ := LArr.Objects[I];
        LSt := LowerCase(LJ.Get('status', ''));
        if (LStatusF <> '') and (LStatusF <> 'all') then
        begin
          if LStatusF = 'active' then
          begin
            if (LSt <> 'running') and (LSt <> 'queued') then Continue;
          end
          else if LSt <> LStatusF then Continue;
        end;
        if LKindF <> '' then
        begin
          if LKindF = 'instrumental' then
          begin
            if Pos('instrumental_', LowerCase(LJ.Get('kind', ''))) <> 1 then Continue;
          end
          else if LowerCase(LJ.Get('kind', '')) <> LKindF then Continue;
        end;
        LProv := nil;
        if (LJ.Find('provenance') <> nil) and (LJ.Find('provenance').JSONType = jtObject) then
          LProv := LJ.Objects['provenance'];
        if LStyleF <> '' then
        begin
          if (LProv = nil) or (not ContainsCI(LProv.Get('style_name', '') + ' ' + LProv.Get('style_label', ''), LStyleF)) then
            Continue;
        end;
        if (LFitF <> '') and (LFitF <> 'all') then
        begin
          if LProv <> nil then LFitVal := LowerCase(LProv.Get('fit_rating', 'unreviewed')) else LFitVal := 'unreviewed';
          if LFitVal <> LFitF then Continue;
        end;
        if LParentF <> '' then
        begin
          if (LProv = nil) or ((LProv.Get('parent_job_id', '') <> LParentF) and (LProv.Get('replay_source_job_id', '') <> LParentF)) then
            Continue;
        end;
        if LSearch <> '' then
        begin
          LTitleText := LJ.Get('job_id', '') + ' ' + LJ.Get('kind', '');
          if LProv <> nil then
            LTitleText := LTitleText + ' ' + LProv.Get('source_title', '') + ' ' +
              LProv.Get('style_name', '') + ' ' + LProv.Get('variant_summary', '') + ' ' + LProv.Get('fit_note', '');
          if not ContainsCI(LTitleText, LSearch) then Continue;
        end;
        Inc(LTotal);
        if (LTotal - 1 >= LOffset) and (LOut.Count < LLimit) then
        begin
          if LDetail = 'full' then LOut.Add(LJ.Clone)
          else LOut.Add(ProjectCompactJob(LJ));
        end;
      end;
    end;
    Result := TJSONObject.Create;
    Result.Add('total', LTotal);
    Result.Add('offset', LOffset);
    Result.Add('limit', LLimit);
    Result.Add('active_workers', LAll.Get('active_workers', 0));
    Result.Add('worker_slots', LAll.Get('worker_slots', 0));
    Result.Add('jobs', LOut);
  finally
    LAll.Free;
  end;
end;

function TStudioMcpEngine.ToolJobGet(const AArgs: TJSONObject): TJSONObject;
var
  LRaw: TJSONObject;
begin
  LRaw := FClient.GetJson('/api/studio/job?id=' + UrlEncodeParam(JsonStr(AArgs, 'job_id', '')));
  if LowerCase(Trim(JsonStr(AArgs, 'detail', 'compact'))) = 'full' then
    Exit(LRaw);
  try
    Result := TJSONObject.Create;
    Result.Add('job_id', LRaw.Get('job_id', ''));
    Result.Add('kind', LRaw.Get('kind', ''));
    Result.Add('status', LRaw.Get('status', ''));
    Result.Add('project_id', LRaw.Get('project_id', ''));
    if LRaw.Get('error_message', '') <> '' then
      Result.Add('error_message', LRaw.Get('error_message', ''));
    if (LRaw.Find('results') <> nil) and (LRaw.Find('results').JSONType = jtObject) then
    begin
      if LRaw.Objects['results'].Get('plan_sha256', '') <> '' then
        Result.Add('plan_sha256', LRaw.Objects['results'].Get('plan_sha256', ''));
      if LRaw.Objects['results'].Get('auto_saved_style_id', '') <> '' then
        Result.Add('auto_saved_style_id', LRaw.Objects['results'].Get('auto_saved_style_id', ''));
      if LRaw.Objects['results'].Get('variant_summary', '') <> '' then
        Result.Add('variant_summary', LRaw.Objects['results'].Get('variant_summary', ''));
    end;
  finally
    LRaw.Free;
  end;
end;

function TStudioMcpEngine.ToolWaitJobs(const AArgs: TJSONObject): TJSONObject;
var
  LIds: TStringList;
  I: Integer;
begin
  Need((AArgs.Find('job_ids') <> nil) and (AArgs.Find('job_ids').JSONType = jtArray) and
    (AArgs.Arrays['job_ids'].Count > 0), 'job_ids array is required');
  LIds := TStringList.Create;
  try
    for I := 0 to AArgs.Arrays['job_ids'].Count - 1 do
      if Trim(AArgs.Arrays['job_ids'].Strings[I]) <> '' then
        LIds.Add(Trim(AArgs.Arrays['job_ids'].Strings[I]));
    Result := WaitForJobsInternal(LIds,
      JsonStr(AArgs, 'mode', 'all'),
      JsonInt(AArgs, 'timeout_sec', 600),
      JsonInt(AArgs, 'poll_interval_ms', 1200),
      JsonStr(AArgs, 'auto_album_id', ''));
  finally
    LIds.Free;
  end;
end;

function TStudioMcpEngine.ToolJobCancel(const AArgs: TJSONObject): TJSONObject;
var
  LReq: TJSONObject;
begin
  LReq := TJSONObject.Create(['job_id', JsonStr(AArgs, 'job_id', '')]);
  try
    Result := FClient.PostJson('/api/studio/cancel', LReq);
  finally
    LReq.Free;
  end;
end;

function TStudioMcpEngine.ToolJobXRay(const AArgs: TJSONObject): TJSONObject;
var
  LRaw: TJSONObject;
begin
  LRaw := FClient.GetJson('/api/studio/job-xray?id=' + UrlEncodeParam(JsonStr(AArgs, 'job_id', '')));
  if LowerCase(Trim(JsonStr(AArgs, 'detail', 'compact'))) = 'full' then
    Exit(LRaw);
  try
    Result := ProjectCompactJobXRay(LRaw);
  finally
    LRaw.Free;
  end;
end;

function TStudioMcpEngine.ToolJobRate(const AArgs: TJSONObject): TJSONObject;
var
  LReq: TJSONObject;
begin
  LReq := TJSONObject.Create([
    'job_id', JsonStr(AArgs, 'job_id', ''),
    'fit_rating', JsonStr(AArgs, 'fit_rating', 'unreviewed'),
    'style_label', JsonStr(AArgs, 'style_label', ''),
    'fit_note', JsonStr(AArgs, 'fit_note', '')
  ]);
  try
    Result := FClient.PostJson('/api/studio/job-meta', LReq);
  finally
    LReq.Free;
  end;
end;

function TStudioMcpEngine.ToolJobDelete(const AArgs: TJSONObject): TJSONObject;
var
  LReq: TJSONObject;
begin
  Need(JsonBool(AArgs, 'confirm', False), 'Track deletion requires confirm=true');
  Need((AArgs.Find('job_ids') <> nil) and (AArgs.Find('job_ids').JSONType = jtArray), 'job_ids array is required');
  LReq := TJSONObject.Create;
  try
    LReq.Add('job_ids', AArgs.Find('job_ids').Clone);
    Result := FClient.PostJson('/api/studio/job-delete', LReq);
  finally
    LReq.Free;
  end;
end;

function TStudioMcpEngine.ToolAlbumsList(const AArgs: TJSONObject): TJSONObject;
var
  LAll, LAlb, LRow: TJSONObject;
  LArr, LOut: TJSONArray;
  LIncIds: Boolean;
  I: Integer;
begin
  LIncIds := JsonBool(AArgs, 'include_track_ids', True);
  LAll := FClient.GetJson('/api/studio/albums');
  try
    LArr := LAll.Arrays['albums'];
    LOut := TJSONArray.Create;
    for I := 0 to LArr.Count - 1 do
      if LArr[I].JSONType = jtObject then
      begin
        LAlb := LArr.Objects[I];
        LRow := TJSONObject.Create;
        LRow.Add('id', LAlb.Get('id', ''));
        LRow.Add('name', LAlb.Get('name', ''));
        LRow.Add('description', LAlb.Get('description', ''));
        LRow.Add('track_count', LAlb.Arrays['job_ids'].Count);
        if LIncIds then LRow.Add('job_ids', LAlb.Arrays['job_ids'].Clone);
        LOut.Add(LRow);
      end;
    Result := TJSONObject.Create;
    Result.Add('count', LOut.Count);
    Result.Add('albums', LOut);
  finally
    LAll.Free;
  end;
end;

function TStudioMcpEngine.ToolAlbumManage(const AArgs: TJSONObject): TJSONObject;
var
  LAction, LAlbumId, LName, LDesc, LId: String;
  LDoc, LReq, LNewAlb, LAlb, LSaved: TJSONObject;
  LArr, LNewArr, LJobs, LInJobs, LKept: TJSONArray;
  I, J, K: Integer;
  LFound, LMatch: Boolean;
begin
  LAction := LowerCase(Trim(JsonStr(AArgs, 'action', '')));
  LAlbumId := Trim(JsonStr(AArgs, 'album_id', ''));
  LName := Trim(JsonStr(AArgs, 'name', ''));
  LDesc := Trim(JsonStr(AArgs, 'description', ''));
  LInJobs := nil;
  if (AArgs.Find('job_ids') <> nil) and (AArgs.Find('job_ids').JSONType = jtArray) then
    LInJobs := AArgs.Arrays['job_ids'];

  LDoc := FClient.GetJson('/api/studio/albums');
  try
    LArr := LDoc.Arrays['albums'];
    if LAction = 'create' then
    begin
      Need(LName <> '', 'name is required to create an album');
      if LAlbumId = '' then
        LAlbumId := 'alb-' + SanitizeSlug(LName) + '-' + IntToStr(GetTickCount64 mod 1000000);
      LNewAlb := TJSONObject.Create;
      LNewAlb.Add('id', LAlbumId);
      LNewAlb.Add('name', Copy(LName, 1, 80));
      LNewAlb.Add('description', Copy(LDesc, 1, 240));
      if LInJobs <> nil then LNewAlb.Add('job_ids', LInJobs.Clone)
      else LNewAlb.Add('job_ids', TJSONArray.Create);
      LArr.Add(LNewAlb);
    end
    else if LAction = 'delete' then
    begin
      Need(LAlbumId <> '', 'album_id is required');
      LNewArr := TJSONArray.Create;
      LFound := False;
      for I := 0 to LArr.Count - 1 do
      begin
        if (LArr[I].JSONType = jtObject) and (LArr.Objects[I].Get('id', '') = LAlbumId) then
          LFound := True
        else
          LNewArr.Add(LArr[I].Clone);
      end;
      if not LFound then begin LNewArr.Free; raise EAudio.Create('Album not found: ' + LAlbumId); end;
      LDoc.Delete('albums');
      LDoc.Add('albums', LNewArr);
      LArr := LNewArr;
    end
    else
    begin
      Need(LAlbumId <> '', 'album_id is required');
      LFound := False;
      for I := 0 to LArr.Count - 1 do
      begin
        if (LArr[I].JSONType <> jtObject) or (LArr.Objects[I].Get('id', '') <> LAlbumId) then Continue;
        LAlb := LArr.Objects[I];
        LFound := True;
        if LAction = 'rename' then
        begin
          Need(LName <> '', 'name is required for rename');
          LAlb.Strings['name'] := Copy(LName, 1, 80);
          if AArgs.Find('description') <> nil then
            LAlb.Strings['description'] := Copy(LDesc, 1, 240);
        end
        else if LAction = 'add_tracks' then
        begin
          Need(LInJobs <> nil, 'job_ids array is required');
          LJobs := LAlb.Arrays['job_ids'];
          for J := 0 to LInJobs.Count - 1 do
          begin
            LId := Trim(LInJobs.Strings[J]);
            if LId = '' then Continue;
            LMatch := False;
            for K := 0 to LJobs.Count - 1 do
              if LJobs.Strings[K] = LId then begin LMatch := True; Break; end;
            if not LMatch then LJobs.Add(LId);
          end;
        end
        else if LAction = 'remove_tracks' then
        begin
          Need(LInJobs <> nil, 'job_ids array is required');
          LJobs := LAlb.Arrays['job_ids'];
          LKept := TJSONArray.Create;
          for J := 0 to LJobs.Count - 1 do
          begin
            LMatch := False;
            for K := 0 to LInJobs.Count - 1 do
              if LJobs.Strings[J] = Trim(LInJobs.Strings[K]) then begin LMatch := True; Break; end;
            if not LMatch then LKept.Add(LJobs.Strings[J]);
          end;
          LAlb.Delete('job_ids');
          LAlb.Add('job_ids', LKept);
        end
        else if LAction = 'set_tracks' then
        begin
          Need(LInJobs <> nil, 'job_ids array is required');
          LAlb.Delete('job_ids');
          LAlb.Add('job_ids', LInJobs.Clone);
        end
        else
          raise EAudio.Create('Unsupported album action: ' + LAction);
        Break;
      end;
      Need(LFound, 'Album not found: ' + LAlbumId);
    end;

    LReq := TJSONObject.Create;
    try
      LReq.Add('albums', LArr.Clone);
      LSaved := FClient.PostJson('/api/studio/albums', LReq);
    finally
      LReq.Free;
    end;
    try
      Result := TJSONObject.Create;
      Result.Add('ok', True);
      Result.Add('action', LAction);
      Result.Add('album_id', LAlbumId);
      Result.Add('album_count', LSaved.Arrays['albums'].Count);
      for I := 0 to LSaved.Arrays['albums'].Count - 1 do
        if LSaved.Arrays['albums'].Objects[I].Get('id', '') = LAlbumId then
        begin
          Result.Add('album', LSaved.Arrays['albums'].Objects[I].Clone);
          Break;
        end;
    finally
      LSaved.Free;
    end;
  finally
    LDoc.Free;
  end;
end;

{ ==== 9. PROJECTS & OPERATOR LISTENING QUEUE ==== }

function TStudioMcpEngine.ToolProjectGet(const AArgs: TJSONObject): TJSONObject;
begin
  Result := FClient.GetJson('/api/studio/project?id=' +
    UrlEncodeParam(JsonStr(AArgs, 'project_id', '')));
end;

function TStudioMcpEngine.ToolProjectSave(const AArgs: TJSONObject): TJSONObject;
var
  LP: TJSONData;
begin
  LP := AArgs.Find('project');
  Need((LP <> nil) and (LP.JSONType = jtObject), 'project object is required');
  Result := FClient.PostJson('/api/studio/project', TJSONObject(LP));
end;

function TStudioMcpEngine.ToolListenQueue(const AArgs: TJSONObject): TJSONObject;
var
  LAction: String;
  LReq: TJSONObject;
begin
  LAction := LowerCase(Trim(JsonStr(AArgs, 'action', 'list')));
  if LAction = 'list' then
    Result := FClient.GetJson('/api/listen-queue')
  else if LAction = 'submit' then
  begin
    LReq := TJSONObject.Create([
      'request_id', JsonStr(AArgs, 'review_id', ''),
      'choice', JsonStr(AArgs, 'choice', ''),
      'note', JsonStr(AArgs, 'note', '')
    ]);
    try
      Result := FClient.PostJson('/api/listen-review', LReq);
    finally
      LReq.Free;
    end;
  end
  else
    raise EAudio.Create('action must be list or submit');
end;

{ ==== 10. MULTI-COLLABORATOR MODE & REVIEW GATE PROTOCOL ==== }

function TStudioMcpEngine.ToolCollabStatus: TJSONObject;
begin
  Result := FClient.GetJson('/api/studio/collab/status');
end;

function TStudioMcpEngine.ToolCollabConfigure(const AArgs: TJSONObject): TJSONObject;
var
  LEnabled, LConfirmed: Boolean;
  LReq: TJSONObject;
begin
  LEnabled := JsonBool(AArgs, 'enabled', False);
  LConfirmed := JsonBool(AArgs, 'operator_confirmed', False);
  if LEnabled and (not LConfirmed) then
    raise EAudio.Create(
      'Enabling Multi-Collaborator Mode requires explicit human operator authorization ' +
      '(pass operator_confirmed=true only after the operator asks to work in collaborator mode ' +
      'and specifies/confirms timeout_minutes).');
  LReq := TJSONObject.Create;
  try
    LReq.Add('enabled', LEnabled);
    if AArgs.Find('timeout_minutes') <> nil then
      LReq.Add('timeout_minutes', JsonNum(AArgs, 'timeout_minutes', 15.0));
    if (AArgs.Find('gated_operations') <> nil) and (AArgs.Find('gated_operations').JSONType = jtArray) then
      LReq.Add('gated_operations', AArgs.Find('gated_operations').Clone);
    if AArgs.Find('allow_self_review') <> nil then
      LReq.Add('allow_self_review', JsonBool(AArgs, 'allow_self_review', False));
    LReq.Add('updated_by', IfThen(LConfirmed, 'operator-via-' + FAgentId, FAgentId));
    Result := FClient.PostJson('/api/studio/collab/config', LReq);
  finally
    LReq.Free;
  end;
end;

function TStudioMcpEngine.ToolCollabListReviews(const AArgs: TJSONObject): TJSONObject;
var
  LUrl: String;
begin
  LUrl := '/api/studio/collab/reviews';
  AppendQueryParam(LUrl, 'state', JsonStr(AArgs, 'state', 'all'));
  AppendQueryParam(LUrl, 'producer', JsonStr(AArgs, 'producer_agent_id', ''));
  AppendQueryParam(LUrl, 'reviewer', JsonStr(AArgs, 'reviewer_agent_id', ''));
  AppendQueryParam(LUrl, 'operation', JsonStr(AArgs, 'operation', ''));
  AppendQueryParam(LUrl, 'limit', IntToStr(Max(1, Min(200, JsonInt(AArgs, 'limit', 30)))));
  AppendQueryParam(LUrl, 'offset', IntToStr(Max(0, JsonInt(AArgs, 'offset', 0))));
  Result := FClient.GetJson(LUrl);
end;

function TStudioMcpEngine.ToolCollabPullPending(const AArgs: TJSONObject): TJSONObject;
var
  LReq, LRes: TJSONObject;
  LWaitSec: Integer;
  LDeadline: QWord;
begin
  LWaitSec := Max(0, Min(120, JsonInt(AArgs, 'wait_sec', 0)));
  LDeadline := GetTickCount64 + QWord(LWaitSec) * 1000;
  repeat
    LReq := TJSONObject.Create;
    try
      LReq.Add('agent_id', JsonStr(AArgs, 'agent_id', FAgentId));
      LReq.Add('claim', JsonBool(AArgs, 'claim', True));
      if JsonStr(AArgs, 'operation', '') <> '' then
        LReq.Add('operation', JsonStr(AArgs, 'operation', ''));
      if JsonStr(AArgs, 'review_id', '') <> '' then
        LReq.Add('review_id', JsonStr(AArgs, 'review_id', ''));
      LRes := FClient.PostJson('/api/studio/collab/pull', LReq);
    finally
      LReq.Free;
    end;
    if LRes.Get('found', False) or (LWaitSec <= 0) or (GetTickCount64 >= LDeadline) then
      Exit(LRes);
    LRes.Free;
    Sleep(500);
  until False;
end;

function TStudioMcpEngine.ToolCollabComment(const AArgs: TJSONObject): TJSONObject;
var
  LReq: TJSONObject;
begin
  LReq := TJSONObject.Create;
  try
    LReq.Add('review_id', JsonStr(AArgs, 'review_id', ''));
    LReq.Add('body', JsonStr(AArgs, 'body', ''));
    LReq.Add('agent_id', JsonStr(AArgs, 'agent_id', FAgentId));
    LReq.Add('role', JsonStr(AArgs, 'role', FAgentRole));
    LReq.Add('severity', JsonStr(AArgs, 'severity', 'info'));
    if JsonStr(AArgs, 'part', '') <> '' then LReq.Add('part', JsonStr(AArgs, 'part', ''));
    if AArgs.Find('bar_start') <> nil then LReq.Add('bar_start', JsonInt(AArgs, 'bar_start', -1));
    if AArgs.Find('bar_end') <> nil then LReq.Add('bar_end', JsonInt(AArgs, 'bar_end', -1));
    if (AArgs.Find('suggested_changes') <> nil) and (AArgs.Find('suggested_changes').JSONType = jtObject) then
      LReq.Add('suggested_changes', AArgs.Find('suggested_changes').Clone);
    Result := FClient.PostJson('/api/studio/collab/comment', LReq);
  finally
    LReq.Free;
  end;
end;

function TStudioMcpEngine.ToolCollabCloseReview(const AArgs: TJSONObject): TJSONObject;
var
  LReq: TJSONObject;
begin
  LReq := TJSONObject.Create;
  try
    LReq.Add('review_id', JsonStr(AArgs, 'review_id', ''));
    LReq.Add('verdict', JsonStr(AArgs, 'verdict', 'approved'));
    LReq.Add('summary', JsonStr(AArgs, 'summary', ''));
    LReq.Add('agent_id', JsonStr(AArgs, 'agent_id', FAgentId));
    LReq.Add('role', JsonStr(AArgs, 'role', IfThen(FAgentRole = 'operator', 'operator', 'collaborator')));
    if (AArgs.Find('suggested_actions') <> nil) and (AArgs.Find('suggested_actions').JSONType = jtArray) then
      LReq.Add('suggested_actions', AArgs.Find('suggested_actions').Clone);
    Result := FClient.PostJson('/api/studio/collab/close', LReq);
  finally
    LReq.Free;
  end;
end;

function TStudioMcpEngine.ToolCollabAwaitRelease(const AArgs: TJSONObject): TJSONObject;
begin
  Result := AwaitCollabReleaseInternal(
    JsonStr(AArgs, 'review_id', ''),
    JsonInt(AArgs, 'max_wait_sec', 300),
    JsonInt(AArgs, 'poll_interval_ms', 750));
end;

function TStudioMcpEngine.ToolCollabReleaseLock(const AArgs: TJSONObject): TJSONObject;
var
  LReq: TJSONObject;
begin
  LReq := TJSONObject.Create;
  try
    LReq.Add('review_id', JsonStr(AArgs, 'review_id', ''));
    LReq.Add('action', JsonStr(AArgs, 'action', 'force_release'));
    LReq.Add('reason', JsonStr(AArgs, 'reason', 'Lock released via MCP'));
    LReq.Add('agent_id', JsonStr(AArgs, 'agent_id', FAgentId));
    Result := FClient.PostJson('/api/studio/collab/release', LReq);
  finally
    LReq.Free;
  end;
end;

{ ==== DISPATCHER & MCP PROTOCOL ==== }

function TStudioMcpEngine.ReadResourceUri(const AUri: String): TJSONObject;
var
  LEmpty: TJSONObject;
begin
  LEmpty := TJSONObject.Create;
  try
    if AUri = 'pythian://studio/overview' then
      Result := ToolOverview
    else if AUri = 'pythian://studio/instruments' then
      Result := ToolCatalogInstruments(LEmpty)
    else if AUri = 'pythian://studio/tone-presets' then
      Result := ToolToneRigPresets(LEmpty)
    else if AUri = 'pythian://studio/collab/status' then
      Result := ToolCollabStatus
    else
      raise EAudio.Create('Unknown MCP resource URI: ' + AUri);
  finally
    LEmpty.Free;
  end;
end;

function TStudioMcpEngine.DispatchTool(const AName: String;
  const AArgs: TJSONObject): TJSONObject;
begin
  if AName = 'studio_overview' then Exit(ToolOverview);
  if AName = 'studio_catalog_instruments' then Exit(ToolCatalogInstruments(AArgs));
  if AName = 'studio_tone_rig_presets' then Exit(ToolToneRigPresets(AArgs));
  if AName = 'studio_preflight' then Exit(ToolPreflight(AArgs));

  if AName = 'studio_library_list' then Exit(ToolLibraryList(AArgs));
  if AName = 'studio_library_scan' then Exit(ToolLibraryScan(AArgs));
  if AName = 'studio_library_import_file' then Exit(ToolLibraryImportFile(AArgs));
  if AName = 'studio_library_import_url' then Exit(ToolLibraryImportUrl(AArgs));
  if AName = 'studio_library_waveform' then Exit(ToolLibraryWaveform(AArgs));
  if AName = 'studio_library_delete' then Exit(ToolLibraryDelete(AArgs));
  if AName = 'studio_clip_xray' then Exit(ToolClipXRay(AArgs));

  if AName = 'studio_clips_list' then Exit(ToolClipsList(AArgs));
  if AName = 'studio_clip_save' then Exit(ToolClipSave(AArgs));
  if AName = 'studio_clip_delete' then Exit(ToolClipDelete(AArgs));

  if AName = 'studio_styles_list' then Exit(ToolStylesList(AArgs));
  if AName = 'studio_style_save' then Exit(ToolStyleSave(AArgs));
  if AName = 'studio_style_rename' then Exit(ToolStyleRename(AArgs));
  if AName = 'studio_style_delete' then Exit(ToolStyleDelete(AArgs));
  if AName = 'studio_learn_clip' then Exit(ToolLearnClip(AArgs));
  if AName = 'studio_learn_bulk_style' then Exit(ToolLearnBulkStyle(AArgs));

  if AName = 'studio_generate_from_style' then Exit(ToolGenerateFromStyle(AArgs));
  if AName = 'studio_blend_styles' then Exit(ToolBlendStyles(AArgs));
  if AName = 'studio_batch_generate' then Exit(ToolBatchGenerate(AArgs));
  if AName = 'studio_reperform' then Exit(ToolReperform(AArgs));
  if AName = 'studio_batch_reperform' then Exit(ToolBatchReperform(AArgs));
  if AName = 'studio_tone_preview' then Exit(ToolTonePreview(AArgs));
  if AName = 'studio_resolve_multigraph' then Exit(ToolResolveMultigraph(AArgs));

  if AName = 'studio_inpaint_history' then Exit(ToolInpaintHistory(AArgs));
  if AName = 'studio_inpaint' then Exit(ToolInpaint(AArgs));
  if AName = 'studio_revert' then Exit(ToolRevert(AArgs));
  if AName = 'studio_inpaint_compare' then Exit(ToolInpaintCompare(AArgs));

  if AName = 'studio_masters_list' then Exit(ToolMastersList(AArgs));
  if AName = 'studio_master_create' then Exit(ToolMasterCreate(AArgs));
  if AName = 'studio_batch_master' then Exit(ToolBatchMaster(AArgs));
  if AName = 'studio_master_manage' then Exit(ToolMasterManage(AArgs));
  if AName = 'studio_audio_metrics' then Exit(ToolAudioMetrics(AArgs));

  if AName = 'studio_jobs_list' then Exit(ToolJobsList(AArgs));
  if AName = 'studio_job_get' then Exit(ToolJobGet(AArgs));
  if AName = 'studio_wait_jobs' then Exit(ToolWaitJobs(AArgs));
  if AName = 'studio_job_cancel' then Exit(ToolJobCancel(AArgs));
  if AName = 'studio_job_xray' then Exit(ToolJobXRay(AArgs));
  if AName = 'studio_job_rate' then Exit(ToolJobRate(AArgs));
  if AName = 'studio_job_delete' then Exit(ToolJobDelete(AArgs));
  if AName = 'studio_albums_list' then Exit(ToolAlbumsList(AArgs));
  if AName = 'studio_album_manage' then Exit(ToolAlbumManage(AArgs));

  if AName = 'studio_project_get' then Exit(ToolProjectGet(AArgs));
  if AName = 'studio_project_save' then Exit(ToolProjectSave(AArgs));
  if AName = 'studio_listen_queue' then Exit(ToolListenQueue(AArgs));

  if AName = 'collab_status' then Exit(ToolCollabStatus);
  if AName = 'collab_configure' then Exit(ToolCollabConfigure(AArgs));
  if AName = 'collab_list_reviews' then Exit(ToolCollabListReviews(AArgs));
  if AName = 'collab_pull_pending' then Exit(ToolCollabPullPending(AArgs));
  if AName = 'collab_comment' then Exit(ToolCollabComment(AArgs));
  if AName = 'collab_close_review' then Exit(ToolCollabCloseReview(AArgs));
  if AName = 'collab_await_release' then Exit(ToolCollabAwaitRelease(AArgs));
  if AName = 'collab_release_lock' then Exit(ToolCollabReleaseLock(AArgs));

  raise EAudio.Create('Unknown MCP tool: ' + AName);
end;

function TStudioMcpEngine.MakeJsonRpcResult(const AId: TJSONData;
  const AResult: TJSONObject): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('jsonrpc', '2.0');
  if AId <> nil then Result.Add('id', AId.Clone) else Result.Add('id', TJSONNull.Create);
  Result.Add('result', AResult);
end;

function TStudioMcpEngine.MakeJsonRpcError(const AId: TJSONData;
  const ACode: Integer; const AMessage: String): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('jsonrpc', '2.0');
  if AId <> nil then Result.Add('id', AId.Clone) else Result.Add('id', TJSONNull.Create);
  Result.Add('error', TJSONObject.Create(['code', ACode, 'message', AMessage]));
end;

function TStudioMcpEngine.HandleJsonRpc(const AReqObj: TJSONObject): TJSONObject;
var
  LMethod, LToolName, LUri, LPromptName, LOutText: String;
  LId, LParamsNode, LArgsNode: TJSONData;
  LParams, LArgs, LRes, LToolOut, LContentItem: TJSONObject;
  LContents: TJSONArray;
  LOwnsArgs: Boolean;
begin
  Result := nil;
  if AReqObj = nil then
    Exit(MakeJsonRpcError(nil, -32600, 'Invalid JSON-RPC request'));

  LId := AReqObj.Find('id');
  LMethod := Trim(AReqObj.Get('method', ''));
  if (Pos('notifications/', LMethod) = 1) or (LId = nil) then
    Exit(nil); { JSON-RPC notifications expect no reply }

  LParams := nil;
  LParamsNode := AReqObj.Find('params');
  if (LParamsNode <> nil) and (LParamsNode.JSONType = jtObject) then
    LParams := TJSONObject(LParamsNode);

  try
    if LMethod = 'initialize' then
    begin
      LRes := TJSONObject.Create;
      LRes.Add('protocolVersion', StudioMcpProtocolVersion);
      LRes.Add('capabilities', TJSONObject.Create([
        'tools', TJSONObject.Create(['listChanged', False]),
        'resources', TJSONObject.Create(['subscribe', False, 'listChanged', False]),
        'prompts', TJSONObject.Create(['listChanged', False])
      ]));
      LRes.Add('serverInfo', TJSONObject.Create([
        'name', StudioMcpServerName,
        'version', StudioMcpServerVersion
      ]));
      LRes.Add('instructions', BuildStudioMcpInstructions);
      Exit(MakeJsonRpcResult(LId, LRes));
    end
    else if LMethod = 'ping' then
    begin
      Exit(MakeJsonRpcResult(LId, TJSONObject.Create));
    end
    else if LMethod = 'tools/list' then
    begin
      LRes := TJSONObject.Create;
      LRes.Add('tools', BuildStudioMcpToolsList);
      Exit(MakeJsonRpcResult(LId, LRes));
    end
    else if LMethod = 'tools/call' then
    begin
      Need(LParams <> nil, 'tools/call requires params');
      LToolName := Trim(LParams.Get('name', ''));
      Need(LToolName <> '', 'tools/call requires tool name');
      LArgsNode := LParams.Find('arguments');
      LOwnsArgs := False;
      if (LArgsNode <> nil) and (LArgsNode.JSONType = jtObject) then
        LArgs := TJSONObject(LArgsNode)
      else
      begin
        LArgs := TJSONObject.Create;
        LOwnsArgs := True;
      end;
      try
        try
          LToolOut := DispatchTool(LToolName, LArgs);
          try
            LOutText := WriteNativeJSON(LToolOut, CMaxMcpJsonBytes);
            LContentItem := TJSONObject.Create(['type', 'text', 'text', LOutText]);
            LContents := TJSONArray.Create;
            LContents.Add(LContentItem);
            LRes := TJSONObject.Create;
            LRes.Add('content', LContents);
            LRes.Add('structuredContent', LToolOut.Clone);
            LRes.Add('isError', False);
            Exit(MakeJsonRpcResult(LId, LRes));
          finally
            LToolOut.Free;
          end;
        except
          on E: Exception do
          begin
            LToolOut := TJSONObject.Create(['error', E.Message, 'tool', LToolName]);
            try
              LOutText := WriteNativeJSON(LToolOut, 65536);
            finally
              LToolOut.Free;
            end;
            LContentItem := TJSONObject.Create(['type', 'text', 'text', LOutText]);
            LContents := TJSONArray.Create;
            LContents.Add(LContentItem);
            LRes := TJSONObject.Create;
            LRes.Add('content', LContents);
            LRes.Add('isError', True);
            Exit(MakeJsonRpcResult(LId, LRes));
          end;
        end;
      finally
        if LOwnsArgs then LArgs.Free;
      end;
    end
    else if LMethod = 'resources/list' then
    begin
      LRes := TJSONObject.Create;
      LRes.Add('resources', BuildStudioMcpResourcesList);
      Exit(MakeJsonRpcResult(LId, LRes));
    end
    else if LMethod = 'resources/read' then
    begin
      Need(LParams <> nil, 'resources/read requires params');
      LUri := Trim(LParams.Get('uri', ''));
      Need(LUri <> '', 'resources/read requires uri');
      LToolOut := ReadResourceUri(LUri);
      try
        LOutText := WriteNativeJSON(LToolOut, CMaxMcpJsonBytes);
      finally
        LToolOut.Free;
      end;
      LContents := TJSONArray.Create;
      LContents.Add(TJSONObject.Create([
        'uri', LUri,
        'mimeType', 'application/json',
        'text', LOutText
      ]));
      LRes := TJSONObject.Create;
      LRes.Add('contents', LContents);
      Exit(MakeJsonRpcResult(LId, LRes));
    end
    else if LMethod = 'prompts/list' then
    begin
      LRes := TJSONObject.Create;
      LRes.Add('prompts', BuildStudioMcpPromptsList);
      Exit(MakeJsonRpcResult(LId, LRes));
    end
    else if LMethod = 'prompts/get' then
    begin
      Need(LParams <> nil, 'prompts/get requires params');
      LPromptName := Trim(LParams.Get('name', ''));
      LArgs := nil;
      if (LParams.Find('arguments') <> nil) and (LParams.Find('arguments').JSONType = jtObject) then
        LArgs := LParams.Objects['arguments'];
      LRes := BuildStudioMcpPromptContent(LPromptName, LArgs);
      Exit(MakeJsonRpcResult(LId, LRes));
    end
    else
      Exit(MakeJsonRpcError(LId, -32601, 'Method not found: ' + LMethod));
  except
    on E: Exception do
      Exit(MakeJsonRpcError(LId, -32603, E.Message));
  end;
end;

function TStudioMcpEngine.HandleJsonRpcText(const ARawText: String): String;
var
  LData: TJSONData;
  LResp: TJSONObject;
begin
  Result := '';
  if Trim(ARawText) = '' then Exit;
  LData := nil;
  LResp := nil;
  try
    try
      LData := GetJSON(ARawText);
    except
      on E: Exception do
      begin
        LResp := MakeJsonRpcError(nil, -32700, 'Parse error: ' + E.Message);
        Result := WriteNativeJSON(LResp, 65536);
        Exit;
      end;
    end;
    if (LData = nil) or (LData.JSONType <> jtObject) then
    begin
      LResp := MakeJsonRpcError(nil, -32600, 'JSON-RPC request must be an object');
      Result := WriteNativeJSON(LResp, 65536);
      Exit;
    end;
    LResp := HandleJsonRpc(TJSONObject(LData));
    if LResp <> nil then
      Result := WriteNativeJSON(LResp, CMaxMcpJsonBytes);
  finally
    LResp.Free;
    LData.Free;
  end;
end;

end.
