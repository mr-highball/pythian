(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
unit pythian.tools.studio.decisions;

{$mode delphi}
{$H+}

interface

uses Classes, fpjson, pythian.music.decisions, pythian.progress;

type
  { Native filesystem adapter only. The portable writer owns the format, clock
    continuity and digest. A partial file has no accepted receipt. Finished data
    is content-addressed in the configured generated-artifact store, not source. }
  TStudioDecisionWriter = class
  private
    FFile: TFileStream;
    FWriter: TMusicDecisionWriter;
    FDirectory: String;
    FStage: String;
    FFinished: Boolean;
    FFinishing: Boolean;
    FFailed: Boolean;
    FRecordVersion: Integer;
  public
    constructor Create(const ACatalogRoot, AJobId: String; const ASuffix: String = '');
    destructor Destroy; override;
    procedure Append(const AChunk: TMusicDecisionChunk);
    function Finish(const ACells, AMusicFrames: Int64;
      const AProgress: TWorkProgressCallback = nil): TJSONObject;
  end;

{ Opens and hashes the exact completed content-addressed journal before returning.
  Caller owns the returned stream; hash checking uses bounded primary reads. }
function OpenStudioDecisionJournal(const ACatalogRoot: String;
  const AReceipt: TJSONObject; const AProgress: TWorkProgressCallback = nil): TFileStream;

{ Only the original performed journal is known to include the production
  guard. An edited score can also contain newly spliced logical notes. }
function StudioJournalHasHarmonicGuard(const AMeta, AScore: TJSONObject): Boolean;

implementation

uses SysUtils, pythian.audio, pythian.hash,
  pythian.tools.listen.assets, pythian.tools.studio.jobs;

function StudioJournalHasHarmonicGuard(const AMeta, AScore: TJSONObject): Boolean;
begin
  { Only new lead-only edits explicitly resolved against a guarded
    performance can skip a second whole-song pass. }
  Result := ((AMeta.Find('inpaint_op') = nil) or
    ((AMeta.Find('inpaint_op') is TJSONObject) and
      AMeta.Objects['inpaint_op'].Get('performed_lead_guard', False))) and
    (AMeta.Find('isolation') is TJSONObject) and
    AMeta.Objects['isolation'].Get('harmonic_clash_guard', False) and
    (AMeta.Find('performed_decisions') is TJSONObject) and
    (AScore.Get('sha256', '') <> '') and
    (AMeta.Objects['performed_decisions'].Get('sha256', '') = AScore.Strings['sha256']);
end;

function DecisionDirectory(const ACatalogRoot: String): String;
begin
  Result := ListeningAssetDirectory(ACatalogRoot) + PathDelim + 'decisions';
end;

function OpenStudioDecisionJournal(const ACatalogRoot: String;
  const AReceipt: TJSONObject; const AProgress: TWorkProgressCallback): TFileStream;
var
  LHash: String;
  LCheck: array[0..63] of Byte;
  LFile: TFileStream;
begin
  if (AReceipt = nil) or (AReceipt.Strings['format'] <> 'pythian.music.decisions.v1') or
    (AReceipt.Integers['version'] <> MusicDecisionJournalVersion) or
    (AReceipt.Strings['status'] <> 'completed') or
    (AReceipt.Int64s['bytes'] < 1) or (AReceipt.Int64s['music_frames'] < 1) or
    (AReceipt.Int64s['cells'] < 1) then
    raise EAudio.Create('A completed musical decision receipt is required');
  LHash := AReceipt.Strings['sha256'];
  WriteSha256Hex(LCheck, 0, LHash);
  LFile := TFileStream.Create(DecisionDirectory(ACatalogRoot) + PathDelim +
    LHash + '.pmd', fmOpenRead or fmShareDenyWrite);
  try
    if (LFile.Size <> AReceipt.Int64s['bytes']) or
      (Sha256Stream(LFile, LFile.Size, AProgress) <> LHash) then
      raise EAudio.Create('Saved musical decision journal differs from its completed receipt');
    LFile.Position := 0;
    ReportWork(AProgress, 'music_decision_open', wuItems, 1, 1);
  except
    LFile.Free;
    raise;
  end;
  Result := LFile;
end;

constructor TStudioDecisionWriter.Create(const ACatalogRoot, AJobId: String;
  const ASuffix: String);
begin
  inherited Create;
  { Reuse the job's existing identity/path validation; never accept an arbitrary
    filename from a future browser request. }
  StudioJobDirectory(ACatalogRoot, AJobId);
  EnsureListeningAssetStorage(ACatalogRoot);
  FDirectory := DecisionDirectory(ACatalogRoot);
  if not ForceDirectories(FDirectory) then
    raise EAudio.Create('Could not create musical decision storage');
  FStage := FDirectory + PathDelim + AJobId + ASuffix + '.partial';
  if FileExists(FStage) then
    raise EAudio.Create('Musical decision stage already exists; preserve the previous failure');
  FFile := TFileStream.Create(FStage, fmCreate or fmShareExclusive);
  FWriter := TMusicDecisionWriter.Create(FFile);
end;

destructor TStudioDecisionWriter.Destroy;
begin
  FWriter.Free;
  FFile.Free;
  inherited Destroy;
end;

procedure TStudioDecisionWriter.Append(const AChunk: TMusicDecisionChunk);
begin
  if FFinished or FFinishing or FFailed then
    raise EAudio.Create('Musical decision publication is finished, busy or failed');
  try
    FWriter.Append(AChunk);
    if AChunk.Version > FRecordVersion then FRecordVersion := AChunk.Version;
  except
    FFailed := True;
    raise;
  end;
end;

function TStudioDecisionWriter.Finish(const ACells, AMusicFrames: Int64;
  const AProgress: TWorkProgressCallback): TJSONObject;
var
  LHash, LFinal: String;
  LReceipt: TJSONObject;
  LExisting: TFileStream;
begin
  if FFinished or FFinishing or FFailed or (FWriter.CellCount <> ACells) or
    (FWriter.FrameCount <> AMusicFrames) then
    raise EAudio.Create('Musical decisions do not cover the completed performance');
  LHash := FWriter.Seal;
  LReceipt := TJSONObject.Create(['format', 'pythian.music.decisions.v1',
    'version', MusicDecisionJournalVersion, 'status', 'completed', 'sha256', LHash,
    'bytes', FWriter.ByteCount, 'cells', ACells, 'music_frames', AMusicFrames,
    'record_version', FRecordVersion]);
  FFinishing := True;
  try
    try
      if not FileFlush(FFile.Handle) then
        raise EAudio.Create('Could not flush completed musical decisions');
      FreeAndNil(FFile);
      LFinal := FDirectory + PathDelim + LHash + '.pmd';
      { A competing identical publisher may win after FileExists. Match the
        existing canonical audio publication rule: failed rename can reuse only
        verified identical content, never a blind overwrite or missing file. }
      if FileExists(LFinal) or not RenameFile(FStage, LFinal) then
      begin
        LExisting := TFileStream.Create(LFinal, fmOpenRead or fmShareDenyWrite);
        try
          if (LExisting.Size <> FWriter.ByteCount) or
            (Sha256Stream(LExisting, LExisting.Size, AProgress) <> LHash) then
            raise EAudio.Create('Existing musical decision content differs');
        finally
          LExisting.Free;
        end;
        if not DeleteFile(FStage) then
          raise EAudio.Create('Could not release duplicate musical decision stage');
      end;
      ReportWork(AProgress, 'music_decision_saved', wuItems, 1, 1);
      FFinished := True;
    except
      FFailed := True;
      LReceipt.Free;
      raise;
    end;
  finally
    FFinishing := False;
  end;
  Result := LReceipt;
end;

end.
