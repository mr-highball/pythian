(*
Copyright (c) 2026 mr-highball
SPDX-License-Identifier: LicenseRef-Pythian-NC-1.0
Pythian - noncommercial research and use with attribution.
Commercial use requires written permission. See LICENSE and NOTICE.md.
*)
program pythian_midi_render;

{$mode delphi}
{$H+}

uses
  Classes,
  SysUtils,
  pythian.audio,
  pythian.wave,
  pythian.music,
  pythian.music.render,
  pythian.synth,
  pythian.midi.smf,
  pythian.midi.notes,
  pythian.tools.progress;

procedure Run;
var
  LStream: TFileStream;
  LBytes: TMidiBytes;
  LLimits: TMidiReadLimits;
  LOptions: TMidiNoteOptions;
  LImport: TMidiNoteReport;
  LRender: TNoteRenderReport;
  LSequence: TNoteSequence;
  LClip: TAudioClip;
  LIndex: Integer;
  LObserver: TConsoleWorkProgress;
begin
  if ParamCount < 2 then
  begin
    raise EAudio.Create('Usage: pythian.midi.render INPUT.mid OUTPUT.wav ' +
      '[--ignore-performance] [--fifo] [--close-dangling] [--exclude-percussion]');
  end;
  if SameFileName(ExpandFileName(ParamStr(1)), ExpandFileName(ParamStr(2))) then
  begin
    raise EAudio.Create('Input and output paths must differ');
  end;
  LOptions := DefaultMidiNoteOptions;
  for LIndex := 3 to ParamCount do
  begin
    if ParamStr(LIndex) = '--ignore-performance' then
    begin
      LOptions.IgnoreUnsupportedEvents := True;
    end
    else if ParamStr(LIndex) = '--fifo' then
    begin
      LOptions.AllowOverlapsFIFO := True;
    end
    else if ParamStr(LIndex) = '--close-dangling' then
    begin
      LOptions.CloseDanglingNotes := True;
    end
    else if ParamStr(LIndex) = '--exclude-percussion' then
    begin
      LOptions.IncludePercussion := False;
    end
    else
    begin
      raise EAudio.Create('Unknown option: ' + ParamStr(LIndex));
    end;
  end;
  LLimits := DefaultMidiReadLimits;
  LStream := TFileStream.Create(ParamStr(1), fmOpenRead or fmShareDenyWrite);
  try
    if LStream.Size > LLimits.MaxFileBytes then
    begin
      raise EAudio.Create('MIDI source exceeds file byte budget');
    end;
    SetLength(LBytes, LStream.Size);
    if Length(LBytes) > 0 then
    begin
      LStream.ReadBuffer(LBytes[0], Length(LBytes));
    end;
  finally
    LStream.Free;
  end;
  LSequence := DecodeMidiNotes(LBytes, LOptions, LImport);
  LObserver := nil;
  try
    LObserver := TConsoleWorkProgress.Create;
    LClip := RenderNoteSequence(LSequence, 44100, DefaultSynthVoice, LRender, LObserver.Observe);
    try
      SaveWavePcm16(ParamStr(2), LClip, LObserver.Observe);
      WriteLn('Rendered ', LRender.RenderedNotes, ' notes, ', LClip.FrameCount,
        ' stereo frames at 44100 Hz');
    finally
      LClip.Free;
    end;
  finally
    LSequence.Free;
    LObserver.Free;
  end;
  WriteLn('Single-voice note preview; channel 10 uses pitched notes unless excluded.');
  WriteLn('Source tracks/events: ', LImport.SourceTracks, '/', LImport.SourceEvents);
  WriteLn('Ignored performance/system/metadata: ', LImport.IgnoredPerformanceEvents,
    '/', LImport.IgnoredSystemEvents, '/', LImport.IgnoredMetadataEvents);
  WriteLn('FIFO overlaps/closed dangling/zero-length/sub-frame: ',
    LImport.OverlappingNotesPairedFIFO, '/', LImport.ClosedDanglingNotes,
    '/', LImport.ZeroLengthNotes, '/', LRender.SubFrameNotes);
  WriteLn('Excluded percussion/release velocities/redundant tempos: ',
    LImport.ExcludedPercussionNotes, '/', LImport.DiscardedReleaseVelocities,
    '/', LImport.RedundantTempoEvents);
  WriteLn('Used default initial tempo: ', LImport.UsedDefaultTempo);
end;

begin
  try
    Run;
  except
    on LException: Exception do
    begin
      WriteLn(StdErr, LException.Message);
      Halt(1);
    end;
  end;
end.
