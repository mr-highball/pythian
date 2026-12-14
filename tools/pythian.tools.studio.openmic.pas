(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.studio.openmic;

{$mode delphi}
{$H+}

interface

uses
  Classes,
  fpjson,
  pythian.audio;

const
  StudioOpenMicSessionFormat = 'pythian.studio.openmic.session.v1';
  StudioOpenMicFeedFormat = 'pythian.studio.openmic.feed.v1';

type
  EOpenMicStageLocked = class(EAudio);
  EOpenMicForbidden = class(EAudio);
  EOpenMicNotFound = class(EAudio);

function ListOpenMicSessions(const ACatalogRoot: String): TJSONObject;
function CreateOpenMicSession(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
function GetOpenMicSession(const ACatalogRoot, ASessionId: String): TJSONObject;
function UpdateOpenMicSession(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
function SetOpenMicStageMic(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;

function JoinOpenMicSession(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
function SetOpenMicParticipantReady(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
function InspectOpenMicReferences(const ACatalogRoot, ASessionId: String): TJSONObject;

function SubmitOpenMicPart(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
function GetOpenMicPartScore(const ACatalogRoot, ASessionId, ARoleId: String;
  const ATake: Integer = 0): TJSONObject;
function UpdateOpenMicMixControl(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
function SetOpenMicVocalFx(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
function AuditOpenMicSessionAudio(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
function PostOpenMicFeedNote(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
function RequestOpenMicPublish(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
function PublishOpenMicSessionToStage(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
function StartOpenMicPublishAsync(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;

function OpenOpenMicAudioStream(const ACatalogRoot, ASessionId, ARoleId: String;
  const ATake: Integer; out AHash: String): TStream;

implementation

uses
  {$IFDEF MSWINDOWS}Windows, {$ENDIF}
  SysUtils,
  StrUtils,
  DateUtils,
  Math,
  SyncObjs,
  jsonparser,
  pythian.acoustic.profile,
  pythian.percussion,
  pythian.phys.types,
  pythian.phys.render,
  pythian.phys.drum.types,
  pythian.tone.rig,
  pythian.mastering,
  pythian.hash,
  pythian.wave,
  pythian.wave.read,
  pythian.wave.stream,
  pythian.vocal.blueprint,
  pythian.openmic.score,
  pythian.tools.json,
  pythian.tools.path,
  pythian.tools.listen.assets,
  pythian.tools.studio.collab,
  pythian.tools.studio.jobs,
  pythian.tools.studio.clips,
  pythian.tools.studio.styles,
  pythian.tools.studio.style.evidence,
  pythian.tools.studio.&library,
  pythian.tools.studio.metrics,
  pythian.tools.studio.vocal.master;

const
  CRoleIds: array[0..7] of String = (
    'bass', 'harmony', 'lead', 'drums', 'vocal', 'aux1', 'aux2', 'producer'
  );
  CRoleLabels: array[0..7] of String = (
    'Bass', 'Harmony / Rhythm', 'Lead', 'Drums / Percussion',
    'Vocal / Lyrics', 'Aux 1 (Keys/Synth)', 'Aux 2 (Pad/FX)', 'Producer / Critic'
  );

var
  GOpenMicLock: TCriticalSection = nil;
  GOpenMicSeq: Int64 = 0;

function OpenMicNowMs: Int64;
{$IFDEF MSWINDOWS}
var
  FT: TFileTime;
  LI: ULARGE_INTEGER;
begin
  GetSystemTimeAsFileTime(FT);
  LI.LowPart := FT.dwLowDateTime;
  LI.HighPart := FT.dwHighDateTime;
  Result := Int64((LI.QuadPart - 116444736000000000) div 10000);
end;
{$ELSE}
begin
  Result := DateTimeToUnix(Now, False) * 1000;
end;
{$ENDIF}

function ClampD(const V, AMin, AMax: Double): Double; inline;
begin
  if IsNan(V) or IsInfinite(V) then Exit(AMin);
  if V < AMin then Exit(AMin);
  if V > AMax then Exit(AMax);
  Result := V;
end;

function Round2(const V: Double): Double; inline;
begin
  if IsNan(V) or IsInfinite(V) then Exit(0.0);
  Result := Round(V * 100.0) / 100.0;
end;

function SafeSessionId(const AId: String): Boolean;
var
  I: Integer;
begin
  Result := (Length(AId) >= 3) and (Length(AId) <= 96);
  if not Result then Exit;
  for I := 1 to Length(AId) do
    if not (AId[I] in ['a'..'z', 'A'..'Z', '0'..'9', '-', '_']) then
      Exit(False);
end;

function OpenMicRoot(const ACatalogRoot: String): String;
begin
  Result := IncludeTrailingPathDelimiter(ExpandFileName(ACatalogRoot)) +
    'studio' + PathDelim + 'openmic';
end;

function SessionDir(const ACatalogRoot, ASessionId: String): String;
begin
  if not SafeSessionId(ASessionId) then
    raise EOpenMicNotFound.Create('Invalid Open Mic session id');
  Result := OpenMicRoot(ACatalogRoot) + PathDelim + ASessionId;
end;

function SessionFilePath(const ACatalogRoot, ASessionId: String): String;
begin
  Result := SessionDir(ACatalogRoot, ASessionId) + PathDelim + 'session.json';
end;

function FeedFilePath(const ACatalogRoot, ASessionId: String): String;
begin
  Result := SessionDir(ACatalogRoot, ASessionId) + PathDelim + 'feed.json';
end;

function PartDir(const ACatalogRoot, ASessionId, ARoleId: String): String;
begin
  Result := SessionDir(ACatalogRoot, ASessionId) + PathDelim + 'parts' +
    PathDelim + NormalizeOpenMicRoleId(ARoleId);
end;

function MixWavPath(const ACatalogRoot, ASessionId: String): String;
begin
  Result := SessionDir(ACatalogRoot, ASessionId) + PathDelim + 'mix' +
    PathDelim + 'rehearsal-mix.wav';
end;

function TakeScorePath(const ACatalogRoot, ASessionId, ARoleId: String;
  const ATake: Integer): String;
begin
  Result := PartDir(ACatalogRoot, ASessionId, ARoleId) + PathDelim +
    Format('take-%.3d.json', [ATake]);
end;

function TakeWavPath(const ACatalogRoot, ASessionId, ARoleId: String;
  const ATake: Integer): String;
begin
  Result := PartDir(ACatalogRoot, ASessionId, ARoleId) + PathDelim +
    Format('take-%.3d.wav', [ATake]);
end;

function TakeDrumSubWavPath(const ACatalogRoot, ASessionId: String;
  const ATake, ASubIdx: Integer): String;
const
  CSuffix: array[0..2] of String = ('kick', 'snare', 'hat');
begin
  Result := PartDir(ACatalogRoot, ASessionId, 'drums') + PathDelim +
    Format('take-%.3d-%s.wav', [ATake, CSuffix[ASubIdx]]);
end;

function IsValidOpenMicRole(const ARoleId: String): Boolean;
var
  I: Integer;
  R: String;
begin
  R := NormalizeOpenMicRoleId(ARoleId);
  for I := 0 to High(CRoleIds) do
    if CRoleIds[I] = R then Exit(True);
  Result := False;
end;

function LoadSessionObject(const ACatalogRoot, ASessionId: String): TJSONObject;
var
  LPath: String;
begin
  LPath := SessionFilePath(ACatalogRoot, ASessionId);
  if not FileExists(LPath) then
    raise EOpenMicNotFound.Create('Open Mic session not found: ' + ASessionId);
  Result := ReadStudioJSON(LPath);
end;

procedure SaveSessionObject(const ACatalogRoot, ASessionId: String;
  const ASession: TJSONObject);
begin
  ForceDirectories(SessionDir(ACatalogRoot, ASessionId));
  ASession.Int64s['updated_at_ms'] := OpenMicNowMs;
  ReplaceStudioJSON(SessionFilePath(ACatalogRoot, ASessionId), ASession);
end;

function LoadFeedObject(const ACatalogRoot, ASessionId: String): TJSONObject;
var
  LPath: String;
begin
  LPath := FeedFilePath(ACatalogRoot, ASessionId);
  if FileExists(LPath) then
    Result := ReadStudioJSON(LPath)
  else
  begin
    Result := TJSONObject.Create;
    Result.Add('format', StudioOpenMicFeedFormat);
    Result.Add('session_id', ASessionId);
    Result.Add('notes', TJSONArray.Create);
  end;
end;

procedure AppendFeedEntry(const ACatalogRoot, ASessionId, AAuthor, AAuthorType,
  ARoleId, AMessage: String; const ABarStart: Integer = 0;
  const ABarEnd: Integer = 0; const ATake: Integer = 0);
var
  LFeed, LEntry: TJSONObject;
  LNotes: TJSONArray;
  LNow: Int64;
begin
  LFeed := LoadFeedObject(ACatalogRoot, ASessionId);
  try
    LNotes := LFeed.Arrays['notes'];
    while LNotes.Count >= 200 do
      LNotes.Delete(0);
    LNow := OpenMicNowMs;
    Inc(GOpenMicSeq);
    LEntry := TJSONObject.Create;
    LEntry.Add('note_id', Format('note-%d-%d', [LNow, GOpenMicSeq]));
    LEntry.Add('author', AAuthor);
    LEntry.Add('author_type', AAuthorType);
    LEntry.Add('role_id', NormalizeOpenMicRoleId(ARoleId));
    LEntry.Add('bar_start', ABarStart);
    LEntry.Add('bar_end', ABarEnd);
    LEntry.Add('take', ATake);
    LEntry.Add('message', Copy(Trim(AMessage), 1, 2000));
    LEntry.Add('created_at_ms', LNow);
    LNotes.Add(LEntry);
    ForceDirectories(SessionDir(ACatalogRoot, ASessionId));
    ReplaceStudioJSON(FeedFilePath(ACatalogRoot, ASessionId), LFeed);
  finally
    LFeed.Free;
  end;
end;

function FindRoleObj(const ASession: TJSONObject; const ARoleId: String): TJSONObject;
var
  LRoles: TJSONArray;
  R: String;
  I: Integer;
begin
  Result := nil;
  R := NormalizeOpenMicRoleId(ARoleId);
  if (ASession = nil) or (ASession.Find('roles') = nil) then Exit;
  LRoles := ASession.Arrays['roles'];
  for I := 0 to LRoles.Count - 1 do
    if LRoles.Objects[I].Get('role_id', '') = R then
      Exit(LRoles.Objects[I]);
end;

function FindParticipantObj(const ASession: TJSONObject;
  const AAgentId: String): TJSONObject;
var
  LParts: TJSONArray;
  LTgt: String;
  I: Integer;
begin
  Result := nil;
  LTgt := LowerCase(Trim(AAgentId));
  if (ASession = nil) or (ASession.Find('participants') = nil) or (LTgt = '') then Exit;
  LParts := ASession.Arrays['participants'];
  for I := 0 to LParts.Count - 1 do
    if LowerCase(LParts.Objects[I].Get('agent_id', '')) = LTgt then
      Exit(LParts.Objects[I]);
end;

function ParseKeyTonicPc(const AKeyStr: String): Integer;
var
  S: String;
begin
  S := UpperCase(Trim(AKeyStr));
  if S = '' then Exit(0);
  if (Copy(S, 1, 2) = 'C#') or (Copy(S, 1, 2) = 'DB') then Exit(1);
  if (Copy(S, 1, 2) = 'D#') or (Copy(S, 1, 2) = 'EB') then Exit(3);
  if (Copy(S, 1, 2) = 'F#') or (Copy(S, 1, 2) = 'GB') then Exit(6);
  if (Copy(S, 1, 2) = 'G#') or (Copy(S, 1, 2) = 'AB') then Exit(8);
  if (Copy(S, 1, 2) = 'A#') or (Copy(S, 1, 2) = 'BB') then Exit(10);
  case S[1] of
    'C': Result := 0;
    'D': Result := 2;
    'E': Result := 4;
    'F': Result := 5;
    'G': Result := 7;
    'A': Result := 9;
    'B': Result := 11;
  else
    Result := 0;
  end;
end;

function ParseQualityStr(const S: String; const ADefault: TPhysicalQualityTier): TPhysicalQualityTier;
var
  K: String;
begin
  K := LowerCase(Trim(S));
  if K = 'draft' then Result := pqtDraft
  else if K = 'studio' then Result := pqtStudio
  else if K = 'luthiery' then Result := pqtLuthiery
  else Result := ADefault;
end;

procedure ComputeReadinessSnapshot(const ACatalogRoot: String;
  const ASession: TJSONObject; out AReqCount, AReadyCount: Integer;
  out AAllReady, ACollabEnabled: Boolean; out ACollabTimeoutMin: Double;
  out AMissingAgents: TStringList);
var
  LRoles: TJSONArray;
  LRole, LPart, LCollabCfg: TJSONObject;
  LReqAgents: TStringList;
  LAssign: String;
  I, J: Integer;
  LHasOpenReq, LHasAnyOpenReady: Boolean;
begin
  AReqCount := 0;
  AReadyCount := 0;
  AAllReady := False;
  ACollabEnabled := False;
  ACollabTimeoutMin := 30.0;
  AMissingAgents := TStringList.Create;
  AMissingAgents.CaseSensitive := False;
  AMissingAgents.Duplicates := dupIgnore;

  LCollabCfg := ReadStudioCollabConfig(ACatalogRoot);
  try
    ACollabEnabled := LCollabCfg.Get('enabled', False);
    ACollabTimeoutMin := LCollabCfg.Get('timeout_minutes', 30.0);
  finally
    LCollabCfg.Free;
  end;

  LReqAgents := TStringList.Create;
  LReqAgents.CaseSensitive := False;
  LReqAgents.Duplicates := dupIgnore;
  try
    LHasOpenReq := False;
    if ASession.Find('roles') <> nil then
    begin
      LRoles := ASession.Arrays['roles'];
      for I := 0 to LRoles.Count - 1 do
      begin
        LRole := LRoles.Objects[I];
        if not LRole.Get('required', False) then Continue;
        LAssign := LowerCase(Trim(LRole.Get('assigned_agent_id', '')));
        if (LAssign = '') or (LAssign = 'off') then Continue;
        if LAssign = 'open' then
          LHasOpenReq := True
        else
          LReqAgents.Add(LAssign);
      end;
    end;

    if LReqAgents.Count > 0 then
    begin
      AReqCount := LReqAgents.Count;
      for I := 0 to LReqAgents.Count - 1 do
      begin
        LPart := FindParticipantObj(ASession, LReqAgents[I]);
        if (LPart <> nil) and LPart.Get('ready', False) then
          Inc(AReadyCount)
        else
          AMissingAgents.Add(LReqAgents[I]);
      end;
      AAllReady := (AReadyCount >= AReqCount);
    end
    else
    begin
      AReqCount := 1;
      LHasAnyOpenReady := False;
      if ASession.Find('participants') <> nil then
        for J := 0 to ASession.Arrays['participants'].Count - 1 do
          if ASession.Arrays['participants'].Objects[J].Get('ready', False) then
          begin
            LHasAnyOpenReady := True;
            Inc(AReadyCount);
          end;
      AAllReady := LHasAnyOpenReady;
      if not AAllReady then
      begin
        if LHasOpenReq then AMissingAgents.Add('any_open_agent')
        else AMissingAgents.Add('participant');
      end;
    end;
  finally
    LReqAgents.Free;
  end;
end;

procedure RefreshStageReadinessState(const ACatalogRoot: String;
  const ASession: TJSONObject);
var
  LReqCnt, LReadyCnt: Integer;
  LAllReady, LCollabOn: Boolean;
  LCollabMin: Double;
  LMissing: TStringList;
  LState: String;
begin
  LState := ASession.Get('stage_state', 'lobby');
  ComputeReadinessSnapshot(ACatalogRoot, ASession, LReqCnt, LReadyCnt,
    LAllReady, LCollabOn, LCollabMin, LMissing);
  try
    if (LState = 'lobby') and LAllReady then
      ASession.Strings['stage_state'] := 'armed'
    else if (LState = 'armed') and (not LAllReady) then
      ASession.Strings['stage_state'] := 'lobby';
  finally
    LMissing.Free;
  end;
end;

function NormalizeVoiceProfileKey(const ARaw: String): String;
var
  K: String;
begin
  K := LowerCase(Trim(ARaw));
  if (K = 'female_soprano') or (K = 'female_mezzo_rock') or (K = 'female_alto_warm') or
     (K = 'male_tenor_rock') or (K = 'male_baritone_deep') or (K = 'male_bass_gravel') or
     (K = 'androgynous_ethereal') or (K = 'duet_call_response') then
    Result := K
  else
    Result := 'auto';
end;

function DescribeVoiceProfileJSON(const AProfile, ANotes: String): TJSONObject;
var
  K, LLabel, LGuide: String;
  LMinMidi, LMaxMidi: Integer;
begin
  K := NormalizeVoiceProfileKey(AProfile);
  LMinMidi := 55; LMaxMidi := 74;
  LLabel := 'Auto (Match Genre & Key)';
  LGuide := 'Choose natural singer register and tone matching the session style prompt and key.';
  if K = 'female_soprano' then
  begin
    LMinMidi := 62; LMaxMidi := 81;
    LLabel := 'Female Soprano (Bright & Soaring, D4-A5)';
    LGuide := 'Bright agile female lead soprano; clear upper-register hooks, crisp diction, airy chorus sustain.';
  end
  else if K = 'female_mezzo_rock' then
  begin
    LMinMidi := 55; LMaxMidi := 76;
    LLabel := 'Female Mezzo-Rock (Punchy & Gritty, G3-E5)';
    LGuide := 'Powerful rock/desert female mezzo chest-mix belt; punchy mid-register phrasing locked to snare/kick.';
  end
  else if K = 'female_alto_warm' then
  begin
    LMinMidi := 52; LMaxMidi := 72;
    LLabel := 'Female Alto (Warm & Smoky, E3-C5)';
    LGuide := 'Rich low-register smoky contralto/alto; soulful warm chest voice, intimate verses, grounded delivery.';
  end
  else if K = 'male_tenor_rock' then
  begin
    LMinMidi := 52; LMaxMidi := 71;
    LLabel := 'Male Tenor (High Rock / Belter, E3-B4)';
    LGuide := 'Cutting rock tenor lead; soaring high choruses with energetic grit and clear consonant attack.';
  end
  else if K = 'male_baritone_deep' then
  begin
    LMinMidi := 45; LMaxMidi := 64;
    LLabel := 'Male Baritone (Deep & Commanding, A2-E4)';
    LGuide := 'Deep resonant male baritone; authoritative low-mid chest voice that sits cleanly below crunchy guitars.';
  end
  else if K = 'male_bass_gravel' then
  begin
    LMinMidi := 40; LMaxMidi := 58;
    LLabel := 'Male Bass (Heavy Gravel / Doom, E2-Bb3)';
    LGuide := 'Low gravelly bass voice for doom/stoner/heavy passages; unhurried resonant phrasing on strong downbeats.';
  end
  else if K = 'androgynous_ethereal' then
  begin
    LMinMidi := 57; LMaxMidi := 77;
    LLabel := 'Ethereal / Androgynous (Airy & Dreamy, A3-F5)';
    LGuide := 'Breathy dreamy voice for chillwave/shoegaze/space rock; smooth legato phrasing with atmospheric tails.';
  end
  else if K = 'duet_call_response' then
  begin
    LMinMidi := 48; LMaxMidi := 76;
    LLabel := 'Duet / Call & Response (Dual Register, C3-E5)';
    LGuide := 'Alternating low/high call-and-response vocal lines (verse vs chorus harmony/response).';
  end;

  Result := TJSONObject.Create;
  Result.Add('profile_id', K);
  Result.Add('label', LLabel);
  Result.Add('recommended_midi_min', LMinMidi);
  Result.Add('recommended_midi_max', LMaxMidi);
  Result.Add('delivery_guidance', LGuide);
  Result.Add('operator_voice_notes', Trim(ANotes));
end;

function BuildEnrichedSessionResponse(const ACatalogRoot, ASessionId: String;
  const ASession: TJSONObject): TJSONObject;
var
  LReqCnt, LReadyCnt, I: Integer;
  LAllReady, LCollabOn: Boolean;
  LCollabMin: Double;
  LMissing: TStringList;
  LMissArr: TJSONArray;
  LFeed, LReadyObj: TJSONObject;
begin
  Result := TJSONObject(ASession.Clone);
  ComputeReadinessSnapshot(ACatalogRoot, ASession, LReqCnt, LReadyCnt,
    LAllReady, LCollabOn, LCollabMin, LMissing);
  try
    LReadyObj := TJSONObject.Create;
    LReadyObj.Add('required_agents', LReqCnt);
    LReadyObj.Add('ready_agents', LReadyCnt);
    LReadyObj.Add('all_ready', LAllReady);
    LReadyObj.Add('collab_mode_enabled', LCollabOn);
    LReadyObj.Add('collab_timeout_minutes', Round2(LCollabMin));
    LReadyObj.Add('can_open_mic', LAllReady and
      ((not ASession.Get('require_collab_mode', True)) or LCollabOn));
    LMissArr := TJSONArray.Create;
    for I := 0 to LMissing.Count - 1 do
      LMissArr.Add(LMissing[I]);
    LReadyObj.Add('missing_agents', LMissArr);
    Result.Delete('readiness');
    Result.Add('readiness', LReadyObj);
  finally
    LMissing.Free;
  end;
  Result.Delete('has_rehearsal_mix');
  Result.Add('has_rehearsal_mix', FileExists(MixWavPath(ACatalogRoot, ASessionId)));
  Result.Delete('vocal_voice_guidance');
  Result.Add('vocal_voice_guidance', DescribeVoiceProfileJSON(
    ASession.Get('vocal_voice_profile', 'auto'),
    ASession.Get('vocal_voice_notes', '')));

  LFeed := LoadFeedObject(ACatalogRoot, ASessionId);
  try
    Result.Delete('feed');
    Result.Add('feed', LFeed.Arrays['notes'].Clone);
  finally
    LFeed.Free;
  end;
end;

procedure WriteStereoFloatWavFile(const APath: String;
  const ASamples: TPhysFloatSamples; const ASampleRate: Integer;
  const AFrameCount: Int64);
var
  LFs: TFileStream;
  LSink: TStreamAudioSink;
  LWriter: TWavePcm16Writer;
  LBuf: TAudioSamples;
  I: Int64;
  LHash: String;
  LHashFs: TFileStream;
begin
  ForceDirectories(ExtractFileDir(APath));
  SetLength(LBuf, SizeInt(AFrameCount) * 2);
  for I := 0 to AFrameCount - 1 do
  begin
    if SizeInt(I) * 2 + 1 < Length(ASamples) then
    begin
      LBuf[SizeInt(I) * 2] := ASamples[SizeInt(I) * 2];
      LBuf[SizeInt(I) * 2 + 1] := ASamples[SizeInt(I) * 2 + 1];
    end;
  end;
  LFs := TFileStream.Create(APath, fmCreate);
  LSink := TStreamAudioSink.Create(LFs);
  LWriter := nil;
  try
    LWriter := TWavePcm16Writer.Create(LSink, ASampleRate, 2, AFrameCount);
    LWriter.AppendSamples(LBuf);
    LWriter.Finish;
  finally
    LWriter.Free;
    LSink.Free;
    LFs.Free;
  end;
  { Persist canonical SHA-256 sidecar so browser/HTTP streaming verifies cleanly in O(1) }
  LFs := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
  try
    LHash := Sha256Stream(LFs, LFs.Size);
  finally
    LFs.Free;
  end;
  LHashFs := TFileStream.Create(APath + '.sha256', fmCreate);
  try
    if Length(LHash) > 0 then
      LHashFs.WriteBuffer(LHash[1], Length(LHash));
  finally
    LHashFs.Free;
  end;
end;

function ComputeOrReadWavSha256(const AWavPath: String; const AStream: TFileStream): String;
var
  LSidePath: String;
  LSl: TStringList;
  LS: String;
begin
  Result := '';
  LSidePath := AWavPath + '.sha256';
  if FileExists(LSidePath) and (FileAge(LSidePath) >= FileAge(AWavPath)) then
  begin
    LSl := TStringList.Create;
    try
      LSl.LoadFromFile(LSidePath);
      LS := LowerCase(Trim(LSl.Text));
      if Length(LS) = 64 then Exit(LS);
    finally
      LSl.Free;
    end;
  end;
  AStream.Position := 0;
  Result := Sha256Stream(AStream, AStream.Size);
  AStream.Position := 0;
end;

procedure UpdateOpenMicPublishProgress(const ACatalogRoot, ASessionId, AState,
  AStage: String; const ADone, ATotal: Integer; const AError: String = '');
var
  LSess: TJSONObject;
  LPubObj: TJSONObject;
begin
  GOpenMicLock.Enter;
  try
    if not FileExists(SessionFilePath(ACatalogRoot, ASessionId)) then Exit;
    LSess := LoadSessionObject(ACatalogRoot, ASessionId);
    try
      LPubObj := TJSONObject.Create;
      LPubObj.Add('state', AState);
      LPubObj.Add('stage', AStage);
      LPubObj.Add('done', ADone);
      LPubObj.Add('total', Max(1, ATotal));
      LPubObj.Add('pct', Min(100, Max(0, Round(100.0 * ADone / Max(1, ATotal)))));
      LPubObj.Add('error', Copy(AError, 1, 400));
      LPubObj.Add('updated_at_ms', OpenMicNowMs);
      LSess.Delete('publish_progress');
      LSess.Add('publish_progress', LPubObj);
      SaveSessionObject(ACatalogRoot, ASessionId, LSess);
    finally
      LSess.Free;
    end;
  finally
    GOpenMicLock.Leave;
  end;
end;

function ReadStereoWavToFloats(const APath: String; out ASampleRate: Integer): TPhysFloatSamples;
var
  LFs: TFileStream;
  LReader: TWaveFrameReader;
  LClip: TAudioClip;
  I: Integer;
begin
  Result := nil;
  ASampleRate := 48000;
  if not FileExists(APath) then Exit;
  LFs := TFileStream.Create(APath, fmOpenRead or fmShareDenyWrite);
  LReader := nil;
  LClip := nil;
  try
    LReader := TWaveFrameReader.Create(LFs);
    ASampleRate := LReader.SampleRate;
    LClip := LReader.ReadClip(0, Integer(Min(LReader.FrameCount, Int64(High(Integer) div 4))));
    SetLength(Result, SizeInt(LClip.FrameCount) * 2);
    for I := 0 to LClip.FrameCount - 1 do
    begin
      Result[SizeInt(I) * 2] := LClip.SampleAt(I, 0);
      if LClip.Channels >= 2 then
        Result[SizeInt(I) * 2 + 1] := LClip.SampleAt(I, 1)
      else
        Result[SizeInt(I) * 2 + 1] := LClip.SampleAt(I, 0);
    end;
  finally
    LClip.Free;
    LReader.Free;
    LFs.Free;
  end;
end;

function RebuildRehearsalMix(const ACatalogRoot, ASessionId: String;
  const ASession: TJSONObject; out APeakDbFs: Double): Boolean;
var
  LTb: TOpenMicTimebase;
  LTotalFrames, F: Int64;
  LMix, LStem: TPhysFloatSamples;
  LRoles: TJSONArray;
  LRole: TJSONObject;
  LRoleId, LWav: String;
  I, LTake, LSr, LStemFrames, LActiveCnt: Integer;
  LHasSolo: Boolean;
  LGain, LPan01, LGainL, LGainR, LVL, LVR, LPeak: Double;
begin
  Result := False;
  APeakDbFs := -120.0;
  LTb := ParseOpenMicTimebaseJSON(ASession.Objects['timebase']);
  LTotalFrames := OpenMicTimebaseTotalFrames(LTb);
  SetLength(LMix, SizeInt(LTotalFrames) * 2);
  LRoles := ASession.Arrays['roles'];

  LHasSolo := False;
  for I := 0 to LRoles.Count - 1 do
    if LRoles.Objects[I].Get('solo', False) and
       (LRoles.Objects[I].Get('current_take', 0) > 0) then
      LHasSolo := True;

  LActiveCnt := 0;
  for I := 0 to LRoles.Count - 1 do
  begin
    LRole := LRoles.Objects[I];
    LRoleId := LRole.Get('role_id', '');
    LTake := LRole.Get('current_take', 0);
    if (LTake <= 0) or (LRoleId = 'producer') then Continue;
    if LRole.Get('muted', False) then Continue;
    if LHasSolo and (not LRole.Get('solo', False)) then Continue;
    LWav := TakeWavPath(ACatalogRoot, ASessionId, LRoleId, LTake);
    if not FileExists(LWav) then Continue;

    LStem := ReadStereoWavToFloats(LWav, LSr);
    LStemFrames := Length(LStem) div 2;
    if LStemFrames <= 0 then Continue;
    Inc(LActiveCnt);

    LGain := Power(10.0, ClampD(LRole.Get('gain_db', 0.0), -36.0, 12.0) / 20.0);
    LPan01 := (ClampD(LRole.Get('pan', 0.0), -1.0, 1.0) + 1.0) * 0.5;
    LGainL := LGain * Cos(LPan01 * Pi * 0.5) * 1.41421356;
    LGainR := LGain * Sin(LPan01 * Pi * 0.5) * 1.41421356;
    for F := 0 to Min(LTotalFrames, Int64(LStemFrames)) - 1 do
    begin
      LMix[SizeInt(F) * 2] := LMix[SizeInt(F) * 2] + ToFloat32(ToFloat64(LStem[SizeInt(F) * 2]) * LGainL);
      LMix[SizeInt(F) * 2 + 1] := LMix[SizeInt(F) * 2 + 1] + ToFloat32(ToFloat64(LStem[SizeInt(F) * 2 + 1]) * LGainR);
    end;
  end;

  if LActiveCnt = 0 then Exit;

  LPeak := 0.0;
  for F := 0 to LTotalFrames - 1 do
  begin
    LVL := ToFloat64(LMix[SizeInt(F) * 2]);
    LVR := ToFloat64(LMix[SizeInt(F) * 2 + 1]);
    if LVL > 0.88 then LVL := 0.88 + 0.10 * Tanh((LVL - 0.88) / 0.10)
    else if LVL < -0.88 then LVL := -0.88 + 0.10 * Tanh((LVL + 0.88) / 0.10);
    if LVR > 0.88 then LVR := 0.88 + 0.10 * Tanh((LVR - 0.88) / 0.10)
    else if LVR < -0.88 then LVR := -0.88 + 0.10 * Tanh((LVR + 0.88) / 0.10);
    LMix[SizeInt(F) * 2] := ToFloat32(LVL);
    LMix[SizeInt(F) * 2 + 1] := ToFloat32(LVR);
    if Abs(LVL) > LPeak then LPeak := Abs(LVL);
    if Abs(LVR) > LPeak then LPeak := Abs(LVR);
  end;
  if LPeak > 1E-7 then APeakDbFs := Round2(20.0 * Log10(LPeak));

  WriteStereoFloatWavFile(MixWavPath(ACatalogRoot, ASessionId), LMix, LTb.SampleRate, LTotalFrames);
  Result := True;
end;

function LoadAllCurrentPartScores(const ACatalogRoot, ASessionId: String;
  const ASession: TJSONObject): TOpenMicPartScores;
var
  LRoles: TJSONArray;
  LRole, LJson: TJSONObject;
  LRoleId, LPath: String;
  I, LTake, LIdx: Integer;
begin
  Result := nil;
  LRoles := ASession.Arrays['roles'];
  for I := 0 to LRoles.Count - 1 do
  begin
    LRole := LRoles.Objects[I];
    LRoleId := LRole.Get('role_id', '');
    LTake := LRole.Get('current_take', 0);
    if (LTake <= 0) or (LRoleId = 'producer') then Continue;
    LPath := TakeScorePath(ACatalogRoot, ASessionId, LRoleId, LTake);
    if not FileExists(LPath) then Continue;
    LJson := ReadStudioJSON(LPath);
    try
      LIdx := Length(Result);
      SetLength(Result, LIdx + 1);
      Result[LIdx] := ParseOpenMicPartJSON(LJson, LRoleId);
    finally
      LJson.Free;
    end;
  end;
end;

function BuildNormalizedRolesArray(const ABody: TJSONObject;
  const AExisting: TJSONArray): TJSONArray;
var
  I, J: Integer;
  LRoleId, LAssign, LVocalMode, LVocalWriter: String;
  LRoleObj, LInObj, LExObj: TJSONObject;
  LInArr: TJSONArray;
  LReq: Boolean;
begin
  Result := TJSONArray.Create;
  LInArr := nil;
  if (ABody <> nil) and (ABody.Find('roles') <> nil) and (ABody.Find('roles').JSONType = jtArray) then
    LInArr := ABody.Arrays['roles'];
  LVocalMode := 'off';
  LVocalWriter := '';
  if ABody <> nil then
  begin
    LVocalMode := LowerCase(Trim(ABody.Get('vocal_mode', 'off')));
    LVocalWriter := Trim(ABody.Get('vocal_writer_agent_id', ''));
  end;

  for I := 0 to High(CRoleIds) do
  begin
    LRoleId := CRoleIds[I];
    LExObj := nil;
    if AExisting <> nil then
      for J := 0 to AExisting.Count - 1 do
        if AExisting.Objects[J].Get('role_id', '') = LRoleId then
        begin
          LExObj := AExisting.Objects[J];
          Break;
        end;

    LInObj := nil;
    if LInArr <> nil then
      for J := 0 to LInArr.Count - 1 do
        if (LInArr.Items[J].JSONType = jtObject) and
           (NormalizeOpenMicRoleId(LInArr.Objects[J].Get('role_id', '')) = LRoleId) then
        begin
          LInObj := LInArr.Objects[J];
          Break;
        end;

    if LExObj <> nil then
      LRoleObj := TJSONObject(LExObj.Clone)
    else
    begin
      LRoleObj := TJSONObject.Create;
      LRoleObj.Add('role_id', LRoleId);
      LRoleObj.Add('label', CRoleLabels[I]);
      if (LRoleId = 'bass') or (LRoleId = 'harmony') or (LRoleId = 'lead') or (LRoleId = 'drums') then
      begin
        LRoleObj.Add('assigned_agent_id', 'open');
        LRoleObj.Add('required', True);
      end
      else
      begin
        LRoleObj.Add('assigned_agent_id', 'off');
        LRoleObj.Add('required', False);
      end;
      LRoleObj.Add('current_take', 0);
      LRoleObj.Add('take_count', 0);
      LRoleObj.Add('gain_db', 0.0);
      if LRoleId = 'harmony' then LRoleObj.Add('pan', -0.35)
      else if LRoleId = 'lead' then LRoleObj.Add('pan', 0.30)
      else LRoleObj.Add('pan', 0.0);
      LRoleObj.Add('muted', False);
      LRoleObj.Add('solo', False);
      LRoleObj.Add('instrument_id', '');
      LRoleObj.Add('last_agent_id', '');
      LRoleObj.Add('last_updated_ms', Int64(0));
      LRoleObj.Add('summary', '');
    end;

    if LInObj <> nil then
    begin
      if LInObj.Find('assigned_agent_id') <> nil then
      begin
        LAssign := Trim(LInObj.Get('assigned_agent_id', ''));
        if LAssign = '' then LAssign := 'off';
        LRoleObj.Strings['assigned_agent_id'] := LAssign;
      end;
      if LInObj.Find('required') <> nil then
        LRoleObj.Booleans['required'] := LInObj.Get('required', False);
      if LInObj.Find('gain_db') <> nil then
        LRoleObj.Floats['gain_db'] := Round2(ClampD(LInObj.Get('gain_db', 0.0), -36.0, 12.0));
      if LInObj.Find('pan') <> nil then
        LRoleObj.Floats['pan'] := Round2(ClampD(LInObj.Get('pan', 0.0), -1.0, 1.0));
      if LInObj.Find('muted') <> nil then
        LRoleObj.Booleans['muted'] := LInObj.Get('muted', False);
      if LInObj.Find('solo') <> nil then
        LRoleObj.Booleans['solo'] := LInObj.Get('solo', False);
    end;

    { Sync vocal role assignment with operator vocal options when provided }
    if (LRoleId = 'vocal') and (ABody <> nil) and (ABody.Find('vocal_mode') <> nil) then
    begin
      if (LVocalMode = 'off') or (LVocalMode = '') then
      begin
        LRoleObj.Strings['assigned_agent_id'] := 'off';
        LRoleObj.Booleans['required'] := False;
      end
      else
      begin
        if LVocalWriter <> '' then
          LRoleObj.Strings['assigned_agent_id'] := LVocalWriter
        else if (LRoleObj.Get('assigned_agent_id', '') = 'off') or
                (LRoleObj.Get('assigned_agent_id', '') = '') then
          LRoleObj.Strings['assigned_agent_id'] := 'open';
        if (LInObj = nil) or (LInObj.Find('required') = nil) then
          LRoleObj.Booleans['required'] := True;
      end;
    end;

    LReq := LRoleObj.Get('required', False);
    LAssign := LowerCase(Trim(LRoleObj.Get('assigned_agent_id', 'off')));
    if (LAssign = '') or (LAssign = 'off') then
      LRoleObj.Booleans['required'] := False
    else
      LRoleObj.Booleans['required'] := LReq;

    Result.Add(LRoleObj);
  end;
end;

function BuildNormalizedRefsObj(const ABody: TJSONObject;
  const AExisting: TJSONObject): TJSONObject;
var
  LIn: TJSONObject;

  procedure CopyStrArray(const AField: String);
  var
    LSrc, LDst: TJSONArray;
    I: Integer;
    S: String;
  begin
    LDst := TJSONArray.Create;
    LSrc := nil;
    if (LIn <> nil) and (LIn.Find(AField) <> nil) and (LIn.Find(AField).JSONType = jtArray) then
      LSrc := LIn.Arrays[AField]
    else if (AExisting <> nil) and (AExisting.Find(AField) <> nil) and
            (AExisting.Find(AField).JSONType = jtArray) then
      LSrc := AExisting.Arrays[AField];
    if LSrc <> nil then
      for I := 0 to Min(63, LSrc.Count - 1) do
      begin
        S := Trim(LSrc.Items[I].AsString);
        if S <> '' then LDst.Add(S);
      end;
    Result.Add(AField, LDst);
  end;

begin
  Result := TJSONObject.Create;
  LIn := nil;
  if (ABody <> nil) and (ABody.Find('references') <> nil) and
     (ABody.Find('references').JSONType = jtObject) then
    LIn := ABody.Objects['references'];
  CopyStrArray('audio_entries');
  CopyStrArray('clips');
  CopyStrArray('style_ids');
end;

function BuildNormalizedRulesArray(const ABody: TJSONObject;
  const AExisting: TJSONArray): TJSONArray;
var
  LSrc: TJSONArray;
  I: Integer;
  S: String;
begin
  Result := TJSONArray.Create;
  LSrc := nil;
  if (ABody <> nil) and (ABody.Find('rules') <> nil) and (ABody.Find('rules').JSONType = jtArray) then
    LSrc := ABody.Arrays['rules']
  else if AExisting <> nil then
    LSrc := AExisting;
  if LSrc <> nil then
    for I := 0 to Min(31, LSrc.Count - 1) do
    begin
      S := Copy(Trim(LSrc.Items[I].AsString), 1, 400);
      if S <> '' then Result.Add(S);
    end;
end;

function ListOpenMicSessions(const ACatalogRoot: String): TJSONObject;
var
  LRoot, LDir: String;
  LRec: TSearchRec;
  LSessions: TJSONArray;
  LSess, LRow: TJSONObject;
  LReqCnt, LReadyCnt, LTakeTotal, I: Integer;
  LAllReady, LCollabOn: Boolean;
  LCollabMin: Double;
  LMissing: TStringList;
begin
  Result := TJSONObject.Create;
  LSessions := TJSONArray.Create;
  Result.Add('format', StudioOpenMicSessionFormat);
  Result.Add('sessions', LSessions);
  LRoot := OpenMicRoot(ACatalogRoot);
  if not DirectoryExists(LRoot) then Exit;

  GOpenMicLock.Enter;
  try
    if FindFirst(LRoot + PathDelim + '*', faDirectory, LRec) = 0 then
    begin
      try
        repeat
          if (LRec.Attr and faDirectory <> 0) and SafeSessionId(LRec.Name) then
          begin
            LDir := LRoot + PathDelim + LRec.Name + PathDelim + 'session.json';
            if FileExists(LDir) then
            begin
              LSess := nil;
              try
                LSess := ReadStudioJSON(LDir);
                ComputeReadinessSnapshot(ACatalogRoot, LSess, LReqCnt, LReadyCnt,
                  LAllReady, LCollabOn, LCollabMin, LMissing);
                try
                  LTakeTotal := 0;
                  if LSess.Find('roles') <> nil then
                    for I := 0 to LSess.Arrays['roles'].Count - 1 do
                      Inc(LTakeTotal, LSess.Arrays['roles'].Objects[I].Get('take_count', 0));
                  LRow := TJSONObject.Create;
                  LRow.Add('session_id', LSess.Get('session_id', LRec.Name));
                  LRow.Add('title', LSess.Get('title', 'Untitled Jam'));
                  LRow.Add('stage_state', LSess.Get('stage_state', 'lobby'));
                  LRow.Add('style_prompt', Copy(LSess.Get('style_prompt', ''), 1, 200));
                  LRow.Add('key', LSess.Get('key', 'E minor'));
                  LRow.Add('tempo_bpm', LSess.Objects['timebase'].Get('tempo_bpm', 96.0));
                  LRow.Add('total_bars', LSess.Objects['timebase'].Get('total_bars', 16));
                  LRow.Add('vocal_mode', LSess.Get('vocal_mode', 'off'));
                  LRow.Add('required_agents', LReqCnt);
                  LRow.Add('ready_agents', LReadyCnt);
                  LRow.Add('all_ready', LAllReady);
                  LRow.Add('total_takes', LTakeTotal);
                  LRow.Add('published_job_id', LSess.Get('published_job_id', ''));
                  LRow.Add('created_at_ms', LSess.Get('created_at_ms', Int64(0)));
                  LRow.Add('updated_at_ms', LSess.Get('updated_at_ms', Int64(0)));
                  LSessions.Add(LRow);
                finally
                  LMissing.Free;
                end;
              except
                { Skip malformed session directory cleanly }
              end;
              LSess.Free;
            end;
          end;
        until FindNext(LRec) <> 0;
      finally
        SysUtils.FindClose(LRec);
      end;
    end;
  finally
    GOpenMicLock.Leave;
  end;
  Result.Add('count', LSessions.Count);
end;

function CreateOpenMicSession(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LSessId, LTitle, LKey, LVocalMode, LReqQual, LPubQual, LMasterPreset: String;
  LSess, LCollabCfg: TJSONObject;
  LTb: TOpenMicTimebase;
  LNow: Int64;
  LTimeoutMin: Double;
begin
  if ABody = nil then
    raise EAudio.Create('Open Mic session creation requires a JSON body');
  GOpenMicLock.Enter;
  try
    LNow := OpenMicNowMs;
    Inc(GOpenMicSeq);
    LSessId := Format('openmic-%d-%d', [LNow, GOpenMicSeq]);
    LTitle := Copy(Trim(ABody.Get('title', 'Open Mic Jam Session')), 1, 160);
    if LTitle = '' then LTitle := 'Open Mic Jam Session';
    LKey := Copy(Trim(ABody.Get('key', 'E minor')), 1, 32);

    if (ABody.Find('timebase') <> nil) and (ABody.Find('timebase').JSONType = jtObject) then
      LTb := ParseOpenMicTimebaseJSON(ABody.Objects['timebase'])
    else
      LTb := ParseOpenMicTimebaseJSON(ABody);
    if (ABody.Find('tonic_pc') = nil) and (LKey <> '') then
      LTb.TonicPitchClass := ParseKeyTonicPc(LKey);

    LVocalMode := LowerCase(Trim(ABody.Get('vocal_mode', 'off')));
    if (LVocalMode <> 'off') and (LVocalMode <> 'guide_only') and
       (LVocalMode <> 'external_voice_stem') then
      LVocalMode := 'off';

    LReqQual := LowerCase(Trim(ABody.Get('rehearsal_quality', 'draft')));
    if (LReqQual <> 'draft') and (LReqQual <> 'studio') and (LReqQual <> 'luthiery') then
      LReqQual := 'draft';
    LPubQual := LowerCase(Trim(ABody.Get('publish_quality', 'studio')));
    if (LPubQual <> 'draft') and (LPubQual <> 'studio') and (LPubQual <> 'luthiery') then
      LPubQual := 'studio';
    LMasterPreset := LowerCase(Trim(ABody.Get('master_preset', 'warm_analog')));

    LCollabCfg := ReadStudioCollabConfig(ACatalogRoot);
    try
      LTimeoutMin := ABody.Get('collab_timeout_minutes', LCollabCfg.Get('timeout_minutes', 30.0));
    finally
      LCollabCfg.Free;
    end;
    LTimeoutMin := ClampD(LTimeoutMin, 0.5, 1440.0);

    LSess := TJSONObject.Create;
    try
      LSess.Add('format', StudioOpenMicSessionFormat);
      LSess.Add('session_id', LSessId);
      LSess.Add('title', LTitle);
      LSess.Add('style_prompt', Copy(Trim(ABody.Get('style_prompt', '')), 1, 4000));
      LSess.Add('rules', BuildNormalizedRulesArray(ABody, nil));
      LSess.Add('key', LKey);
      LSess.Add('timebase', EncodeOpenMicTimebaseJSON(LTb));
      LSess.Add('rehearsal_quality', LReqQual);
      LSess.Add('publish_quality', LPubQual);
      LSess.Add('master_preset', LMasterPreset);
      LSess.Add('physical_strings', ABody.Get('physical_strings', True));
      LSess.Add('physical_drums', ABody.Get('physical_drums', True));
      LSess.Add('vocal_mode', LVocalMode);
      LSess.Add('vocal_writer_agent_id', Trim(ABody.Get('vocal_writer_agent_id', '')));
      LSess.Add('vocal_voice_profile', NormalizeVoiceProfileKey(ABody.Get('vocal_voice_profile', 'auto')));
      LSess.Add('vocal_voice_notes', Copy(Trim(ABody.Get('vocal_voice_notes', '')), 1, 1000));
      LSess.Add('vocal_theme_prompt', Copy(Trim(ABody.Get('vocal_theme_prompt', '')), 1, 4000));
      LSess.Add('references', BuildNormalizedRefsObj(ABody, nil));
      LSess.Add('roles', BuildNormalizedRolesArray(ABody, nil));
      LSess.Add('participants', TJSONArray.Create);
      LSess.Add('stage_state', 'lobby');
      LSess.Add('require_collab_mode', ABody.Get('require_collab_mode', True));
      LSess.Add('collab_timeout_minutes', Round2(LTimeoutMin));
      LSess.Add('operator_override_ready', False);
      LSess.Add('mic_opened_at_ms', Int64(0));
      LSess.Add('mic_closed_at_ms', Int64(0));
      LSess.Add('publish_requested_by', '');
      LSess.Add('publish_request_note', '');
      LSess.Add('publish_requested_at_ms', Int64(0));
      LSess.Add('published_job_id', '');
      LSess.Add('published_at_ms', Int64(0));
      LSess.Add('created_at_ms', LNow);
      LSess.Add('updated_at_ms', LNow);

      SaveSessionObject(ACatalogRoot, LSessId, LSess);
      AppendFeedEntry(ACatalogRoot, LSessId, 'operator', 'operator', '',
        'Session created: "' + LTitle + '". Waiting for band participants in Green Room.');
      Result := BuildEnrichedSessionResponse(ACatalogRoot, LSessId, LSess);
    finally
      LSess.Free;
    end;
  finally
    GOpenMicLock.Leave;
  end;
end;

function GetOpenMicSession(const ACatalogRoot, ASessionId: String): TJSONObject;
var
  LSess: TJSONObject;
begin
  GOpenMicLock.Enter;
  try
    LSess := LoadSessionObject(ACatalogRoot, ASessionId);
    try
      Result := BuildEnrichedSessionResponse(ACatalogRoot, ASessionId, LSess);
    finally
      LSess.Free;
    end;
  finally
    GOpenMicLock.Leave;
  end;
end;

function UpdateOpenMicSession(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LSessId, LKey, LVocalMode: String;
  LSess: TJSONObject;
  LTb: TOpenMicTimebase;
  LRolesNew: TJSONArray;
  LRefsNew: TJSONObject;
  LRulesNew: TJSONArray;
begin
  if ABody = nil then raise EAudio.Create('Update requires a JSON body');
  LSessId := Trim(ABody.Get('session_id', ''));
  GOpenMicLock.Enter;
  try
    LSess := LoadSessionObject(ACatalogRoot, LSessId);
    try
      if ABody.Find('title') <> nil then
        LSess.Strings['title'] := Copy(Trim(ABody.Get('title', LSess.Get('title', ''))), 1, 160);
      if ABody.Find('style_prompt') <> nil then
        LSess.Strings['style_prompt'] := Copy(Trim(ABody.Get('style_prompt', '')), 1, 4000);
      if ABody.Find('rules') <> nil then
      begin
        LRulesNew := BuildNormalizedRulesArray(ABody, LSess.Arrays['rules']);
        LSess.Delete('rules');
        LSess.Add('rules', LRulesNew);
      end;
      if ABody.Find('key') <> nil then
      begin
        LKey := Copy(Trim(ABody.Get('key', 'E minor')), 1, 32);
        LSess.Strings['key'] := LKey;
      end;
      if (ABody.Find('timebase') <> nil) or (ABody.Find('tempo_bpm') <> nil) or
         (ABody.Find('total_bars') <> nil) then
      begin
        if (ABody.Find('timebase') <> nil) and (ABody.Find('timebase').JSONType = jtObject) then
          LTb := ParseOpenMicTimebaseJSON(ABody.Objects['timebase'])
        else
        begin
          LTb := ParseOpenMicTimebaseJSON(LSess.Objects['timebase']);
          if ABody.Find('tempo_bpm') <> nil then
            LTb.TempoBpm := ClampD(ABody.Get('tempo_bpm', LTb.TempoBpm), 35.0, 260.0);
          if ABody.Find('total_bars') <> nil then
            LTb.TotalBars := Max(1, Min(512, ABody.Get('total_bars', LTb.TotalBars)));
          if ABody.Find('tail_seconds') <> nil then
            LTb.TailSeconds := ClampD(ABody.Get('tail_seconds', LTb.TailSeconds), 0.5, 12.0);
        end;
        LTb.TonicPitchClass := ParseKeyTonicPc(LSess.Get('key', 'E minor'));
        LSess.Delete('timebase');
        LSess.Add('timebase', EncodeOpenMicTimebaseJSON(LTb));
      end;
      if ABody.Find('rehearsal_quality') <> nil then
        LSess.Strings['rehearsal_quality'] := PhysicalQualityTierKey(
          ParseQualityStr(ABody.Get('rehearsal_quality', 'draft'), pqtDraft));
      if ABody.Find('publish_quality') <> nil then
        LSess.Strings['publish_quality'] := PhysicalQualityTierKey(
          ParseQualityStr(ABody.Get('publish_quality', 'studio'), pqtStudio));
      if ABody.Find('master_preset') <> nil then
        LSess.Strings['master_preset'] := LowerCase(Trim(ABody.Get('master_preset', 'warm_analog')));
      if ABody.Find('physical_strings') <> nil then
        LSess.Booleans['physical_strings'] := ABody.Get('physical_strings', True);
      if ABody.Find('physical_drums') <> nil then
        LSess.Booleans['physical_drums'] := ABody.Get('physical_drums', True);
      if ABody.Find('vocal_mode') <> nil then
      begin
        LVocalMode := LowerCase(Trim(ABody.Get('vocal_mode', 'off')));
        if (LVocalMode <> 'off') and (LVocalMode <> 'guide_only') and
           (LVocalMode <> 'external_voice_stem') then
          LVocalMode := 'off';
        LSess.Strings['vocal_mode'] := LVocalMode;
      end;
      if ABody.Find('vocal_writer_agent_id') <> nil then
        LSess.Strings['vocal_writer_agent_id'] := Trim(ABody.Get('vocal_writer_agent_id', ''));
      if ABody.Find('vocal_voice_profile') <> nil then
        LSess.Strings['vocal_voice_profile'] := NormalizeVoiceProfileKey(ABody.Get('vocal_voice_profile', 'auto'));
      if ABody.Find('vocal_voice_notes') <> nil then
        LSess.Strings['vocal_voice_notes'] := Copy(Trim(ABody.Get('vocal_voice_notes', '')), 1, 1000);
      if ABody.Find('vocal_theme_prompt') <> nil then
        LSess.Strings['vocal_theme_prompt'] := Copy(Trim(ABody.Get('vocal_theme_prompt', '')), 1, 4000);
      if ABody.Find('require_collab_mode') <> nil then
        LSess.Booleans['require_collab_mode'] := ABody.Get('require_collab_mode', True);
      if ABody.Find('collab_timeout_minutes') <> nil then
        LSess.Floats['collab_timeout_minutes'] := Round2(ClampD(ABody.Get('collab_timeout_minutes', 30.0), 0.5, 1440.0));
      if ABody.Find('references') <> nil then
      begin
        LRefsNew := BuildNormalizedRefsObj(ABody, LSess.Objects['references']);
        LSess.Delete('references');
        LSess.Add('references', LRefsNew);
      end;
      if (ABody.Find('roles') <> nil) or (ABody.Find('vocal_mode') <> nil) then
      begin
        LRolesNew := BuildNormalizedRolesArray(ABody, LSess.Arrays['roles']);
        LSess.Delete('roles');
        LSess.Add('roles', LRolesNew);
      end;

      RefreshStageReadinessState(ACatalogRoot, LSess);
      SaveSessionObject(ACatalogRoot, LSessId, LSess);
      if (ABody.Find('total_bars') <> nil) or (ABody.Find('tempo_bpm') <> nil) or
         (ABody.Find('key') <> nil) then
        AppendFeedEntry(ACatalogRoot, LSessId, 'operator', 'operator', '',
          Format('Updated session brief: %d bars · %.0f BPM · %s',
            [LSess.Objects['timebase'].Get('total_bars', 16),
             LSess.Objects['timebase'].Get('tempo_bpm', 96.0),
             LSess.Get('key', 'F minor')]));
      Result := BuildEnrichedSessionResponse(ACatalogRoot, LSessId, LSess);
    finally
      LSess.Free;
    end;
  finally
    GOpenMicLock.Leave;
  end;
end;

function SetOpenMicStageMic(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LSessId: String;
  LOpen, LOverride: Boolean;
  LSess: TJSONObject;
  LReqCnt, LReadyCnt: Integer;
  LAllReady, LCollabOn: Boolean;
  LCollabMin: Double;
  LMissing: TStringList;
begin
  if ABody = nil then raise EAudio.Create('Mic switch requires a JSON body');
  LSessId := Trim(ABody.Get('session_id', ''));
  LOpen := ABody.Get('open', True);
  LOverride := ABody.Get('override_ready', False);

  GOpenMicLock.Enter;
  try
    LSess := LoadSessionObject(ACatalogRoot, LSessId);
    try
      if LOpen then
      begin
        ComputeReadinessSnapshot(ACatalogRoot, LSess, LReqCnt, LReadyCnt,
          LAllReady, LCollabOn, LCollabMin, LMissing);
        try
          if LSess.Get('require_collab_mode', True) and (not LCollabOn) and (not LOverride) then
            raise EOpenMicStageLocked.Create(
              'Collab Mode must be enabled before opening the Open Mic stage (enable Collab Mode or pass override_ready=true)');
          if (not LAllReady) and (not LOverride) then
            raise EOpenMicStageLocked.Create(
              'Cannot open mic yet: waiting for required participants to mark Ready (' +
              LMissing.CommaText + ')');
        finally
          LMissing.Free;
        end;
        LSess.Strings['stage_state'] := 'live_jam';
        LSess.Booleans['operator_override_ready'] := LOverride;
        LSess.Int64s['mic_opened_at_ms'] := OpenMicNowMs;
        SaveSessionObject(ACatalogRoot, LSessId, LSess);
        AppendFeedEntry(ACatalogRoot, LSessId, 'operator', 'operator', '',
          'MIC IS LIVE! Stage opened — agents may now lay down tracks and iterate.');
      end
      else
      begin
        if LSess.Get('stage_state', '') = 'live_jam' then
          LSess.Strings['stage_state'] := 'paused';
        LSess.Int64s['mic_closed_at_ms'] := OpenMicNowMs;
        SaveSessionObject(ACatalogRoot, LSessId, LSess);
        AppendFeedEntry(ACatalogRoot, LSessId, 'operator', 'operator', '',
          'Mic muted / stage paused by operator. All takes preserved.');
      end;
      Result := BuildEnrichedSessionResponse(ACatalogRoot, LSessId, LSess);
    finally
      LSess.Free;
    end;
  finally
    GOpenMicLock.Leave;
  end;
end;

function JoinOpenMicSession(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LSessId, LAgentId, LClaimRole, LAssign: String;
  LSess, LPart, LRole: TJSONObject;
  LClaimArr, LParts, LRoles: TJSONArray;
  I, J: Integer;
  LNow: Int64;
begin
  if ABody = nil then raise EAudio.Create('Join requires a JSON body');
  LSessId := Trim(ABody.Get('session_id', ''));
  LAgentId := Trim(ABody.Get('agent_id', ''));
  if LAgentId = '' then raise EAudio.Create('agent_id is required to join Open Mic');

  GOpenMicLock.Enter;
  try
    LSess := LoadSessionObject(ACatalogRoot, LSessId);
    try
      LNow := OpenMicNowMs;
      LPart := FindParticipantObj(LSess, LAgentId);
      if LPart = nil then
      begin
        LPart := TJSONObject.Create;
        LPart.Add('agent_id', LAgentId);
        LPart.Add('joined_at_ms', LNow);
        LPart.Add('ready', False);
        LPart.Add('ready_note', '');
        LPart.Add('last_seen_ms', LNow);
        LPart.Add('claimed_roles', TJSONArray.Create);
        LParts := LSess.Arrays['participants'];
        LParts.Add(LPart);
      end
      else
        LPart.Int64s['last_seen_ms'] := LNow;

      { Claim any requested "open" role(s) }
      if (ABody.Find('claim_roles') <> nil) and (ABody.Find('claim_roles').JSONType = jtArray) then
      begin
        LClaimArr := ABody.Arrays['claim_roles'];
        for I := 0 to LClaimArr.Count - 1 do
        begin
          LClaimRole := NormalizeOpenMicRoleId(LClaimArr.Items[I].AsString);
          LRole := FindRoleObj(LSess, LClaimRole);
          if LRole <> nil then
          begin
            LAssign := LowerCase(Trim(LRole.Get('assigned_agent_id', '')));
            if (LAssign = 'open') or (LAssign = LowerCase(LAgentId)) then
              LRole.Strings['assigned_agent_id'] := LAgentId;
          end;
        end;
      end;

      { Refresh participant's claimed_roles list from the session roster }
      LPart.Delete('claimed_roles');
      LClaimArr := TJSONArray.Create;
      LRoles := LSess.Arrays['roles'];
      for J := 0 to LRoles.Count - 1 do
        if LowerCase(Trim(LRoles.Objects[J].Get('assigned_agent_id', ''))) = LowerCase(LAgentId) then
          LClaimArr.Add(LRoles.Objects[J].Get('role_id', ''));
      LPart.Add('claimed_roles', LClaimArr);

      RefreshStageReadinessState(ACatalogRoot, LSess);
      SaveSessionObject(ACatalogRoot, LSessId, LSess);
      AppendFeedEntry(ACatalogRoot, LSessId, LAgentId, 'agent', '',
        LAgentId + ' entered the Green Room.');
      Result := BuildEnrichedSessionResponse(ACatalogRoot, LSessId, LSess);
    finally
      LSess.Free;
    end;
  finally
    GOpenMicLock.Leave;
  end;
end;

function SetOpenMicParticipantReady(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LSessId, LAgentId, LNote: String;
  LReady: Boolean;
  LSess, LPart: TJSONObject;
  LNow: Int64;
begin
  if ABody = nil then raise EAudio.Create('Ready toggle requires a JSON body');
  LSessId := Trim(ABody.Get('session_id', ''));
  LAgentId := Trim(ABody.Get('agent_id', ''));
  if LAgentId = '' then raise EAudio.Create('agent_id is required');
  LReady := ABody.Get('ready', True);
  LNote := Copy(Trim(ABody.Get('note', ABody.Get('ready_note', ''))), 1, 500);

  GOpenMicLock.Enter;
  try
    LSess := LoadSessionObject(ACatalogRoot, LSessId);
    try
      LNow := OpenMicNowMs;
      LPart := FindParticipantObj(LSess, LAgentId);
      if LPart = nil then
      begin
        LPart := TJSONObject.Create;
        LPart.Add('agent_id', LAgentId);
        LPart.Add('joined_at_ms', LNow);
        LPart.Add('ready', LReady);
        LPart.Add('ready_note', LNote);
        LPart.Add('last_seen_ms', LNow);
        LPart.Add('claimed_roles', TJSONArray.Create);
        LSess.Arrays['participants'].Add(LPart);
      end
      else
      begin
        LPart.Booleans['ready'] := LReady;
        LPart.Strings['ready_note'] := LNote;
        LPart.Int64s['last_seen_ms'] := LNow;
      end;

      RefreshStageReadinessState(ACatalogRoot, LSess);
      SaveSessionObject(ACatalogRoot, LSessId, LSess);
      if LReady then
        AppendFeedEntry(ACatalogRoot, LSessId, LAgentId, 'agent', '',
          LAgentId + ' is READY' + IfThen(LNote <> '', ': ' + LNote, '.'))
      else
        AppendFeedEntry(ACatalogRoot, LSessId, LAgentId, 'agent', '',
          LAgentId + ' stepped back to not-ready.');
      Result := BuildEnrichedSessionResponse(ACatalogRoot, LSessId, LSess);
    finally
      LSess.Free;
    end;
  finally
    GOpenMicLock.Leave;
  end;
end;

{ The saved style is a reference for the writer. Keep the catalog reader
  independent of WFC and never turn a missing observation into a rest.
  Only expose attack positions and supported links, not source notes. }
procedure AddStyleCues(const AStyle, AItem: TJSONObject);
const
  Fields: array[0..2] of String = ('off_beat_entry_ratio', 'sub_beat_run_ratio', 'unison_riff_ratio');
var
  LBank, LCues, LExample: TJSONObject;
  LMotifs, LExamples, LNotes, LLinks, LAttacks: TJSONArray;
  LField: String;
  LData: TJSONData;
  I, J, K: Integer;
  LKnown, LMatches: TStudioLeadSteps;
begin
  if not AItem.Get('has_learned_style', False) then Exit;
  LData := AStyle.FindPath('learned_style.motif_bank');
  if not (LData is TJSONObject) then Exit;
  LBank := TJSONObject(LData);
  if not LBank.Get('valid', False) then Exit;
  LCues := TJSONObject.Create;
  try
    for LField in Fields do
    begin
      LData := LBank.Find(LField);
      if (LData <> nil) and (LData.JSONType = jtNumber) and
        (LData.AsFloat >= 0) and (LData.AsFloat <= 1) then LCues.Add(LField, LData.Clone);
    end;
    if LCues.Count <> 0 then AItem.Add('learned_ratios', LCues.Clone);
  finally
    LCues.Free;
  end;
  if not (LBank.Find('motifs') is TJSONArray) then Exit;
  LMotifs := LBank.Arrays['motifs'];
  for I := 0 to LMotifs.Count - 1 do
  begin
    if not (LMotifs[I] is TJSONObject) or
       not (LMotifs.Objects[I].Find('examples') is TJSONArray) then Continue;
    LExamples := LMotifs.Objects[I].Arrays['examples'];
    for J := 0 to LExamples.Count - 1 do
    begin
      if not (LExamples[J] is TJSONObject) then Continue;
      LExample := LExamples.Objects[J];
      if not (LExample.Find('lead_bass_steps') is TJSONArray) or
         not (LExample.Find('lead_attacks') is TJSONArray) then Continue;
      LNotes := LExample.Arrays['lead_attacks'];
      LLinks := LExample.Arrays['lead_bass_steps'];
      if (LNotes.Count <> 16) or not (LLinks.Count in [1..16]) then Continue;
      try
        LKnown := ReadObservedAttacks(LNotes);
        LMatches := ReadLinkedSteps(LLinks, LKnown, 'bass match');
      except
        on E: EAudio do Continue;
      end;
      if LMatches = [] then Continue;
      LAttacks := TJSONArray.Create;
      try
        for K in LKnown do LAttacks.Add(K);
        AItem.Add('estimated_phrase', TJSONObject.Create(['motif_index', I, 'example_index', J,
          'steps_per_bar', 8, 'bars', 2, 'step_base', 0,
          'lead_attacks', LAttacks.Clone, 'lead_bass_steps', LLinks.Clone]));
        Exit;
      finally
        LAttacks.Free;
      end;
    end;
  end;
end;

function InspectOpenMicReferences(const ACatalogRoot, ASessionId: String): TJSONObject;
var
  LSess, LRefs, LLib, LClips, LStyleMeta, LItem, LRow, LMem: TJSONObject;
  LAudioArr, LClipArr, LStyleArr, LOutAudio, LOutClips, LOutStyles: TJSONArray;
  I, J, LIdx, LSr: Integer;
  LId: String;
begin
  GOpenMicLock.Enter;
  try
    LSess := LoadSessionObject(ACatalogRoot, ASessionId);
  finally
    GOpenMicLock.Leave;
  end;

  Result := TJSONObject.Create;
  try
    Result.Add('session_id', ASessionId);
    Result.Add('title', LSess.Get('title', ''));
    Result.Add('style_prompt', LSess.Get('style_prompt', ''));
    Result.Add('rules', LSess.Arrays['rules'].Clone);
    Result.Add('vocal_mode', LSess.Get('vocal_mode', 'off'));
    Result.Add('vocal_writer_agent_id', LSess.Get('vocal_writer_agent_id', ''));
    Result.Add('vocal_voice_profile', NormalizeVoiceProfileKey(LSess.Get('vocal_voice_profile', 'auto')));
    Result.Add('vocal_voice_notes', LSess.Get('vocal_voice_notes', ''));
    Result.Add('vocal_voice_guidance', DescribeVoiceProfileJSON(
      LSess.Get('vocal_voice_profile', 'auto'),
      LSess.Get('vocal_voice_notes', '')));
    Result.Add('vocal_theme_prompt', LSess.Get('vocal_theme_prompt', ''));
    Result.Add('timebase', LSess.Objects['timebase'].Clone);

    LRefs := LSess.Objects['references'];
    LOutAudio := TJSONArray.Create;
    LOutClips := TJSONArray.Create;
    LOutStyles := TJSONArray.Create;
    Result.Add('audio_references', LOutAudio);
    Result.Add('clip_references', LOutClips);
    Result.Add('style_references', LOutStyles);

    { 1. Library audio entry metadata (collections[].memberships[]) }
    LAudioArr := LRefs.Arrays['audio_entries'];
    if LAudioArr.Count > 0 then
    begin
      LLib := ListStudioLibrary(ACatalogRoot);
      try
        for I := 0 to LAudioArr.Count - 1 do
        begin
          LId := LAudioArr.Items[I].AsString;
          if (LLib.Find('collections') <> nil) and (LLib.Find('collections').JSONType = jtArray) then
          begin
            for J := 0 to LLib.Arrays['collections'].Count - 1 do
            begin
              LRow := LLib.Arrays['collections'].Objects[J];
              if (LRow.Find('memberships') <> nil) and (LRow.Find('memberships').JSONType = jtArray) then
              begin
                for LIdx := 0 to LRow.Arrays['memberships'].Count - 1 do
                begin
                  LMem := LRow.Arrays['memberships'].Objects[LIdx];
                  if (LMem.Get('source_sha256', '') = LId) or
                     (LMem.Get('original_name', '') = LId) then
                  begin
                    LItem := TJSONObject.Create;
                    LItem.Add('source_sha256', LMem.Get('source_sha256', LId));
                    LItem.Add('name', LMem.Get('original_name', LId));
                    LItem.Add('collection', LRow.Get('name', ''));
                    LItem.Add('source_bytes', LMem.Get('source_bytes', Int64(0)));
                    LOutAudio.Add(LItem);
                    Break;
                  end;
                end;
              end;
            end;
          end;
        end;
      finally
        LLib.Free;
      end;
    end;

    { 2. Saved clip references (parent_metadata.title + recipe frame range + classifications) }
    LClipArr := LRefs.Arrays['clips'];
    if LClipArr.Count > 0 then
    begin
      LClips := ListStudioSavedClips(ACatalogRoot);
      try
        for I := 0 to LClipArr.Count - 1 do
        begin
          LId := LClipArr.Items[I].AsString;
          if LClips.Find('clips') <> nil then
            for J := 0 to LClips.Arrays['clips'].Count - 1 do
            begin
              LRow := LClips.Arrays['clips'].Objects[J];
              if LRow.Get('clip_id', '') = LId then
              begin
                LItem := TJSONObject.Create;
                LItem.Add('clip_id', LId);
                if (LRow.Find('parent_metadata') <> nil) and (LRow.Find('parent_metadata').JSONType = jtObject) then
                  LItem.Add('title', LRow.Objects['parent_metadata'].Get('title', LId))
                else
                  LItem.Add('title', LId);
                if (LRow.Find('recipe') <> nil) and (LRow.Find('recipe').JSONType = jtObject) then
                begin
                  LSr := Max(8000, LRow.Objects['recipe'].Get('sample_rate', 48000));
                  LItem.Add('start_sec', Round2(LRow.Objects['recipe'].Get('start_frame', Int64(0)) / LSr));
                  LItem.Add('end_sec', Round2(LRow.Objects['recipe'].Get('end_frame', Int64(0)) / LSr));
                end;
                if (LRow.Find('classifications') <> nil) and (LRow.Find('classifications').JSONType = jtArray) then
                  LItem.Add('classifications', LRow.Arrays['classifications'].Clone);
                LOutClips.Add(LItem);
                Break;
              end;
            end;
        end;
      finally
        LClips.Free;
      end;
    end;

    { 3. Learned Saved Style references }
    LStyleArr := LRefs.Arrays['style_ids'];
    for I := 0 to LStyleArr.Count - 1 do
    begin
      LId := LStyleArr.Items[I].AsString;
      LStyleMeta := nil;
      try
        LStyleMeta := ReadStudioNamedStyle(ACatalogRoot, LId);
        if LStyleMeta <> nil then
        begin
          LItem := TJSONObject.Create;
          try
            LItem.Add('style_id', LId);
            LItem.Add('name', LStyleMeta.Get('name', LId));
            AddStudioStyleSummary(LStyleMeta, LItem);
            AddStyleCues(LStyleMeta, LItem);
            LOutStyles.Add(LItem);
          except
            LItem.Free;
            raise;
          end;
        end;
      except
        { Missing style id skipped safely }
      end;
      LStyleMeta.Free;
    end;
  finally
    LSess.Free;
  end;
end;

function SubmitOpenMicPart(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LSessId, LAgentId, LRoleId, LStageState, LAssigned, LQualStr: String;
  LSess, LRole, LScoreJson, LAuditJson: TJSONObject;
  LTb: TOpenMicTimebase;
  LPartScore: TOpenMicPartScore;
  LRenderRes: TOpenMicStemRenderResult;
  LQuality: TPhysicalQualityTier;
  LAcoustic: TAcousticProfile;
  LNextTake, S: Integer;
  LMixPeakDb: Double;
  LAllParts: TOpenMicPartScores;
  LCrossAudit: TOpenMicCrossPartAudit;
  LSeed: Cardinal;
begin
  if ABody = nil then raise EAudio.Create('Submitting a part requires a JSON body');
  LSessId := Trim(ABody.Get('session_id', ''));
  LAgentId := Trim(ABody.Get('agent_id', ''));
  LRoleId := NormalizeOpenMicRoleId(ABody.Get('role_id', ABody.Get('role', '')));
  if LAgentId = '' then raise EAudio.Create('agent_id is required');
  if (not IsValidOpenMicRole(LRoleId)) or (LRoleId = 'producer') then
    raise EAudio.Create('Invalid musical role_id: ' + LRoleId);

  { 1. Validate Stage Gate + Role Ownership under lock, extract timebase & next take }
  GOpenMicLock.Enter;
  try
    LSess := LoadSessionObject(ACatalogRoot, LSessId);
    try
      LStageState := LSess.Get('stage_state', 'lobby');
      if LStageState <> 'live_jam' then
        raise EOpenMicStageLocked.Create(
          'Open Mic stage is locked (state=' + LStageState +
          '). Wait until all required participants are Ready and the Operator opens the Mic.');

      LRole := FindRoleObj(LSess, LRoleId);
      if LRole = nil then
        raise EAudio.Create('Role not found in session: ' + LRoleId);

      LAssigned := LowerCase(Trim(LRole.Get('assigned_agent_id', 'off')));
      if (LAssigned = '') or (LAssigned = 'off') then
        raise EOpenMicForbidden.Create('Role "' + LRoleId + '" is disabled in this Open Mic session');
      if (LAssigned <> 'open') and (LAssigned <> LowerCase(LAgentId)) then
        raise EOpenMicForbidden.Create(
          'Role "' + LRoleId + '" is assigned to "' + LRole.Get('assigned_agent_id', '') +
          '", not "' + LAgentId + '"');

      LTb := ParseOpenMicTimebaseJSON(LSess.Objects['timebase']);
      LQualStr := Trim(ABody.Get('quality', LSess.Get('rehearsal_quality', 'draft')));
      LQuality := ParseQualityStr(LQualStr, pqtDraft);
      LNextTake := LRole.Get('take_count', 0) + 1;
      LPartScore := ParseOpenMicPartJSON(ABody, LRoleId);
      if ABody.Find('physical_strings') = nil then
        LPartScore.UsePhysicalStrings := LSess.Get('physical_strings', True);
      if ABody.Find('physical_drums') = nil then
        LPartScore.UsePhysicalDrums := LSess.Get('physical_drums', True);
    finally
      LSess.Free;
    end;
  finally
    GOpenMicLock.Leave;
  end;

  { 2. Render full pure-Pascal audio stem OUTSIDE session lock so parallel agents never block each other! }
  LAcoustic := DefaultAcousticProfile;
  LSeed := Cardinal((OpenMicNowMs xor (LNextTake * 7919)) and $7FFFFFFF);
  if LSeed = 0 then LSeed := 1337;
  RenderOpenMicPartStereo(LPartScore, LTb, LQuality, LAcoustic, LSeed, LRenderRes);

  { 3. Persist take score JSON + stem WAV (+ drum sub-stems) and update session & rehearsal mix }
  LScoreJson := EncodeOpenMicPartJSON(LPartScore);
  try
    LScoreJson.Add('session_id', LSessId);
    LScoreJson.Add('take', LNextTake);
    LScoreJson.Add('agent_id', LAgentId);
    LScoreJson.Add('engine_used', LRenderRes.EngineUsed);
    LScoreJson.Add('peak_dbfs', LRenderRes.PeakDbFs);
    LScoreJson.Add('rms_dbfs', LRenderRes.RmsDbFs);
    LScoreJson.Add('created_at_ms', OpenMicNowMs);

    ForceDirectories(PartDir(ACatalogRoot, LSessId, LRoleId));
    ReplaceStudioJSON(TakeScorePath(ACatalogRoot, LSessId, LRoleId, LNextTake), LScoreJson);
    WriteStereoFloatWavFile(TakeWavPath(ACatalogRoot, LSessId, LRoleId, LNextTake),
      LRenderRes.Samples, LRenderRes.SampleRate, LRenderRes.FrameCount);
    if LRenderRes.HasDrumSubStems then
      for S := 0 to 2 do
        WriteStereoFloatWavFile(TakeDrumSubWavPath(ACatalogRoot, LSessId, LNextTake, S),
          LRenderRes.DrumSubStems[S], LRenderRes.SampleRate, LRenderRes.FrameCount);
  finally
    LScoreJson.Free;
  end;

  GOpenMicLock.Enter;
  try
    LSess := LoadSessionObject(ACatalogRoot, LSessId);
    try
      LRole := FindRoleObj(LSess, LRoleId);
      if LRole <> nil then
      begin
        if LowerCase(Trim(LRole.Get('assigned_agent_id', ''))) = 'open' then
          LRole.Strings['assigned_agent_id'] := LAgentId;
        LRole.Integers['take_count'] := Max(LRole.Get('take_count', 0), LNextTake);
        LRole.Integers['current_take'] := LNextTake;
        LRole.Strings['instrument_id'] := LPartScore.InstrumentId;
        LRole.Strings['last_agent_id'] := LAgentId;
        LRole.Int64s['last_updated_ms'] := OpenMicNowMs;
        LRole.Strings['summary'] := LRenderRes.Summary;
      end;

      RebuildRehearsalMix(ACatalogRoot, LSessId, LSess, LMixPeakDb);
      LAllParts := LoadAllCurrentPartScores(ACatalogRoot, LSessId, LSess);
      LCrossAudit := AuditOpenMicCrossPartScores(LAllParts, LTb);
      LAuditJson := EncodeOpenMicCrossPartAuditJSON(LCrossAudit);
      try
        LSess.Delete('last_cross_part_audit');
        LSess.Add('last_cross_part_audit', LAuditJson.Clone);
      finally
        LAuditJson.Free;
      end;

      SaveSessionObject(ACatalogRoot, LSessId, LSess);
      AppendFeedEntry(ACatalogRoot, LSessId, LAgentId, 'agent', LRoleId,
        Format('Laid down %s Take #%d (%s)%s',
          [LRoleId, LNextTake, LRenderRes.Summary,
           IfThen(LPartScore.SummaryNote <> '', ' — ' + LPartScore.SummaryNote, '')]),
        0, 0, LNextTake);

      Result := TJSONObject.Create;
      Result.Add('session_id', LSessId);
      Result.Add('role_id', LRoleId);
      Result.Add('take', LNextTake);
      Result.Add('agent_id', LAgentId);
      Result.Add('engine_used', LRenderRes.EngineUsed);
      Result.Add('event_count', LRenderRes.EventCount);
      Result.Add('peak_dbfs', LRenderRes.PeakDbFs);
      Result.Add('rms_dbfs', LRenderRes.RmsDbFs);
      Result.Add('rehearsal_mix_peak_dbfs', LMixPeakDb);
      Result.Add('summary', LRenderRes.Summary);
      Result.Add('cross_part_audit', EncodeOpenMicCrossPartAuditJSON(LCrossAudit));
    finally
      LSess.Free;
    end;
  finally
    GOpenMicLock.Leave;
  end;
end;

function GetOpenMicPartScore(const ACatalogRoot, ASessionId, ARoleId: String;
  const ATake: Integer): TJSONObject;
var
  LRoleNorm, LPath: String;
  LSess, LRole: TJSONObject;
  LTake: Integer;
begin
  LRoleNorm := NormalizeOpenMicRoleId(ARoleId);
  GOpenMicLock.Enter;
  try
    LSess := LoadSessionObject(ACatalogRoot, ASessionId);
    try
      LRole := FindRoleObj(LSess, LRoleNorm);
      if LRole = nil then
        raise EOpenMicNotFound.Create('Role not found: ' + LRoleNorm);
      LTake := ATake;
      if LTake <= 0 then LTake := LRole.Get('current_take', 0);
      if LTake <= 0 then
      begin
        Result := TJSONObject.Create;
        Result.Add('session_id', ASessionId);
        Result.Add('role_id', LRoleNorm);
        Result.Add('take', 0);
        Result.Add('empty', True);
        Result.Add('notes', TJSONArray.Create);
        Result.Add('drum_hits', TJSONArray.Create);
        Exit;
      end;
      LPath := TakeScorePath(ACatalogRoot, ASessionId, LRoleNorm, LTake);
      if not FileExists(LPath) then
        raise EOpenMicNotFound.Create('Take score not found');
      Result := ReadStudioJSON(LPath);
    finally
      LSess.Free;
    end;
  finally
    GOpenMicLock.Leave;
  end;
end;

function UpdateOpenMicMixControl(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LSessId, LRoleId: String;
  LSess, LRole: TJSONObject;
  LRevTake: Integer;
  LMixPeakDb: Double;
begin
  if ABody = nil then raise EAudio.Create('Mix control requires a JSON body');
  LSessId := Trim(ABody.Get('session_id', ''));
  LRoleId := NormalizeOpenMicRoleId(ABody.Get('role_id', ''));

  GOpenMicLock.Enter;
  try
    LSess := LoadSessionObject(ACatalogRoot, LSessId);
    try
      if LRoleId <> '' then
      begin
        LRole := FindRoleObj(LSess, LRoleId);
        if LRole = nil then
          raise EOpenMicNotFound.Create('Role not found: ' + LRoleId);
        if ABody.Find('gain_db') <> nil then
          LRole.Floats['gain_db'] := Round2(ClampD(ABody.Get('gain_db', 0.0), -36.0, 12.0));
        if ABody.Find('pan') <> nil then
          LRole.Floats['pan'] := Round2(ClampD(ABody.Get('pan', 0.0), -1.0, 1.0));
        if ABody.Find('muted') <> nil then
          LRole.Booleans['muted'] := ABody.Get('muted', False);
        if ABody.Find('solo') <> nil then
          LRole.Booleans['solo'] := ABody.Get('solo', False);
        if ABody.Find('revert_to_take') <> nil then
        begin
          LRevTake := ABody.Get('revert_to_take', 0);
          if (LRevTake >= 1) and (LRevTake <= LRole.Get('take_count', 0)) and
             FileExists(TakeWavPath(ACatalogRoot, LSessId, LRoleId, LRevTake)) then
          begin
            LRole.Integers['current_take'] := LRevTake;
            AppendFeedEntry(ACatalogRoot, LSessId, ABody.Get('agent_id', 'operator'),
              'operator', LRoleId, Format('Reverted %s to Take #%d', [LRoleId, LRevTake]),
              0, 0, LRevTake);
          end
          else
            raise EAudio.Create('Requested revert take does not exist');
        end;
      end;

      RebuildRehearsalMix(ACatalogRoot, LSessId, LSess, LMixPeakDb);
      SaveSessionObject(ACatalogRoot, LSessId, LSess);
      Result := BuildEnrichedSessionResponse(ACatalogRoot, LSessId, LSess);
      Result.Add('rehearsal_mix_peak_dbfs', LMixPeakDb);
    finally
      LSess.Free;
    end;
  finally
    GOpenMicLock.Leave;
  end;
end;

function SetOpenMicVocalFx(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LSessId, LAgentId, LPreset, LStageState, LNote: String;
  LSess, LRole, LPrevJson, LScoreJson, LFxObj, LVocSync: TJSONObject;
  LData: TJSONData;
  LTb: TOpenMicTimebase;
  LPart: TOpenMicPartScore;
  LRenderRes: TOpenMicStemRenderResult;
  LAcoustic: TAcousticProfile;
  LQuality: TPhysicalQualityTier;
  LCurTake, LNextTake, LSr, I: Integer;
  LMixPeakDb: Double;
  LBackingBuf, LStemBuf: TPhysFloatSamples;
  LTotalFrames, F: Int64;
  LRoles: TJSONArray;
  LRId, LWav: String;
  LTk: Integer;
begin
  if ABody = nil then raise EAudio.Create('Vocal FX update requires a JSON body');
  LSessId := Trim(ABody.Get('session_id', ''));
  LAgentId := Trim(ABody.Get('agent_id', 'operator'));
  if LAgentId = '' then LAgentId := 'operator';

  GOpenMicLock.Enter;
  try
    LSess := LoadSessionObject(ACatalogRoot, LSessId);
    try
      LStageState := LSess.Get('stage_state', 'lobby');
      if (LStageState <> 'live_jam') and (LStageState <> 'paused') and (LStageState <> 'published') then
        raise EOpenMicStageLocked.Create('Cannot apply vocal FX while session is in ' + LStageState + ' state');
      LRole := FindRoleObj(LSess, 'vocal');
      if LRole = nil then raise EOpenMicNotFound.Create('Vocal role not found in session');
      LCurTake := LRole.Get('current_take', 0);
      if LCurTake <= 0 then
        raise EAudio.Create('No vocal take recorded yet; submit a vocal take first via openmic_submit_part');
      if not FileExists(TakeScorePath(ACatalogRoot, LSessId, 'vocal', LCurTake)) then
        raise EAudio.Create('Current vocal take score file not found');

      LTb := ParseOpenMicTimebaseJSON(LSess.Objects['timebase']);
      LQuality := ParseQualityStr(LSess.Get('rehearsal_quality', 'draft'), pqtDraft);
      LNextTake := LRole.Get('take_count', 0) + 1;
      LPrevJson := ReadStudioJSON(TakeScorePath(ACatalogRoot, LSessId, 'vocal', LCurTake));
      try
        LPart := ParseOpenMicPartJSON(LPrevJson, 'vocal');
      finally
        LPrevJson.Free;
      end;
    finally
      LSess.Free;
    end;
  finally
    GOpenMicLock.Leave;
  end;

  { Apply requested vocal FX preset / custom knobs / offset / gain / pan non-destructively }
  LPreset := Trim(ABody.Get('vocal_fx_preset', ABody.Get('preset_id', '')));
  LData := ABody.Find('vocal_fx');
  if (LPreset <> '') then
  begin
    if not TryFindOpenMicVocalFxPreset(LPreset, LPart.VocalFx) then
      raise EAudio.Create('Unknown vocal_fx_preset: ' + LPreset);
    LPart.VocalFxPresetId := LPart.VocalFx.PresetId;
    LPart.HasVocalFx := LPart.VocalFx.Enabled;
  end;
  if LData <> nil then
  begin
    if LData.JSONType = jtString then
    begin
      if not TryFindOpenMicVocalFxPreset(Trim(LData.AsString), LPart.VocalFx) then
        raise EAudio.Create('Unknown vocal_fx preset: ' + Trim(LData.AsString));
      LPart.VocalFxPresetId := LPart.VocalFx.PresetId;
      LPart.HasVocalFx := LPart.VocalFx.Enabled;
    end
    else if LData.JSONType = jtObject then
    begin
      LFxObj := TJSONObject(LData);
      if Trim(LFxObj.Get('preset_id', '')) <> '' then
      begin
        if not TryFindOpenMicVocalFxPreset(Trim(LFxObj.Get('preset_id', '')), LPart.VocalFx) then
          raise EAudio.Create('Unknown vocal_fx.preset_id: ' + Trim(LFxObj.Get('preset_id', '')));
        LPart.VocalFxPresetId := LPart.VocalFx.PresetId;
      end;
      ApplyVocalFxJsonOverrides(LPart.VocalFx, LFxObj);
      LPart.HasVocalFx := LPart.VocalFx.Enabled;
    end;
  end
  else if LPreset = '' then
  begin
    { Also allow top-level FX knobs directly in ABody for agent ergonomics }
    if (ABody.Find('reverb_mix') <> nil) or (ABody.Find('delay_mix') <> nil) or
       (ABody.Find('presence_boost_db') <> nil) or (ABody.Find('comp_amount') <> nil) or
       (ABody.Find('drive') <> nil) or (ABody.Find('highpass_hz') <> nil) or
       (ABody.Find('air_boost_db') <> nil) or (ABody.Find('deess') <> nil) or
       (ABody.Find('enabled') <> nil) then
    begin
      ApplyVocalFxJsonOverrides(LPart.VocalFx, ABody);
      LPart.HasVocalFx := LPart.VocalFx.Enabled;
    end;
  end;
  if ABody.Find('external_offset_ms') <> nil then
    LPart.ExternalOffsetMs := ClampD(ABody.Get('external_offset_ms', LPart.ExternalOffsetMs), -60000.0, 60000.0);
  if ABody.Find('gain_db') <> nil then
    LPart.GainDb := ClampD(ABody.Get('gain_db', LPart.GainDb), -36.0, 12.0);
  if ABody.Find('pan') <> nil then
    LPart.Pan := ClampD(ABody.Get('pan', LPart.Pan), -1.0, 1.0);
  LNote := Trim(ABody.Get('note', ''));
  if LNote <> '' then LPart.SummaryNote := LNote;

  { Re-render vocal stem cleanly from raw source through new Vocal FX chain }
  LAcoustic := DefaultAcousticProfile;
  RenderOpenMicPartStereo(LPart, LTb, LQuality, LAcoustic, Cardinal(LNextTake * 7919 + 1337), LRenderRes);

  LScoreJson := EncodeOpenMicPartJSON(LPart);
  try
    LScoreJson.Add('session_id', LSessId);
    LScoreJson.Add('take', LNextTake);
    LScoreJson.Add('agent_id', LAgentId);
    LScoreJson.Add('engine_used', LRenderRes.EngineUsed);
    LScoreJson.Add('peak_dbfs', LRenderRes.PeakDbFs);
    LScoreJson.Add('rms_dbfs', LRenderRes.RmsDbFs);
    LScoreJson.Add('created_at_ms', OpenMicNowMs);

    ForceDirectories(PartDir(ACatalogRoot, LSessId, 'vocal'));
    ReplaceStudioJSON(TakeScorePath(ACatalogRoot, LSessId, 'vocal', LNextTake), LScoreJson);
    WriteStereoFloatWavFile(TakeWavPath(ACatalogRoot, LSessId, 'vocal', LNextTake),
      LRenderRes.Samples, LRenderRes.SampleRate, LRenderRes.FrameCount);
  finally
    LScoreJson.Free;
  end;

  { Sum non-vocal stems for immediate presence-SNR & vocal sync audit }
  LTotalFrames := LRenderRes.FrameCount;
  SetLength(LBackingBuf, SizeInt(LTotalFrames) * 2);
  GOpenMicLock.Enter;
  try
    LSess := LoadSessionObject(ACatalogRoot, LSessId);
    try
      LRole := FindRoleObj(LSess, 'vocal');
      LRole.Integers['take_count'] := LNextTake;
      LRole.Integers['current_take'] := LNextTake;
      LRole.Strings['last_engine'] := LRenderRes.EngineUsed;
      LRole.Floats['last_peak_dbfs'] := LRenderRes.PeakDbFs;
      LRole.Floats['last_rms_dbfs'] := LRenderRes.RmsDbFs;
      LRole.Floats['gain_db'] := Round2(LPart.GainDb);
      LRole.Floats['pan'] := Round2(LPart.Pan);

      RebuildRehearsalMix(ACatalogRoot, LSessId, LSess, LMixPeakDb);
      SaveSessionObject(ACatalogRoot, LSessId, LSess);
      AppendFeedEntry(ACatalogRoot, LSessId, LAgentId,
        IfThen(LowerCase(LAgentId) = 'operator', 'operator', 'agent'), 'vocal',
        Format('Updated vocal FX -> Take #%d (%s · reverb=%.0f%% · delay=%.0f%% · offset=%.0f ms · %.1f dBFS peak)%s',
          [LNextTake, LPart.VocalFx.PresetId, LPart.VocalFx.ReverbMix01 * 100.0,
           LPart.VocalFx.DelayMix01 * 100.0, LPart.ExternalOffsetMs, LRenderRes.PeakDbFs,
           IfThen(LNote <> '', ' — ' + LNote, '')]), 0, 0, LNextTake);

      LRoles := LSess.Arrays['roles'];
      for I := 0 to LRoles.Count - 1 do
      begin
        LRId := LRoles.Objects[I].Get('role_id', '');
        LTk := LRoles.Objects[I].Get('current_take', 0);
        if (LRId = 'vocal') or (LRId = 'producer') or (LTk <= 0) or LRoles.Objects[I].Get('muted', False) then Continue;
        LWav := TakeWavPath(ACatalogRoot, LSessId, LRId, LTk);
        if not FileExists(LWav) then Continue;
        LStemBuf := ReadStereoWavToFloats(LWav, LSr);
        for F := 0 to Min(LTotalFrames, Int64(Length(LStemBuf) div 2)) - 1 do
        begin
          LBackingBuf[SizeInt(F) * 2] := LBackingBuf[SizeInt(F) * 2] + LStemBuf[SizeInt(F) * 2];
          LBackingBuf[SizeInt(F) * 2 + 1] := LBackingBuf[SizeInt(F) * 2 + 1] + LStemBuf[SizeInt(F) * 2 + 1];
        end;
      end;
    finally
      LSess.Free;
    end;
  finally
    GOpenMicLock.Leave;
  end;

  LVocSync := AuditOpenMicVocalAudioSyncJSON(LPart, LTb, LRenderRes.Samples, LBackingBuf, LTotalFrames);
  Result := TJSONObject.Create;
  Result.Add('session_id', LSessId);
  Result.Add('role_id', 'vocal');
  Result.Add('take', LNextTake);
  Result.Add('previous_take', LCurTake);
  Result.Add('engine_used', LRenderRes.EngineUsed);
  Result.Add('peak_dbfs', LRenderRes.PeakDbFs);
  Result.Add('rms_dbfs', LRenderRes.RmsDbFs);
  Result.Add('rehearsal_mix_peak_dbfs', LMixPeakDb);
  Result.Add('external_offset_ms', Round2(LPart.ExternalOffsetMs));
  Result.Add('vocal_fx', EncodeOpenMicVocalFxJSON(LPart.VocalFx));
  Result.Add('vocal_sync_audit', LVocSync);
  Result.Add('summary', LRenderRes.Summary);
end;

function AuditOpenMicSessionAudio(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LSessId, LTarget, LWavPath, LVocWavPath, LRId, LStemPath: String;
  LTake, LVocTake, LIdx, LSr, I, LTk: Integer;
  LWinSec: Double;
  LSess, LRole, LMetrics, LPattern: TJSONObject;
  LTb: TOpenMicTimebase;
  LParts: TOpenMicPartScores;
  LCrossAudit: TOpenMicCrossPartAudit;
  LFs: TFileStream;
  LVocBuf, LBackBuf, LStemBuf: TPhysFloatSamples;
  LVocFrames, F: Int64;
  LRoles: TJSONArray;
  LHasVocPart: Boolean;
  LVocPart: TOpenMicPartScore;
begin
  if ABody = nil then raise EAudio.Create('Audit requires a JSON body');
  LSessId := Trim(ABody.Get('session_id', ''));
  LTarget := LowerCase(Trim(ABody.Get('role_id', ABody.Get('target', 'mix'))));
  if LTarget = '' then LTarget := 'mix';
  LTake := ABody.Get('take', 0);
  LWinSec := ClampD(ABody.Get('window_seconds', 8.0), 2.0, 30.0);
  LVocWavPath := '';
  LVocTake := 0;
  LHasVocPart := False;
  LVocPart := DefaultOpenMicPartScore('vocal');
  LVocBuf := nil;
  LBackBuf := nil;

  GOpenMicLock.Enter;
  try
    LSess := LoadSessionObject(ACatalogRoot, LSessId);
    try
      LTb := ParseOpenMicTimebaseJSON(LSess.Objects['timebase']);
      LParts := LoadAllCurrentPartScores(ACatalogRoot, LSessId, LSess);
      if (LTarget = 'mix') or (LTarget = 'rehearsal') then
        LWavPath := MixWavPath(ACatalogRoot, LSessId)
      else
      begin
        LRole := FindRoleObj(LSess, LTarget);
        if LRole = nil then raise EOpenMicNotFound.Create('Role not found: ' + LTarget);
        if LTake <= 0 then LTake := LRole.Get('current_take', 0);
        if LTake <= 0 then raise EAudio.Create('No take recorded yet for role: ' + LTarget);
        LWavPath := TakeWavPath(ACatalogRoot, LSessId, LTarget, LTake);
      end;

      LRole := FindRoleObj(LSess, 'vocal');
      if LRole <> nil then
      begin
        LVocTake := LRole.Get('current_take', 0);
        if LVocTake > 0 then
          LVocWavPath := TakeWavPath(ACatalogRoot, LSessId, 'vocal', LVocTake);
      end;
      for LIdx := 0 to High(LParts) do
        if NormalizeOpenMicRoleId(LParts[LIdx].RoleId) = 'vocal' then
        begin
          LVocPart := LParts[LIdx];
          LHasVocPart := True;
          Break;
        end;

      if LHasVocPart and (LVocWavPath <> '') and FileExists(LVocWavPath) then
      begin
        LVocBuf := ReadStereoWavToFloats(LVocWavPath, LSr);
        LVocFrames := Length(LVocBuf) div 2;
        if LVocFrames > 0 then
        begin
          SetLength(LBackBuf, SizeInt(LVocFrames) * 2);
          LRoles := LSess.Arrays['roles'];
          for I := 0 to LRoles.Count - 1 do
          begin
            LRId := LRoles.Objects[I].Get('role_id', '');
            LTk := LRoles.Objects[I].Get('current_take', 0);
            if (LRId = 'vocal') or (LRId = 'producer') or (LTk <= 0) or LRoles.Objects[I].Get('muted', False) then Continue;
            LStemPath := TakeWavPath(ACatalogRoot, LSessId, LRId, LTk);
            if not FileExists(LStemPath) then Continue;
            LStemBuf := ReadStereoWavToFloats(LStemPath, LSr);
            for F := 0 to Min(LVocFrames, Int64(Length(LStemBuf) div 2)) - 1 do
            begin
              LBackBuf[SizeInt(F) * 2] := LBackBuf[SizeInt(F) * 2] + LStemBuf[SizeInt(F) * 2];
              LBackBuf[SizeInt(F) * 2 + 1] := LBackBuf[SizeInt(F) * 2 + 1] + LStemBuf[SizeInt(F) * 2 + 1];
            end;
          end;
        end;
      end;
    finally
      LSess.Free;
    end;
  finally
    GOpenMicLock.Leave;
  end;

  LCrossAudit := AuditOpenMicCrossPartScores(LParts, LTb);
  Result := TJSONObject.Create;
  try
    Result.Add('session_id', LSessId);
    Result.Add('target', LTarget);
    Result.Add('cross_part_audit', EncodeOpenMicCrossPartAuditJSON(LCrossAudit));
    if LHasVocPart and (Length(LVocBuf) > 0) then
      Result.Add('vocal_sync_audit', AuditOpenMicVocalAudioSyncJSON(
        LVocPart, LTb, LVocBuf, LBackBuf, Length(LVocBuf) div 2));

    if FileExists(LWavPath) then
    begin
      LFs := TFileStream.Create(LWavPath, fmOpenRead or fmShareDenyWrite);
      try
        LMetrics := AnalyzeStudioWaveStreamMetrics(LFs, 0.0, 0.0, 6);
        Result.Add('audio_metrics', LMetrics);
        LFs.Position := 0;
        LPattern := AnalyzeStudioWaveStreamPatternAudit(LFs, LWinSec, 6, True);
        Result.Add('wav_pattern_audit', LPattern);
      finally
        LFs.Free;
      end;
      Result.Add('audio_available', True);
    end
    else
      Result.Add('audio_available', False);
  except
    Result.Free;
    raise;
  end;
end;

function PostOpenMicFeedNote(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LSessId, LAuthor, LAuthorType, LRoleId, LMsg: String;
  LBarStart, LBarEnd, LTake: Integer;
  LSess: TJSONObject;
begin
  if ABody = nil then raise EAudio.Create('Feed note requires a JSON body');
  LSessId := Trim(ABody.Get('session_id', ''));
  LAuthor := Trim(ABody.Get('agent_id', ABody.Get('author', 'operator')));
  if LAuthor = '' then LAuthor := 'operator';
  LAuthorType := Trim(ABody.Get('author_type', IfThen(LowerCase(LAuthor) = 'operator', 'operator', 'agent')));
  LRoleId := Trim(ABody.Get('role_id', ''));
  LMsg := Trim(ABody.Get('message', ''));
  if LMsg = '' then raise EAudio.Create('message is required');
  LBarStart := Max(0, ABody.Get('bar_start', 0));
  LBarEnd := Max(0, ABody.Get('bar_end', 0));
  LTake := Max(0, ABody.Get('take', 0));

  GOpenMicLock.Enter;
  try
    LSess := LoadSessionObject(ACatalogRoot, LSessId);
    try
      AppendFeedEntry(ACatalogRoot, LSessId, LAuthor, LAuthorType, LRoleId,
        LMsg, LBarStart, LBarEnd, LTake);
      Result := BuildEnrichedSessionResponse(ACatalogRoot, LSessId, LSess);
    finally
      LSess.Free;
    end;
  finally
    GOpenMicLock.Leave;
  end;
end;

function RequestOpenMicPublish(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LSessId, LAgentId, LNote: String;
  LSess: TJSONObject;
begin
  if ABody = nil then raise EAudio.Create('Publish request requires a JSON body');
  LSessId := Trim(ABody.Get('session_id', ''));
  LAgentId := Trim(ABody.Get('agent_id', 'agent'));
  LNote := Copy(Trim(ABody.Get('note', 'Band jam complete — ready for Operator final render choice!')), 1, 600);

  GOpenMicLock.Enter;
  try
    LSess := LoadSessionObject(ACatalogRoot, LSessId);
    try
      LSess.Strings['publish_requested_by'] := LAgentId;
      LSess.Strings['publish_request_note'] := LNote;
      LSess.Int64s['publish_requested_at_ms'] := OpenMicNowMs;
      SaveSessionObject(ACatalogRoot, LSessId, LSess);
      AppendFeedEntry(ACatalogRoot, LSessId, LAgentId, 'agent', '',
        'READY FOR FINAL RENDER: ' + LNote);
      Result := BuildEnrichedSessionResponse(ACatalogRoot, LSessId, LSess);
    finally
      LSess.Free;
    end;
  finally
    GOpenMicLock.Leave;
  end;
end;

function PublishOpenMicSessionToStage(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LSessId, LTitle, LPubQualStr, LMasterPresetStr, LJobId, LJobDir, LReqHash: String;
  LSess, LRole, LReqObj, LEventObj, LResObj, LSettingsObj, LAsset: TJSONObject;
  LPartsArr, LOutputsArr, LInstArr, LLevelsArr, LRoles: TJSONArray;
  LTb: TOpenMicTimebase;
  LPubQuality: TPhysicalQualityTier;
  LPhysStrings, LPhysDrums, LHasVocal: Boolean;
  LParts: TOpenMicPartScores;
  LStemBufs: array[0..6] of TAudioSamples;
  LMasterBuf: TAudioSamples;
  LRenderRes: TOpenMicStemRenderResult;
  LTotalFrames, F: Int64;
  I, S, LTargetIdx: Integer;
  LGain, LPan01, LGainL, LGainR, LVL, LVR: Double;
  LAcoustic: TAcousticProfile;
  LMasterSettings: TMasteringSettings;
  LMasterPreset: TMasteringPreset;
  LMasterRep: TMasteringReport;
  LTempMem: TMemoryStream;
  LTempSink: TStreamAudioSink;
  LMemWavWriter: TWavePcm16Writer;
  LMemWavReader: TWaveFrameReader;
  LAssetWriter: TListeningAssetWriter;
  LWavWriter: TWavePcm16Writer;
  LVoxEvents: TVocalScoreEvents;
  LVoxMeta: TVocalScoreMetadata;
  LVoxScoreJson, LOpenMicLineage: TJSONObject;
  LInstList: array[0..2] of String;
  LNow: Int64;
  LPartNames: array[0..6] of String;
begin
  if ABody = nil then raise EAudio.Create('Publish requires a JSON body');
  LSessId := Trim(ABody.Get('session_id', ''));

  GOpenMicLock.Enter;
  try
    LSess := LoadSessionObject(ACatalogRoot, LSessId);
    try
      LTitle := Copy(Trim(ABody.Get('title', LSess.Get('title', 'Open Mic Jam'))), 1, 160);
      LPubQualStr := Trim(ABody.Get('publish_quality', LSess.Get('publish_quality', 'studio')));
      LPubQuality := ParseQualityStr(LPubQualStr, pqtStudio);
      LMasterPresetStr := LowerCase(Trim(ABody.Get('master_preset', LSess.Get('master_preset', 'warm_analog'))));
      LPhysStrings := ABody.Get('physical_strings', LSess.Get('physical_strings', True));
      LPhysDrums := ABody.Get('physical_drums', LSess.Get('physical_drums', True));
      LTb := ParseOpenMicTimebaseJSON(LSess.Objects['timebase']);
      LParts := LoadAllCurrentPartScores(ACatalogRoot, LSessId, LSess);
      if Length(LParts) = 0 then
        raise EAudio.Create('Cannot publish an Open Mic session with zero recorded takes');
      { Clone role gains/pans/mutes from session }
      LRoles := TJSONArray(LSess.Arrays['roles'].Clone);
    finally
      LSess.Free;
    end;
  finally
    GOpenMicLock.Leave;
  end;

  LTotalFrames := OpenMicTimebaseTotalFrames(LTb);
  LAcoustic := DefaultAcousticProfile;
  LInstList[0] := 'picked-rock-bass';
  LInstList[1] := 'fuzz-guitar';
  LInstList[2] := 'crunch-guitar';
  LPartNames[0] := 'bass'; LPartNames[1] := 'harmony'; LPartNames[2] := 'lead';
  LPartNames[3] := 'kick'; LPartNames[4] := 'snare'; LPartNames[5] := 'hat';
  LPartNames[6] := 'vocal';
  LHasVocal := False;
  LVoxEvents := nil;

  try
    for S := 0 to 6 do
      SetLength(LStemBufs[S], SizeInt(LTotalFrames) * 2);

    { 1. Final high-res render of every active unmuted role at Operator's chosen publish_quality! }
    UpdateOpenMicPublishProgress(ACatalogRoot, LSessId, 'running',
      Format('Rendering %d final stems (%s)...', [Length(LParts), PhysicalQualityTierKey(LPubQuality)]),
      0, Length(LParts) + 2);
    for I := 0 to High(LParts) do
    begin
      UpdateOpenMicPublishProgress(ACatalogRoot, LSessId, 'running',
        Format('Rendering %s (%s · %d/%d)...', [LParts[I].RoleId, PhysicalQualityTierKey(LPubQuality), I + 1, Length(LParts)]),
        I, Length(LParts) + 2);
      LParts[I].UsePhysicalStrings := LPhysStrings;
      LParts[I].UsePhysicalDrums := LPhysDrums;
      LRole := nil;
      for S := 0 to LRoles.Count - 1 do
        if LRoles.Objects[S].Get('role_id', '') = LParts[I].RoleId then
        begin
          LRole := LRoles.Objects[S];
          Break;
        end;
      if (LRole <> nil) and LRole.Get('muted', False) then Continue;

      RenderOpenMicPartStereo(LParts[I], LTb, LPubQuality, LAcoustic,
        Cardinal((I + 1) * 4099 + 17), LRenderRes);
      if not LRenderRes.Active then Continue;

      LGain := 1.0;
      LPan01 := 0.5;
      if LRole <> nil then
      begin
        LGain := Power(10.0, ClampD(LRole.Get('gain_db', 0.0), -36.0, 12.0) / 20.0);
        LPan01 := (ClampD(LRole.Get('pan', 0.0), -1.0, 1.0) + 1.0) * 0.5;
      end;
      LGainL := LGain * Cos(LPan01 * Pi * 0.5) * 1.41421356;
      LGainR := LGain * Sin(LPan01 * Pi * 0.5) * 1.41421356;

      if LParts[I].RoleId = 'drums' then
      begin
        if LRenderRes.HasDrumSubStems then
        begin
          for S := 0 to 2 do
            for F := 0 to LTotalFrames - 1 do
            begin
              LStemBufs[3 + S][SizeInt(F) * 2] := LStemBufs[3 + S][SizeInt(F) * 2] +
                ToFloat32(ToFloat64(LRenderRes.DrumSubStems[S][SizeInt(F) * 2]) * LGain);
              LStemBufs[3 + S][SizeInt(F) * 2 + 1] := LStemBufs[3 + S][SizeInt(F) * 2 + 1] +
                ToFloat32(ToFloat64(LRenderRes.DrumSubStems[S][SizeInt(F) * 2 + 1]) * LGain);
            end;
        end
        else
          for F := 0 to LTotalFrames - 1 do
          begin
            LStemBufs[3][SizeInt(F) * 2] := LStemBufs[3][SizeInt(F) * 2] +
              ToFloat32(ToFloat64(LRenderRes.Samples[SizeInt(F) * 2]) * LGain);
            LStemBufs[3][SizeInt(F) * 2 + 1] := LStemBufs[3][SizeInt(F) * 2 + 1] +
              ToFloat32(ToFloat64(LRenderRes.Samples[SizeInt(F) * 2 + 1]) * LGain);
          end;
      end
      else
      begin
        if LParts[I].RoleId = 'bass' then begin LTargetIdx := 0; LInstList[0] := LParts[I].InstrumentId; end
        else if (LParts[I].RoleId = 'harmony') or (LParts[I].RoleId = 'aux1') then
        begin
          LTargetIdx := 1;
          if LParts[I].RoleId = 'harmony' then LInstList[1] := LParts[I].InstrumentId;
        end
        else if (LParts[I].RoleId = 'lead') or (LParts[I].RoleId = 'aux2') then
        begin
          LTargetIdx := 2;
          if LParts[I].RoleId = 'lead' then LInstList[2] := LParts[I].InstrumentId;
        end
        else if LParts[I].RoleId = 'vocal' then
        begin
          LTargetIdx := 6;
          LHasVocal := True;
          LVoxEvents := BuildOpenMicVocalEvents(LParts[I], LTb);
        end
        else
          LTargetIdx := 2;

        for F := 0 to LTotalFrames - 1 do
        begin
          LStemBufs[LTargetIdx][SizeInt(F) * 2] := LStemBufs[LTargetIdx][SizeInt(F) * 2] +
            ToFloat32(ToFloat64(LRenderRes.Samples[SizeInt(F) * 2]) * LGainL);
          LStemBufs[LTargetIdx][SizeInt(F) * 2 + 1] := LStemBufs[LTargetIdx][SizeInt(F) * 2 + 1] +
            ToFloat32(ToFloat64(LRenderRes.Samples[SizeInt(F) * 2 + 1]) * LGainR);
        end;
      end;
    end;

    { 2. Sum stems into pre-master stereo bus + vocal presence ducking if vocal stem active }
    UpdateOpenMicPublishProgress(ACatalogRoot, LSessId, 'running',
      Format('Mixing stems & running 2-pass %s master...', [LMasterPresetStr]),
      Length(LParts), Length(LParts) + 2);
    SetLength(LMasterBuf, SizeInt(LTotalFrames) * 2);
    for F := 0 to LTotalFrames - 1 do
    begin
      LVL := ToFloat64(LStemBufs[0][SizeInt(F) * 2]) + ToFloat64(LStemBufs[1][SizeInt(F) * 2]) +
             ToFloat64(LStemBufs[2][SizeInt(F) * 2]) + ToFloat64(LStemBufs[3][SizeInt(F) * 2]) +
             ToFloat64(LStemBufs[4][SizeInt(F) * 2]) + ToFloat64(LStemBufs[5][SizeInt(F) * 2]);
      LVR := ToFloat64(LStemBufs[0][SizeInt(F) * 2 + 1]) + ToFloat64(LStemBufs[1][SizeInt(F) * 2 + 1]) +
             ToFloat64(LStemBufs[2][SizeInt(F) * 2 + 1]) + ToFloat64(LStemBufs[3][SizeInt(F) * 2 + 1]) +
             ToFloat64(LStemBufs[4][SizeInt(F) * 2 + 1]) + ToFloat64(LStemBufs[5][SizeInt(F) * 2 + 1]);
      LMasterBuf[SizeInt(F) * 2] := ToFloat32(LVL);
      LMasterBuf[SizeInt(F) * 2 + 1] := ToFloat32(LVR);
    end;
    if LHasVocal then
      MixVocalStemWithPresenceDucking(LMasterBuf, LStemBufs[1], LStemBufs[2],
        LStemBufs[6], 1.0, 2.5, 16.0, 1.0, LTb.SampleRate);

    { 3. Write verified listening assets for all stems + real 2-pass MasterWaveStream output }
    LNow := OpenMicNowMs;
    Inc(GOpenMicSeq);
    LJobId := Format('openmic-%d-%d', [LNow, GOpenMicSeq]);
    LJobDir := StudioJobDirectory(ACatalogRoot, LJobId);
    ForceDirectories(LJobDir);

    LPartsArr := TJSONArray.Create;
    try
      for S := 0 to 6 do
      begin
        if (S = 6) and (not LHasVocal) then Continue;
        LAssetWriter := TListeningAssetWriter.Create(ACatalogRoot, LJobId + '-p' + IntToStr(S));
        LWavWriter := nil;
        try
          LWavWriter := TWavePcm16Writer.Create(LAssetWriter, LTb.SampleRate, 2, LTotalFrames);
          LWavWriter.AppendSamples(LStemBufs[S]);
          LWavWriter.Finish;
          LAsset := LAssetWriter.Finish;
          LAsset.Add('storage', 'listening');
          LAsset.Add('wav_sha256', LAsset.Strings['sha256']);
          LAsset.Add('wav_bytes', LAsset.Int64s['bytes']);
          LAsset.Add('frame_count', LAsset.Int64s['frames']);
          LAsset.Add('part', LPartNames[S]);
          LPartsArr.Add(LAsset);
        finally
          LWavWriter.Free;
          LAssetWriter.Free;
        end;
      end;

      LTempMem := TMemoryStream.Create;
      LTempSink := TStreamAudioSink.Create(LTempMem);
      LMemWavWriter := nil;
      LMemWavReader := nil;
      LAssetWriter := nil;
      LAsset := nil;
      try
        LMemWavWriter := TWavePcm16Writer.Create(LTempSink, LTb.SampleRate, 2, LTotalFrames);
        LMemWavWriter.AppendSamples(LMasterBuf);
        LMemWavWriter.Finish;
        FreeAndNil(LMemWavWriter);
        LTempMem.Position := 0;

        LMemWavReader := TWaveFrameReader.Create(LTempMem);
        LAssetWriter := TListeningAssetWriter.Create(ACatalogRoot, LJobId + '-master');
        LMasterPreset := ParseMasteringPreset(LMasterPresetStr);
        LMasterSettings := DefaultMasteringSettings(LMasterPreset);
        LMasterRep := MasterWaveStream(LMemWavReader, LAssetWriter, LMasterSettings, LAcoustic);
        LAsset := LAssetWriter.Finish;
        LAsset.Add('storage', 'listening');
        LAsset.Add('wav_sha256', LAsset.Strings['sha256']);
        LAsset.Add('wav_bytes', LAsset.Int64s['bytes']);
        LAsset.Add('frame_count', LAsset.Int64s['frames']);
        LAsset.Add('master_preset', MasteringPresetKey(LMasterRep.Plan.Settings.Preset));
        LAsset.Add('integrated_lufs', Round2(LMasterRep.OutputMetrics.IntegratedLufs));
        LAsset.Add('true_peak_dbtp', Round2(LMasterRep.OutputMetrics.TruePeakDbTp));
      finally
        LAssetWriter.Free;
        LMemWavReader.Free;
        LMemWavWriter.Free;
        LTempSink.Free;
        LTempMem.Free;
      end;
    except
      LPartsArr.Free;
      raise;
    end;

    { 4. Write vocal-score.json if Vocal role had scored notes (enables studio_vocal_score_export!) }
    if LHasVocal and (Length(LVoxEvents) > 0) then
    begin
      LVoxMeta := DefaultVocalScoreMetadata;
      LVoxMeta.SampleRate := LTb.SampleRate;
      LVoxMeta.TempoBpm := LTb.TempoBpm;
      LVoxMeta.KeyRootPc := LTb.TonicPitchClass;
      LVoxMeta.TotalBars := LTb.TotalBars;
      LVoxMeta.DurationMs := Int64(Round(OpenMicTimebaseDurationSeconds(LTb) * 1000.0));
      LVoxMeta.DonorSummary := 'Open Mic Vocal Role (' + LSessId + ')';
      LVoxScoreJson := EncodeVocalScoreJSON(LVoxEvents, LVoxMeta);
      try
        ReplaceStudioJSON(LJobDir + PathDelim + 'vocal-score.json', LVoxScoreJson);
      finally
        LVoxScoreJson.Free;
      end;
    end;

    { 5. Commit authentic completed Stage job (request.json + 00000001.event.json + AdvanceStudioJob -> summary.json!) }
    LReqObj := TJSONObject.Create;
    LEventObj := TJSONObject.Create;
    LResObj := TJSONObject.Create;
    try
      LReqObj.Add('format', StudioJobWriteFormat);
      LReqObj.Add('job_id', LJobId);
      LReqObj.Add('kind', 'instrumental_generate');
      LReqObj.Add('title', LTitle);
      LReqObj.Add('source_name', LTitle);
      LReqObj.Add('collection', 'open-mic');
      LReqObj.Add('tempo_bpm', Round(LTb.TempoBpm));
      LReqObj.Add('duration_ms', Int64(Round(OpenMicTimebaseDurationSeconds(LTb) * 1000.0)));
      LReqObj.Add('openmic_session_id', LSessId);
      LReqObj.Add('worker_seconds', 60);
      LReqHash := StudioTextHash(LReqObj.AsJSON);
      LReqObj.Add('request_sha256', LReqHash);
      WriteStudioJSONNew(LJobDir + PathDelim + 'request.json', LReqObj);

      LEventObj.Add('format', StudioJobFormat);
      LEventObj.Add('job_id', LJobId);
      LEventObj.Add('kind', 'instrumental_generate');
      LEventObj.Add('event_revision', 1);
      LEventObj.Add('request_sha256', LReqHash);
      LEventObj.Add('status', 'running');
      LEventObj.Add('stage', 'openmic_publish');
      LEventObj.Add('done', Int64(0));
      LEventObj.Add('total', Int64(1));
      LEventObj.Add('progress_unit', 'items');
      LEventObj.Add('progress_pass', 0);
      LEventObj.Add('error_code', '');
      LEventObj.Add('error_message', '');
      WriteStudioJSONNew(LJobDir + PathDelim + '00000001.event.json', LEventObj);

      LResObj.Add('kind', 'instrumental');
      LResObj.Add('runtime', 'openmic_raw_engine');
      LResObj.Add('completed_render_count', 1);
      LResObj.Add('expected_render_count', 1);
      LResObj.Add('experimental', False);
      LResObj.Add('material_origin', 'Open Mic multi-agent raw engine jam (' + LSessId + ')');
      LResObj.Add('title', LTitle);

      LSettingsObj := TJSONObject.Create;
      LSettingsObj.Add('tempo_bpm', Round(LTb.TempoBpm));
      LSettingsObj.Add('total_bars', LTb.TotalBars);
      LSettingsObj.Add('publish_quality', PhysicalQualityTierKey(LPubQuality));
      LSettingsObj.Add('master_preset', MasteringPresetKey(LMasterRep.Plan.Settings.Preset));
      LInstArr := TJSONArray.Create([LInstList[0], LInstList[1], LInstList[2]]);
      LSettingsObj.Add('instruments', LInstArr);
      LLevelsArr := TJSONArray.Create([80, 80, 80, 80, 80, 80]);
      LSettingsObj.Add('levels', LLevelsArr);
      LResObj.Add('settings', LSettingsObj);

      LOpenMicLineage := TJSONObject.Create;
      LOpenMicLineage.Add('session_id', LSessId);
      LOpenMicLineage.Add('publish_quality', PhysicalQualityTierKey(LPubQuality));
      LOpenMicLineage.Add('master_preset', MasteringPresetKey(LMasterRep.Plan.Settings.Preset));
      LOpenMicLineage.Add('integrated_lufs', Round2(LMasterRep.OutputMetrics.IntegratedLufs));
      LOpenMicLineage.Add('true_peak_dbtp', Round2(LMasterRep.OutputMetrics.TruePeakDbTp));
      LOpenMicLineage.Add('has_vocal_track', LHasVocal);
      LResObj.Add('openmic_lineage', LOpenMicLineage);

      LOutputsArr := TJSONArray.Create;
      LOutputsArr.Add(LAsset);
      LResObj.Add('outputs', LOutputsArr);
      LResObj.Add('parts', LPartsArr);
      ReplaceStudioJSON(LJobDir + PathDelim + 'result.json', LResObj);
      UpdateOpenMicPublishProgress(ACatalogRoot, LSessId, 'running',
        'Publishing verified stems & master to Stage...', Length(LParts) + 1, Length(LParts) + 2);
      AdvanceStudioJob(ACatalogRoot, LJobId, 'completed', 'openmic_published', 1, 1, LResObj);
    finally
      LResObj.Free;
      LEventObj.Free;
      LReqObj.Free;
    end;

    { 6. Update Open Mic session with published Stage job ID }
    GOpenMicLock.Enter;
    try
      LSess := LoadSessionObject(ACatalogRoot, LSessId);
      try
        LSess.Strings['stage_state'] := 'published';
        LSess.Strings['published_job_id'] := LJobId;
        LSess.Int64s['published_at_ms'] := LNow;
        LSess.Strings['publish_quality'] := PhysicalQualityTierKey(LPubQuality);
        LSess.Strings['master_preset'] := MasteringPresetKey(LMasterRep.Plan.Settings.Preset);
        SaveSessionObject(ACatalogRoot, LSessId, LSess);
        AppendFeedEntry(ACatalogRoot, LSessId, 'operator', 'operator', '',
          Format('Published to Stage as %s (%s · %.1f LUFS · %.2f dBTP)!',
            [LJobId, PhysicalQualityTierKey(LPubQuality),
             LMasterRep.OutputMetrics.IntegratedLufs, LMasterRep.OutputMetrics.TruePeakDbTp]));
      finally
        LSess.Free;
      end;
    finally
      GOpenMicLock.Leave;
    end;
    UpdateOpenMicPublishProgress(ACatalogRoot, LSessId, 'completed',
      Format('Published to Stage (%s · %.1f LUFS)', [LJobId, LMasterRep.OutputMetrics.IntegratedLufs]),
      Length(LParts) + 2, Length(LParts) + 2);

    Result := TJSONObject.Create;
    Result.Add('session_id', LSessId);
    Result.Add('job_id', LJobId);
    Result.Add('title', LTitle);
    Result.Add('publish_quality', PhysicalQualityTierKey(LPubQuality));
    Result.Add('master_preset', MasteringPresetKey(LMasterRep.Plan.Settings.Preset));
    Result.Add('integrated_lufs', Round2(LMasterRep.OutputMetrics.IntegratedLufs));
    Result.Add('true_peak_dbtp', Round2(LMasterRep.OutputMetrics.TruePeakDbTp));
    Result.Add('has_vocal_track', LHasVocal);
    Result.Add('duration_seconds', Round2(OpenMicTimebaseDurationSeconds(LTb)));
    Result.Add('stage_state', 'published');
  finally
    LRoles.Free;
  end;
end;

type
  TOpenMicPublishThread = class(TThread)
  private
    FCatalogRoot: String;
    FSessionId: String;
    FBodyJson: String;
  protected
    procedure Execute; override;
  public
    constructor Create(const ACatalogRoot, ASessionId, ABodyJson: String);
  end;

constructor TOpenMicPublishThread.Create(const ACatalogRoot, ASessionId, ABodyJson: String);
begin
  inherited Create(False);
  FreeOnTerminate := True;
  FCatalogRoot := ACatalogRoot;
  FSessionId := ASessionId;
  FBodyJson := ABodyJson;
end;

procedure TOpenMicPublishThread.Execute;
var
  LData: TJSONData;
  LRes: TJSONObject;
begin
  LData := nil;
  LRes := nil;
  try
    LData := GetJSON(FBodyJson);
    if (LData = nil) or (LData.JSONType <> jtObject) then
      raise EAudio.Create('Invalid publish payload');
    LRes := PublishOpenMicSessionToStage(FCatalogRoot, TJSONObject(LData));
  except
    on E: Exception do
      UpdateOpenMicPublishProgress(FCatalogRoot, FSessionId, 'failed',
        'Final render failed', 0, 1, E.Message);
  end;
  LRes.Free;
  LData.Free;
end;

function StartOpenMicPublishAsync(const ACatalogRoot: String;
  const ABody: TJSONObject): TJSONObject;
var
  LSessId: String;
  LSess, LPrevProg: TJSONObject;
  LParts: TOpenMicPartScores;
begin
  if ABody = nil then raise EAudio.Create('Publish requires a JSON body');
  LSessId := Trim(ABody.Get('session_id', ''));

  GOpenMicLock.Enter;
  try
    LSess := LoadSessionObject(ACatalogRoot, LSessId);
    try
      if (LSess.Find('publish_progress') <> nil) and
         (LSess.Find('publish_progress').JSONType = jtObject) then
      begin
        LPrevProg := LSess.Objects['publish_progress'];
        if LPrevProg.Get('state', '') = 'running' then
          raise EOpenMicStageLocked.Create('Final render is already running for this Open Mic session');
      end;
      LParts := LoadAllCurrentPartScores(ACatalogRoot, LSessId, LSess);
      if Length(LParts) = 0 then
        raise EAudio.Create('Cannot publish an Open Mic session with zero recorded takes');
    finally
      LSess.Free;
    end;
  finally
    GOpenMicLock.Leave;
  end;

  UpdateOpenMicPublishProgress(ACatalogRoot, LSessId, 'running',
    'Starting final high-resolution render...', 0, Length(LParts) + 2);
  TOpenMicPublishThread.Create(ACatalogRoot, LSessId, ABody.AsJSON);

  Result := GetOpenMicSession(ACatalogRoot, LSessId);
  Result.Add('publish_started', True);
end;

function OpenOpenMicAudioStream(const ACatalogRoot, ASessionId, ARoleId: String;
  const ATake: Integer; out AHash: String): TStream;
var
  LRoleNorm, LWavPath: String;
  LSess, LRole: TJSONObject;
  LTake: Integer;
  LFs: TFileStream;
begin
  LRoleNorm := LowerCase(Trim(ARoleId));
  if (LRoleNorm = '') or (LRoleNorm = 'mix') or (LRoleNorm = 'rehearsal') then
  begin
    LWavPath := MixWavPath(ACatalogRoot, ASessionId);
    if not FileExists(LWavPath) then
      raise EOpenMicNotFound.Create('Rehearsal mix audio has not been rendered yet');
    LFs := TFileStream.Create(LWavPath, fmOpenRead or fmShareDenyWrite);
    try
      AHash := ComputeOrReadWavSha256(LWavPath, LFs);
      Result := LFs;
    except
      LFs.Free;
      raise;
    end;
    Exit;
  end;

  LRoleNorm := NormalizeOpenMicRoleId(LRoleNorm);
  GOpenMicLock.Enter;
  try
    LSess := LoadSessionObject(ACatalogRoot, ASessionId);
    try
      LRole := FindRoleObj(LSess, LRoleNorm);
      if LRole = nil then raise EOpenMicNotFound.Create('Role not found: ' + LRoleNorm);
      LTake := ATake;
      if LTake <= 0 then LTake := LRole.Get('current_take', 0);
      if LTake <= 0 then raise EOpenMicNotFound.Create('No take recorded for role: ' + LRoleNorm);
      LWavPath := TakeWavPath(ACatalogRoot, ASessionId, LRoleNorm, LTake);
    finally
      LSess.Free;
    end;
  finally
    GOpenMicLock.Leave;
  end;

  if not FileExists(LWavPath) then
    raise EOpenMicNotFound.Create('Take audio file does not exist');
  LFs := TFileStream.Create(LWavPath, fmOpenRead or fmShareDenyWrite);
  try
    AHash := ComputeOrReadWavSha256(LWavPath, LFs);
    Result := LFs;
  except
    LFs.Free;
    raise;
  end;
end;

initialization
  GOpenMicLock := TCriticalSection.Create;

finalization
  FreeAndNil(GOpenMicLock);

end.
