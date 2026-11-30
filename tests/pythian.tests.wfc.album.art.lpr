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
program pythian.tests.wfc.album.art;

{$mode delphi}
{$H+}

uses
  SysUtils,
  pythian.wfc.album.art.elements,
  pythian.wfc.album.art;

procedure Check(const ACondition: Boolean; const AMessage: String);
begin
  if not ACondition then
    raise Exception.Create('FAIL: ' + AMessage);
end;

procedure ValidateSvgFragment(const ASvg, ALabel: String);
var
  I, LOpen, LClose: Integer;
begin
  Check(Length(ASvg) >= 20, ALabel + ' is empty or too short');
  Check(Pos('$', ASvg) = 0, ALabel + ' contains unexpanded template token');
  LOpen := 0;
  LClose := 0;
  for I := 1 to Length(ASvg) do
  begin
    if ASvg[I] = '<' then Inc(LOpen)
    else if ASvg[I] = '>' then Inc(LClose);
  end;
  Check((LOpen > 0) and (LOpen = LClose), ALabel + ' has unbalanced angle brackets');
end;

var
  LPal: TArtPalette;
  I, F, V: Integer;
  LSvg: String;
  LResA, LResB: TWfcAlbumArtResult;
  LGenres: array[0..4] of String = ('chillwave', 'lofi', 'stoner-rock', 'ambient', '');
  LKinds: array[0..3] of String = ('genre', 'custom', 'new', 'track');
  LUniqueCount, LChecks: Integer;
  LSeen: array of String;
  J: Integer;
  LFound: Boolean;
begin
  LChecks := 0;
  LPal.Name := 'Test';
  LPal.Bg0 := '#072235';
  LPal.Bg1 := '#0f172a';
  LPal.Bg2 := '#1a1333';
  LPal.Acc1 := '#22d3ee';
  LPal.Acc2 := '#818cf8';
  LPal.Acc3 := '#38bdf8';
  LPal.Ink := '#e0f2fe';

  // 1. Validate library size exceeds +300 added elements (341 total)
  Check(ArtTotalElementCount = 341, 'Expected 341 total reusable SVG elements');
  Check(WfcAlbumArtLibrarySize = 341, 'Expected WfcAlbumArtLibrarySize = 341');

  // 2. Validate ALL 341 individual SVG elements expand cleanly & validly
  for I := 0 to ArtAtmosphereElementCount - 1 do
  begin
    LSvg := ArtAtmosphereSvg(I, 'tst', LPal);
    ValidateSvgFragment(LSvg, 'Atmosphere[' + IntToStr(I) + ']');
    Inc(LChecks);
  end;

  for F := 0 to ArtMotifFamilyCount - 1 do
    for V := 0 to ArtMotifsPerFamily - 1 do
    begin
      LSvg := ArtMotifSvg(F, V, 'tst', LPal);
      ValidateSvgFragment(LSvg, 'Motif[' + IntToStr(F) + ',' + IntToStr(V) + ']');
      Inc(LChecks);
    end;

  for F := 0 to ArtDetailFamilyCount - 1 do
    for V := 0 to ArtDetailsPerFamily - 1 do
    begin
      LSvg := ArtDetailSvg(F, V, 'tst', LPal);
      ValidateSvgFragment(LSvg, 'Detail[' + IntToStr(F) + ',' + IntToStr(V) + ']');
      Inc(LChecks);
    end;

  // 3. Validate 3-pass WFC album cover generation across 40 seeds/genres/rerolls
  LSeen := nil;
  LUniqueCount := 0;
  for I := 0 to 39 do
  begin
    LResA := GenerateWfcAlbumArt(DefaultWfcAlbumArtConfig(
      'album-seed-' + IntToStr(I), LGenres[I mod 5], LKinds[I mod 4], I mod 7, 'u' + IntToStr(I)));
    LResB := GenerateWfcAlbumArt(DefaultWfcAlbumArtConfig(
      'album-seed-' + IntToStr(I), LGenres[I mod 5], LKinds[I mod 4], I mod 7, 'u' + IntToStr(I)));
    Check(LResA.Solved, 'WFC album cover failed to solve at seed ' + IntToStr(I));
    Check(LResA.Svg = LResB.Svg, 'WFC album art must be deterministic');
    Check(LResA.FocalCount >= 1, 'Cover must contain at least one focal anchor');
    Check(LResA.MotifCount >= 1, 'Cover must contain at least one motif');
    Check(Pos('<svg ', LResA.Svg) = 1, 'Must start with <svg');
    Check(Pos('</svg>', LResA.Svg) > 50, 'Must close </svg>');
    ValidateSvgFragment(LResA.Svg, 'Cover[' + IntToStr(I) + ']');
    LFound := False;
    for J := 0 to High(LSeen) do
      if LSeen[J] = LResA.Svg then
      begin
        LFound := True;
        Break;
      end;
    if not LFound then
    begin
      SetLength(LSeen, Length(LSeen) + 1);
      LSeen[High(LSeen)] := LResA.Svg;
      Inc(LUniqueCount);
    end;
    Inc(LChecks);
  end;
  Check(LUniqueCount = 40, 'Expected all 40 covers to be distinct, got ' + IntToStr(LUniqueCount));

  WriteLn('PASS pythian.tests.wfc.album.art: ', LChecks, ' checks (', ArtTotalElementCount, ' SVG elements + 40 distinct 3-pass WFC covers)');
end.
