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
unit pythian.studio.modals;

{$mode delphi}
{$H+}
{$modeswitch externalclass}

interface

uses
  SysUtils, Math, Web, JS;

type
  TModalEventProc = reference to procedure(AE: TJSEvent);
  TModalConfig = record
    Id: String;
    ContainerId: String;
    SurfaceSelector: String;  // '' means container itself is the movable surface
    HandleSelector: String;
    MinWidth: Double;
    MinHeight: Double;
    MaxWidth: Double;
    DefaultWidthFrac: Double;
    DefaultHeightFrac: Double; // <= 0 means auto height capped to viewport
    AutoWideThreshold: Double; // > 0 adds .is-wide-layout when width >= threshold
  end;

  { Unified desktop floating modal manager:
    - Computes viewport-aware dynamic default width, height & centered position on desktop
    - Adds header-bar dragging (with double-click to reset) and SE/E/S resize handles
    - Memorizes per-modal (left, top, width, height) strictly IN MEMORY for the current
      session only (new session / reload cleanly resets to dynamic defaults)
    - Automatically re-clamps open modals on window resize and yields cleanly on mobile (<= 720px). }
  TStudioModalManager = class
  private
    FModals: array of TModalConfig;
    FGeom: TJSObject;       // Strictly in-memory map: ModalId -> { left, top, width, height }
    FActiveMode: String;    // '' | 'drag' | 'resize-se' | 'resize-e' | 'resize-s'
    FActiveIdx: Integer;
    FStartX: Double;
    FStartY: Double;
    FStartLeft: Double;
    FStartTop: Double;
    FStartW: Double;
    FStartH: Double;

    function IsDesktop: Boolean;
    function FindModalIndex(const AId: String): Integer;
    function ResolveContainer(const ACfg: TModalConfig): TJSHTMLElement;
    function ResolveSurface(const ACfg: TModalConfig): TJSHTMLElement;
    function ResolveHandle(const ACfg: TModalConfig; const ASurface: TJSHTMLElement): TJSHTMLElement;
    function IsInteractiveTarget(const ATarget: TJSElement): Boolean;
    procedure ClearDesktopStyles(const ASurface: TJSHTMLElement);
    procedure UpdateWideClass(const ACfg: TModalConfig; const ASurface: TJSHTMLElement; const AWidth: Double);
    procedure SaveGeom(const AId: String; const ALeft, ATop, AWidth, AHeight: Double);
    procedure AttachHandles(const AIdx: Integer);
    procedure StartDrag(const AIdx: Integer; const AE: TJSEvent);
    procedure StartResize(const AIdx: Integer; const AMode: String; const AE: TJSEvent);
    procedure HandlePointerMove(const AE: TJSEvent);
    procedure HandlePointerUp(const AE: TJSEvent);
    procedure ObserveContainerHidden(const AIdx: Integer);
  public
    constructor Create;
    procedure RegisterModal(const AId, AContainerId, ASurfaceSelector, AHandleSelector: String;
      const AMinWidth, AMinHeight, AMaxWidth, ADefaultWidthFrac: Double;
      const ADefaultHeightFrac: Double = 0.0; const AAutoWideThreshold: Double = 0.0);
    procedure ApplyLayout(const AId: String; const AForceDefault: Boolean = False);
    procedure ClampVisible(const AId: String);
    procedure ClampAllOpen;
    procedure ResetGeometry(const AId: String);
    function GetSavedGeom(const AId: String): TJSObject;
  end;

implementation

const
  CDesktopMinViewportWidth = 720.0;
  CEdgePad = 12.0;

procedure ListenEl(const ATarget: TJSEventTarget; const AEvent: String;
  const AHandler: TModalEventProc);
begin
  if ATarget <> nil then
    ATarget.addEventListener(AEvent, TJSRawEventHandler(AHandler));
end;

function EvClientX(const AE: TJSEvent): Double;
var
  O: TJSObject;
begin
  O := TJSObject(AE);
  if isNumber(O['clientX']) then Result := Double(O['clientX'])
  else Result := 0.0;
end;

function EvClientY(const AE: TJSEvent): Double;
var
  O: TJSObject;
begin
  O := TJSObject(AE);
  if isNumber(O['clientY']) then Result := Double(O['clientY'])
  else Result := 0.0;
end;

function EvButton(const AE: TJSEvent): Integer;
var
  O: TJSObject;
begin
  O := TJSObject(AE);
  if isNumber(O['button']) then Result := Trunc(Double(O['button']))
  else Result := 0;
end;

function HasExplicitHeight(const AGeom: TJSObject): Boolean;
begin
  Result := (AGeom <> nil) and isNumber(AGeom['height']) and (Double(AGeom['height']) > 40.0);
end;

constructor TStudioModalManager.Create;
begin
  inherited Create;
  FModals := nil;
  FGeom := TJSObject.new;
  FActiveMode := '';
  FActiveIdx := -1;

  ListenEl(window, 'pointermove', procedure(AE: TJSEvent)
  begin
    HandlePointerMove(AE);
  end);
  ListenEl(window, 'pointerup', procedure(AE: TJSEvent)
  begin
    HandlePointerUp(AE);
  end);
  ListenEl(window, 'pointercancel', procedure(AE: TJSEvent)
  begin
    HandlePointerUp(AE);
  end);
  ListenEl(window, 'resize', procedure(AE: TJSEvent)
  begin
    ClampAllOpen;
  end);
end;

function TStudioModalManager.IsDesktop: Boolean;
begin
  Result := window.innerWidth > CDesktopMinViewportWidth;
end;

function TStudioModalManager.FindModalIndex(const AId: String): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FModals) do
    if FModals[I].Id = AId then
    begin
      Result := I;
      Exit;
    end;
  Result := -1;
end;

function TStudioModalManager.ResolveContainer(const ACfg: TModalConfig): TJSHTMLElement;
var
  E: TJSElement;
begin
  E := document.getElementById(ACfg.ContainerId);
  if E <> nil then Result := TJSHTMLElement(E)
  else Result := nil;
end;

function TStudioModalManager.ResolveSurface(const ACfg: TModalConfig): TJSHTMLElement;
var
  C: TJSHTMLElement;
  S: TJSElement;
begin
  C := ResolveContainer(ACfg);
  if C = nil then begin Result := nil; Exit; end;
  if Trim(ACfg.SurfaceSelector) = '' then
    Result := C
  else
  begin
    S := C.querySelector(ACfg.SurfaceSelector);
    if S <> nil then Result := TJSHTMLElement(S)
    else Result := C;
  end;
end;

function TStudioModalManager.ResolveHandle(const ACfg: TModalConfig;
  const ASurface: TJSHTMLElement): TJSHTMLElement;
var
  H: TJSElement;
begin
  if (ASurface = nil) or (Trim(ACfg.HandleSelector) = '') then begin Result := nil; Exit; end;
  H := ASurface.querySelector(ACfg.HandleSelector);
  if H <> nil then Result := TJSHTMLElement(H)
  else Result := nil;
end;

function TStudioModalManager.IsInteractiveTarget(const ATarget: TJSElement): Boolean;
var
  Cur: TJSElement;
  Tag: String;
begin
  Result := False;
  Cur := ATarget;
  while Cur <> nil do
  begin
    Tag := UpperCase(Cur.tagName);
    if (Tag = 'BUTTON') or (Tag = 'INPUT') or (Tag = 'SELECT') or
       (Tag = 'TEXTAREA') or (Tag = 'A') or (Tag = 'LABEL') or (Tag = 'OPTION') then
    begin
      Result := True;
      Exit;
    end;
    if Cur.classList.contains('modal-resize-grip') then
    begin
      Result := True;
      Exit;
    end;
    if (Cur.parentElement = nil) or (Cur.classList.contains('is-modal-drag-handle')) then
      Break;
    Cur := Cur.parentElement;
  end;
end;

procedure TStudioModalManager.ClearDesktopStyles(const ASurface: TJSHTMLElement);
begin
  if ASurface = nil then Exit;
  ASurface.classList.remove('is-desktop-managed');
  ASurface.classList.remove('is-wide-layout');
  ASurface.style.removeProperty('position');
  ASurface.style.removeProperty('left');
  ASurface.style.removeProperty('top');
  ASurface.style.removeProperty('right');
  ASurface.style.removeProperty('bottom');
  ASurface.style.removeProperty('width');
  ASurface.style.removeProperty('height');
  ASurface.style.removeProperty('max-width');
  ASurface.style.removeProperty('max-height');
  ASurface.style.removeProperty('margin');
  ASurface.style.removeProperty('transform');
end;

procedure TStudioModalManager.UpdateWideClass(const ACfg: TModalConfig;
  const ASurface: TJSHTMLElement; const AWidth: Double);
begin
  if (ASurface = nil) or (ACfg.AutoWideThreshold <= 0.0) then Exit;
  if AWidth >= ACfg.AutoWideThreshold then
    ASurface.classList.add('is-wide-layout')
  else
    ASurface.classList.remove('is-wide-layout');
end;

procedure TStudioModalManager.SaveGeom(const AId: String;
  const ALeft, ATop, AWidth, AHeight: Double);
var
  G: TJSObject;
begin
  G := TJSObject.new;
  G['left'] := Round(ALeft);
  G['top'] := Round(ATop);
  G['width'] := Round(AWidth);
  if AHeight > 40.0 then
    G['height'] := Round(AHeight);
  FGeom[AId] := G;
end;

procedure TStudioModalManager.ObserveContainerHidden(const AIdx: Integer);
type
  TMutCallback = reference to procedure;
var
  LCont: TJSHTMLElement;
  LId: String;
  LPrevHidden: Boolean;
  LCb: TMutCallback;
begin
  LCont := ResolveContainer(FModals[AIdx]);
  if LCont = nil then Exit;
  LId := FModals[AIdx].Id;
  LPrevHidden := LCont.hasAttribute('hidden');
  LCb := procedure
  var
    LNowHidden: Boolean;
  begin
    LNowHidden := LCont.hasAttribute('hidden');
    if LPrevHidden and (not LNowHidden) then
      ApplyLayout(LId, False);
    LPrevHidden := LNowHidden;
  end;
  asm
    if (typeof MutationObserver !== 'undefined') {
      var cb = LCb;
      var obs = new MutationObserver(function() { cb(); });
      obs.observe(LCont, { attributes: true, attributeFilter: ['hidden'] });
    }
  end;
end;

procedure TStudioModalManager.AttachHandles(const AIdx: Integer);
var
  LSurf, LHandle: TJSHTMLElement;
  LGripSE, LGripE, LGripS: TJSHTMLElement;
  LModalId: String;
begin
  LSurf := ResolveSurface(FModals[AIdx]);
  if LSurf = nil then Exit;
  LModalId := FModals[AIdx].Id;
  LSurf.setAttribute('data-modal-id', LModalId);

  LHandle := ResolveHandle(FModals[AIdx], LSurf);
  if LHandle <> nil then
  begin
    LHandle.classList.add('is-modal-drag-handle');
    LHandle.setAttribute('title', 'Drag to move (double-click to reset position & size)');
    ListenEl(LHandle, 'pointerdown', procedure(AE: TJSEvent)
    var
      LId: String;
      LFound: Integer;
    begin
      LId := LSurf.getAttribute('data-modal-id');
      LFound := FindModalIndex(LId);
      if LFound >= 0 then StartDrag(LFound, AE);
    end);
    ListenEl(LHandle, 'dblclick', procedure(AE: TJSEvent)
    var
      LId: String;
    begin
      if not IsDesktop then Exit;
      if IsInteractiveTarget(TJSElement(AE.target)) then Exit;
      LId := LSurf.getAttribute('data-modal-id');
      ResetGeometry(LId);
    end);
  end;

  if LSurf.querySelector('.modal-resize-grip.is-se') = nil then
  begin
    LGripE := TJSHTMLElement(document.createElement('div'));
    LGripE.className := 'modal-resize-grip is-e';
    LGripE.setAttribute('aria-hidden', 'true');
    ListenEl(LGripE, 'pointerdown', procedure(AE: TJSEvent)
    var
      LFound: Integer;
    begin
      LFound := FindModalIndex(LSurf.getAttribute('data-modal-id'));
      if LFound >= 0 then StartResize(LFound, 'resize-e', AE);
    end);
    LSurf.appendChild(LGripE);

    LGripS := TJSHTMLElement(document.createElement('div'));
    LGripS.className := 'modal-resize-grip is-s';
    LGripS.setAttribute('aria-hidden', 'true');
    ListenEl(LGripS, 'pointerdown', procedure(AE: TJSEvent)
    var
      LFound: Integer;
    begin
      LFound := FindModalIndex(LSurf.getAttribute('data-modal-id'));
      if LFound >= 0 then StartResize(LFound, 'resize-s', AE);
    end);
    LSurf.appendChild(LGripS);

    LGripSE := TJSHTMLElement(document.createElement('div'));
    LGripSE.className := 'modal-resize-grip is-se';
    LGripSE.setAttribute('title', 'Drag corner to resize');
    LGripSE.setAttribute('aria-hidden', 'true');
    LGripSE.innerHTML :=
      '<svg width="14" height="14" viewBox="0 0 14 14" fill="none" aria-hidden="true">' +
      '<path d="M4 13L13 4M8 13L13 8M11.5 13L13 11.5" stroke="currentColor" stroke-width="1.5" stroke-linecap="round"/>' +
      '</svg>';
    ListenEl(LGripSE, 'pointerdown', procedure(AE: TJSEvent)
    var
      LFound: Integer;
    begin
      LFound := FindModalIndex(LSurf.getAttribute('data-modal-id'));
      if LFound >= 0 then StartResize(LFound, 'resize-se', AE);
    end);
    LSurf.appendChild(LGripSE);
  end;
end;

procedure TStudioModalManager.RegisterModal(const AId, AContainerId,
  ASurfaceSelector, AHandleSelector: String;
  const AMinWidth, AMinHeight, AMaxWidth, ADefaultWidthFrac: Double;
  const ADefaultHeightFrac: Double; const AAutoWideThreshold: Double);
var
  LIdx: Integer;
begin
  if FindModalIndex(AId) >= 0 then Exit;
  LIdx := Length(FModals);
  SetLength(FModals, LIdx + 1);
  FModals[LIdx].Id := AId;
  FModals[LIdx].ContainerId := AContainerId;
  FModals[LIdx].SurfaceSelector := ASurfaceSelector;
  FModals[LIdx].HandleSelector := AHandleSelector;
  FModals[LIdx].MinWidth := AMinWidth;
  FModals[LIdx].MinHeight := AMinHeight;
  FModals[LIdx].MaxWidth := AMaxWidth;
  FModals[LIdx].DefaultWidthFrac := ADefaultWidthFrac;
  FModals[LIdx].DefaultHeightFrac := ADefaultHeightFrac;
  FModals[LIdx].AutoWideThreshold := AAutoWideThreshold;
  AttachHandles(LIdx);
  ObserveContainerHidden(LIdx);
end;

procedure TStudioModalManager.ApplyLayout(const AId: String; const AForceDefault: Boolean);
var
  LIdx: Integer;
  LCfg: TModalConfig;
  LSurf: TJSHTMLElement;
  LSaved: TJSObject;
  LRect: TJSDOMRect;
  LVw, LVh, LW, LH, LLeft, LTop, LMaxW, LMaxH: Double;
  LUseSavedH: Boolean;
begin
  LIdx := FindModalIndex(AId);
  if LIdx < 0 then Exit;
  LCfg := FModals[LIdx];
  LSurf := ResolveSurface(LCfg);
  if LSurf = nil then Exit;

  if not IsDesktop then
  begin
    ClearDesktopStyles(LSurf);
    Exit;
  end;

  LVw := window.innerWidth;
  LVh := window.innerHeight;
  LMaxW := Max(280.0, LVw - CEdgePad * 2.0);
  LMaxH := Max(220.0, LVh - CEdgePad * 2.0);

  LSaved := nil;
  if (not AForceDefault) and isObject(FGeom[AId]) then
    LSaved := TJSObject(FGeom[AId]);

  LSurf.classList.add('is-desktop-managed');
  LSurf.style.setProperty('position', 'fixed');
  LSurf.style.setProperty('margin', '0');
  LSurf.style.setProperty('right', 'auto');
  LSurf.style.setProperty('bottom', 'auto');
  LSurf.style.setProperty('transform', 'none');
  LSurf.style.setProperty('max-width', IntToStr(Round(LMaxW)) + 'px');
  LSurf.style.setProperty('max-height', IntToStr(Round(LMaxH)) + 'px');

  if LSaved <> nil then
  begin
    LW := Min(LMaxW, Max(Min(LCfg.MinWidth, LMaxW), Double(LSaved['width'])));
    LSurf.style.setProperty('width', IntToStr(Round(LW)) + 'px');
    UpdateWideClass(LCfg, LSurf, LW);

    LUseSavedH := HasExplicitHeight(LSaved);
    if LUseSavedH then
    begin
      LH := Min(LMaxH, Max(Min(LCfg.MinHeight, LMaxH), Double(LSaved['height'])));
      LSurf.style.setProperty('height', IntToStr(Round(LH)) + 'px');
    end
    else
    begin
      LSurf.style.removeProperty('height');
      LRect := LSurf.getBoundingClientRect;
      LH := Min(LMaxH, Max(160.0, LRect.height));
    end;

    LLeft := Max(CEdgePad, Min(LVw - LW - CEdgePad, Double(LSaved['left'])));
    LTop := Max(CEdgePad, Min(LVh - LH - CEdgePad, Double(LSaved['top'])));
    LSurf.style.setProperty('left', IntToStr(Round(LLeft)) + 'px');
    LSurf.style.setProperty('top', IntToStr(Round(LTop)) + 'px');
  end
  else
  begin
    LW := Min(LMaxW, Min(LCfg.MaxWidth, Max(Min(LCfg.MinWidth, LMaxW), Round(LVw * LCfg.DefaultWidthFrac))));
    LSurf.style.setProperty('width', IntToStr(Round(LW)) + 'px');
    UpdateWideClass(LCfg, LSurf, LW);

    if LCfg.DefaultHeightFrac > 0.0 then
    begin
      LH := Min(LMaxH, Max(Min(LCfg.MinHeight, LMaxH), Round(LVh * LCfg.DefaultHeightFrac)));
      LSurf.style.setProperty('height', IntToStr(Round(LH)) + 'px');
    end
    else
    begin
      LSurf.style.removeProperty('height');
      LRect := LSurf.getBoundingClientRect;
      LH := Min(LMaxH, Max(160.0, LRect.height));
    end;

    LLeft := Max(CEdgePad, Round((LVw - LW) * 0.5));
    LTop := Max(CEdgePad, Round((LVh - LH) * 0.5));
    LSurf.style.setProperty('left', IntToStr(Round(LLeft)) + 'px');
    LSurf.style.setProperty('top', IntToStr(Round(LTop)) + 'px');
  end;
end;

procedure TStudioModalManager.ClampVisible(const AId: String);
var
  LIdx: Integer;
  LCfg: TModalConfig;
  LCont, LSurf: TJSHTMLElement;
  LRect: TJSDOMRect;
  LVw, LVh, LW, LH, LLeft, LTop, LMaxW, LMaxH: Double;
begin
  LIdx := FindModalIndex(AId);
  if LIdx < 0 then Exit;
  LCfg := FModals[LIdx];
  LCont := ResolveContainer(LCfg);
  LSurf := ResolveSurface(LCfg);
  if (LCont = nil) or (LSurf = nil) or LCont.hasAttribute('hidden') then Exit;

  if not IsDesktop then
  begin
    ClearDesktopStyles(LSurf);
    Exit;
  end;

  LVw := window.innerWidth;
  LVh := window.innerHeight;
  LMaxW := Max(280.0, LVw - CEdgePad * 2.0);
  LMaxH := Max(220.0, LVh - CEdgePad * 2.0);
  LRect := LSurf.getBoundingClientRect;
  LW := Min(LMaxW, Max(240.0, LRect.width));
  LH := Min(LMaxH, Max(140.0, LRect.height));
  LLeft := Max(CEdgePad, Min(LVw - LW - CEdgePad, LRect.left));
  LTop := Max(CEdgePad, Min(LVh - LH - CEdgePad, LRect.top));

  LSurf.style.setProperty('max-width', IntToStr(Round(LMaxW)) + 'px');
  LSurf.style.setProperty('max-height', IntToStr(Round(LMaxH)) + 'px');
  LSurf.style.setProperty('width', IntToStr(Round(LW)) + 'px');
  LSurf.style.setProperty('left', IntToStr(Round(LLeft)) + 'px');
  LSurf.style.setProperty('top', IntToStr(Round(LTop)) + 'px');
  UpdateWideClass(LCfg, LSurf, LW);
end;

procedure TStudioModalManager.ClampAllOpen;
var
  I: Integer;
begin
  for I := 0 to High(FModals) do
    ClampVisible(FModals[I].Id);
end;

procedure TStudioModalManager.ResetGeometry(const AId: String);
var
  LKey: String;
  LG: TJSObject;
begin
  LKey := AId;
  LG := FGeom;
  asm
    delete LG[LKey];
  end;
  ApplyLayout(AId, True);
end;

function TStudioModalManager.GetSavedGeom(const AId: String): TJSObject;
begin
  if isObject(FGeom[AId]) then
    Result := TJSObject(FGeom[AId])
  else
    Result := nil;
end;

procedure TStudioModalManager.StartDrag(const AIdx: Integer; const AE: TJSEvent);
var
  LSurf: TJSHTMLElement;
  LRect: TJSDOMRect;
begin
  if not IsDesktop then Exit;
  if EvButton(AE) <> 0 then Exit;
  if IsInteractiveTarget(TJSElement(AE.target)) then Exit;
  LSurf := ResolveSurface(FModals[AIdx]);
  if LSurf = nil then Exit;

  AE.preventDefault;
  LRect := LSurf.getBoundingClientRect;
  FActiveIdx := AIdx;
  FActiveMode := 'drag';
  FStartX := EvClientX(AE);
  FStartY := EvClientY(AE);
  FStartLeft := LRect.left;
  FStartTop := LRect.top;
  FStartW := LRect.width;
  FStartH := LRect.height;

  LSurf.classList.add('is-desktop-managed');
  LSurf.classList.add('is-dragging');
  LSurf.style.setProperty('position', 'fixed');
  LSurf.style.setProperty('margin', '0');
  LSurf.style.setProperty('right', 'auto');
  LSurf.style.setProperty('bottom', 'auto');
  LSurf.style.setProperty('transform', 'none');
  LSurf.style.setProperty('width', IntToStr(Round(FStartW)) + 'px');
  LSurf.style.setProperty('left', IntToStr(Round(FStartLeft)) + 'px');
  LSurf.style.setProperty('top', IntToStr(Round(FStartTop)) + 'px');
end;

procedure TStudioModalManager.StartResize(const AIdx: Integer; const AMode: String; const AE: TJSEvent);
var
  LSurf: TJSHTMLElement;
  LRect: TJSDOMRect;
begin
  if not IsDesktop then Exit;
  if EvButton(AE) <> 0 then Exit;
  LSurf := ResolveSurface(FModals[AIdx]);
  if LSurf = nil then Exit;

  AE.preventDefault;
  AE.stopPropagation;
  LRect := LSurf.getBoundingClientRect;
  FActiveIdx := AIdx;
  FActiveMode := AMode;
  FStartX := EvClientX(AE);
  FStartY := EvClientY(AE);
  FStartLeft := LRect.left;
  FStartTop := LRect.top;
  FStartW := LRect.width;
  FStartH := LRect.height;

  LSurf.classList.add('is-desktop-managed');
  LSurf.classList.add('is-resizing');
  LSurf.style.setProperty('position', 'fixed');
  LSurf.style.setProperty('margin', '0');
  LSurf.style.setProperty('right', 'auto');
  LSurf.style.setProperty('bottom', 'auto');
  LSurf.style.setProperty('transform', 'none');
  LSurf.style.setProperty('left', IntToStr(Round(FStartLeft)) + 'px');
  LSurf.style.setProperty('top', IntToStr(Round(FStartTop)) + 'px');
  LSurf.style.setProperty('width', IntToStr(Round(FStartW)) + 'px');
  LSurf.style.setProperty('height', IntToStr(Round(FStartH)) + 'px');
end;

procedure TStudioModalManager.HandlePointerMove(const AE: TJSEvent);
var
  LCfg: TModalConfig;
  LSurf: TJSHTMLElement;
  LDx, LDy, LVw, LVh, LNewLeft, LNewTop, LNewW, LNewH, LMinW, LMinH, LMaxW, LMaxH: Double;
begin
  if (FActiveMode = '') or (FActiveIdx < 0) or (FActiveIdx > High(FModals)) then Exit;
  LCfg := FModals[FActiveIdx];
  LSurf := ResolveSurface(LCfg);
  if LSurf = nil then Exit;

  LDx := EvClientX(AE) - FStartX;
  LDy := EvClientY(AE) - FStartY;
  LVw := window.innerWidth;
  LVh := window.innerHeight;

  if FActiveMode = 'drag' then
  begin
    LNewLeft := Max(CEdgePad, Min(LVw - FStartW - CEdgePad, FStartLeft + LDx));
    LNewTop := Max(CEdgePad, Min(LVh - FStartH - CEdgePad, FStartTop + LDy));
    LSurf.style.setProperty('left', IntToStr(Round(LNewLeft)) + 'px');
    LSurf.style.setProperty('top', IntToStr(Round(LNewTop)) + 'px');
  end
  else
  begin
    LMinW := Min(LCfg.MinWidth, LVw - CEdgePad * 2.0);
    LMinH := Min(LCfg.MinHeight, LVh - CEdgePad * 2.0);
    LMaxW := Max(LMinW, LVw - FStartLeft - CEdgePad);
    LMaxH := Max(LMinH, LVh - FStartTop - CEdgePad);
    LNewW := FStartW;
    LNewH := FStartH;
    if (FActiveMode = 'resize-se') or (FActiveMode = 'resize-e') then
      LNewW := Max(LMinW, Min(LMaxW, FStartW + LDx));
    if (FActiveMode = 'resize-se') or (FActiveMode = 'resize-s') then
      LNewH := Max(LMinH, Min(LMaxH, FStartH + LDy));
    LSurf.style.setProperty('width', IntToStr(Round(LNewW)) + 'px');
    if (FActiveMode = 'resize-se') or (FActiveMode = 'resize-s') then
      LSurf.style.setProperty('height', IntToStr(Round(LNewH)) + 'px');
    UpdateWideClass(LCfg, LSurf, LNewW);
  end;
end;

procedure TStudioModalManager.HandlePointerUp(const AE: TJSEvent);
var
  LSurf: TJSHTMLElement;
  LRect: TJSDOMRect;
  LSavedH: Double;
begin
  if (FActiveMode = '') or (FActiveIdx < 0) or (FActiveIdx > High(FModals)) then Exit;
  LSurf := ResolveSurface(FModals[FActiveIdx]);
  if LSurf <> nil then
  begin
    LSurf.classList.remove('is-dragging');
    LSurf.classList.remove('is-resizing');
    LRect := LSurf.getBoundingClientRect;
    if (FActiveMode = 'resize-se') or (FActiveMode = 'resize-s') or
       (LSurf.style.getPropertyValue('height') <> '') then
      LSavedH := LRect.height
    else
      LSavedH := 0.0;
    SaveGeom(FModals[FActiveIdx].Id, LRect.left, LRect.top, LRect.width, LSavedH);
  end;
  FActiveMode := '';
  FActiveIdx := -1;
end;

end.
