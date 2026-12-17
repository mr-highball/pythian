(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)

unit pythian.music.directions;

{$mode delphi}
{$H+}

interface

type
  { Half-open source time, independent of the generated eighth-note clock.
    Empty source id addresses the same passage of each contributing track. }
  TSourcePassage = record
    SourceId: String;
    StartMs, EndMs: Integer;
  end;

  { Backing policy for ordinary learned motifs outside the directed hook. }
  TReplyMode = (rmExplore, rmSingle, rmThrough);

  { Portable WFC graph direction language (native + pas2js, WFC-free).
    Separates soft preferences (wcsPrefer) and soft bridge muting (wcsMute) from
    hard requirements/locks/forbids so Studio, MCP and native Pascal share one
    deterministic direction contract. }
  TWfcConstraintStrength = (wcsPrefer, wcsRequire, wcsLock, wcsForbid, wcsMute);
  TWfcDirectiveKind = (wdkTokens, wdkPitchRange, wdkDensity, wdkArcPin, wdkCadencePin,
    wdkRelationAnswer, wdkRestBeforeAnswer);
  TWfcDensityDirective = (wddAny, wddRest, wddActive, wddSparse);
  TWfcStringArray = array of String;

  TRelationshipDirectiveKind = (rdkAnswerReturn, rdkRestBeforeAnswer);
  TRelationshipDirective = record
    Kind: TRelationshipDirectiveKind;
    Strength: TWfcConstraintStrength;
    RelationId: String;     // optional exact source relation ID ('' = any eligible in scope)
    RoleName: String;       // e.g. 'lead', 'harmony', 'bass', 'kick', 'snare', 'hat'
    PhraseIndex: Integer;   // -1 = any phrase
    StartBar: Integer;      // -1 = any bar
    EndBar: Integer;        // -1 = any bar
    HasCellBounds: Boolean; // True when explicit StartCell..EndCell constrain the occurrence
    StartCell: Integer;     // 0-based inclusive cell bound when HasCellBounds=True
    EndCell: Integer;       // 0-based inclusive cell bound when HasCellBounds=True
    PreAnswerRestSteps: Integer; // 1..4 steps before answer (for rdkRestBeforeAnswer)
    Weight: Integer;        // 1..64 soft weight multiplier (default 4)
    Origin: String;         // 'operator' | 'mcp' | 'pascal' | 'kept_discovery' | 'authored_guidance' | 'style_lock' | 'measured'
    LabelText: String;
  end;
  TRelationshipDirectives = array of TRelationshipDirective;

  TCompositionDirections = record
    Replies: TReplyMode;
    Enabled: Boolean;
    GuitarFocus: TSourcePassage;
    PreferBassAccents: Boolean;
    FollowContour: Boolean;     // keep measured lead intervals inside each fragment
    FollowBreaks: Boolean;      // admit observed low-band breaks as a WFC choice
    FollowPairs: Boolean;       // allow measured double stops during those breaks
    RequireBreaks: Boolean;     // require at least one supported opening break
    RequireFigure: Boolean;     // keep a repeated rhythm from the focused passage
    DevelopAnswer: Boolean;     // prefer a new measured ending on a later return
    WaitForGuitar: Boolean;
    ReturnBar: Integer;         // 0 = learned preference, -1 = opening only, otherwise odd bar >=3
    PhraseEndStep: Integer;     // 0 = infer, otherwise exclusive
    LatestEligibleStep: Integer; // 0 = free, otherwise kit must be free by here
    RelationshipDirectives: TRelationshipDirectives;
    DisableRelationshipBridge: Boolean;
    BehaviorBundleText: String;
  end;

  TWfcEditDirective = record
    Strength: TWfcConstraintStrength;
    Kind: TWfcDirectiveKind;
    RoleOrProvider: String;
    StartBar: Integer;     // 0-based inclusive, -1 = unset
    EndBar: Integer;       // 0-based inclusive, -1 = unset
    StartCell: Integer;    // 0-based inclusive, -1 = unset
    EndCell: Integer;      // 0-based inclusive, -1 = unset
    PhraseIndex: Integer;  // 0-based phrase index, -1 = unset
    SectionId: String;
    RelationId: String;    // optional source relation ID for wdkRelationAnswer / wdkRestBeforeAnswer
    PreAnswerRestSteps: Integer; // 1..4 steps before answer for wdkRestBeforeAnswer
    Tokens: TWfcStringArray;
    MinPitch: Integer;     // -1 = unbounded
    MaxPitch: Integer;     // -1 = unbounded
    Density: TWfcDensityDirective;
    Weight: Integer;       // 2..16 for wcsPrefer
    LabelText: String;
    Origin: String;        // 'operator' | 'mcp' | 'pascal' | 'style_lock' | 'measured'
  end;
  TWfcEditDirectives = array of TWfcEditDirective;

  TWfcEditScript = record
    Directives: TWfcEditDirectives;
    Seed: Integer;
    Origin: String;
  end;

function DefaultCompositionDirections: TCompositionDirections;
function DefaultRelationshipDirective: TRelationshipDirective;
function DirectionError(const AValue: TCompositionDirections): String;

function WfcConstraintStrengthName(const AStrength: TWfcConstraintStrength): String;
function TryParseWfcConstraintStrength(const AText: String; out AStrength: TWfcConstraintStrength): Boolean;
function WfcDirectiveKindName(const AKind: TWfcDirectiveKind): String;
function TryParseWfcDirectiveKind(const AText: String; out AKind: TWfcDirectiveKind): Boolean;
function WfcDensityDirectiveName(const ADensity: TWfcDensityDirective): String;
function TryParseWfcDensityDirective(const AText: String; out ADensity: TWfcDensityDirective): Boolean;
function DefaultWfcEditDirective: TWfcEditDirective;
function CopyWfcEditScript(const AScript: TWfcEditScript): TWfcEditScript;
function IsValidWfcRoleOrProvider(const AName: String): Boolean;
function ParseWfcDirectionScript(const AText: String; out AScript: TWfcEditScript;
  out AError: String): Boolean;
function FormatWfcDirectionScript(const AScript: TWfcEditScript): String;
function ValidateWfcEditScript(const AScript: TWfcEditScript; out AError: String): Boolean;

implementation

uses SysUtils;

function DefaultCompositionDirections: TCompositionDirections;
begin
  Result := Default(TCompositionDirections);
  Result.Enabled := True;
  Result.FollowContour := True;
  Result.FollowBreaks := True;
  Result.FollowPairs := True;
end;

function DefaultRelationshipDirective: TRelationshipDirective;
begin
  Result := Default(TRelationshipDirective);
  Result.PhraseIndex := -1;
  Result.StartBar := -1;
  Result.EndBar := -1;
  Result.HasCellBounds := False;
  Result.StartCell := -1;
  Result.EndCell := -1;
  Result.PreAnswerRestSteps := 1;
  Result.Weight := 4;
end;

function DirectionError(const AValue: TCompositionDirections): String;
begin
  Result := '';
  if AValue.DevelopAnswer then
  begin
    if not AValue.Enabled then Exit('Enable the opening before varying its answer');
    if not AValue.FollowContour then Exit('Follow the lead line to vary its answer');
    if AValue.ReturnBar = -1 then Exit('Allow a hook return to vary its answer');
  end;
  if AValue.RequireFigure then
  begin
    if not AValue.Enabled then
      Exit('Enable the opening before requiring a repeated rhythm');
    if AValue.GuitarFocus.EndMs = 0 then
      Exit('Choose a source passage with an end time to require a repeated rhythm');
  end;
  if not AValue.Enabled then Exit;
  if AValue.RequireBreaks and not AValue.FollowBreaks then
    Exit('Requiring a backing break conflicts with ignoring breaks');
  if (AValue.GuitarFocus.StartMs < 0) or
     (AValue.GuitarFocus.EndMs < 0) or
     ((AValue.GuitarFocus.EndMs = 0) and
      ((AValue.GuitarFocus.StartMs <> 0) or (AValue.GuitarFocus.SourceId <> ''))) or
     ((AValue.GuitarFocus.EndMs > 0) and
      (AValue.GuitarFocus.EndMs <= AValue.GuitarFocus.StartMs)) then
    Exit('Guitar focus needs a nonempty source passage');
  if (AValue.ReturnBar < -1) or ((AValue.ReturnBar > 0) and
     ((AValue.ReturnBar < 3) or (AValue.ReturnBar mod 2 = 0))) then
    Exit('Return bar must be -1, 0 or an odd bar starting at 3');
  if (AValue.PhraseEndStep < 0) or (AValue.PhraseEndStep > 16) or
     (AValue.PhraseEndStep = 1) then
    Exit('Guitar phrase end must be automatic or 2..16 eighth notes');
  if (AValue.LatestEligibleStep < 0) or (AValue.LatestEligibleStep > 16) then
    Exit('Latest drum eligibility must be automatic or 1..16 eighth notes');
end;

function WfcConstraintStrengthName(const AStrength: TWfcConstraintStrength): String;
begin
  case AStrength of
    wcsPrefer:  Result := 'prefer';
    wcsRequire: Result := 'require';
    wcsLock:    Result := 'lock';
    wcsForbid:  Result := 'forbid';
    wcsMute:    Result := 'mute';
  else
    Result := 'prefer';
  end;
end;

function TryParseWfcConstraintStrength(const AText: String;
  out AStrength: TWfcConstraintStrength): Boolean;
var
  S: String;
begin
  S := LowerCase(Trim(AText));
  Result := True;
  if S = 'prefer' then AStrength := wcsPrefer
  else if S = 'require' then AStrength := wcsRequire
  else if S = 'lock' then AStrength := wcsLock
  else if S = 'forbid' then AStrength := wcsForbid
  else if S = 'mute' then AStrength := wcsMute
  else
  begin
    AStrength := wcsPrefer;
    Result := False;
  end;
end;

function WfcDirectiveKindName(const AKind: TWfcDirectiveKind): String;
begin
  case AKind of
    wdkTokens:           Result := 'tokens';
    wdkPitchRange:       Result := 'pitch_range';
    wdkDensity:          Result := 'density';
    wdkArcPin:           Result := 'arc_pin';
    wdkCadencePin:       Result := 'cadence_pin';
    wdkRelationAnswer:   Result := 'answer';
    wdkRestBeforeAnswer: Result := 'rest_before_answer';
  else
    Result := 'tokens';
  end;
end;

function TryParseWfcDirectiveKind(const AText: String; out AKind: TWfcDirectiveKind): Boolean;
var
  S: String;
begin
  S := LowerCase(Trim(AText));
  Result := True;
  if (S = 'tokens') or (S = 'token') then AKind := wdkTokens
  else if (S = 'pitch_range') or (S = 'pitch') then AKind := wdkPitchRange
  else if (S = 'density') then AKind := wdkDensity
  else if (S = 'arc_pin') or (S = 'arc') then AKind := wdkArcPin
  else if (S = 'cadence_pin') or (S = 'cadence') then AKind := wdkCadencePin
  else if (S = 'answer') or (S = 'relation_answer') then AKind := wdkRelationAnswer
  else if (S = 'rest_before_answer') then AKind := wdkRestBeforeAnswer
  else
  begin
    AKind := wdkTokens;
    Result := False;
  end;
end;

function WfcDensityDirectiveName(const ADensity: TWfcDensityDirective): String;
begin
  case ADensity of
    wddRest:   Result := 'rest';
    wddActive: Result := 'active';
    wddSparse: Result := 'sparse';
  else
    Result := 'any';
  end;
end;

function TryParseWfcDensityDirective(const AText: String;
  out ADensity: TWfcDensityDirective): Boolean;
var
  S: String;
begin
  S := LowerCase(Trim(AText));
  Result := True;
  if S = 'rest' then ADensity := wddRest
  else if S = 'active' then ADensity := wddActive
  else if S = 'sparse' then ADensity := wddSparse
  else if S = 'any' then ADensity := wddAny
  else
  begin
    ADensity := wddAny;
    Result := False;
  end;
end;

function DefaultWfcEditDirective: TWfcEditDirective;
begin
  Result := Default(TWfcEditDirective);
  Result.Strength := wcsPrefer;
  Result.Kind := wdkDensity;
  Result.StartBar := -1;
  Result.EndBar := -1;
  Result.StartCell := -1;
  Result.EndCell := -1;
  Result.PhraseIndex := -1;
  Result.PreAnswerRestSteps := 1;
  Result.MinPitch := -1;
  Result.MaxPitch := -1;
  Result.Density := wddAny;
  Result.Weight := 4;
  Result.Origin := '';
end;

function CopyWfcEditScript(const AScript: TWfcEditScript): TWfcEditScript;
var
  I, J: Integer;
begin
  Result.Seed := AScript.Seed;
  Result.Origin := AScript.Origin;
  SetLength(Result.Directives, Length(AScript.Directives));
  for I := 0 to High(AScript.Directives) do
  begin
    Result.Directives[I] := AScript.Directives[I];
    SetLength(Result.Directives[I].Tokens, Length(AScript.Directives[I].Tokens));
    for J := 0 to High(AScript.Directives[I].Tokens) do
      Result.Directives[I].Tokens[J] := AScript.Directives[I].Tokens[J];
  end;
end;

function NormalizeWfcRole(const AName: String): String;
begin
  Result := LowerCase(Trim(AName));
  if (Result = 'chord') or (Result = 'harmony_chord') or (Result = 'harmony_graph') then
    Result := 'chords'
  else if Result = 'context' then
    Result := 'musical-context';
end;

function IsValidWfcRoleOrProvider(const AName: String): Boolean;
var
  S: String;
begin
  S := NormalizeWfcRole(AName);
  Result := (S = 'bass') or (S = 'harmony') or (S = 'lead') or
    (S = 'kick') or (S = 'snare') or (S = 'hat') or
    (S = 'chords') or (S = 'rhythm') or (S = 'musical-context') or
    (S = 'all') or
    (S = 'voice:bass') or (S = 'voice:harmony') or (S = 'voice:lead') or
    (S = 'percussion:kick') or (S = 'percussion:snare') or (S = 'percussion:hat');
end;

function ParseRangePair(const AText: String; out AStart, AEnd: Integer): Boolean;
var
  P: Integer;
  S1, S2: String;
begin
  Result := False;
  AStart := -1;
  AEnd := -1;
  P := Pos('..', AText);
  if P > 0 then
  begin
    S1 := Trim(Copy(AText, 1, P - 1));
    S2 := Trim(Copy(AText, P + 2, Length(AText)));
    if TryStrToInt(S1, AStart) and TryStrToInt(S2, AEnd) then
      Result := True;
  end
  else if TryStrToInt(Trim(AText), AStart) then
  begin
    AEnd := AStart;
    Result := True;
  end;
end;

function SplitCommaTokens(const AText: String): TWfcStringArray;
var
  I, LStart, N: Integer;
  LTok: String;
begin
  Result := nil;
  LStart := 1;
  for I := 1 to Length(AText) + 1 do
  begin
    if (I > Length(AText)) or (AText[I] = ',') then
    begin
      LTok := Trim(Copy(AText, LStart, I - LStart));
      if LTok <> '' then
      begin
        N := Length(Result);
        SetLength(Result, N + 1);
        Result[N] := LTok;
      end;
      LStart := I + 1;
    end;
  end;
end;

function TokenizeClauseWords(const AClause: String): TWfcStringArray;
var
  I, LLen, N: Integer;
  LBuf: String;
  LInQuote: Boolean;
  LQuoteChar: Char;
begin
  Result := nil;
  LLen := Length(AClause);
  I := 1;
  while I <= LLen do
  begin
    while (I <= LLen) and ((AClause[I] = ' ') or (AClause[I] = #9)) do Inc(I);
    if I > LLen then Break;
    LBuf := '';
    LInQuote := False;
    LQuoteChar := '"';
    if (AClause[I] = '"') or (AClause[I] = '''') then
    begin
      LInQuote := True;
      LQuoteChar := AClause[I];
      Inc(I);
    end;
    while I <= LLen do
    begin
      if LInQuote then
      begin
        if AClause[I] = LQuoteChar then
        begin
          Inc(I);
          Break;
        end;
        LBuf := LBuf + AClause[I];
        Inc(I);
      end
      else
      begin
        if (AClause[I] = ' ') or (AClause[I] = #9) then Break;
        LBuf := LBuf + AClause[I];
        Inc(I);
      end;
    end;
    N := Length(Result);
    SetLength(Result, N + 1);
    Result[N] := LBuf;
  end;
end;

function ParseWfcDirectionScript(const AText: String; out AScript: TWfcEditScript;
  out AError: String): Boolean;
var
  I, LStart, LLineNo, W, N, LSeed, LA, LB, LW: Integer;
  LRaw, LLine, LClause, LKey: String;
  LWords: TWfcStringArray;
  LDir: TWfcEditDirective;
  LHasTarget: Boolean;
  LCh: Char;
  LInQuote: Boolean;
  LClauses: TWfcStringArray;
  procedure StripCommentAndPush(const ASeg: String);
  var
    P1, P2, P, C: Integer;
    S: String;
  begin
    S := ASeg;
    P1 := Pos('//', S);
    P2 := Pos('#', S);
    P := 0;
    if (P1 > 0) and ((P2 = 0) or (P1 < P2)) then P := P1
    else if P2 > 0 then P := P2;
    if P > 0 then S := Copy(S, 1, P - 1);
    S := Trim(S);
    if S <> '' then
    begin
      C := Length(LClauses);
      SetLength(LClauses, C + 1);
      LClauses[C] := S;
    end;
  end;
begin
  AScript := Default(TWfcEditScript);
  AScript.Origin := 'operator';
  AError := '';
  Result := False;
  LClauses := nil;

  { Split lines first, then split non-quoted semicolons so comments never leak across clauses }
  LRaw := StringReplace(AText, #13#10, #10, [rfReplaceAll]);
  LRaw := StringReplace(LRaw, #13, #10, [rfReplaceAll]);
  LStart := 1;
  for I := 1 to Length(LRaw) + 1 do
  begin
    if (I > Length(LRaw)) or (LRaw[I] = #10) then
    begin
      LLine := Copy(LRaw, LStart, I - LStart);
      LStart := I + 1;
      LInQuote := False;
      LClause := '';
      for W := 1 to Length(LLine) do
      begin
        LCh := LLine[W];
        if (LCh = '"') or (LCh = '''') then LInQuote := not LInQuote;
        if (not LInQuote) and (LCh = ';') then
        begin
          StripCommentAndPush(LClause);
          LClause := '';
        end
        else
          LClause := LClause + LCh;
      end;
      StripCommentAndPush(LClause);
    end;
  end;

  for LLineNo := 0 to High(LClauses) do
  begin
    LWords := TokenizeClauseWords(LClauses[LLineNo]);
    if Length(LWords) = 0 then Continue;
    LKey := LowerCase(LWords[0]);
    if LKey = 'seed' then
    begin
      if (Length(LWords) <> 2) or (not TryStrToInt(LWords[1], LSeed)) or (LSeed < 0) then
      begin
        AError := 'Clause ' + IntToStr(LLineNo + 1) + ': seed expects a non-negative integer';
        Exit(False);
      end;
      AScript.Seed := LSeed;
      Continue;
    end;

    LDir := DefaultWfcEditDirective;
    if not TryParseWfcConstraintStrength(LKey, LDir.Strength) then
    begin
      AError := 'Clause ' + IntToStr(LLineNo + 1) + ': expected prefer, require, lock, forbid, mute or seed, got "' + LWords[0] + '"';
      Exit(False);
    end;
    if Length(LWords) < 3 then
    begin
      AError := 'Clause ' + IntToStr(LLineNo + 1) + ': incomplete directive (need role and musical target)';
      Exit(False);
    end;
    LDir.RoleOrProvider := NormalizeWfcRole(LWords[1]);
    if not IsValidWfcRoleOrProvider(LDir.RoleOrProvider) then
    begin
      AError := 'Clause ' + IntToStr(LLineNo + 1) + ': unknown role or provider "' + LWords[1] + '"';
      Exit(False);
    end;

    LHasTarget := False;
    W := 2;
    while W <= High(LWords) do
    begin
      LKey := LowerCase(LWords[W]);
      if (LKey = 'bars') or (LKey = 'bar') then
      begin
        if LDir.StartBar >= 0 then
        begin
          AError := 'Clause ' + IntToStr(LLineNo + 1) + ': duplicate bars selector';
          Exit(False);
        end;
        if (W + 1 > High(LWords)) or (not ParseRangePair(LWords[W + 1], LA, LB)) or (LA < 0) or (LB < LA) then
        begin
          AError := 'Clause ' + IntToStr(LLineNo + 1) + ': invalid bars range';
          Exit(False);
        end;
        LDir.StartBar := LA;
        LDir.EndBar := LB;
        Inc(W, 2);
      end
      else if (LKey = 'cells') or (LKey = 'cell') then
      begin
        if LDir.StartCell >= 0 then
        begin
          AError := 'Clause ' + IntToStr(LLineNo + 1) + ': duplicate cells selector';
          Exit(False);
        end;
        if (W + 1 > High(LWords)) or (not ParseRangePair(LWords[W + 1], LA, LB)) or (LA < 0) or (LB < LA) then
        begin
          AError := 'Clause ' + IntToStr(LLineNo + 1) + ': invalid cells range';
          Exit(False);
        end;
        LDir.StartCell := LA;
        LDir.EndCell := LB;
        Inc(W, 2);
      end
      else if LKey = 'section' then
      begin
        if LDir.SectionId <> '' then
        begin
          AError := 'Clause ' + IntToStr(LLineNo + 1) + ': duplicate section selector';
          Exit(False);
        end;
        if W + 1 > High(LWords) then
        begin
          AError := 'Clause ' + IntToStr(LLineNo + 1) + ': missing section name';
          Exit(False);
        end;
        LDir.SectionId := Trim(LWords[W + 1]);
        Inc(W, 2);
      end
      else if LKey = 'pitch' then
      begin
        if (W + 1 > High(LWords)) or (not ParseRangePair(LWords[W + 1], LA, LB)) or
           (LA < 0) or (LB > 127) or (LB < LA) then
        begin
          AError := 'Clause ' + IntToStr(LLineNo + 1) + ': invalid pitch range (expected 0..127)';
          Exit(False);
        end;
        LDir.Kind := wdkPitchRange;
        LDir.MinPitch := LA;
        LDir.MaxPitch := LB;
        LHasTarget := True;
        Inc(W, 2);
      end
      else if (LKey = 'tokens') or (LKey = 'token') then
      begin
        if W + 1 > High(LWords) then
        begin
          AError := 'Clause ' + IntToStr(LLineNo + 1) + ': missing tokens list';
          Exit(False);
        end;
        LDir.Kind := wdkTokens;
        LDir.Tokens := SplitCommaTokens(LWords[W + 1]);
        if Length(LDir.Tokens) = 0 then
        begin
          AError := 'Clause ' + IntToStr(LLineNo + 1) + ': empty tokens list';
          Exit(False);
        end;
        LHasTarget := True;
        Inc(W, 2);
      end
      else if (LKey = 'arc') or (LKey = 'cadence') then
      begin
        if W + 1 > High(LWords) then
        begin
          AError := 'Clause ' + IntToStr(LLineNo + 1) + ': missing ' + LKey + ' token';
          Exit(False);
        end;
        if LKey = 'arc' then LDir.Kind := wdkArcPin else LDir.Kind := wdkCadencePin;
        LDir.Tokens := SplitCommaTokens(LWords[W + 1]);
        LHasTarget := Length(LDir.Tokens) > 0;
        Inc(W, 2);
      end
      else if (LKey = 'rest') or (LKey = 'active') or (LKey = 'sparse') then
      begin
        LDir.Kind := wdkDensity;
        TryParseWfcDensityDirective(LKey, LDir.Density);
        LHasTarget := True;
        Inc(W);
      end
      else if LKey = 'phrase' then
      begin
        if (W + 1 > High(LWords)) or (not TryStrToInt(LWords[W + 1], LW)) or (LW < 0) then
        begin
          AError := 'Clause ' + IntToStr(LLineNo + 1) + ': phrase index must be >= 0';
          Exit(False);
        end;
        LDir.PhraseIndex := LW;
        Inc(W, 2);
      end
      else if LKey = 'relation' then
      begin
        if W + 1 > High(LWords) then
        begin
          AError := 'Clause ' + IntToStr(LLineNo + 1) + ': missing relation id';
          Exit(False);
        end;
        LDir.RelationId := Trim(LWords[W + 1]);
        Inc(W, 2);
      end
      else if LKey = 'answer' then
      begin
        LDir.Kind := wdkRelationAnswer;
        LHasTarget := True;
        Inc(W);
      end
      else if LKey = 'rest_before_answer' then
      begin
        LDir.Kind := wdkRestBeforeAnswer;
        LHasTarget := True;
        Inc(W);
      end
      else if LKey = 'steps' then
      begin
        if (W + 1 > High(LWords)) or (not TryStrToInt(LWords[W + 1], LW)) or (LW < 1) or (LW > 4) then
        begin
          AError := 'Clause ' + IntToStr(LLineNo + 1) + ': steps must be 1..4';
          Exit(False);
        end;
        LDir.PreAnswerRestSteps := LW;
        Inc(W, 2);
      end
      else if LKey = 'weight' then
      begin
        if (W + 1 > High(LWords)) or (not TryStrToInt(LWords[W + 1], LW)) or (LW < 1) or (LW > 64) then
        begin
          AError := 'Clause ' + IntToStr(LLineNo + 1) + ': weight must be 1..64';
          Exit(False);
        end;
        LDir.Weight := LW;
        Inc(W, 2);
      end
      else if LKey = 'label' then
      begin
        if W + 1 > High(LWords) then
        begin
          AError := 'Clause ' + IntToStr(LLineNo + 1) + ': missing label text';
          Exit(False);
        end;
        LDir.LabelText := Trim(LWords[W + 1]);
        Inc(W, 2);
      end
      else if LKey = 'origin' then
      begin
        if W + 1 > High(LWords) then
        begin
          AError := 'Clause ' + IntToStr(LLineNo + 1) + ': missing origin text';
          Exit(False);
        end;
        LDir.Origin := Trim(LWords[W + 1]);
        Inc(W, 2);
      end
      else
      begin
        AError := 'Clause ' + IntToStr(LLineNo + 1) + ': unexpected token "' + LWords[W] + '"';
        Exit(False);
      end;
    end;

    if not LHasTarget then
    begin
      AError := 'Clause ' + IntToStr(LLineNo + 1) + ': specify pitch, tokens, rest, active, sparse, arc or cadence';
      Exit(False);
    end;
    if LDir.LabelText = '' then
      LDir.LabelText := WfcConstraintStrengthName(LDir.Strength) + '_' + LDir.RoleOrProvider + '_' + IntToStr(Length(AScript.Directives) + 1);

    N := Length(AScript.Directives);
    SetLength(AScript.Directives, N + 1);
    AScript.Directives[N] := LDir;
  end;

  Result := ValidateWfcEditScript(AScript, AError);
end;

function FormatWfcDirectionScript(const AScript: TWfcEditScript): String;
var
  I, J: Integer;
  D: TWfcEditDirective;
  LLine, LToks: String;
begin
  Result := '';
  if AScript.Seed > 0 then
    Result := 'seed ' + IntToStr(AScript.Seed) + ';' + #10;
  for I := 0 to High(AScript.Directives) do
  begin
    D := AScript.Directives[I];
    LLine := WfcConstraintStrengthName(D.Strength) + ' ' + D.RoleOrProvider;
    if D.SectionId <> '' then
      LLine := LLine + ' section ' + D.SectionId
    else if (D.StartCell >= 0) and (D.EndCell >= D.StartCell) then
      LLine := LLine + ' cells ' + IntToStr(D.StartCell) + '..' + IntToStr(D.EndCell)
    else if (D.StartBar >= 0) and (D.EndBar >= D.StartBar) then
      LLine := LLine + ' bars ' + IntToStr(D.StartBar) + '..' + IntToStr(D.EndBar);
    if D.PhraseIndex >= 0 then
      LLine := LLine + ' phrase ' + IntToStr(D.PhraseIndex);
    if D.RelationId <> '' then
      LLine := LLine + ' relation "' + D.RelationId + '"';

    case D.Kind of
      wdkPitchRange:
        LLine := LLine + ' pitch ' + IntToStr(D.MinPitch) + '..' + IntToStr(D.MaxPitch);
      wdkTokens, wdkArcPin, wdkCadencePin:
      begin
        LToks := '';
        for J := 0 to High(D.Tokens) do
        begin
          if J > 0 then LToks := LToks + ',';
          LToks := LToks + D.Tokens[J];
        end;
        if D.Kind = wdkArcPin then LLine := LLine + ' arc ' + LToks
        else if D.Kind = wdkCadencePin then LLine := LLine + ' cadence ' + LToks
        else LLine := LLine + ' tokens ' + LToks;
      end;
      wdkDensity:
        LLine := LLine + ' ' + WfcDensityDirectiveName(D.Density);
      wdkRelationAnswer:
        LLine := LLine + ' answer';
      wdkRestBeforeAnswer:
      begin
        LLine := LLine + ' rest_before_answer';
        if D.PreAnswerRestSteps > 1 then
          LLine := LLine + ' steps ' + IntToStr(D.PreAnswerRestSteps);
      end;
    end;
    if (D.Strength = wcsPrefer) and (D.Weight > 0) and (D.Weight <> 4) then
      LLine := LLine + ' weight ' + IntToStr(D.Weight);
    if D.LabelText <> '' then
      LLine := LLine + ' label "' + D.LabelText + '"';
    Result := Result + LLine + ';';
    if I < High(AScript.Directives) then Result := Result + #10;
  end;
end;

function ValidateWfcEditScript(const AScript: TWfcEditScript; out AError: String): Boolean;
var
  I: Integer;
  D: TWfcEditDirective;
begin
  AError := '';
  if Length(AScript.Directives) > 64 then
  begin
    AError := 'WFC direction script exceeds 64 directives';
    Exit(False);
  end;
  for I := 0 to High(AScript.Directives) do
  begin
    D := AScript.Directives[I];
    if not IsValidWfcRoleOrProvider(D.RoleOrProvider) then
    begin
      AError := 'Directive ' + IntToStr(I + 1) + ': invalid role or provider "' + D.RoleOrProvider + '"';
      Exit(False);
    end;
    if (D.StartBar < -1) or (D.EndBar < -1) then
    begin
      AError := 'Directive ' + IntToStr(I + 1) + ': bar bounds cannot be negative';
      Exit(False);
    end;
    if (D.StartCell < -1) or (D.EndCell < -1) then
    begin
      AError := 'Directive ' + IntToStr(I + 1) + ': cell bounds cannot be negative';
      Exit(False);
    end;
    if (D.StartBar = -1) <> (D.EndBar = -1) then
    begin
      AError := 'Directive ' + IntToStr(I + 1) + ': bar range requires both start_bar and end_bar';
      Exit(False);
    end;
    if (D.StartCell = -1) <> (D.EndCell = -1) then
    begin
      AError := 'Directive ' + IntToStr(I + 1) + ': cell range requires both start_cell and end_cell';
      Exit(False);
    end;
    if (D.StartBar >= 0) and (D.StartCell >= 0) then
    begin
      AError := 'Directive ' + IntToStr(I + 1) + ': cannot combine bar range and cell range on the same directive';
      Exit(False);
    end;
    if (D.StartBar >= 0) and (D.EndBar < D.StartBar) then
    begin
      AError := 'Directive ' + IntToStr(I + 1) + ': end bar precedes start bar';
      Exit(False);
    end;
    if (D.StartCell >= 0) and (D.EndCell < D.StartCell) then
    begin
      AError := 'Directive ' + IntToStr(I + 1) + ': end cell precedes start cell';
      Exit(False);
    end;
    if D.Kind = wdkPitchRange then
    begin
      if (D.MinPitch < 0) or (D.MaxPitch > 127) or (D.MaxPitch < D.MinPitch) then
      begin
        AError := 'Directive ' + IntToStr(I + 1) + ': invalid pitch bounds';
        Exit(False);
      end;
    end
    else if (D.Kind in [wdkTokens, wdkArcPin, wdkCadencePin]) and (Length(D.Tokens) = 0) then
    begin
      AError := 'Directive ' + IntToStr(I + 1) + ': token directive requires at least one token';
      Exit(False);
    end;
  end;
  Result := True;
end;

end.
