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
unit pythian.studio.picker;

{$mode delphi}
{$H+}

interface

uses
  SysUtils, Math, Web, JS,
  pythian.audio,
  pythian.source.wind,
  pythian.source.modal,
  pythian.instrument.recipe,
  pythian.instrument.catalog,
  pythian.percussion,
  pythian.engine,
  pythian.effects.catalog,
  pythian.studio.webaudio;

type
  TPickerCustomCallback = reference to procedure(const AInstrumentId: String);

  TPickerSlot = record
    SelectId: String;
    Title: String;
    DefaultRole: Integer; // -1 = any, 0 = bass, 1 = harmony, 2 = lead
    TriggerBtn: TJSHTMLButtonElement;
  end;

  TPaletteEntry = record
    Value: String;
    GroupKey: String;
    Title: String;
    Detail: String;
    BassId: String;
    HarmId: String;
    LeadId: String;
    DrumHint: String;
  end;

  TStudioInstrumentPicker = class
  private
    FRecipes: TInstrumentRecipes;
    FPlayer: TStudioAudioPlayer;
    FSlots: array of TPickerSlot;
    FPalettes: array of TPaletteEntry;
    FPaletteTrigger: TJSHTMLButtonElement;

    // Active Instrument Modal State
    FActiveSlotIdx: Integer;
    FCustomCallback: TPickerCustomCallback;
    FCustomCurrentId: String;
    FViewLevel: Integer; // 0 = categories, 1 = instruments
    FActiveCategory: TInstrumentCategory;
    FActiveRoleFilter: Integer; // -1 = all, 0..3 = TInstrumentRole
    FSearchQuery: String;

    // Active Palette Modal State
    FPalViewLevel: Integer; // 0 = groups, 1 = palettes
    FPalActiveGroup: String;

    function El(const AId: String): TJSElement;
    function SelectEl(const AId: String): TJSHTMLSelectElement;
    function InputEl(const AId: String): TJSHTMLInputElement;
    procedure InitPalettes;
    function FindRecipeIndex(const AId: String): Integer;
    function CategoryDescription(const ACat: TInstrumentCategory): String;
    function CategoryAccentClass(const ACat: TInstrumentCategory): String;
    function RecipeEngineTag(const ARecipe: TInstrumentRecipe): String;
    function RecipeSearchText(const ARecipe: TInstrumentRecipe): String;
    function CategoryCount(const ACat: TInstrumentCategory): Integer;

    procedure UpdateSlotTrigger(const AIdx: Integer);
    procedure RenderInstModal;
    procedure RenderCategoryGrid;
    procedure RenderInstrumentList;
    procedure OpenForSlot(const AIdx: Integer);
    procedure CloseInstModal;
    procedure SelectInstrument(const AId: String);
    procedure PreviewInstrument(const AId: String);

    procedure UpdatePaletteTrigger;
    procedure RenderPaletteModal;
    procedure OpenPaletteModal;
    procedure ClosePaletteModal;
    procedure SelectPalette(const AValue: String);
  public
    constructor Create(const ARecipes: TInstrumentRecipes;
      const APlayer: TStudioAudioPlayer);
    procedure AttachInstrumentSelect(const ASelectId, ATitle: String;
      const ADefaultRole: Integer);
    procedure AttachPaletteSelect(const ASelectId: String);
    procedure BindModalEvents;
    procedure SyncAllTriggers;
    procedure OpenForCustomPick(const ATitle: String; const ADefaultRole: Integer;
      const ACurrentId: String; const AOnPick: TPickerCustomCallback);
    function RecipeCaptionById(const AId: String): String;
  end;

function PaletteGroupLabel(const AGroupKey: String): String;
function PaletteGroupDescription(const AGroupKey: String): String;

implementation

type
  TPickerEventProc = reference to procedure(AE: TJSEvent);

procedure ListenTarget(const ATarget: TJSEventTarget; const AEvent: String;
  const AHandler: TPickerEventProc);
begin
  if ATarget <> nil then
    ATarget.addEventListener(AEvent, JSValue(AHandler));
end;

function EscHtml(const S: String): String;
begin
  Result := StringReplace(S, '&', '&amp;', [rfReplaceAll]);
  Result := StringReplace(Result, '<', '&lt;', [rfReplaceAll]);
  Result := StringReplace(Result, '>', '&gt;', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '&quot;', [rfReplaceAll]);
end;

function PaletteGroupLabel(const AGroupKey: String): String;
begin
  if AGroupKey = 'classical' then Exit('Classical & Orchestral');
  if AGroupKey = 'jazz' then Exit('Jazz, Soul & Funk');
  if AGroupKey = 'rock_folk' then Exit('Rock, Blues & Folk');
  if AGroupKey = 'world' then Exit('World, Japan & Americas');
  if AGroupKey = 'electronic' then Exit('Vocal, Lo-Fi & Electronic');
  Result := 'Auto · Pure-DSP';
end;

function PaletteGroupDescription(const AGroupKey: String): String;
begin
  if AGroupKey = 'classical' then
    Exit('Grand Piano, Chamber Strings, Full Orchestral Winds & Brass, Baroque Harpsichord');
  if AGroupKey = 'jazz' then
    Exit('Acoustic Jazz Quartet, Hammond B3 Organ Trio, Funk Clavinet & Slap Bass');
  if AGroupKey = 'rock_folk' then
    Exit('Rock / Fuzz Guitar Band, Clean Indie, Bluegrass & Folk Acoustic, Classical Nylon');
  if AGroupKey = 'world' then
    Exit('Japanese Gagaku & Koto, Native Cedar Flute, Andean Quena, Jaw Harp & Kazoo, Didgeridoo, Sitar, Oud, Kora, Gamelan');
  if AGroupKey = 'electronic' then
    Exit('Ethereal Choir & Glass Pad, Lo-Fi Keys, Chillwave / Synthwave, Ambient Pad, Live Rack');
  Result := 'Measures spectral brightness, grit, attack, and space directly from audio';
end;

constructor TStudioInstrumentPicker.Create(const ARecipes: TInstrumentRecipes;
  const APlayer: TStudioAudioPlayer);
begin
  inherited Create;
  FRecipes := ARecipes;
  FPlayer := APlayer;
  FActiveSlotIdx := -1;
  FViewLevel := 0;
  FActiveCategory := icWorldIndigenous;
  FActiveRoleFilter := -1;
  FSearchQuery := '';
  FPalViewLevel := 0;
  FPalActiveGroup := 'world';
  InitPalettes;
end;

function TStudioInstrumentPicker.El(const AId: String): TJSElement;
begin
  Result := document.getElementById(AId);
end;

function TStudioInstrumentPicker.SelectEl(const AId: String): TJSHTMLSelectElement;
begin
  Result := TJSHTMLSelectElement(document.getElementById(AId));
end;

function TStudioInstrumentPicker.InputEl(const AId: String): TJSHTMLInputElement;
begin
  Result := TJSHTMLInputElement(document.getElementById(AId));
end;

procedure TStudioInstrumentPicker.InitPalettes;
  procedure AddPal(const AVal, AGrp, ATitle, ADetail, ABass, AHarm, ALead, ADrum: String);
  var
    LAt: Integer;
  begin
    LAt := Length(FPalettes);
    SetLength(FPalettes, LAt + 1);
    FPalettes[LAt].Value := AVal;
    FPalettes[LAt].GroupKey := AGrp;
    FPalettes[LAt].Title := ATitle;
    FPalettes[LAt].Detail := ADetail;
    FPalettes[LAt].BassId := ABass;
    FPalettes[LAt].HarmId := AHarm;
    FPalettes[LAt].LeadId := ALead;
    FPalettes[LAt].DrumHint := ADrum;
  end;
begin
  SetLength(FPalettes, 0);
  AddPal('auto', 'auto', 'Auto · Measure from Audio (Experimental)',
    'Pure-DSP acoustic profile picks matching instruments & mix staging automatically',
    'auto', 'auto', 'auto', 'Auto');

  // Classical & Orchestral
  AddPal('classical_piano', 'classical', 'Classical / Solo Grand Piano',
    'grand-piano · grand-piano · grand-piano (drumless)',
    'grand-piano', 'grand-piano', 'grand-piano', 'Drumless');
  AddPal('chamber_strings', 'classical', 'Chamber Strings & Cello',
    'cello-bass · bowed-strings · solo-violin (drumless)',
    'cello-bass', 'bowed-strings', 'solo-violin', 'Drumless');
  AddPal('orchestral_winds', 'classical', 'Orchestral Winds, Strings & Timpani',
    'bassoon · french-horn · concert-flute + Orchestral Kit',
    'bassoon', 'french-horn', 'concert-flute', 'Orchestral');
  AddPal('baroque_harpsichord', 'classical', 'Baroque Harpsichord & Oboe',
    'cello-bass · harpsichord · oboe (drumless)',
    'cello-bass', 'harpsichord', 'oboe', 'Drumless');

  // Jazz, Soul & Funk
  AddPal('jazz_quartet', 'jazz', 'Acoustic Jazz Quartet',
    'upright-bass · jazz-guitar · tenor-sax + Brushed Jazz',
    'upright-bass', 'jazz-guitar', 'tenor-sax', 'Brushed Jazz');
  AddPal('jazz_organ_trio', 'jazz', 'Hammond Organ & Muted Trumpet',
    'upright-bass · hammond-organ · muted-trumpet + Brushed Jazz',
    'upright-bass', 'hammond-organ', 'muted-trumpet', 'Brushed Jazz');
  AddPal('funk_clav', 'jazz', 'Funk Slap Bass & Clavinet',
    'slap-bass · clavinet · alto-sax + Studio Hybrid',
    'slap-bass', 'clavinet', 'alto-sax', 'Studio Hybrid');

  // Rock, Blues & Folk
  AddPal('stoner', 'rock_folk', 'Rock / Fuzz Guitar Band',
    'picked-rock-bass · crunch-guitar · fuzz-guitar + Live Rock',
    'picked-rock-bass', 'crunch-guitar', 'fuzz-guitar', 'Live Rock');
  AddPal('clean_guitar', 'rock_folk', 'Clean Indie / Plucked Guitar',
    'fingered-ebass · clean-guitar · plucked-string + Live Rock',
    'fingered-ebass', 'clean-guitar', 'plucked-string', 'Live Rock');
  AddPal('folk_bluegrass', 'rock_folk', 'Folk & Bluegrass Acoustic',
    'upright-bass · acoustic-guitar · folk-fiddle + World Hand',
    'upright-bass', 'acoustic-guitar', 'folk-fiddle', 'World Hand');
  AddPal('classical_nylon', 'rock_folk', 'Nylon Guitar & Concert Harp',
    'upright-bass · nylon-guitar · concert-harp (gentle perc)',
    'upright-bass', 'nylon-guitar', 'concert-harp', 'World Hand');

  // World, Japan & Americas
  AddPal('japan_gagaku', 'world', 'Japanese Gagaku (Sho & Hichiriki)',
    'taiko-pitched · sho · hichiriki + World Hand',
    'taiko-pitched', 'sho', 'hichiriki', 'World Hand');
  AddPal('japan_koto_flute', 'world', 'Japanese Koto & Shakuhachi',
    'biwa · koto · shakuhachi + World Hand',
    'biwa', 'koto', 'shakuhachi', 'World Hand');
  AddPal('native_americas', 'world', 'Indigenous Cedar Flute & Hide Drum',
    'powwow-drum · appalachian-dulcimer · cedar-flute + World Hand',
    'powwow-drum', 'appalachian-dulcimer', 'cedar-flute', 'World Hand');
  AddPal('andean_folk', 'world', 'Andean Quena, Charango & Panpipes',
    'guitarron · charango · quena + World Hand',
    'guitarron', 'charango', 'quena', 'World Hand');
  AddPal('americas_quirky', 'world', 'Americas Folk: Jaw Harp, Banjo & Kazoo',
    'jaw-harp · banjo · kazoo + World Hand',
    'jaw-harp', 'banjo', 'kazoo', 'World Hand');
  AddPal('didgeridoo_drone', 'world', 'Australian Didgeridoo & Handpan',
    'didgeridoo · handpan · bansuri + World Hand',
    'didgeridoo', 'handpan', 'bansuri', 'World Hand');
  AddPal('south_asian', 'world', 'South Asian Sitar, Bansuri & Tabla',
    'tabla-pitched · sitar · bansuri + World Hand',
    'tabla-pitched', 'sitar', 'bansuri', 'World Hand');
  AddPal('middle_east', 'world', 'Middle Eastern Oud & Duduk',
    'oud · oud · duduk + World Hand',
    'oud', 'oud', 'duduk', 'World Hand');
  AddPal('west_african', 'world', 'West African Kora, Balafon & Kalimba',
    'balafon · kora · kalimba + World Hand',
    'balafon', 'kora', 'kalimba', 'World Hand');
  AddPal('gamelan_ensemble', 'world', 'Indonesian Gamelan & Handpan',
    'gamelan-metallophone · handpan · shinobue + World Hand',
    'gamelan-metallophone', 'handpan', 'shinobue', 'World Hand');

  // Vocal, Lo-Fi & Electronic
  AddPal('choir_ethereal', 'electronic', 'Ethereal Choir & Glass Pad',
    'overtone-chant · choir-aah · choir-ooh (ambient)',
    'overtone-chant', 'choir-aah', 'choir-ooh', 'Orchestral');
  AddPal('lofi', 'electronic', 'Lo-Fi Warm Keys',
    'sub-bass · lofi-keys · clean-guitar + Studio Hybrid',
    'sub-bass', 'lofi-keys', 'clean-guitar', 'Studio Hybrid');
  AddPal('chillwave', 'electronic', 'Chillwave / Synthwave',
    'analog-bass · unison-pad · soft-lead + Analog 808',
    'analog-bass', 'unison-pad', 'soft-lead', 'Analog 808');
  AddPal('ambient', 'electronic', 'Ambient Glass & Moving Pad',
    'sub-bass · glass-pad · electric-piano',
    'sub-bass', 'glass-pad', 'electric-piano', 'Studio Hybrid');
  AddPal('mixer', 'electronic', 'Use Live Synth & FX Rack Patches',
    'Uses the exact Bass / Harmony / Lead patches currently set in Compose & Synth Rack',
    'mixer', 'mixer', 'mixer', 'Auto');
end;

function TStudioInstrumentPicker.FindRecipeIndex(const AId: String): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FRecipes) do
    if FRecipes[I].Id = AId then
      Exit(I);
  Result := -1;
end;

function TStudioInstrumentPicker.RecipeCaptionById(const AId: String): String;
var
  LIdx: Integer;
begin
  LIdx := FindRecipeIndex(AId);
  if LIdx >= 0 then
    Result := String(FRecipes[LIdx].Caption)
  else
    Result := AId;
end;

function TStudioInstrumentPicker.CategoryDescription(const ACat: TInstrumentCategory): String;
begin
  case ACat of
    icBass:            Result := 'Upright Double Bass, Guitarrón, Fingered, Slap, Rock, Cello, Analog & Sub';
    icKeysOrgan:       Result := 'Grand & Upright Piano, Hammond B3, Pipe Organ, Harpsichord, Clavinet, Accordion';
    icGuitarPlucked:   Result := 'Acoustic, Nylon, Jazz, Rock/Fuzz, Harp, Banjo, Mandolin, Charango, Cuatro, Dulcimer';
    icBowedStrings:    Result := 'Chamber Strings, Solo Violin, Folk Fiddle, Orchestral Pizzicato';
    icWoodwindFlute:   Result := 'Flute, Piccolo, Recorder, Ocarina, Clarinets, Oboe, Bassoon, 4 Saxes, Harmonica, Bagpipe';
    icBrass:           Result := 'French Horn, Jazz & Muted Trumpet, Trombone, Tuba, Warm Brass';
    icMalletTunedPerc: Result := 'Marimba, Vibraphone, Celesta, Tubular Bells, Steelpan, Timpani, Taiko, Powwow Drum';
    icWorldIndigenous: Result := 'Japanese (Sho, Hichiriki, Shakuhachi, Shinobue, Koto, Shamisen, Biwa), Americas (Cedar Flute, Quena, Jaw Harp, Kazoo, Berimbau), Didgeridoo, Sitar, Oud, Duduk, Kora, Gamelan, Handpan';
    icVocalChoir:      Result := 'Mixed Concert Choir (Aah), Ethereal Choir (Ooh), Harmonic Throat Chant';
  else
    Result := 'Unison Pads, Acid Lead, Synth Brass, Glass Pad, Moving & Layered Pads';
  end;
end;

function TStudioInstrumentPicker.CategoryAccentClass(const ACat: TInstrumentCategory): String;
begin
  case ACat of
    icBass:            Result := 'cat-bass';
    icKeysOrgan:       Result := 'cat-keys';
    icGuitarPlucked:   Result := 'cat-guitar';
    icBowedStrings:    Result := 'cat-strings';
    icWoodwindFlute:   Result := 'cat-woodwind';
    icBrass:           Result := 'cat-brass';
    icMalletTunedPerc: Result := 'cat-mallet';
    icWorldIndigenous: Result := 'cat-world';
    icVocalChoir:      Result := 'cat-vocal';
  else
    Result := 'cat-synth';
  end;
end;

function TStudioInstrumentPicker.RecipeEngineTag(const ARecipe: TInstrumentRecipe): String;
begin
  if Length(ARecipe.Zones) = 0 then Exit('Synth');
  case ARecipe.Zones[0].Source.Kind of
    iskWind:
      case ARecipe.Zones[0].Source.Wind.Excitation of
        wekAirJet:       Result := 'Wind · Air-Jet';
        wekSingleReed:   Result := 'Wind · Single Reed';
        wekDoubleReed:   Result := 'Wind · Double Reed';
        wekLipBrass:     Result := 'Wind · Lip Brass';
      else
        Result := 'Formant · Vocal/Bow';
      end;
    iskModal:
      case ARecipe.Zones[0].Source.Modal.Profile of
        mpWoodBar:     Result := 'Modal · Wood Bar';
        mpMetalBar:    Result := 'Modal · Metal Bar';
        mpTineLamella: Result := 'Modal · Lamella';
        mpHandpan:     Result := 'Modal · Handpan';
        mpGamelanBell: Result := 'Modal · Bronze Bell';
        mpMembrane:    Result := 'Modal · Membrane';
      else
        Result := 'Modal · Sympathetic';
      end;
    iskKarplus:   Result := 'Karplus · String';
    iskAdditive:  Result := 'Additive · Harmonics';
    iskUnison:    Result := 'Stereo Unison';
    iskWavetable: Result := 'Wavetable';
    iskFm:        Result := 'FM Synth';
    iskPm:        Result := 'PM Tine';
  else
    Result := 'Oscillator';
  end;
  if Length(ARecipe.Zones) > 1 then
    Result := Result + ' · ' + IntToStr(Length(ARecipe.Zones)) + 'z';
end;

function TStudioInstrumentPicker.RecipeSearchText(const ARecipe: TInstrumentRecipe): String;
var
  LExtra: String;
begin
  LExtra := '';
  if (ARecipe.Id = 'shakuhachi') or (ARecipe.Id = 'shinobue') or (ARecipe.Id = 'sho') or
     (ARecipe.Id = 'hichiriki') or (ARecipe.Id = 'koto') or (ARecipe.Id = 'shamisen') or
     (ARecipe.Id = 'biwa') or (ARecipe.Id = 'taiko-pitched') then
    LExtra := ' japan japanese east asia gagaku zen';
  if (ARecipe.Id = 'cedar-flute') or (ARecipe.Id = 'quena') or (ARecipe.Id = 'panpipes') or
     (ARecipe.Id = 'charango') or (ARecipe.Id = 'cuatro') or (ARecipe.Id = 'guitarron') or
     (ARecipe.Id = 'berimbau') or (ARecipe.Id = 'jaw-harp') or (ARecipe.Id = 'kazoo') or
     (ARecipe.Id = 'banjo') or (ARecipe.Id = 'appalachian-dulcimer') or
     (ARecipe.Id = 'powwow-drum') or (ARecipe.Id = 'steelpan') or (ARecipe.Id = 'harmonica') then
    LExtra := LExtra + ' americas native indigenous folk mouth harp buzz';
  if ARecipe.Id = 'didgeridoo' then
    LExtra := LExtra + ' australia aboriginal dijirido didge drone';
  if ARecipe.Id = 'kazoo' then
    LExtra := LExtra + ' cazoo mirliton hum buzz';
  if ARecipe.Id = 'jaw-harp' then
    LExtra := LExtra + ' harp jaw jews harp mouth harp guimbarde twang';
  if (ARecipe.Id = 'sitar') or (ARecipe.Id = 'bansuri') or (ARecipe.Id = 'tabla-pitched') then
    LExtra := LExtra + ' india indian south asia raga';
  if (ARecipe.Id = 'kalimba') or (ARecipe.Id = 'kora') or (ARecipe.Id = 'balafon') then
    LExtra := LExtra + ' africa african thumb piano';
  if (ARecipe.Id = 'oud') or (ARecipe.Id = 'duduk') then
    LExtra := LExtra + ' middle east arabic persian armenian';
  if ARecipe.Id = 'gamelan-metallophone' then
    LExtra := LExtra + ' indonesia java bali bronze';
  if ARecipe.Id = 'cowbell' then
    LExtra := LExtra + ' cowbell agogo bell rock latin metallic perc aux';
  Result := LowerCase(String(ARecipe.Id) + ' ' + String(ARecipe.Caption) + ' ' +
    InstrumentCategoryLabel(ARecipe.Category) + ' ' + RecipeEngineTag(ARecipe) + LExtra);
end;

function TStudioInstrumentPicker.CategoryCount(const ACat: TInstrumentCategory): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(FRecipes) do
    if FRecipes[I].Category = ACat then
      Inc(Result);
end;

procedure TStudioInstrumentPicker.AttachInstrumentSelect(const ASelectId, ATitle: String;
  const ADefaultRole: Integer);
var
  LSel: TJSHTMLSelectElement;
  LGrp: TJSElement;
  LOpt: TJSHTMLOptionElement;
  LBtn: TJSHTMLButtonElement;
  LCat: TInstrumentCategory;
  I, LIdx: Integer;
begin
  LSel := SelectEl(ASelectId);
  if LSel = nil then Exit;

  // Populate backing <select> with categorized <optgroup>s for fallback & value integrity
  LSel.innerHTML := '';
  for LCat := Low(TInstrumentCategory) to High(TInstrumentCategory) do
  begin
    if CategoryCount(LCat) = 0 then Continue;
    LGrp := document.createElement('optgroup');
    LGrp.setAttribute('label', InstrumentCategoryLabel(LCat));
    for I := 0 to High(FRecipes) do
      if FRecipes[I].Category = LCat then
      begin
        LOpt := TJSHTMLOptionElement(document.createElement('option'));
        LOpt.value := String(FRecipes[I].Id);
        LOpt.textContent := String(FRecipes[I].Caption);
        LGrp.appendChild(LOpt);
      end;
    LSel.appendChild(LGrp);
  end;

  // Hide native select and insert tactile custom modal trigger button right after it
  LSel.setAttribute('hidden', 'hidden');
  LBtn := TJSHTMLButtonElement(document.createElement('button'));
  LBtn.setAttribute('type', 'button');
  LBtn.className := 'inst-picker-trigger';
  LBtn.setAttribute('data-picker-for', ASelectId);
  LBtn.setAttribute('aria-haspopup', 'dialog');
  LBtn.setAttribute('aria-label', ATitle);
  if LSel.parentNode <> nil then
    LSel.parentNode.insertBefore(LBtn, LSel.nextSibling);

  LIdx := Length(FSlots);
  SetLength(FSlots, LIdx + 1);
  FSlots[LIdx].SelectId := ASelectId;
  FSlots[LIdx].Title := ATitle;
  FSlots[LIdx].DefaultRole := ADefaultRole;
  FSlots[LIdx].TriggerBtn := LBtn;

  ListenTarget(LBtn, 'click', procedure(AE: TJSEvent)
  begin
    OpenForSlot(LIdx);
  end);
  ListenTarget(LSel, 'change', procedure(AE: TJSEvent)
  begin
    UpdateSlotTrigger(LIdx);
  end);

  UpdateSlotTrigger(LIdx);
end;

procedure TStudioInstrumentPicker.AttachPaletteSelect(const ASelectId: String);
var
  LSel: TJSHTMLSelectElement;
  LOpt: TJSHTMLOptionElement;
  LBtn: TJSHTMLButtonElement;
  I: Integer;
begin
  LSel := SelectEl(ASelectId);
  if LSel = nil then Exit;
  LSel.innerHTML := '';
  for I := 0 to High(FPalettes) do
  begin
    LOpt := TJSHTMLOptionElement(document.createElement('option'));
    LOpt.value := FPalettes[I].Value;
    LOpt.textContent := FPalettes[I].Title;
    LSel.appendChild(LOpt);
  end;
  LSel.value := 'auto';
  LSel.setAttribute('hidden', 'hidden');

  LBtn := TJSHTMLButtonElement(document.createElement('button'));
  LBtn.setAttribute('type', 'button');
  LBtn.className := 'inst-picker-trigger palette-picker-trigger';
  LBtn.setAttribute('data-palette-trigger', ASelectId);
  LBtn.setAttribute('aria-haspopup', 'dialog');
  LBtn.setAttribute('aria-label', 'Choose Instrument Palette');
  if LSel.parentNode <> nil then
    LSel.parentNode.insertBefore(LBtn, LSel.nextSibling);

  FPaletteTrigger := LBtn;
  ListenTarget(LBtn, 'click', procedure(AE: TJSEvent)
  begin
    OpenPaletteModal;
  end);
  ListenTarget(LSel, 'change', procedure(AE: TJSEvent)
  begin
    UpdatePaletteTrigger;
  end);
  UpdatePaletteTrigger;
end;

procedure TStudioInstrumentPicker.UpdateSlotTrigger(const AIdx: Integer);
var
  LSel: TJSHTMLSelectElement;
  LId, LCap, LCatLbl, LCatCls: String;
  LRIdx: Integer;
begin
  if (AIdx < 0) or (AIdx > High(FSlots)) or (FSlots[AIdx].TriggerBtn = nil) then Exit;
  LSel := SelectEl(FSlots[AIdx].SelectId);
  if LSel = nil then Exit;
  LId := LSel.value;
  LRIdx := FindRecipeIndex(LId);
  if LRIdx >= 0 then
  begin
    LCap := String(FRecipes[LRIdx].Caption);
    LCatLbl := InstrumentCategoryLabel(FRecipes[LRIdx].Category);
    LCatCls := CategoryAccentClass(FRecipes[LRIdx].Category);
  end
  else
  begin
    LCap := LId;
    LCatLbl := 'Instrument';
    LCatCls := 'cat-synth';
  end;
  FSlots[AIdx].TriggerBtn.innerHTML :=
    '<span class="inst-trig-copy">' +
      '<span class="inst-trig-name">' + EscHtml(LCap) + '</span>' +
      '<span class="inst-trig-cat ' + LCatCls + '">' + EscHtml(LCatLbl) + '</span>' +
    '</span>' +
    '<span class="inst-trig-chev" aria-hidden="true">▾</span>';
end;

procedure TStudioInstrumentPicker.UpdatePaletteTrigger;
var
  LSel: TJSHTMLSelectElement;
  LVal, LTitle, LSub: String;
  I: Integer;
begin
  if FPaletteTrigger = nil then Exit;
  LSel := SelectEl('learn-sound-palette');
  if LSel = nil then Exit;
  LVal := LSel.value;
  LTitle := 'Auto · Measure from Audio (Experimental)';
  LSub := 'Auto · Pure-DSP';
  for I := 0 to High(FPalettes) do
    if FPalettes[I].Value = LVal then
    begin
      LTitle := FPalettes[I].Title;
      LSub := PaletteGroupLabel(FPalettes[I].GroupKey);
      Break;
    end;
  FPaletteTrigger.innerHTML :=
    '<span class="inst-trig-copy">' +
      '<span class="inst-trig-name">' + EscHtml(LTitle) + '</span>' +
      '<span class="inst-trig-cat cat-world">' + EscHtml(LSub) + '</span>' +
    '</span>' +
    '<span class="inst-trig-chev" aria-hidden="true">▾</span>';
end;

procedure TStudioInstrumentPicker.SyncAllTriggers;
var
  I: Integer;
begin
  for I := 0 to High(FSlots) do
    UpdateSlotTrigger(I);
  UpdatePaletteTrigger;
end;

procedure TStudioInstrumentPicker.OpenForSlot(const AIdx: Integer);
var
  LSel: TJSHTMLSelectElement;
  LRIdx: Integer;
  LModal: TJSElement;
begin
  if (AIdx < 0) or (AIdx > High(FSlots)) then Exit;
  FCustomCallback := nil;
  FCustomCurrentId := '';
  FActiveSlotIdx := AIdx;
  FViewLevel := 0; // Always start at Level 1 (Category Selection) as requested!
  FActiveRoleFilter := -1;
  FSearchQuery := '';
  LSel := SelectEl(FSlots[AIdx].SelectId);
  if LSel <> nil then
  begin
    LRIdx := FindRecipeIndex(LSel.value);
    if LRIdx >= 0 then
      FActiveCategory := FRecipes[LRIdx].Category;
  end;
  if El('inst-picker-title') <> nil then
    El('inst-picker-title').textContent := FSlots[AIdx].Title;
  if El('inst-picker-count') <> nil then
    El('inst-picker-count').textContent := IntToStr(Length(FRecipes)) + ' Instruments';
  if InputEl('inst-picker-search') <> nil then
    InputEl('inst-picker-search').value := '';
  RenderInstModal;
  LModal := El('inst-picker-modal');
  if LModal <> nil then
    LModal.removeAttribute('hidden');
  if El('inst-picker-backdrop') <> nil then
    El('inst-picker-backdrop').removeAttribute('hidden');
end;

procedure TStudioInstrumentPicker.OpenForCustomPick(const ATitle: String;
  const ADefaultRole: Integer; const ACurrentId: String;
  const AOnPick: TPickerCustomCallback);
var
  LRIdx: Integer;
  LModal: TJSElement;
begin
  FActiveSlotIdx := -1;
  FCustomCallback := AOnPick;
  FCustomCurrentId := ACurrentId;
  FViewLevel := 0;
  FActiveRoleFilter := -1;
  FSearchQuery := '';
  LRIdx := FindRecipeIndex(ACurrentId);
  if LRIdx >= 0 then
    FActiveCategory := FRecipes[LRIdx].Category;
  if El('inst-picker-title') <> nil then
    El('inst-picker-title').textContent := ATitle;
  if El('inst-picker-count') <> nil then
    El('inst-picker-count').textContent := IntToStr(Length(FRecipes)) + ' Instruments';
  if InputEl('inst-picker-search') <> nil then
    InputEl('inst-picker-search').value := '';
  RenderInstModal;
  LModal := El('inst-picker-modal');
  if LModal <> nil then
    LModal.removeAttribute('hidden');
  if El('inst-picker-backdrop') <> nil then
    El('inst-picker-backdrop').removeAttribute('hidden');
end;

procedure TStudioInstrumentPicker.CloseInstModal;
begin
  FCustomCallback := nil;
  FCustomCurrentId := '';
  if El('inst-picker-modal') <> nil then
    El('inst-picker-modal').setAttribute('hidden', 'hidden');
  if El('inst-picker-backdrop') <> nil then
    El('inst-picker-backdrop').setAttribute('hidden', 'hidden');
end;

procedure TStudioInstrumentPicker.SelectInstrument(const AId: String);
var
  LSel: TJSHTMLSelectElement;
  LCb: TPickerCustomCallback;
begin
  if Assigned(FCustomCallback) then
  begin
    LCb := FCustomCallback;
    CloseInstModal;
    LCb(AId);
    Exit;
  end;
  if (FActiveSlotIdx < 0) or (FActiveSlotIdx > High(FSlots)) then Exit;
  LSel := SelectEl(FSlots[FActiveSlotIdx].SelectId);
  if LSel <> nil then
  begin
    LSel.value := AId;
    LSel.dispatchEvent(TJSEvent.new('change'));
  end;
  UpdateSlotTrigger(FActiveSlotIdx);
  CloseInstModal;
end;

procedure TStudioInstrumentPicker.PreviewInstrument(const AId: String);
var
  LRIdx: Integer;
  LRec: TInstrumentRecipe;
  LEngine: TPythianSynthEngine;
  LClip: TAudioClip;
  LNote: Integer;
  LUseChord: Boolean;
begin
  if FPlayer = nil then Exit;
  LRIdx := FindRecipeIndex(AId);
  if LRIdx < 0 then Exit;
  LRec := CopyInstrumentRecipe(FRecipes[LRIdx]);

  // Pick a musically natural register for this instrument so Bass/Wind/World shine immediately
  LUseChord := False;
  if (irBass in LRec.Roles) and not (irLead in LRec.Roles) then
    LNote := 45 // A2
  else if (LRec.Id = 'didgeridoo') or (LRec.Id = 'tuba') or (LRec.Id = 'bassoon') or
          (LRec.Id = 'bass-clarinet') or (LRec.Id = 'timpani') or (LRec.Id = 'taiko-pitched') or
          (LRec.Id = 'powwow-drum') or (LRec.Id = 'overtone-chant') or (LRec.Id = 'guitarron') then
    LNote := 43 // G2
  else if (LRec.Id = 'piccolo') or (LRec.Id = 'shinobue') or (LRec.Id = 'charango') then
    LNote := 76 // E5
  else if (irHarmony in LRec.Roles) and not (irLead in LRec.Roles) then
  begin
    LNote := 60;
    LUseChord := True;
  end
  else
    LNote := 64; // E4

  LEngine := TPythianSynthEngine.Create(22050, 1, 731 + Cardinal(LRIdx) * 19, 24);
  try
    LEngine.LoadRecipe(0, LRec);
    LEngine.AddMasterEffect(DefaultCatalogEffect(ceReverb));
    if LUseChord then
    begin
      LEngine.ScheduleNote(0, LNote, 102, 0.00, 0.55);
      LEngine.ScheduleNote(0, LNote + 4, 96, 0.04, 0.55);
      LEngine.ScheduleNote(0, LNote + 7, 98, 0.08, 0.55);
      LClip := LEngine.RenderClip(1.05);
    end
    else
    begin
      LEngine.ScheduleNote(0, LNote, 108, 0.00, 0.42);
      LEngine.ScheduleNote(0, LNote + 7, 104, 0.34, 0.45);
      LClip := LEngine.RenderClip(1.15);
    end;
    try
      FPlayer.PlayOneShot(LClip);
    finally
      LClip.Free;
    end;
  finally
    LEngine.Free;
  end;
end;

procedure TStudioInstrumentPicker.RenderInstModal;
var
  LNodes: TJSNodeList;
  I, LR: Integer;
  LB: TJSElement;
  LHasSearch: Boolean;
begin
  // Update role filter active chips
  LNodes := document.querySelectorAll('#inst-picker-roles .inst-role-chip');
  for I := 0 to LNodes.length - 1 do
  begin
    LB := TJSElement(LNodes.item(I));
    LR := StrToIntDef(LB.getAttribute('data-role'), -1);
    if LR = FActiveRoleFilter then LB.classList.add('is-active')
    else LB.classList.remove('is-active');
  end;

  LHasSearch := (Trim(FSearchQuery) <> '') or (FActiveRoleFilter >= 0);
  if (FViewLevel = 0) and (not LHasSearch) then
  begin
    if El('inst-cat-view') <> nil then El('inst-cat-view').removeAttribute('hidden');
    if El('inst-list-view') <> nil then El('inst-list-view').setAttribute('hidden', 'hidden');
    RenderCategoryGrid;
  end
  else
  begin
    if El('inst-cat-view') <> nil then El('inst-cat-view').setAttribute('hidden', 'hidden');
    if El('inst-list-view') <> nil then El('inst-list-view').removeAttribute('hidden');
    RenderInstrumentList;
  end;
end;

procedure TStudioInstrumentPicker.RenderCategoryGrid;
var
  LHost: TJSElement;
  LCat, LCurrCat: TInstrumentCategory;
  LSel: TJSHTMLSelectElement;
  LCard: TJSHTMLButtonElement;
  LRIdx, LCount: Integer;
  LHasCurr: Boolean;
  procedure BindCat(const ABtn: TJSHTMLButtonElement; const ACatVal: TInstrumentCategory);
  begin
    ListenTarget(ABtn, 'click', procedure(AE: TJSEvent)
    begin
      FActiveCategory := ACatVal;
      FViewLevel := 1;
      RenderInstModal;
    end);
  end;
begin
  LHost := El('inst-cat-grid');
  if LHost = nil then Exit;
  LHost.innerHTML := '';

  LHasCurr := False;
  LCurrCat := icElectronicSynth;
  if (FActiveSlotIdx >= 0) and (FActiveSlotIdx <= High(FSlots)) then
  begin
    LSel := SelectEl(FSlots[FActiveSlotIdx].SelectId);
    if LSel <> nil then
    begin
      LRIdx := FindRecipeIndex(LSel.value);
      if LRIdx >= 0 then
      begin
        LCurrCat := FRecipes[LRIdx].Category;
        LHasCurr := True;
      end;
    end;
  end
  else if FCustomCurrentId <> '' then
  begin
    LRIdx := FindRecipeIndex(FCustomCurrentId);
    if LRIdx >= 0 then
    begin
      LCurrCat := FRecipes[LRIdx].Category;
      LHasCurr := True;
    end;
  end;

  for LCat := Low(TInstrumentCategory) to High(TInstrumentCategory) do
  begin
    LCount := CategoryCount(LCat);
    if LCount = 0 then Continue;
    LCard := TJSHTMLButtonElement(document.createElement('button'));
    LCard.setAttribute('type', 'button');
    LCard.className := 'inst-cat-card ' + CategoryAccentClass(LCat);
    if LHasCurr and (LCat = LCurrCat) then
      LCard.classList.add('is-current');
    LCard.setAttribute('data-cat', InstrumentCategoryKey(LCat));
    LCard.innerHTML :=
      '<div class="inst-cat-head">' +
        '<span class="inst-cat-title">' + EscHtml(InstrumentCategoryLabel(LCat)) + '</span>' +
        '<span class="inst-cat-badge">' + IntToStr(LCount) + '</span>' +
      '</div>' +
      '<p class="inst-cat-desc">' + EscHtml(CategoryDescription(LCat)) + '</p>';
    BindCat(LCard, LCat);
    LHost.appendChild(LCard);
  end;
end;

procedure TStudioInstrumentPicker.RenderInstrumentList;
var
  LHost, LPills, LHeading: TJSElement;
  LSel: TJSHTMLSelectElement;
  LCurrId, LQ, LSearch: String;
  LGlobalFilter: Boolean;
  LCat: TInstrumentCategory;
  LPill: TJSHTMLButtonElement;
  LRow: TJSElement;
  LMainBtn, LPlayBtn: TJSHTMLButtonElement;
  I, LMatched: Integer;
  LRolesHtml, LCatBadgeHtml: String;

  procedure BindPill(const ABtn: TJSHTMLButtonElement; const ACatVal: TInstrumentCategory);
  begin
    ListenTarget(ABtn, 'click', procedure(AE: TJSEvent)
    begin
      FSearchQuery := '';
      if InputEl('inst-picker-search') <> nil then
        InputEl('inst-picker-search').value := '';
      FActiveCategory := ACatVal;
      FViewLevel := 1;
      RenderInstModal;
    end);
  end;

  procedure BindRow(const AMain, APlay: TJSHTMLButtonElement; const AId: String);
  begin
    ListenTarget(AMain, 'click', procedure(AE: TJSEvent)
    begin
      SelectInstrument(AId);
    end);
    ListenTarget(APlay, 'click', procedure(AE: TJSEvent)
    begin
      AE.stopPropagation;
      PreviewInstrument(AId);
    end);
  end;
begin
  LHost := El('inst-items-grid');
  LPills := El('inst-cat-pills');
  LHeading := El('inst-list-heading');
  if LHost = nil then Exit;

  LCurrId := '';
  if (FActiveSlotIdx >= 0) and (FActiveSlotIdx <= High(FSlots)) then
  begin
    LSel := SelectEl(FSlots[FActiveSlotIdx].SelectId);
    if LSel <> nil then LCurrId := LSel.value;
  end
  else if FCustomCurrentId <> '' then
    LCurrId := FCustomCurrentId;

  LQ := LowerCase(Trim(FSearchQuery));
  LGlobalFilter := (LQ <> '') or (FActiveRoleFilter >= 0);

  // Horizontal quick-switch category pills at Level 2
  if LPills <> nil then
  begin
    LPills.innerHTML := '';
    for LCat := Low(TInstrumentCategory) to High(TInstrumentCategory) do
    begin
      if CategoryCount(LCat) = 0 then Continue;
      LPill := TJSHTMLButtonElement(document.createElement('button'));
      LPill.setAttribute('type', 'button');
      LPill.className := 'inst-cat-pill';
      if (not LGlobalFilter) and (LCat = FActiveCategory) then
        LPill.classList.add('is-active');
      LPill.textContent := InstrumentCategoryLabel(LCat) + ' (' + IntToStr(CategoryCount(LCat)) + ')';
      BindPill(LPill, LCat);
      LPills.appendChild(LPill);
    end;
  end;

  LHost.innerHTML := '';
  LMatched := 0;
  for I := 0 to High(FRecipes) do
  begin
    if (not LGlobalFilter) and (FRecipes[I].Category <> FActiveCategory) then
      Continue;
    if (FActiveRoleFilter >= 0) and
       not (TInstrumentRole(FActiveRoleFilter) in FRecipes[I].Roles) then
      Continue;
    if LQ <> '' then
    begin
      LSearch := RecipeSearchText(FRecipes[I]);
      if Pos(LQ, LSearch) = 0 then
        Continue;
    end;

    Inc(LMatched);
    LRolesHtml := '';
    if irBass in FRecipes[I].Roles then LRolesHtml := LRolesHtml + '<span class="inst-tag tag-bass">Bass</span>';
    if irHarmony in FRecipes[I].Roles then LRolesHtml := LRolesHtml + '<span class="inst-tag tag-harm">Harmony</span>';
    if irLead in FRecipes[I].Roles then LRolesHtml := LRolesHtml + '<span class="inst-tag tag-lead">Lead</span>';
    if irPercussive in FRecipes[I].Roles then LRolesHtml := LRolesHtml + '<span class="inst-tag tag-perc">Perc</span>';

    LRow := document.createElement('div');
    LRow.className := 'inst-item-card';
    if String(FRecipes[I].Id) = LCurrId then
      LRow.classList.add('is-selected');
    LRow.setAttribute('data-inst-id', String(FRecipes[I].Id));

    if LGlobalFilter then
      LCatBadgeHtml := '<span class="inst-trig-cat ' + CategoryAccentClass(FRecipes[I].Category) + '">' +
        EscHtml(InstrumentCategoryLabel(FRecipes[I].Category)) + '</span>'
    else
      LCatBadgeHtml := '';

    LMainBtn := TJSHTMLButtonElement(document.createElement('button'));
    LMainBtn.setAttribute('type', 'button');
    LMainBtn.className := 'inst-item-select';
    LMainBtn.innerHTML :=
      '<div class="inst-item-title">' + EscHtml(String(FRecipes[I].Caption)) + '</div>' +
      '<div class="inst-item-meta">' +
        '<span class="inst-item-engine">' + EscHtml(RecipeEngineTag(FRecipes[I])) + '</span>' +
        LCatBadgeHtml +
        LRolesHtml +
      '</div>';

    LPlayBtn := TJSHTMLButtonElement(document.createElement('button'));
    LPlayBtn.setAttribute('type', 'button');
    LPlayBtn.className := 'inst-item-preview';
    LPlayBtn.setAttribute('title', 'Audition ' + String(FRecipes[I].Caption));
    LPlayBtn.setAttribute('aria-label', 'Audition ' + String(FRecipes[I].Caption));
    LPlayBtn.textContent := '▶';

    BindRow(LMainBtn, LPlayBtn, String(FRecipes[I].Id));
    LRow.appendChild(LMainBtn);
    LRow.appendChild(LPlayBtn);
    LHost.appendChild(LRow);
  end;

  if LHeading <> nil then
  begin
    if LGlobalFilter then
      LHeading.textContent := 'Matching Instruments (' + IntToStr(LMatched) + ')'
    else
      LHeading.textContent := InstrumentCategoryLabel(FActiveCategory) + ' (' + IntToStr(LMatched) + ')';
  end;

  if LMatched = 0 then
    LHost.innerHTML := '<div class="inst-empty-msg">No instruments match that filter. Try clearing search or role filters.</div>';
end;

procedure TStudioInstrumentPicker.OpenPaletteModal;
begin
  FPalViewLevel := 0;
  RenderPaletteModal;
  if El('palette-picker-modal') <> nil then
    El('palette-picker-modal').removeAttribute('hidden');
  if El('palette-picker-backdrop') <> nil then
    El('palette-picker-backdrop').removeAttribute('hidden');
end;

procedure TStudioInstrumentPicker.ClosePaletteModal;
begin
  if El('palette-picker-modal') <> nil then
    El('palette-picker-modal').setAttribute('hidden', 'hidden');
  if El('palette-picker-backdrop') <> nil then
    El('palette-picker-backdrop').setAttribute('hidden', 'hidden');
end;

procedure TStudioInstrumentPicker.SelectPalette(const AValue: String);
var
  LSel: TJSHTMLSelectElement;
begin
  LSel := SelectEl('learn-sound-palette');
  if LSel <> nil then
  begin
    LSel.value := AValue;
    LSel.dispatchEvent(TJSEvent.new('change'));
  end;
  UpdatePaletteTrigger;
  ClosePaletteModal;
end;

procedure TStudioInstrumentPicker.RenderPaletteModal;
const
  CGroups: array[0..4] of String = ('classical', 'jazz', 'rock_folk', 'world', 'electronic');
var
  LCatHost, LListHost, LHead: TJSElement;
  LSel: TJSHTMLSelectElement;
  LCurrVal: String;
  LCard: TJSHTMLButtonElement;
  I, J, LCount: Integer;

  procedure BindPalGroup(const ABtn: TJSHTMLButtonElement; const AGrp: String);
  begin
    ListenTarget(ABtn, 'click', procedure(AE: TJSEvent)
    begin
      FPalActiveGroup := AGrp;
      FPalViewLevel := 1;
      RenderPaletteModal;
    end);
  end;

  procedure BindPalPick(const ABtn: TJSHTMLButtonElement; const AVal: String);
  begin
    ListenTarget(ABtn, 'click', procedure(AE: TJSEvent)
    begin
      SelectPalette(AVal);
    end);
  end;
begin
  LSel := SelectEl('learn-sound-palette');
  if LSel <> nil then LCurrVal := LSel.value else LCurrVal := 'auto';

  if FPalViewLevel = 0 then
  begin
    if El('pal-cat-view') <> nil then El('pal-cat-view').removeAttribute('hidden');
    if El('pal-list-view') <> nil then El('pal-list-view').setAttribute('hidden', 'hidden');
    LCatHost := El('pal-cat-grid');
    if LCatHost = nil then Exit;
    LCatHost.innerHTML := '';

    // Top 1-tap Auto card
    LCard := TJSHTMLButtonElement(document.createElement('button'));
    LCard.setAttribute('type', 'button');
    LCard.className := 'inst-cat-card cat-synth pal-auto-card';
    if LCurrVal = 'auto' then LCard.classList.add('is-current');
    LCard.innerHTML :=
      '<div class="inst-cat-head">' +
        '<span class="inst-cat-title">Auto · Measure from Audio (Experimental · Recommended)</span>' +
        '<span class="inst-cat-badge">Pure-DSP</span>' +
      '</div>' +
      '<p class="inst-cat-desc">' + EscHtml(PaletteGroupDescription('auto')) + '</p>';
    BindPalPick(LCard, 'auto');
    LCatHost.appendChild(LCard);

    for I := 0 to High(CGroups) do
    begin
      LCount := 0;
      for J := 0 to High(FPalettes) do
        if FPalettes[J].GroupKey = CGroups[I] then
          Inc(LCount);
      LCard := TJSHTMLButtonElement(document.createElement('button'));
      LCard.setAttribute('type', 'button');
      LCard.className := 'inst-cat-card';
      if CGroups[I] = 'world' then LCard.classList.add('cat-world')
      else if CGroups[I] = 'classical' then LCard.classList.add('cat-strings')
      else if CGroups[I] = 'jazz' then LCard.classList.add('cat-brass')
      else if CGroups[I] = 'rock_folk' then LCard.classList.add('cat-guitar')
      else LCard.classList.add('cat-synth');
      LCard.innerHTML :=
        '<div class="inst-cat-head">' +
          '<span class="inst-cat-title">' + EscHtml(PaletteGroupLabel(CGroups[I])) + '</span>' +
          '<span class="inst-cat-badge">' + IntToStr(LCount) + ' palettes →</span>' +
        '</div>' +
        '<p class="inst-cat-desc">' + EscHtml(PaletteGroupDescription(CGroups[I])) + '</p>';
      BindPalGroup(LCard, CGroups[I]);
      LCatHost.appendChild(LCard);
    end;
  end
  else
  begin
    if El('pal-cat-view') <> nil then El('pal-cat-view').setAttribute('hidden', 'hidden');
    if El('pal-list-view') <> nil then El('pal-list-view').removeAttribute('hidden');
    LHead := El('pal-list-heading');
    if LHead <> nil then
      LHead.textContent := PaletteGroupLabel(FPalActiveGroup);
    LListHost := El('pal-items-grid');
    if LListHost = nil then Exit;
    LListHost.innerHTML := '';
    for I := 0 to High(FPalettes) do
    begin
      if FPalettes[I].GroupKey <> FPalActiveGroup then Continue;
      LCard := TJSHTMLButtonElement(document.createElement('button'));
      LCard.setAttribute('type', 'button');
      LCard.className := 'inst-cat-card pal-item-card';
      if FPalettes[I].Value = LCurrVal then LCard.classList.add('is-current');
      LCard.innerHTML :=
        '<div class="inst-cat-head">' +
          '<span class="inst-cat-title">' + EscHtml(FPalettes[I].Title) + '</span>' +
          '<span class="inst-cat-badge">' + EscHtml(FPalettes[I].DrumHint) + '</span>' +
        '</div>' +
        '<p class="inst-cat-desc">' + EscHtml(FPalettes[I].Detail) + '</p>';
      BindPalPick(LCard, FPalettes[I].Value);
      LListHost.appendChild(LCard);
    end;
  end;
end;

procedure TStudioInstrumentPicker.BindModalEvents;
var
  LNodes: TJSNodeList;
  I: Integer;
  LB: TJSElement;
  procedure BindRoleChip(const AEl: TJSElement; const ARoleVal: Integer);
  begin
    ListenTarget(AEl, 'click', procedure(AE: TJSEvent)
    begin
      if FActiveRoleFilter = ARoleVal then
        FActiveRoleFilter := -1
      else
        FActiveRoleFilter := ARoleVal;
      RenderInstModal;
    end);
  end;
begin
  ListenTarget(El('btn-inst-picker-close'), 'click', procedure(AE: TJSEvent)
  begin
    CloseInstModal;
  end);
  ListenTarget(El('inst-picker-backdrop'), 'click', procedure(AE: TJSEvent)
  begin
    CloseInstModal;
  end);
  ListenTarget(El('btn-inst-back-cats'), 'click', procedure(AE: TJSEvent)
  begin
    FViewLevel := 0;
    FSearchQuery := '';
    FActiveRoleFilter := -1;
    if InputEl('inst-picker-search') <> nil then
      InputEl('inst-picker-search').value := '';
    RenderInstModal;
  end);
  ListenTarget(InputEl('inst-picker-search'), 'input', procedure(AE: TJSEvent)
  begin
    FSearchQuery := InputEl('inst-picker-search').value;
    RenderInstModal;
  end);

  LNodes := document.querySelectorAll('#inst-picker-roles .inst-role-chip');
  for I := 0 to LNodes.length - 1 do
  begin
    LB := TJSElement(LNodes.item(I));
    BindRoleChip(LB, StrToIntDef(LB.getAttribute('data-role'), -1));
  end;

  ListenTarget(El('btn-pal-picker-close'), 'click', procedure(AE: TJSEvent)
  begin
    ClosePaletteModal;
  end);
  ListenTarget(El('palette-picker-backdrop'), 'click', procedure(AE: TJSEvent)
  begin
    ClosePaletteModal;
  end);
  ListenTarget(El('btn-pal-back-cats'), 'click', procedure(AE: TJSEvent)
  begin
    FPalViewLevel := 0;
    RenderPaletteModal;
  end);

  // Escape key closes either custom picker modal cleanly
  ListenTarget(document, 'keydown', procedure(AE: TJSEvent)
  var
    LKey: String;
  begin
    LKey := String(TJSObject(AE)['key']);
    if LKey = 'Escape' then
    begin
      if (El('inst-picker-modal') <> nil) and (not El('inst-picker-modal').hasAttribute('hidden')) then
        CloseInstModal;
      if (El('palette-picker-modal') <> nil) and (not El('palette-picker-modal').hasAttribute('hidden')) then
        ClosePaletteModal;
    end;
  end);

  // Listen for cross-unit picker sync events (e.g. from pythian.studio.learn.pas)
  ListenTarget(window, 'pythian-picker-sync', procedure(AE: TJSEvent)
  begin
    SyncAllTriggers;
  end);
end;

end.
