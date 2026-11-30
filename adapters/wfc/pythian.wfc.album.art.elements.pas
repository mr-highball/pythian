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
unit pythian.wfc.album.art.elements;

{$mode delphi}
{$H+}

interface

type
  TArtPalette = record
    Name: String;
    Bg0: String;
    Bg1: String;
    Bg2: String;
    Acc1: String;
    Acc2: String;
    Acc3: String;
    Ink: String;
  end;

const
  ArtAtmosphereElementCount = 24;
  ArtMotifFamilyCount = 15;
  ArtMotifsPerFamily = 16;
  ArtMotifElementCount = ArtMotifFamilyCount * ArtMotifsPerFamily; // 240
  ArtDetailFamilyCount = 7;
  ArtDetailsPerFamily = 11;
  ArtDetailElementCount = ArtDetailFamilyCount * ArtDetailsPerFamily; // 77
  ArtTotalElementCount = ArtAtmosphereElementCount + ArtMotifElementCount + ArtDetailElementCount; // 341

function ExpandArtSvgTemplate(const ATemplate, APrefix: String;
  const APal: TArtPalette): String;
function ArtAtmosphereSvg(const AIndex: Integer; const APrefix: String;
  const APal: TArtPalette): String;
function ArtMotifSvg(const AFamilyIndex, AVariantIndex: Integer;
  const APrefix: String; const APal: TArtPalette): String;
function ArtMotifKeepUpright(const AFamilyIndex, AVariantIndex: Integer): Boolean;
function ArtDetailSvg(const AFamilyIndex, AVariantIndex: Integer;
  const APrefix: String; const APal: TArtPalette): String;

implementation

uses
  SysUtils;

const
  // =========================================================================
  // PASS 0: 24 REUSABLE ATMOSPHERE / BACKDROP ELEMENTS (240x240 canvas space)
  // =========================================================================
  CAtmosphereTemplates: array[0..ArtAtmosphereElementCount - 1] of String = (
    // 0: Soft dual radial nebula mist
    '<circle cx="72" cy="78" r="108" fill="$G1"/><circle cx="178" cy="168" r="96" fill="$G2"/>',
    // 1: Perspective synthwave horizon grid
    '<path d="M0,152 L240,152 M0,164 L240,164 M0,180 L240,180 M0,202 L240,202 M0,228 L240,228 M120,148 L-20,240 M120,148 L48,240 M120,148 L96,240 M120,148 L144,240 M120,148 L192,240 M120,148 L260,240" stroke="$A1" stroke-opacity="0.16" stroke-width="1"/>',
    // 2: Concentric vinyl record groove field
    '<circle cx="120" cy="120" r="112" fill="none" stroke="$IK" stroke-opacity="0.06" stroke-width="1"/><circle cx="120" cy="120" r="96" fill="none" stroke="$A1" stroke-opacity="0.08" stroke-width="1"/><circle cx="120" cy="120" r="80" fill="none" stroke="$IK" stroke-opacity="0.06" stroke-width="1"/><circle cx="120" cy="120" r="64" fill="none" stroke="$A2" stroke-opacity="0.09" stroke-width="1"/>',
    // 3: Diagonal Swiss light beams
    '<polygon points="-20,190 130,-20 175,-20 25,190" fill="$GA" fill-opacity="0.08"/><polygon points="65,250 210,-10 245,-10 100,250" fill="$A3" fill-opacity="0.06"/>',
    // 4: Horizontal sunset strata bands
    '<rect x="0" y="138" width="240" height="14" fill="$A1" fill-opacity="0.07"/><rect x="0" y="158" width="240" height="22" fill="$A2" fill-opacity="0.08"/><rect x="0" y="186" width="240" height="34" fill="$A3" fill-opacity="0.06"/><line x1="0" y1="138" x2="240" y2="138" stroke="$A1" stroke-opacity="0.20" stroke-width="1"/>',
    // 5: Starfield dust veil
    '<g fill="$IK" fill-opacity="0.34"><circle cx="24" cy="30" r="1.2"/><circle cx="62" cy="18" r="1.5"/><circle cx="104" cy="42" r="1"/><circle cx="152" cy="22" r="1.4"/><circle cx="204" cy="38" r="1.6"/><circle cx="38" cy="94" r="1"/><circle cx="188" cy="86" r="1.3"/><circle cx="218" cy="130" r="1.1"/><circle cx="26" cy="176" r="1.4"/><circle cx="88" cy="212" r="1.2"/><circle cx="164" cy="198" r="1.5"/><circle cx="212" cy="218" r="1"/></g>',
    // 6: Brutalist quadrant color blocks
    '<rect x="0" y="0" width="118" height="118" fill="$A1" fill-opacity="0.05"/><rect x="122" y="122" width="118" height="118" fill="$A2" fill-opacity="0.07"/><line x1="120" y1="0" x2="120" y2="240" stroke="$IK" stroke-opacity="0.09" stroke-width="1"/><line x1="0" y1="120" x2="240" y2="120" stroke="$IK" stroke-opacity="0.09" stroke-width="1"/>',
    // 7: Topographic elevation contours
    '<path d="M-10,60 Q60,20 120,66 T250,54" fill="none" stroke="$A3" stroke-opacity="0.12" stroke-width="1.2"/><path d="M-10,98 Q74,56 138,104 T250,92" fill="none" stroke="$A1" stroke-opacity="0.11" stroke-width="1.2"/><path d="M-10,140 Q88,98 152,146 T250,136" fill="none" stroke="$A2" stroke-opacity="0.11" stroke-width="1.2"/><path d="M-10,184 Q72,146 136,192 T250,180" fill="none" stroke="$IK" stroke-opacity="0.08" stroke-width="1.1"/>',
    // 8: Radial sunburst spotlight rays
    '<g stroke="$A1" stroke-opacity="0.08" stroke-width="6"><line x1="120" y1="120" x2="120" y2="0"/><line x1="120" y1="120" x2="240" y2="30"/><line x1="120" y1="120" x2="240" y2="120"/><line x1="120" y1="120" x2="210" y2="240"/><line x1="120" y1="120" x2="120" y2="240"/><line x1="120" y1="120" x2="30" y2="240"/><line x1="120" y1="120" x2="0" y2="120"/><line x1="120" y1="120" x2="30" y2="0"/></g>',
    // 9: Fine architectural blueprint grid
    '<path d="M40,0 V240 M80,0 V240 M120,0 V240 M160,0 V240 M200,0 V240 M0,40 H240 M0,80 H240 M0,120 H240 M0,160 H240 M0,200 H240" stroke="$IK" stroke-opacity="0.06" stroke-width="0.9"/>',
    // 10: Vintage cassette stripe band
    '<rect x="0" y="182" width="240" height="7" fill="$A1" fill-opacity="0.18"/><rect x="0" y="192" width="240" height="5" fill="$A2" fill-opacity="0.16"/><rect x="0" y="200" width="240" height="4" fill="$A3" fill-opacity="0.14"/>',
    // 11: Vertical rain / CRT scanline curtain
    '<path d="M20,0 V240 M52,0 V240 M84,0 V240 M116,0 V240 M148,0 V240 M180,0 V240 M212,0 V240" stroke="$A3" stroke-opacity="0.07" stroke-width="1" stroke-dasharray="10 8"/>',
    // 12: Concentric radar sweep arcs
    '<circle cx="120" cy="120" r="46" fill="none" stroke="$A1" stroke-opacity="0.10" stroke-width="1" stroke-dasharray="4 4"/><circle cx="120" cy="120" r="88" fill="none" stroke="$A2" stroke-opacity="0.10" stroke-width="1" stroke-dasharray="6 6"/><path d="M120,120 L216,58 A114,114 0 0,1 232,142 Z" fill="$A1" fill-opacity="0.06"/>',
    // 13: Dual opposing corner crescents
    '<circle cx="0" cy="0" r="106" fill="$A1" fill-opacity="0.08"/><circle cx="240" cy="240" r="118" fill="$A2" fill-opacity="0.09"/>',
    // 14: Isometric diamond mesh
    '<path d="M120,0 L240,120 L120,240 L0,120 Z M120,40 L200,120 L120,200 L40,120 Z M120,80 L160,120 L120,160 L80,120 Z" fill="none" stroke="$IK" stroke-opacity="0.08" stroke-width="1"/>',
    // 15: Bauhaus vertical split pillar
    '<rect x="18" y="0" width="54" height="240" fill="$A2" fill-opacity="0.08"/><rect x="78" y="0" width="6" height="240" fill="$A1" fill-opacity="0.14"/><circle cx="172" cy="84" r="78" fill="$G2"/>',
    // 16: Oscilloscope graticule
    '<rect x="16" y="16" width="208" height="208" rx="14" fill="none" stroke="$A1" stroke-opacity="0.14" stroke-width="1.2"/><line x1="16" y1="120" x2="224" y2="120" stroke="$A1" stroke-opacity="0.11" stroke-width="1" stroke-dasharray="3 5"/><line x1="120" y1="16" x2="120" y2="224" stroke="$A1" stroke-opacity="0.11" stroke-width="1" stroke-dasharray="3 5"/>',
    // 17: Eclipse aura ring backdrop
    '<circle cx="120" cy="112" r="82" fill="$G1"/><circle cx="120" cy="112" r="62" fill="$B1" fill-opacity="0.48" stroke="$A1" stroke-opacity="0.18" stroke-width="1.5"/>',
    // 18: Gallery passe-partout double frame
    '<rect x="12" y="12" width="216" height="216" fill="none" stroke="$IK" stroke-opacity="0.14" stroke-width="1.2"/><rect x="20" y="20" width="200" height="200" fill="none" stroke="$A2" stroke-opacity="0.10" stroke-width="1"/>',
    // 19: Diagonal chevron atmospheric wash
    '<polyline points="-10,90 120,24 250,90" fill="none" stroke="$A1" stroke-opacity="0.10" stroke-width="14"/><polyline points="-10,168 120,102 250,168" fill="none" stroke="$A2" stroke-opacity="0.09" stroke-width="12"/>',
    // 20: Sweeping organic silk arc
    '<path d="M-20,180 C40,40 160,210 260,64" fill="none" stroke="$GA" stroke-opacity="0.12" stroke-width="26"/><path d="M-20,196 C52,70 172,226 260,90" fill="none" stroke="$A3" stroke-opacity="0.10" stroke-width="6"/>',
    // 21: Retro halftone sky gradient rows
    '<g fill="$A1" fill-opacity="0.12"><circle cx="24" cy="24" r="3"/><circle cx="56" cy="24" r="3"/><circle cx="88" cy="24" r="3"/><circle cx="120" cy="24" r="3"/><circle cx="152" cy="24" r="3"/><circle cx="184" cy="24" r="3"/><circle cx="216" cy="24" r="3"/><circle cx="40" cy="48" r="2.2"/><circle cx="72" cy="48" r="2.2"/><circle cx="104" cy="48" r="2.2"/><circle cx="136" cy="48" r="2.2"/><circle cx="168" cy="48" r="2.2"/><circle cx="200" cy="48" r="2.2"/><circle cx="24" cy="72" r="1.4"/><circle cx="88" cy="72" r="1.4"/><circle cx="152" cy="72" r="1.4"/><circle cx="216" cy="72" r="1.4"/></g>',
    // 22: Minimalist archway shadow silhouette
    '<path d="M36,240 L36,104 A84,84 0 0,1 204,104 L204,240 Z" fill="$A2" fill-opacity="0.07" stroke="$A1" stroke-opacity="0.12" stroke-width="1.2"/>',
    // 23: Twin atmospheric light leaks
    '<ellipse cx="28" cy="120" rx="56" ry="124" fill="$G1"/><ellipse cx="212" cy="116" rx="52" ry="118" fill="$G2"/>'
  );

  // =========================================================================
  // PASS 1: 15 FAMILIES x 16 = 240 STYLIZED REUSABLE MOTIF SVG ELEMENTS
  // Centered at (0,0) in canonical [-44..+44] vector space
  // =========================================================================

  // Family 0: m_vinyl_audio (16)
  CFam00VinylAudio: array[0..15] of String = (
    // 0: Classic LP Vinyl Disc with sheen & label
    '<circle cx="0" cy="0" r="42" fill="$B0" fill-opacity="0.65" stroke="$A1" stroke-opacity="0.55" stroke-width="1.8"/><circle cx="0" cy="0" r="33" fill="none" stroke="$A2" stroke-opacity="0.48" stroke-width="1.6"/><circle cx="0" cy="0" r="24" fill="none" stroke="$GA" stroke-width="2.2"/><path d="M-28,-22 A36,36 0 0,1 -6,-35" fill="none" stroke="$IK" stroke-opacity="0.55" stroke-width="2.4" stroke-linecap="round"/><circle cx="0" cy="0" r="13" fill="$GA" fill-opacity="0.88"/><circle cx="0" cy="0" r="4" fill="$B1"/>',
    // 1: 45 RPM Adapter Spider
    '<circle cx="0" cy="0" r="36" fill="none" stroke="$GA" stroke-width="2.6"/><path d="M0,-36 L0,-14 M31,18 L12,7 M-31,18 L-12,7" stroke="$A1" stroke-width="5" stroke-linecap="round"/><circle cx="0" cy="0" r="13" fill="$B1" stroke="$A3" stroke-width="2.2"/><circle cx="0" cy="0" r="5" fill="$IK"/>',
    // 2: Analog Cassette Tape
    '<rect x="-40" y="-26" width="80" height="52" rx="6" fill="$A2" fill-opacity="0.16" stroke="$GA" stroke-width="2.2"/><rect x="-28" y="-14" width="56" height="22" rx="3" fill="$B0" fill-opacity="0.6" stroke="$A3" stroke-opacity="0.65" stroke-width="1.4"/><circle cx="-15" cy="-3" r="7" fill="none" stroke="$A1" stroke-width="2.2"/><circle cx="15" cy="-3" r="7" fill="none" stroke="$A1" stroke-width="2.2"/><polygon points="-24,26 -18,14 18,14 24,26" fill="$A1" fill-opacity="0.28" stroke="$A2" stroke-width="1.4"/>',
    // 3: Reel-to-Reel Tape Spools
    '<circle cx="-18" cy="-8" r="18" fill="$A1" fill-opacity="0.15" stroke="$GA" stroke-width="2"/><circle cx="18" cy="-8" r="18" fill="$A2" fill-opacity="0.15" stroke="$GB" stroke-width="2"/><circle cx="-18" cy="-8" r="5" fill="$IK"/><circle cx="18" cy="-8" r="5" fill="$IK"/><path d="M-28,12 L-16,28 L16,28 L28,12" fill="none" stroke="$A3" stroke-width="2"/><rect x="-10" y="22" width="20" height="10" rx="2" fill="$A1" fill-opacity="0.65"/>',
    // 4: Studio Analog VU Meter
    '<rect x="-38" y="-26" width="76" height="52" rx="6" fill="$A2" fill-opacity="0.14" stroke="$GA" stroke-width="2"/><path d="M-26,6 A30,30 0 0,1 26,6" fill="none" stroke="$A3" stroke-width="2.2"/><path d="M10,-8 A30,30 0 0,1 26,6" fill="none" stroke="$A1" stroke-width="3.2"/><line x1="0" y1="18" x2="18" y2="-14" stroke="$IK" stroke-width="2.4" stroke-linecap="round"/><circle cx="0" cy="18" r="4.5" fill="$A1"/>',
    // 5: Studio Monitor Woofer Cone
    '<rect x="-32" y="-38" width="64" height="76" rx="8" fill="$A2" fill-opacity="0.14" stroke="$GA" stroke-width="2"/><circle cx="0" cy="-18" r="9" fill="$A3" fill-opacity="0.26" stroke="$A3" stroke-width="1.8"/><circle cx="0" cy="14" r="20" fill="$A1" fill-opacity="0.16" stroke="$A1" stroke-width="2.2"/><circle cx="0" cy="14" r="8" fill="$GA"/>',
    // 6: Studio Monitoring Headphones
    '<path d="M-30,6 A30,30 0 0,1 30,6" fill="none" stroke="$GA" stroke-width="4.5" stroke-linecap="round"/><rect x="-36" y="4" width="12" height="26" rx="6" fill="$A1" fill-opacity="0.82"/><rect x="24" y="4" width="12" height="26" rx="6" fill="$A2" fill-opacity="0.82"/><path d="M-22,2 A22,22 0 0,1 22,2" fill="none" stroke="$IK" stroke-opacity="0.45" stroke-width="1.4"/>',
    // 7: Turntable Tonearm & Platter
    '<circle cx="-8" cy="4" r="30" fill="$A2" fill-opacity="0.14" stroke="$GA" stroke-width="2.2"/><circle cx="-8" cy="4" r="10" fill="$A1" fill-opacity="0.72"/><circle cx="30" cy="-24" r="8" fill="$A3" fill-opacity="0.42" stroke="$IK" stroke-width="1.6"/><path d="M30,-24 L26,12 L10,22" fill="none" stroke="$IK" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"/><rect x="4" y="18" width="10" height="7" rx="1.5" transform="rotate(-30 9 21)" fill="$A1"/>',
    // 8: Rotary Synth Filter Knob
    '<circle cx="0" cy="0" r="36" fill="none" stroke="$A2" stroke-opacity="0.4" stroke-width="2" stroke-dasharray="4 5"/><circle cx="0" cy="0" r="24" fill="$GA" fill-opacity="0.24" stroke="$GA" stroke-width="2.6"/><line x1="0" y1="0" x2="14" y2="-16" stroke="$IK" stroke-width="3.2" stroke-linecap="round"/><circle cx="0" cy="0" r="5" fill="$A1"/>',
    // 9: Modular Patch Bay Jacks
    '<rect x="-34" y="-34" width="68" height="68" rx="6" fill="$A2" fill-opacity="0.12" stroke="$A2" stroke-opacity="0.6" stroke-width="1.8"/><circle cx="-16" cy="-16" r="6" fill="none" stroke="$A1" stroke-width="2.2"/><circle cx="16" cy="-16" r="6" fill="none" stroke="$A3" stroke-width="2.2"/><circle cx="-16" cy="16" r="6" fill="none" stroke="$A3" stroke-width="2.2"/><circle cx="16" cy="16" r="6" fill="none" stroke="$A1" stroke-width="2.2"/><path d="M-16,-16 Q0,8 16,16" fill="none" stroke="$GA" stroke-width="2.8" stroke-linecap="round"/>',
    // 10: Condenser Studio Microphone
    '<rect x="-12" y="-36" width="24" height="36" rx="12" fill="$GA" fill-opacity="0.26" stroke="$GA" stroke-width="2.2"/><line x1="-10" y1="-22" x2="10" y2="-22" stroke="$IK" stroke-opacity="0.6" stroke-width="1.5"/><line x1="-10" y1="-14" x2="10" y2="-14" stroke="$IK" stroke-opacity="0.6" stroke-width="1.5"/><path d="M-20,-10 A20,20 0 0,0 20,-10" fill="none" stroke="$A3" stroke-width="2.2"/><line x1="0" y1="10" x2="0" y2="32" stroke="$A1" stroke-width="2.4"/><line x1="-14" y1="32" x2="14" y2="32" stroke="$A1" stroke-width="2.6" stroke-linecap="round"/>',
    // 11: Retro Boombox Silhouette
    '<rect x="-40" y="-18" width="80" height="44" rx="5" fill="$A2" fill-opacity="0.18" stroke="$GA" stroke-width="2"/><path d="M-24,-18 L-24,-30 L24,-30 L24,-18" fill="none" stroke="$IK" stroke-width="2.6"/><circle cx="-22" cy="5" r="13" fill="none" stroke="$A1" stroke-width="2.2"/><circle cx="22" cy="5" r="13" fill="none" stroke="$A3" stroke-width="2.2"/><rect x="-7" y="-6" width="14" height="16" rx="2" fill="$A1" fill-opacity="0.5"/>',
    // 12: Slipmat Radial Sound Disc
    '<circle cx="0" cy="0" r="38" fill="none" stroke="$GA" stroke-width="2"/><path d="M0,-38 L0,38 M-38,0 L38,0 M-27,-27 L27,27 M27,-27 L-27,27" stroke="$A2" stroke-opacity="0.42" stroke-width="1.4"/><circle cx="0" cy="0" r="22" fill="$A1" fill-opacity="0.18" stroke="$A3" stroke-width="1.8"/><circle cx="0" cy="0" r="6" fill="$IK"/>',
    // 13: Strobe Platter Dot Ring
    '<circle cx="0" cy="0" r="38" fill="none" stroke="$A1" stroke-width="4" stroke-dasharray="2 8"/><circle cx="0" cy="0" r="30" fill="none" stroke="$A3" stroke-width="3" stroke-dasharray="2 6"/><circle cx="0" cy="0" r="20" fill="$GA" fill-opacity="0.22" stroke="$GA" stroke-width="2"/><circle cx="0" cy="0" r="6" fill="$A1"/>',
    // 14: Dual Channel Fader Bank
    '<line x1="-22" y1="-32" x2="-22" y2="32" stroke="$IK" stroke-opacity="0.45" stroke-width="2.5"/><line x1="0" y1="-32" x2="0" y2="32" stroke="$IK" stroke-opacity="0.45" stroke-width="2.5"/><line x1="22" y1="-32" x2="22" y2="32" stroke="$IK" stroke-opacity="0.45" stroke-width="2.5"/><rect x="-30" y="-18" width="16" height="9" rx="2" fill="$A1"/><rect x="-8" y="4" width="16" height="9" rx="2" fill="$A3"/><rect x="14" y="-10" width="16" height="9" rx="2" fill="$A2"/>',
    // 15: Split Vinyl Sleeve Peek
    '<rect x="-36" y="-32" width="54" height="64" rx="4" fill="$GA" fill-opacity="0.24" stroke="$GA" stroke-width="2"/><path d="M18,-28 A28,28 0 0,1 18,28 Z" fill="$B0" stroke="$A1" stroke-width="2"/><path d="M18,-18 A18,18 0 0,1 18,18" fill="none" stroke="$A3" stroke-width="1.6"/><circle cx="-10" cy="0" r="10" fill="$A1" fill-opacity="0.65"/>'
  );

  // Family 1: m_celestial (16)
  CFam01Celestial: array[0..15] of String = (
    // 0: Crescent Moon & Companion Star
    '<circle cx="0" cy="0" r="34" fill="$GA" fill-opacity="0.90"/><circle cx="13" cy="-9" r="29" fill="$B1"/><path d="M22,-22 L24.5,-15 L31,-13 L24.5,-11 L22,-4 L19.5,-11 L13,-13 L19.5,-15 Z" fill="$IK"/>',
    // 1: Ringed Saturn Planet
    '<circle cx="0" cy="0" r="22" fill="$GA" fill-opacity="0.86"/><ellipse cx="0" cy="0" rx="44" ry="13" transform="rotate(-22)" fill="none" stroke="$A3" stroke-width="3"/><ellipse cx="0" cy="0" rx="36" ry="9" transform="rotate(-22)" fill="none" stroke="$IK" stroke-opacity="0.55" stroke-width="1.4"/>',
    // 2: Total Solar Eclipse Corona
    '<circle cx="0" cy="0" r="38" fill="$G1"/><circle cx="0" cy="0" r="26" fill="$B1" stroke="$A1" stroke-width="2.8"/><circle cx="0" cy="0" r="34" fill="none" stroke="$A3" stroke-opacity="0.5" stroke-width="1.2" stroke-dasharray="4 6"/><circle cx="24" cy="-12" r="4.5" fill="$IK"/>',
    // 3: Celestial Astrolabe Sphere
    '<circle cx="0" cy="0" r="34" fill="$A2" fill-opacity="0.12" stroke="$GA" stroke-width="2.2"/><ellipse cx="0" cy="0" rx="18" ry="34" fill="none" stroke="$A1" stroke-opacity="0.7" stroke-width="1.5"/><ellipse cx="0" cy="0" rx="34" ry="13" fill="none" stroke="$A3" stroke-opacity="0.7" stroke-width="1.5"/><line x1="-38" y1="0" x2="38" y2="0" stroke="$IK" stroke-opacity="0.45" stroke-width="1.2"/><circle cx="0" cy="0" r="4" fill="$IK"/>',
    // 4: Armillary Ring Gyroscope
    '<circle cx="0" cy="0" r="36" fill="none" stroke="$A2" stroke-width="1.8"/><ellipse cx="0" cy="0" rx="36" ry="14" transform="rotate(35)" fill="none" stroke="$A1" stroke-width="2"/><ellipse cx="0" cy="0" rx="36" ry="14" transform="rotate(-35)" fill="none" stroke="$A3" stroke-width="2"/><circle cx="0" cy="0" r="9" fill="$GA"/>',
    // 5: Blazing Comet Arc
    '<path d="M-38,24 Q-6,12 24,-22" fill="none" stroke="$GA" stroke-width="5" stroke-linecap="round"/><path d="M-34,32 Q2,18 24,-22" fill="none" stroke="$A3" stroke-opacity="0.55" stroke-width="2.2"/><circle cx="24" cy="-22" r="8" fill="$IK"/><circle cx="24" cy="-22" r="14" fill="none" stroke="$A1" stroke-opacity="0.6" stroke-width="1.5"/>',
    // 6: Binary Twin Moons
    '<circle cx="-14" cy="6" r="22" fill="$GA" fill-opacity="0.78"/><circle cx="16" cy="-10" r="16" fill="$GB" fill-opacity="0.88" stroke="$B1" stroke-width="2.5"/><circle cx="-14" cy="6" r="30" fill="none" stroke="$IK" stroke-opacity="0.3" stroke-width="1.2" stroke-dasharray="3 5"/>',
    // 7: Supernova 8-Point Starburst
    '<polygon points="0,-40 6,-8 40,0 6,8 0,40 -6,8 -40,0 -6,-8" fill="$GA" fill-opacity="0.88"/><polygon points="0,-24 4,-4 24,0 4,4 0,24 -4,4 -24,0 -4,-4" transform="rotate(45)" fill="$A3" fill-opacity="0.75"/><circle cx="0" cy="0" r="5" fill="$IK"/>',
    // 8: Five Lunar Phases Strip
    '<circle cx="-32" cy="0" r="6" fill="none" stroke="$A2" stroke-width="1.6"/><path d="M-16,-7 A7,7 0 0,0 -16,7 A4,7 0 0,1 -16,-7 Z" fill="$A1"/><circle cx="0" cy="0" r="8.5" fill="$IK"/><path d="M16,-7 A7,7 0 0,1 16,7 A4,7 0 0,0 16,-7 Z" fill="$A1"/><circle cx="32" cy="0" r="6" fill="$A3" fill-opacity="0.35" stroke="$A3" stroke-width="1.4"/>',
    // 9: Orrery Planetary Alignment
    '<line x1="-42" y1="0" x2="42" y2="0" stroke="$IK" stroke-opacity="0.35" stroke-width="1.2"/><circle cx="-28" cy="0" r="5" fill="$A3"/><circle cx="-10" cy="0" r="9" fill="$A1"/><circle cx="12" cy="0" r="13" fill="$GA"/><circle cx="32" cy="0" r="4" fill="$IK"/><circle cx="12" cy="0" r="20" fill="none" stroke="$A2" stroke-opacity="0.5" stroke-width="1.3"/>',
    // 10: Cratered Full Moon
    '<circle cx="0" cy="0" r="34" fill="$GA" fill-opacity="0.24" stroke="$GA" stroke-width="2.4"/><circle cx="-10" cy="-10" r="8" fill="$A1" fill-opacity="0.32"/><circle cx="12" cy="6" r="10" fill="$A2" fill-opacity="0.30"/><circle cx="-8" cy="14" r="5" fill="$A3" fill-opacity="0.45"/>',
    // 11: Celestial Sundial Arc
    '<path d="M-36,18 A36,36 0 0,1 36,18 Z" fill="$A2" fill-opacity="0.16" stroke="$GA" stroke-width="2"/><polygon points="0,18 -4,-28 24,18" fill="$A1" fill-opacity="0.65"/><line x1="-40" y1="18" x2="40" y2="18" stroke="$IK" stroke-width="2"/>',
    // 12: Constellation Lyre Map
    '<polyline points="-28,18 -14,-18 10,-26 28,-4 12,20 -14,-18" fill="none" stroke="$A3" stroke-opacity="0.72" stroke-width="1.6"/><circle cx="-28" cy="18" r="3.5" fill="$IK"/><circle cx="-14" cy="-18" r="4.5" fill="$A1"/><circle cx="10" cy="-26" r="3.5" fill="$IK"/><circle cx="28" cy="-4" r="4" fill="$A2"/><circle cx="12" cy="20" r="3.5" fill="$A3"/>',
    // 13: Spiral Galaxy Vortex
    '<path d="M0,0 C12,-14 34,-8 36,12 M0,0 C-12,14 -34,8 -36,-12 M0,0 C14,12 8,34 -12,36 M0,0 C-14,-12 -8,-34 12,-36" fill="none" stroke="$GA" stroke-width="2.4" stroke-linecap="round"/><circle cx="0" cy="0" r="7" fill="$IK"/>',
    // 14: Meteor Shower Diagonal Streaks
    '<line x1="-30" y1="-28" x2="-4" y2="-2" stroke="$A1" stroke-width="2.6" stroke-linecap="round"/><line x1="-8" y1="-34" x2="26" y2="0" stroke="$IK" stroke-width="2.8" stroke-linecap="round"/><line x1="-26" y1="4" x2="8" y2="34" stroke="$A3" stroke-width="2.2" stroke-linecap="round"/><circle cx="-4" cy="-2" r="3" fill="$IK"/><circle cx="26" cy="0" r="3.5" fill="$A1"/>',
    // 15: Aurora Polar Crown
    '<path d="M-38,16 Q-18,-36 0,-8 T38,-22" fill="none" stroke="$GA" stroke-width="4" stroke-linecap="round"/><path d="M-34,26 Q-12,-20 6,6 T36,-8" fill="none" stroke="$A3" stroke-opacity="0.7" stroke-width="2.4" stroke-linecap="round"/><circle cx="0" cy="-26" r="4" fill="$IK"/>'
  );

  // Family 2: m_synth_retro (16)
  CFam02SynthRetro: array[0..15] of String = (
    // 0: Outrun Sliced Sun
    '<path d="M-38,2 A38,38 0 0,1 38,2 Z" fill="$GB" fill-opacity="0.92"/><rect x="-36" y="6" width="72" height="5.5" rx="2" fill="$GA"/><rect x="-31" y="15" width="62" height="4.5" rx="2" fill="$A2" fill-opacity="0.76"/><rect x="-23" y="23" width="46" height="3.8" rx="1.8" fill="$A1" fill-opacity="0.60"/><rect x="-14" y="30" width="28" height="3" rx="1.5" fill="$A3" fill-opacity="0.45"/>',
    // 1: Neon Wireframe Pyramid
    '<polygon points="0,-36 40,28 -40,28" fill="$GA" fill-opacity="0.18" stroke="$GA" stroke-width="2.4"/><line x1="0" y1="-36" x2="10" y2="28" stroke="$A3" stroke-width="1.8"/><line x1="-20" y1="-4" x2="20" y2="-4" stroke="$IK" stroke-opacity="0.55" stroke-width="1.4"/><line x1="-30" y1="12" x2="30" y2="12" stroke="$A1" stroke-opacity="0.65" stroke-width="1.4"/>',
    // 2: Retro CRT Scanline Monitor
    '<rect x="-36" y="-28" width="72" height="54" rx="10" fill="$A2" fill-opacity="0.18" stroke="$GA" stroke-width="2.4"/><rect x="-26" y="-18" width="52" height="34" rx="5" fill="$B0" stroke="$A3" stroke-width="1.5"/><path d="M-20,0 L-10,-8 L0,6 L10,-10 L20,2" fill="none" stroke="$A1" stroke-width="2.2" stroke-linecap="round"/>',
    // 3: VHS Tracking Ribbon Bars
    '<rect x="-38" y="-26" width="76" height="10" rx="2" fill="$A1" fill-opacity="0.82"/><rect x="-38" y="-10" width="60" height="10" rx="2" fill="$A2" fill-opacity="0.74"/><rect x="-38" y="6" width="70" height="10" rx="2" fill="$A3" fill-opacity="0.68"/><rect x="-38" y="22" width="44" height="6" rx="2" fill="$IK" fill-opacity="0.62"/>',
    // 4: Laser Refraction Prism
    '<polygon points="0,-34 34,26 -34,26" fill="$A2" fill-opacity="0.16" stroke="$IK" stroke-width="2.2"/><line x1="-42" y1="-2" x2="-10" y2="-2" stroke="$IK" stroke-width="2.6"/><line x1="12" y1="-2" x2="42" y2="-16" stroke="$A1" stroke-width="2.4"/><line x1="12" y1="2" x2="42" y2="2" stroke="$A2" stroke-width="2.4"/><line x1="12" y1="6" x2="42" y2="20" stroke="$A3" stroke-width="2.4"/>',
    // 5: Vaporwave Palm & Sun
    '<circle cx="6" cy="-6" r="24" fill="$GB" fill-opacity="0.78"/><path d="M-12,34 Q-6,8 -2,-8" fill="none" stroke="$B0" stroke-width="4.5" stroke-linecap="round"/><path d="M-2,-8 Q-24,-18 -34,-2 M-2,-8 Q-18,-28 -26,-26 M-2,-8 Q14,-26 28,-16 M-2,-8 Q18,-10 30,4" fill="none" stroke="$IK" stroke-width="2.2" stroke-linecap="round"/>',
    // 6: Chrome Horizon Diamond
    '<polygon points="0,-38 38,0 0,38 -38,0" fill="$GA" fill-opacity="0.20" stroke="$GA" stroke-width="2.4"/><line x1="-38" y1="0" x2="38" y2="0" stroke="$IK" stroke-width="2"/><polygon points="0,-38 38,0 0,0" fill="$IK" fill-opacity="0.16"/><polygon points="0,38 -38,0 0,0" fill="$A1" fill-opacity="0.30"/>',
    // 7: Synth Keyboard Octave
    '<rect x="-36" y="-22" width="72" height="44" rx="4" fill="$IK" fill-opacity="0.14" stroke="$GA" stroke-width="2"/><line x1="-18" y1="-22" x2="-18" y2="22" stroke="$A2" stroke-width="1.4"/><line x1="0" y1="-22" x2="0" y2="22" stroke="$A2" stroke-width="1.4"/><line x1="18" y1="-22" x2="18" y2="22" stroke="$A2" stroke-width="1.4"/><rect x="-24" y="-22" width="11" height="24" rx="1.5" fill="$A1"/><rect x="-6" y="-22" width="11" height="24" rx="1.5" fill="$A3"/><rect x="12" y="-22" width="11" height="24" rx="1.5" fill="$A1"/>',
    // 8: Step-Sequencer LED Matrix
    '<g><rect x="-30" y="-30" width="14" height="14" rx="3" fill="$A1"/><rect x="-7" y="-30" width="14" height="14" rx="3" fill="$A2" fill-opacity="0.3"/><rect x="16" y="-30" width="14" height="14" rx="3" fill="$A3"/><rect x="-30" y="-7" width="14" height="14" rx="3" fill="$A2" fill-opacity="0.3"/><rect x="-7" y="-7" width="14" height="14" rx="3" fill="$IK"/><rect x="16" y="-7" width="14" height="14" rx="3" fill="$A2" fill-opacity="0.3"/><rect x="-30" y="16" width="14" height="14" rx="3" fill="$A3"/><rect x="-7" y="16" width="14" height="14" rx="3" fill="$A1"/><rect x="16" y="16" width="14" height="14" rx="3" fill="$A2"/></g>',
    // 9: Oscilloscope Lissajous Figure
    '<path d="M0,-34 C28,-34 34,-12 0,0 C-34,12 -28,34 0,34 C28,34 34,12 0,0 C-34,-12 -28,-34 0,-34 Z" fill="none" stroke="$GA" stroke-width="2.6"/><circle cx="0" cy="0" r="5" fill="$IK"/>',
    // 10: Cybernetic Scan Visor
    '<path d="M-38,-8 Q0,-22 38,-8 L30,14 Q0,24 -30,14 Z" fill="$GA" fill-opacity="0.28" stroke="$GA" stroke-width="2.4"/><line x1="-28" y1="0" x2="28" y2="0" stroke="$IK" stroke-width="2"/><circle cx="-14" cy="0" r="3" fill="$A3"/><circle cx="14" cy="0" r="3" fill="$A3"/>',
    // 11: Wireframe Torus Rings
    '<ellipse cx="0" cy="0" rx="36" ry="22" fill="none" stroke="$GA" stroke-width="2.2"/><ellipse cx="0" cy="0" rx="18" ry="10" fill="none" stroke="$A3" stroke-width="2"/><ellipse cx="-16" cy="0" rx="14" ry="20" fill="none" stroke="$A1" stroke-opacity="0.55" stroke-width="1.4"/><ellipse cx="16" cy="0" rx="14" ry="20" fill="none" stroke="$A2" stroke-opacity="0.55" stroke-width="1.4"/>',
    // 12: Isometric Cube Stack
    '<polygon points="0,-36 30,-18 0,0 -30,-18" fill="$A1" fill-opacity="0.45" stroke="$IK" stroke-width="1.6"/><polygon points="-30,-18 0,0 0,34 -30,16" fill="$A2" fill-opacity="0.32" stroke="$A2" stroke-width="1.6"/><polygon points="30,-18 0,0 0,34 30,16" fill="$A3" fill-opacity="0.22" stroke="$A3" stroke-width="1.6"/>',
    // 13: Cybernetic Eye
    '<path d="M-40,0 Q0,-30 40,0 Q0,30 -40,0 Z" fill="$A2" fill-opacity="0.18" stroke="$GA" stroke-width="2.4"/><circle cx="0" cy="0" r="14" fill="none" stroke="$A1" stroke-width="2.4"/><circle cx="0" cy="0" r="6" fill="$IK"/>',
    // 14: Neon Lightning Bolt
    '<polygon points="6,-38 -22,4 -2,4 -10,38 24,-4 4,-4" fill="$GB" fill-opacity="0.86" stroke="$IK" stroke-width="1.6"/>',
    // 15: Arcade Perspective Tunnel
    '<rect x="-36" y="-36" width="72" height="72" fill="none" stroke="$A2" stroke-opacity="0.55" stroke-width="1.8"/><rect x="-22" y="-22" width="44" height="44" fill="none" stroke="$A1" stroke-width="2"/><rect x="-10" y="-10" width="20" height="20" fill="$GA" fill-opacity="0.55"/><line x1="-36" y1="-36" x2="-10" y2="-10" stroke="$A3" stroke-width="1.2"/><line x1="36" y1="-36" x2="10" y2="-10" stroke="$A3" stroke-width="1.2"/><line x1="-36" y1="36" x2="-10" y2="10" stroke="$A3" stroke-width="1.2"/><line x1="36" y1="36" x2="10" y2="10" stroke="$A3" stroke-width="1.2"/>'
  );

  // Family 3: m_architecture (16)
  CFam03Architecture: array[0..15] of String = (
    // 0: Romanesque Portal Arch
    '<path d="M-28,36 L-28,-8 A28,28 0 0,1 28,-8 L28,36 Z" fill="$GA" fill-opacity="0.20" stroke="$GA" stroke-width="2.4"/><path d="M-16,36 L-16,-4 A16,16 0 0,1 16,-4 L16,36" fill="none" stroke="$A3" stroke-width="2"/><circle cx="0" cy="-6" r="5" fill="$IK"/><line x1="-34" y1="36" x2="34" y2="36" stroke="$A2" stroke-width="2"/>',
    // 1: Art Deco Sunburst Pediment
    '<path d="M-36,28 A36,36 0 0,1 36,28 Z" fill="$A2" fill-opacity="0.18" stroke="$GA" stroke-width="2"/><line x1="0" y1="28" x2="0" y2="-28" stroke="$A1" stroke-width="2.2"/><line x1="0" y1="28" x2="-24" y2="-14" stroke="$A3" stroke-width="1.8"/><line x1="0" y1="28" x2="24" y2="-14" stroke="$A3" stroke-width="1.8"/><rect x="-38" y="28" width="76" height="6" fill="$GA"/>',
    // 2: Brutalist Concrete Monolith
    '<rect x="-18" y="-38" width="36" height="74" fill="$GA" fill-opacity="0.26" stroke="$GA" stroke-width="2.2"/><rect x="-8" y="-26" width="16" height="10" fill="$B1"/><rect x="-8" y="-10" width="16" height="10" fill="$A3" fill-opacity="0.72"/><line x1="-30" y1="36" x2="30" y2="36" stroke="$IK" stroke-width="2"/>',
    // 3: Japanese Torii Gate
    '<path d="M-38,-26 Q0,-18 38,-26 L34,-18 Q0,-12 -34,-18 Z" fill="$A1"/><rect x="-30" y="-10" width="60" height="5" fill="$A2"/><rect x="-20" y="-18" width="6" height="54" fill="$GA"/><rect x="14" y="-18" width="6" height="54" fill="$GA"/>',
    // 4: Spiral Staircase Top View
    '<circle cx="0" cy="0" r="34" fill="none" stroke="$GA" stroke-width="2.2"/><path d="M0,0 L34,0 M0,0 L28,18 M0,0 L16,30 M0,0 L0,34 M0,0 L-16,30 M0,0 L-28,18 M0,0 L-34,0 M0,0 L-24,-24" stroke="$A3" stroke-width="1.8"/><circle cx="0" cy="0" r="8" fill="$A1"/>',
    // 5: Gothic Lancet Rose Window
    '<path d="M-24,34 L-24,-2 Q-24,-26 0,-38 Q24,-26 24,-2 L24,34 Z" fill="$A2" fill-opacity="0.18" stroke="$GA" stroke-width="2.2"/><circle cx="0" cy="-12" r="10" fill="none" stroke="$A3" stroke-width="1.8"/><line x1="0" y1="-2" x2="0" y2="34" stroke="$A1" stroke-width="1.8"/>',
    // 6: Bauhaus Interlocking Arches
    '<path d="M-36,28 L-36,-4 A18,18 0 0,1 0,-4 L0,28" fill="$A1" fill-opacity="0.24" stroke="$A1" stroke-width="2.2"/><path d="M0,28 L0,-4 A18,18 0 0,1 36,-4 L36,28" fill="$A2" fill-opacity="0.24" stroke="$A2" stroke-width="2.2"/><circle cx="-18" cy="-4" r="4" fill="$IK"/><circle cx="18" cy="-4" r="4" fill="$A3"/>',
    // 7: Suspension Bridge Cables
    '<line x1="-22" y1="-32" x2="-22" y2="32" stroke="$A1" stroke-width="3.2"/><line x1="22" y1="-32" x2="22" y2="32" stroke="$A1" stroke-width="3.2"/><path d="M-40,12 Q-22,-28 0,14 Q22,-28 40,12" fill="none" stroke="$A3" stroke-width="2"/><line x1="-42" y1="16" x2="42" y2="16" stroke="$IK" stroke-width="2.4"/>',
    // 8: Lighthouse Beacon Tower
    '<polygon points="-14,34 -8,-22 8,-22 14,34" fill="$GA" fill-opacity="0.28" stroke="$GA" stroke-width="2"/><rect x="-10" y="-30" width="20" height="8" fill="$IK"/><polygon points="10,-26 42,-36 42,-14" fill="$A1" fill-opacity="0.32"/><polygon points="-10,-26 -42,-36 -42,-14" fill="$A3" fill-opacity="0.24"/>',
    // 9: Classical Fluted Column
    '<rect x="-24" y="-34" width="48" height="8" rx="2" fill="$A1" fill-opacity="0.78"/><rect x="-16" y="-26" width="32" height="52" fill="$A2" fill-opacity="0.18" stroke="$GA" stroke-width="2"/><line x1="-6" y1="-26" x2="-6" y2="26" stroke="$IK" stroke-opacity="0.5" stroke-width="1.6"/><line x1="6" y1="-26" x2="6" y2="26" stroke="$IK" stroke-opacity="0.5" stroke-width="1.6"/><rect x="-24" y="26" width="48" height="8" rx="2" fill="$A2" fill-opacity="0.78"/>',
    // 10: Modernist Stepped Ziggurat
    '<rect x="-36" y="16" width="72" height="14" fill="$A2" fill-opacity="0.35" stroke="$A2" stroke-width="1.8"/><rect x="-26" y="0" width="52" height="16" fill="$A1" fill-opacity="0.35" stroke="$A1" stroke-width="1.8"/><rect x="-14" y="-16" width="28" height="16" fill="$A3" fill-opacity="0.45" stroke="$IK" stroke-width="1.6"/><circle cx="0" cy="-26" r="5" fill="$IK"/>',
    // 11: Cantilevered Modern Balcony
    '<rect x="-34" y="-22" width="48" height="10" fill="$A1" fill-opacity="0.78"/><rect x="-14" y="-4" width="48" height="10" fill="$A2" fill-opacity="0.70"/><rect x="-30" y="14" width="44" height="10" fill="$A3" fill-opacity="0.62"/><line x1="-8" y1="-34" x2="-8" y2="34" stroke="$IK" stroke-width="2.4"/>',
    // 12: Astronomical Observatory Dome
    '<path d="M-32,12 A32,32 0 0,1 32,12 Z" fill="$GA" fill-opacity="0.22" stroke="$GA" stroke-width="2.2"/><rect x="-36" y="12" width="72" height="20" rx="2" fill="$A2" fill-opacity="0.26" stroke="$A2" stroke-width="1.8"/><line x1="6" y1="-10" x2="28" y2="-32" stroke="$IK" stroke-width="3.5" stroke-linecap="round"/>',
    // 13: Geodesic Dome Lattice
    '<path d="M-36,22 A36,36 0 0,1 36,22 Z" fill="$A3" fill-opacity="0.14" stroke="$GA" stroke-width="2"/><polyline points="-36,22 -18,-6 0,-14 18,-6 36,22" fill="none" stroke="$A1" stroke-width="1.6"/><polyline points="-22,22 0,-14 22,22" fill="none" stroke="$A3" stroke-width="1.6"/>',
    // 14: Roman Aqueduct Triple Arch
    '<rect x="-40" y="-20" width="80" height="8" fill="$GA"/><path d="M-36,28 L-36,2 A10,10 0 0,1 -16,2 L-16,28 M-10,28 L-10,2 A10,10 0 0,1 10,2 L10,28 M16,28 L16,2 A10,10 0 0,1 36,2 L36,28" fill="none" stroke="$A1" stroke-width="2.4"/>',
    // 15: Skylight Atrium Perspective
    '<polygon points="-34,-34 34,-34 22,34 -22,34" fill="$A2" fill-opacity="0.16" stroke="$GA" stroke-width="2.2"/><line x1="0" y1="-34" x2="0" y2="34" stroke="$A3" stroke-width="1.6"/><line x1="-30" y1="-8" x2="30" y2="-8" stroke="$A1" stroke-width="1.6"/><line x1="-26" y1="14" x2="26" y2="14" stroke="$A1" stroke-width="1.6"/>'
  );

  // Family 4: m_botanical (16)
  CFam04Botanical: array[0..15] of String = (
    // 0: Minimalist Lotus Bloom
    '<path d="M0,-34 Q16,-8 0,24 Q-16,-8 0,-34 Z" fill="$GA" fill-opacity="0.45" stroke="$GA" stroke-width="2"/><path d="M-28,-12 Q-6,-6 0,24 Q-22,14 -28,-12 Z" fill="$A2" fill-opacity="0.32" stroke="$A2" stroke-width="1.8"/><path d="M28,-12 Q6,-6 0,24 Q22,14 28,-12 Z" fill="$A3" fill-opacity="0.32" stroke="$A3" stroke-width="1.8"/>',
    // 1: Fern Frond Curve
    '<path d="M-16,34 Q-12,-14 20,-32" fill="none" stroke="$A1" stroke-width="2.4" stroke-linecap="round"/><path d="M-14,18 L-28,10 M-12,4 L-26,-4 M-6,-10 L-18,-20 M-10,14 L6,10 M-6,0 L12,-4 M2,-14 L18,-18" stroke="$A3" stroke-width="2" stroke-linecap="round"/>',
    // 2: Monstera Leaf Silhouette
    '<path d="M0,-34 C26,-26 34,4 18,24 C8,34 -8,34 -18,24 C-34,4 -26,-26 0,-34 Z" fill="$GA" fill-opacity="0.30" stroke="$GA" stroke-width="2.2"/><line x1="0" y1="-26" x2="0" y2="34" stroke="$IK" stroke-width="1.8"/><line x1="0" y1="-8" x2="20" y2="-12" stroke="$B1" stroke-width="3.2"/><line x1="0" y1="8" x2="-22" y2="4" stroke="$B1" stroke-width="3.2"/>',
    // 3: Ginkgo Fan Leaf
    '<path d="M0,34 L0,10 M0,10 L-32,-14 A34,34 0 0,1 -4,-30 L0,-14 L4,-30 A34,34 0 0,1 32,-14 Z" fill="$GB" fill-opacity="0.34" stroke="$A1" stroke-width="2.2" stroke-linejoin="round"/>',
    // 4: Crescent Botanical Wreath
    '<path d="M-18,-30 A34,34 0 1,0 18,30" fill="none" stroke="$A1" stroke-width="2"/><circle cx="-26" cy="-16" r="4" fill="$A3"/><circle cx="-32" cy="4" r="4.5" fill="$A1"/><circle cx="-22" cy="22" r="4" fill="$A2"/><circle cx="0" cy="34" r="4.5" fill="$IK"/>',
    // 5: Geometric Pine Trio
    '<polygon points="-18,-18 -4,18 -32,18" fill="$A2" fill-opacity="0.35" stroke="$A2" stroke-width="1.8"/><polygon points="0,-34 18,18 -18,18" fill="$GA" fill-opacity="0.45" stroke="$GA" stroke-width="2"/><polygon points="20,-14 34,18 6,18" fill="$A3" fill-opacity="0.35" stroke="$A3" stroke-width="1.8"/><line x1="-36" y1="24" x2="36" y2="24" stroke="$IK" stroke-opacity="0.5" stroke-width="1.6"/>',
    // 6: Bonsai Canopy Cloud
    '<path d="M-10,34 Q-4,16 4,4 Q12,-8 2,-18" fill="none" stroke="$A2" stroke-width="3.5" stroke-linecap="round"/><ellipse cx="4" cy="-18" rx="26" ry="12" fill="$GA" fill-opacity="0.35" stroke="$A1" stroke-width="2"/><ellipse cx="-16" cy="-4" rx="14" ry="7" fill="$A3" fill-opacity="0.35" stroke="$A3" stroke-width="1.6"/>',
    // 7: Succulent Rosette
    '<ellipse cx="0" cy="0" rx="34" ry="11" fill="$A1" fill-opacity="0.18" stroke="$A1" stroke-width="1.8"/><ellipse cx="0" cy="0" rx="34" ry="11" transform="rotate(60)" fill="$A2" fill-opacity="0.18" stroke="$A2" stroke-width="1.8"/><ellipse cx="0" cy="0" rx="34" ry="11" transform="rotate(120)" fill="$A3" fill-opacity="0.18" stroke="$A3" stroke-width="1.8"/><circle cx="0" cy="0" r="7" fill="$IK"/>',
    // 8: Minimalist Poppy Pod
    '<path d="M0,36 Q-8,8 0,-16" fill="none" stroke="$A3" stroke-width="2.4"/><circle cx="0" cy="-22" r="12" fill="$GA" fill-opacity="0.65" stroke="$IK" stroke-width="1.8"/><path d="M-14,-28 L14,-28" stroke="$IK" stroke-width="2.6" stroke-linecap="round"/>',
    // 9: Desert Saguaro Silhouette
    '<path d="M0,36 L0,-30 M0,4 L-18,4 L-18,-14 M0,-4 L18,-4 L18,-20" fill="none" stroke="$GA" stroke-width="6.5" stroke-linecap="round" stroke-linejoin="round"/>',
    // 10: Bamboo Stalks & Nodes
    '<line x1="-14" y1="-34" x2="-14" y2="34" stroke="$A1" stroke-width="4"/><line x1="12" y1="-28" x2="12" y2="34" stroke="$A3" stroke-width="4"/><line x1="-20" y1="-10" x2="-8" y2="-10" stroke="$IK" stroke-width="2"/><line x1="-20" y1="12" x2="-8" y2="12" stroke="$IK" stroke-width="2"/><line x1="6" y1="-2" x2="18" y2="-2" stroke="$IK" stroke-width="2"/><line x1="6" y1="18" x2="18" y2="18" stroke="$IK" stroke-width="2"/>',
    // 11: Dandelion Seed Burst
    '<line x1="0" y1="36" x2="0" y2="-6" stroke="$A2" stroke-width="2"/><circle cx="0" cy="-12" r="22" fill="none" stroke="$A1" stroke-width="2" stroke-dasharray="2 6"/><circle cx="0" cy="-12" r="12" fill="none" stroke="$A3" stroke-width="1.6" stroke-dasharray="2 4"/><circle cx="0" cy="-12" r="4" fill="$IK"/>',
    // 12: Cherry Blossom Five-Petal
    '<circle cx="0" cy="-16" r="10" fill="$A1" fill-opacity="0.45"/><circle cx="15" cy="-5" r="10" fill="$A2" fill-opacity="0.45"/><circle cx="9" cy="13" r="10" fill="$A1" fill-opacity="0.45"/><circle cx="-9" cy="13" r="10" fill="$A3" fill-opacity="0.45"/><circle cx="-15" cy="-5" r="10" fill="$A2" fill-opacity="0.45"/><circle cx="0" cy="0" r="5" fill="$IK"/>',
    // 13: Weeping Willow Strands
    '<path d="M-24,-30 Q-28,0 -20,30 M-10,-34 Q-12,0 -6,34 M6,-34 Q8,0 12,30 M22,-28 Q26,0 24,26" fill="none" stroke="$GA" stroke-width="2.2" stroke-linecap="round"/><path d="M-32,-26 Q0,-40 32,-26" fill="none" stroke="$A3" stroke-width="2.4"/>',
    // 14: Underwater Kelp Ribbon
    '<path d="M-12,36 C-26,16 6,-4 -10,-34" fill="none" stroke="$A3" stroke-width="4.5" stroke-linecap="round"/><path d="M12,36 C-4,14 26,-6 10,-34" fill="none" stroke="$A1" stroke-opacity="0.72" stroke-width="3.5" stroke-linecap="round"/>',
    // 15: Terraced Rice Field Contours
    '<path d="M-38,24 Q0,6 38,24 M-34,10 Q0,-8 34,10 M-26,-4 Q0,-20 26,-4 M-16,-18 Q0,-30 16,-18" fill="none" stroke="$GA" stroke-width="2.6" stroke-linecap="round"/>'
  );

  // Family 5: m_sacred_geo (16)
  CFam05SacredGeo: array[0..15] of String = (
    // 0: Seed of Life 7-Circle
    '<circle cx="0" cy="0" r="16" fill="none" stroke="$IK" stroke-width="1.6"/><circle cx="0" cy="-16" r="16" fill="none" stroke="$A1" stroke-opacity="0.72" stroke-width="1.4"/><circle cx="14" cy="-8" r="16" fill="none" stroke="$A2" stroke-opacity="0.72" stroke-width="1.4"/><circle cx="14" cy="8" r="16" fill="none" stroke="$A3" stroke-opacity="0.72" stroke-width="1.4"/><circle cx="0" cy="16" r="16" fill="none" stroke="$A1" stroke-opacity="0.72" stroke-width="1.4"/><circle cx="-14" cy="8" r="16" fill="none" stroke="$A2" stroke-opacity="0.72" stroke-width="1.4"/><circle cx="-14" cy="-8" r="16" fill="none" stroke="$A3" stroke-opacity="0.72" stroke-width="1.4"/>',
    // 1: Hexagram Star of Balance
    '<polygon points="0,-36 31,18 -31,18" fill="$A1" fill-opacity="0.14" stroke="$A1" stroke-width="2"/><polygon points="0,36 31,-18 -31,-18" fill="$A2" fill-opacity="0.14" stroke="$A3" stroke-width="2"/><circle cx="0" cy="0" r="5" fill="$IK"/>',
    // 2: Nested Harmonic Triangles
    '<polygon points="0,-38 36,28 -36,28" fill="none" stroke="$A2" stroke-width="2"/><polygon points="0,-24 23,20 -23,20" fill="none" stroke="$A1" stroke-width="2"/><polygon points="0,-10 11,12 -11,12" fill="$GA" fill-opacity="0.72"/>',
    // 3: Golden Ratio Spiral
    '<path d="M-32,24 A32,32 0 0,1 0,-8 A20,20 0 0,1 20,12 A12,12 0 0,1 8,24 A7,7 0 0,1 1,17" fill="none" stroke="$GA" stroke-width="3" stroke-linecap="round"/><rect x="-32" y="-8" width="52" height="32" fill="none" stroke="$IK" stroke-opacity="0.28" stroke-width="1.2"/>',
    // 4: Impossible Penrose Triangle
    '<polygon points="0,-34 32,22 22,22 0,-16 -22,22 -32,22" fill="$A1" fill-opacity="0.72"/><polygon points="-32,22 32,22 26,30 -26,30" fill="$A2" fill-opacity="0.78"/><polygon points="0,-34 10,-34 32,4 22,4" fill="$A3" fill-opacity="0.78"/>',
    // 5: Concentric Labyrinth Rings
    '<path d="M-34,0 A34,34 0 1,1 34,0 M-24,0 A24,24 0 1,0 24,0 M-14,0 A14,14 0 1,1 14,0" fill="none" stroke="$GA" stroke-width="2.6" stroke-linecap="round"/><circle cx="0" cy="0" r="4" fill="$IK"/>',
    // 6: Nested Hexagon Mandala
    '<polygon points="0,-34 30,-17 30,17 0,34 -30,17 -30,-17" fill="$A2" fill-opacity="0.14" stroke="$GA" stroke-width="2"/><polygon points="0,-20 17,-10 17,10 0,20 -17,10 -17,-10" fill="none" stroke="$A3" stroke-width="1.8"/><line x1="0" y1="-34" x2="0" y2="34" stroke="$IK" stroke-opacity="0.28" stroke-width="1.2"/><circle cx="0" cy="0" r="4.5" fill="$A1"/>',
    // 7: Vesica Piscis Twin Circles
    '<circle cx="-14" cy="0" r="24" fill="$A1" fill-opacity="0.18" stroke="$A1" stroke-width="2.2"/><circle cx="14" cy="0" r="24" fill="$A2" fill-opacity="0.18" stroke="$A3" stroke-width="2.2"/><circle cx="0" cy="0" r="4" fill="$IK"/>',
    // 8: Infinity Mobius Loop
    '<path d="M-20,0 C-20,-18 -4,-18 0,0 C4,18 20,18 20,0 C20,-18 4,-18 0,0 C-4,18 -20,18 -20,0 Z" fill="none" stroke="$GA" stroke-width="3.6"/><circle cx="-18" cy="0" r="3" fill="$IK"/><circle cx="18" cy="0" r="3" fill="$IK"/>',
    // 9: Octagon Vortex Tunnel
    '<polygon points="-14,-34 14,-34 34,-14 34,14 14,34 -14,34 -34,14 -34,-14" fill="none" stroke="$A2" stroke-width="2"/><polygon points="-9,-22 9,-22 22,-9 22,9 9,22 -9,22 -22,9 -22,-9" fill="$GA" fill-opacity="0.18" stroke="$A1" stroke-width="2"/><circle cx="0" cy="0" r="6" fill="$A3"/>',
    // 10: Platonic Icosahedron Wireframe
    '<polygon points="0,-36 32,-14 20,30 -20,30 -32,-14" fill="$A2" fill-opacity="0.14" stroke="$GA" stroke-width="2"/><polygon points="0,-16 18,12 -18,12" fill="none" stroke="$IK" stroke-width="1.6"/><line x1="0" y1="-36" x2="0" y2="-16" stroke="$A3" stroke-width="1.4"/><line x1="32" y1="-14" x2="18" y2="12" stroke="$A3" stroke-width="1.4"/><line x1="-32" y1="-14" x2="-18" y2="12" stroke="$A3" stroke-width="1.4"/>',
    // 11: Harmonic Yin-Yang Wave
    '<circle cx="0" cy="0" r="32" fill="none" stroke="$GA" stroke-width="2.4"/><path d="M0,-32 A16,16 0 0,1 0,0 A16,16 0 0,0 0,32 A32,32 0 0,1 0,-32 Z" fill="$A1" fill-opacity="0.65"/><circle cx="0" cy="-16" r="5" fill="$B1"/><circle cx="0" cy="16" r="5" fill="$A3"/>',
    // 12: Trefoil Geometric Knot
    '<circle cx="0" cy="-14" r="18" fill="none" stroke="$A1" stroke-width="2.8"/><circle cx="-14" cy="10" r="18" fill="none" stroke="$A2" stroke-width="2.8"/><circle cx="14" cy="10" r="18" fill="none" stroke="$A3" stroke-width="2.8"/>',
    // 13: 12-Ray Compass Rose
    '<circle cx="0" cy="0" r="30" fill="none" stroke="$A2" stroke-opacity="0.55" stroke-width="1.6"/><polygon points="0,-38 5,-5 38,0 5,5 0,38 -5,5 -38,0 -5,-5" fill="$GA"/><circle cx="0" cy="0" r="6" fill="$B1" stroke="$IK" stroke-width="1.8"/>',
    // 14: Interlocking Diamond Lattice
    '<polygon points="0,-34 18,0 0,34 -18,0" fill="$A1" fill-opacity="0.22" stroke="$A1" stroke-width="2"/><polygon points="-34,0 0,-18 34,0 0,18" fill="$A3" fill-opacity="0.22" stroke="$A3" stroke-width="2"/><circle cx="0" cy="0" r="5" fill="$IK"/>',
    // 15: Mystic Radiant Triangle
    '<polygon points="0,-34 34,26 -34,26" fill="$GA" fill-opacity="0.18" stroke="$GA" stroke-width="2.2"/><ellipse cx="0" cy="6" rx="14" ry="8" fill="none" stroke="$IK" stroke-width="1.8"/><circle cx="0" cy="6" r="4" fill="$A1"/>'
  );

  // Family 6: m_landscape (16)
  CFam06Landscape: array[0..15] of String = (
    // 0: Twin Alpine Peaks
    '<polygon points="-42,24 -14,-22 14,24" fill="$GA" fill-opacity="0.28" stroke="$A1" stroke-width="2"/><polygon points="-10,24 18,-30 44,24" fill="$GB" fill-opacity="0.34" stroke="$A2" stroke-width="2.2"/><line x1="18" y1="-30" x2="18" y2="24" stroke="$IK" stroke-opacity="0.35" stroke-width="1.4"/>',
    // 1: Layered Desert Mesas
    '<polygon points="-42,24 -30,-4 -4,-4 8,24" fill="$A1" fill-opacity="0.32" stroke="$A1" stroke-width="1.8"/><polygon points="-12,24 4,-18 30,-18 42,24" fill="$GA" fill-opacity="0.28" stroke="$A2" stroke-width="2"/><circle cx="-18" cy="-22" r="7" fill="$A3"/>',
    // 2: Ukiyo-e Stylized Wave Crest
    '<path d="M-40,20 Q-20,-28 8,-14 Q28,-4 16,14 Q6,22 -4,12" fill="none" stroke="$GA" stroke-width="4" stroke-linecap="round"/><path d="M-38,28 Q-8,8 38,24" fill="none" stroke="$A3" stroke-width="2.4" stroke-linecap="round"/><circle cx="22" cy="-22" r="4" fill="$IK"/>',
    // 3: Volcanic Caldera Glow
    '<polygon points="-40,26 -14,-16 14,-16 40,26" fill="$A2" fill-opacity="0.26" stroke="$GA" stroke-width="2.2"/><circle cx="0" cy="-20" r="14" fill="$G1"/><path d="M-8,-18 Q0,-34 8,-18" fill="none" stroke="$A1" stroke-width="2.4"/>',
    // 4: Canyon River Meander
    '<rect x="-36" y="-30" width="72" height="60" rx="6" fill="none" stroke="$A2" stroke-opacity="0.5" stroke-width="1.6"/><path d="M-4,-30 C24,-10 -24,10 6,30" fill="none" stroke="$GA" stroke-width="5" stroke-linecap="round"/><path d="M-4,-30 C24,-10 -24,10 6,30" fill="none" stroke="$IK" stroke-opacity="0.45" stroke-width="1.5"/>',
    // 5: Rolling Desert Dunes
    '<path d="M-42,24 Q-16,-14 14,10 T42,24 Z" fill="$A1" fill-opacity="0.28" stroke="$A1" stroke-width="1.8"/><path d="M-42,28 Q4,-2 42,20 L42,28 Z" fill="$A2" fill-opacity="0.38" stroke="$A3" stroke-width="1.6"/>',
    // 6: Coastal Cliff & Horizon Moon
    '<polygon points="-40,28 -40,-16 -6,-16 6,28" fill="$A2" fill-opacity="0.42" stroke="$A2" stroke-width="1.8"/><circle cx="22" cy="-14" r="12" fill="$GA"/><line x1="6" y1="22" x2="40" y2="22" stroke="$A3" stroke-width="2"/><line x1="12" y1="28" x2="36" y2="28" stroke="$A1" stroke-opacity="0.6" stroke-width="1.6"/>',
    // 7: Faceted Glacier Iceberg
    '<polygon points="-28,6 0,-32 28,6" fill="$A3" fill-opacity="0.42" stroke="$IK" stroke-width="2"/><polygon points="-24,10 24,10 8,34 -12,30" fill="$A2" fill-opacity="0.26" stroke="$A1" stroke-width="1.6"/><line x1="-38" y1="8" x2="38" y2="8" stroke="$A1" stroke-width="2"/>',
    // 8: Misty Ridge Layers
    '<path d="M-42,6 L-20,-14 L4,2 L24,-18 L42,4" fill="none" stroke="$A3" stroke-width="2"/><path d="M-42,18 L-14,0 L12,14 L30,-2 L42,16" fill="none" stroke="$A1" stroke-width="2.4"/><path d="M-42,28 L42,28" stroke="$A2" stroke-width="2"/>',
    // 9: Island Reflection Horizon
    '<path d="M-24,0 Q0,-26 24,0 Z" fill="$GA" fill-opacity="0.72"/><path d="M-20,6 Q0,26 20,6 Z" fill="$A2" fill-opacity="0.32"/><line x1="-40" y1="3" x2="40" y2="3" stroke="$IK" stroke-width="1.6"/>',
    // 10: Waterfall Stepped Cascade
    '<path d="M-28,-28 L-8,-28 L-8,28 M-16,-28 L-16,28 M0,-28 L0,28" fill="none" stroke="$GA" stroke-width="3" stroke-linecap="round"/><ellipse cx="-8" cy="28" rx="22" ry="6" fill="none" stroke="$A3" stroke-width="2"/>',
    // 11: Terraced Plateau Valley
    '<line x1="-38" y1="-16" x2="38" y2="-16" stroke="$A1" stroke-width="2.4"/><line x1="-30" y1="-2" x2="30" y2="-2" stroke="$A2" stroke-width="2.4"/><line x1="-22" y1="12" x2="22" y2="12" stroke="$A3" stroke-width="2.4"/><line x1="-12" y1="26" x2="12" y2="26" stroke="$IK" stroke-width="2.4"/>',
    // 12: Salt-Flat Mirror Horizon
    '<polygon points="-36,0 0,-28 36,0" fill="$A1" fill-opacity="0.40" stroke="$A1" stroke-width="1.8"/><polygon points="-36,4 0,32 36,4" fill="$A2" fill-opacity="0.22" stroke="$A2" stroke-dasharray="3 3" stroke-width="1.5"/><line x1="-42" y1="2" x2="42" y2="2" stroke="$IK" stroke-width="1.6"/>',
    // 13: Archipelago Island Dots
    '<circle cx="-22" cy="-12" r="10" fill="$A1" fill-opacity="0.45" stroke="$A1" stroke-width="1.6"/><circle cx="14" cy="-16" r="7" fill="$A3" fill-opacity="0.65"/><circle cx="4" cy="12" r="14" fill="$GA" fill-opacity="0.38" stroke="$IK" stroke-width="1.5"/><circle cx="28" cy="18" r="5" fill="$A2"/>',
    // 14: Cumulus Cloud Bank
    '<path d="M-30,16 A12,12 0 0,1 -22,-6 A16,16 0 0,1 10,-12 A14,14 0 0,1 30,16 Z" fill="$GA" fill-opacity="0.26" stroke="$GA" stroke-width="2.2"/><line x1="-34" y1="24" x2="34" y2="24" stroke="$A3" stroke-width="1.8"/>',
    // 15: Crater Rim Horizon
    '<path d="M-40,14 Q-20,-18 0,4 Q20,-18 40,14" fill="none" stroke="$GA" stroke-width="2.6"/><circle cx="0" cy="-16" r="9" fill="$A1" fill-opacity="0.78"/><line x1="-40" y1="24" x2="40" y2="24" stroke="$A2" stroke-width="1.6"/>'
  );

  // Family 7: m_waveform (16)
  CFam07Waveform: array[0..15] of String = (
    // 0: Flowing Dual Sine Ribbon
    '<path d="M-42,6 Q-20,-24 0,0 T42,-6" fill="none" stroke="$GA" stroke-width="3.4" stroke-linecap="round"/><path d="M-42,16 Q-18,-8 4,10 T42,6" fill="none" stroke="$A3" stroke-opacity="0.65" stroke-width="2" stroke-linecap="round"/><circle cx="-20" cy="-8" r="3" fill="$IK"/><circle cx="22" cy="4" r="3" fill="$A1"/>',
    // 1: Stacked Pulsar Ridges
    '<path d="M-36,-18 L-14,-18 L-6,-32 L2,-16 L10,-26 L18,-18 L36,-18" fill="none" stroke="$IK" stroke-width="1.8"/><path d="M-36,0 L-16,0 L-4,-18 L6,2 L16,-10 L24,0 L36,0" fill="none" stroke="$A1" stroke-width="2.2"/><path d="M-36,18 L-10,18 L0,4 L12,20 L22,12 L36,18" fill="none" stroke="$A3" stroke-width="2"/>',
    // 2: Vertical EQ Spectrum Pillars
    '<rect x="-28" y="-8" width="7" height="32" rx="3.5" fill="$A2" fill-opacity="0.65"/><rect x="-16" y="-26" width="7" height="50" rx="3.5" fill="$A1"/><rect x="-4" y="-16" width="7" height="40" rx="3.5" fill="$A3"/><rect x="8" y="-32" width="7" height="56" rx="3.5" fill="$GA"/><rect x="20" y="-12" width="7" height="36" rx="3.5" fill="$A2" fill-opacity="0.72"/>',
    // 3: Circular Radial Visualizer
    '<circle cx="0" cy="0" r="18" fill="$A2" fill-opacity="0.18" stroke="$GA" stroke-width="2"/><path d="M0,-22 V-36 M16,-16 L28,-28 M22,0 H34 M16,16 L24,24 M0,22 V38 M-16,16 L-28,28 M-22,0 H-36 M-16,-16 L-24,-24" stroke="$A1" stroke-width="3" stroke-linecap="round"/>',
    // 4: Stepped Sample-and-Hold Square Wave
    '<polyline points="-38,14 -24,14 -24,-18 -10,-18 -10,6 4,6 4,-26 18,-26 18,18 38,18" fill="none" stroke="$GA" stroke-width="2.8" stroke-linejoin="round"/>',
    // 5: ADSR Envelope Curve Emblem
    '<polyline points="-38,24 -22,-26 -6,-2 18,-2 38,24" fill="$GA" fill-opacity="0.22" stroke="$GA" stroke-width="2.8" stroke-linejoin="round"/><circle cx="-22" cy="-26" r="3.5" fill="$IK"/><circle cx="-6" cy="-2" r="3.5" fill="$A3"/><circle cx="18" cy="-2" r="3.5" fill="$A1"/>',
    // 6: Damped Harmonic Decay Wave
    '<path d="M-38,0 Q-30,-34 -22,0 T-6,0 T10,0 T26,0 T38,0" fill="none" stroke="$A1" stroke-width="2.8"/><line x1="-40" y1="0" x2="40" y2="0" stroke="$IK" stroke-opacity="0.3" stroke-width="1"/>',
    // 7: Binaural Double Helix Wave
    '<path d="M-38,-14 Q-18,22 0,-14 T38,-14" fill="none" stroke="$A1" stroke-width="2.6"/><path d="M-38,14 Q-18,-22 0,14 T38,14" fill="none" stroke="$A3" stroke-width="2.6"/>',
    // 8: Acoustic Tuning Fork Ripples
    '<path d="M-12,-32 L-12,-2 A12,12 0 0,0 12,-2 L12,-32 M0,10 L0,34" fill="none" stroke="$IK" stroke-width="3" stroke-linecap="round"/><path d="M-22,-26 A18,18 0 0,0 -22,-4 M22,-26 A18,18 0 0,1 22,-4" fill="none" stroke="$A1" stroke-width="2"/>',
    // 9: Polyrhythmic Circular Beat Wheel
    '<circle cx="0" cy="0" r="32" fill="none" stroke="$A2" stroke-width="1.8"/><polygon points="0,-32 28,16 -28,16" fill="none" stroke="$A1" stroke-width="2"/><polygon points="0,-32 32,0 0,32 -32,0" fill="none" stroke="$A3" stroke-opacity="0.72" stroke-width="1.6"/><circle cx="0" cy="-32" r="4" fill="$IK"/>',
    // 10: Symmetrical Audio Waveform Mirror
    '<g fill="$GA"><rect x="-32" y="-6" width="5" height="12" rx="2"/><rect x="-22" y="-18" width="5" height="36" rx="2"/><rect x="-12" y="-28" width="5" height="56" rx="2"/><rect x="-2" y="-14" width="5" height="28" rx="2"/><rect x="8" y="-34" width="5" height="68" rx="2"/><rect x="18" y="-20" width="5" height="40" rx="2"/><rect x="28" y="-8" width="5" height="16" rx="2"/></g>',
    // 11: Sawtooth Oscillator Teeth
    '<polyline points="-38,16 -14,-20 -14,16 10,-20 10,16 34,-20 34,16" fill="none" stroke="$GB" stroke-width="2.8" stroke-linejoin="round"/>',
    // 12: Granular Cloud Dot Scatter
    '<g><circle cx="-26" cy="4" r="4" fill="$A1" fill-opacity="0.7"/><circle cx="-14" cy="-12" r="6" fill="$A2" fill-opacity="0.65"/><circle cx="-4" cy="10" r="5" fill="$A3" fill-opacity="0.75"/><circle cx="8" cy="-18" r="4.5" fill="$IK" fill-opacity="0.8"/><circle cx="16" cy="2" r="7" fill="$GA" fill-opacity="0.7"/><circle cx="28" cy="-8" r="3.5" fill="$A1"/></g>',
    // 13: Spectrogram Heat Bands
    '<rect x="-36" y="-24" width="72" height="8" rx="4" fill="$A3" fill-opacity="0.32"/><rect x="-28" y="-10" width="56" height="8" rx="4" fill="$A1" fill-opacity="0.68"/><rect x="-34" y="4" width="68" height="8" rx="4" fill="$GA"/><rect x="-20" y="18" width="40" height="8" rx="4" fill="$A2" fill-opacity="0.55"/>',
    // 14: Transient Impulse Spike
    '<polyline points="-40,8 -14,8 -8,-34 -2,26 6,-16 14,12 22,4 40,8" fill="none" stroke="$IK" stroke-width="2.4" stroke-linejoin="round"/><circle cx="-8" cy="-34" r="3.5" fill="$A1"/>',
    // 15: Concentric Sound Ripple Arcs
    '<circle cx="0" cy="0" r="6" fill="$A1"/><path d="M-16,-10 A18,18 0 0,0 -16,10 M16,-10 A18,18 0 0,1 16,10" fill="none" stroke="$A3" stroke-width="2.4" stroke-linecap="round"/><path d="M-28,-18 A32,32 0 0,0 -28,18 M28,-18 A32,32 0 0,1 28,18" fill="none" stroke="$A2" stroke-width="2.2" stroke-linecap="round"/>'
  );

  // Family 8: m_typography_emblem (16)
  CFam08TypographyEmblem: array[0..15] of String = (
    // 0: Minimalist LP Side-A Crest
    '<rect x="-34" y="-22" width="68" height="44" rx="22" fill="$A2" fill-opacity="0.18" stroke="$GA" stroke-width="2.2"/><polygon points="-10,12 0,-12 10,12 5,12 0,0 -5,12" fill="$IK"/><line x1="-26" y1="0" x2="-16" y2="0" stroke="$A1" stroke-width="2"/><line x1="16" y1="0" x2="26" y2="0" stroke="$A3" stroke-width="2"/>',
    // 1: Swiss Modernist Grid Badge
    '<rect x="-32" y="-32" width="64" height="64" fill="none" stroke="$IK" stroke-width="2"/><rect x="-32" y="-32" width="32" height="32" fill="$A1" fill-opacity="0.65"/><circle cx="16" cy="16" r="12" fill="$A3"/><line x1="-24" y1="12" x2="-4" y2="12" stroke="$IK" stroke-width="2.2"/><line x1="-24" y1="20" x2="-10" y2="20" stroke="$A2" stroke-width="2.2"/>',
    // 2: Hi-Fi Stereo Interlocking Rings
    '<circle cx="-14" cy="0" r="20" fill="none" stroke="$A1" stroke-width="3"/><circle cx="14" cy="0" r="20" fill="none" stroke="$A3" stroke-width="3"/><circle cx="-14" cy="0" r="5" fill="$IK"/><circle cx="14" cy="0" r="5" fill="$IK"/>',
    // 3: Catalog Serial Barcode Block
    '<g fill="$IK" fill-opacity="0.82"><rect x="-34" y="-20" width="4" height="40"/><rect x="-26" y="-20" width="2" height="40"/><rect x="-20" y="-20" width="6" height="40"/><rect x="-10" y="-20" width="3" height="40"/><rect x="-3" y="-20" width="7" height="40"/><rect x="8" y="-20" width="2" height="40"/><rect x="14" y="-20" width="5" height="40"/><rect x="23" y="-20" width="3" height="40"/><rect x="30" y="-20" width="4" height="40"/></g><line x1="-38" y1="26" x2="38" y2="26" stroke="$A1" stroke-width="2.4"/>',
    // 4: Vinyl 33 RPM Circular Seal
    '<circle cx="0" cy="0" r="34" fill="$GA" fill-opacity="0.16" stroke="$GA" stroke-width="2.2"/><circle cx="0" cy="0" r="26" fill="none" stroke="$IK" stroke-opacity="0.55" stroke-width="1.4" stroke-dasharray="6 4"/><rect x="-18" y="-6" width="36" height="12" rx="6" fill="$A1"/><circle cx="0" cy="0" r="2.8" fill="$B1"/>',
    // 5: Cassette C-60 Label Frame
    '<rect x="-36" y="-24" width="72" height="48" rx="4" fill="$A2" fill-opacity="0.16" stroke="$IK" stroke-width="1.8"/><rect x="-36" y="-24" width="72" height="14" fill="$GA" fill-opacity="0.72"/><line x1="-26" y1="2" x2="26" y2="2" stroke="$A3" stroke-width="2"/><line x1="-26" y1="12" x2="10" y2="12" stroke="$IK" stroke-opacity="0.65" stroke-width="2"/>',
    // 6: Geometric Glyph Monogram Block
    '<rect x="-26" y="-26" width="52" height="52" rx="6" fill="$A1" fill-opacity="0.14" stroke="$A1" stroke-width="2"/><path d="M-14,-14 H14 M0,-14 V16 M-14,4 H14 M-10,16 L10,16" stroke="$IK" stroke-width="2.6" stroke-linecap="round"/>',
    // 7: Bauhaus Asymmetric Bar Emblem
    '<rect x="-36" y="-28" width="46" height="12" fill="$A1"/><rect x="-10" y="-8" width="46" height="12" fill="$A2"/><rect x="-28" y="12" width="34" height="12" fill="$A3"/><circle cx="24" cy="18" r="7" fill="$IK"/>',
    // 8: Wax Seal Emblem Crest
    '<circle cx="0" cy="0" r="30" fill="$GA" fill-opacity="0.28" stroke="$GA" stroke-width="3.2" stroke-dasharray="8 4"/><circle cx="0" cy="0" r="20" fill="none" stroke="$IK" stroke-width="1.8"/><polygon points="0,-12 10,8 -10,8" fill="$A1"/>',
    // 9: Technical Spec Cross-Table
    '<rect x="-34" y="-24" width="68" height="48" fill="none" stroke="$A3" stroke-width="1.8"/><line x1="-34" y1="0" x2="34" y2="0" stroke="$A3" stroke-width="1.4"/><line x1="-10" y1="-24" x2="-10" y2="24" stroke="$A3" stroke-width="1.4"/><circle cx="-22" cy="-12" r="5" fill="$A1"/><rect x="0" y="-16" width="24" height="8" fill="$A2"/><rect x="0" y="8" width="16" height="8" fill="$IK"/>',
    // 10: Brutalist Slash-Stripe Shield
    '<polygon points="-32,-26 32,-26 24,26 -24,26" fill="$A2" fill-opacity="0.18" stroke="$GA" stroke-width="2.2"/><line x1="-18" y1="20" x2="6" y2="-20" stroke="$A1" stroke-width="4"/><line x1="-2" y1="20" x2="22" y2="-20" stroke="$A3" stroke-width="4"/>',
    // 11: Soundwave Monogram Crest
    '<polygon points="0,-34 30,-17 30,17 0,34 -30,17 -30,-17" fill="$B0" fill-opacity="0.6" stroke="$GA" stroke-width="2.2"/><polyline points="-18,0 -10,-12 -2,12 6,-14 14,8 18,0" fill="none" stroke="$IK" stroke-width="2.4" stroke-linejoin="round"/>',
    // 12: Modular Frequency Ruler
    '<line x1="-38" y1="10" x2="38" y2="10" stroke="$IK" stroke-width="2"/><path d="M-36,10 V-14 M-24,10 V-2 M-12,10 V-10 M0,10 V-18 M12,10 V-2 M24,10 V-10 M36,10 V-14" stroke="$A1" stroke-width="2.2"/><circle cx="0" cy="-24" r="4" fill="$A3"/>',
    // 13: Timecode Frame Counter Pill
    '<rect x="-38" y="-14" width="76" height="28" rx="14" fill="$GA" fill-opacity="0.22" stroke="$GA" stroke-width="2"/><circle cx="-22" cy="0" r="5" fill="$A1"/><rect x="-10" y="-5" width="12" height="10" rx="2" fill="$IK"/><rect x="6" y="-5" width="12" height="10" rx="2" fill="$A3"/><rect x="22" y="-5" width="8" height="10" rx="2" fill="$A2"/>',
    // 14: Vintage Record Label Arch
    '<path d="M-34,18 A34,34 0 0,1 34,18 Z" fill="$A1" fill-opacity="0.28" stroke="$A1" stroke-width="2"/><path d="M-22,18 A22,22 0 0,1 22,18 Z" fill="$A3" fill-opacity="0.35"/><line x1="-38" y1="18" x2="38" y2="18" stroke="$IK" stroke-width="2.2"/><circle cx="0" cy="4" r="5" fill="$IK"/>',
    // 15: Edition Numbered Cartouche
    '<polygon points="-28,-22 28,-22 36,0 28,22 -28,22 -36,0" fill="$A2" fill-opacity="0.18" stroke="$GA" stroke-width="2.2"/><line x1="-20" y1="-6" x2="20" y2="-6" stroke="$IK" stroke-width="2.4"/><line x1="-14" y1="6" x2="14" y2="6" stroke="$A1" stroke-width="2.4"/>'
  );

  // Family 9: m_optical_illusion (16)
  CFam09OpticalIllusion: array[0..15] of String = (
    // 0: Op-Art Warped Sphere
    '<circle cx="0" cy="0" r="34" fill="$A2" fill-opacity="0.16" stroke="$GA" stroke-width="2"/><ellipse cx="0" cy="0" rx="34" ry="8" fill="none" stroke="$A1" stroke-width="1.6"/><ellipse cx="0" cy="0" rx="34" ry="20" fill="none" stroke="$A3" stroke-width="1.6"/><ellipse cx="0" cy="0" rx="8" ry="34" fill="none" stroke="$A1" stroke-width="1.6"/><ellipse cx="0" cy="0" rx="20" ry="34" fill="none" stroke="$A3" stroke-width="1.6"/>',
    // 1: Moire Interference Twin Rings
    '<circle cx="-8" cy="0" r="28" fill="none" stroke="$A1" stroke-opacity="0.72" stroke-width="1.6"/><circle cx="-8" cy="0" r="18" fill="none" stroke="$A1" stroke-opacity="0.72" stroke-width="1.6"/><circle cx="8" cy="0" r="28" fill="none" stroke="$A3" stroke-opacity="0.72" stroke-width="1.6"/><circle cx="8" cy="0" r="18" fill="none" stroke="$A3" stroke-opacity="0.72" stroke-width="1.6"/>',
    // 2: Shifting Venetian Stripes
    '<rect x="-34" y="-30" width="68" height="6" fill="$A1"/><rect x="-26" y="-18" width="60" height="6" fill="$A2"/><rect x="-34" y="-6" width="68" height="6" fill="$A3"/><rect x="-26" y="6" width="60" height="6" fill="$A1"/><rect x="-34" y="18" width="68" height="6" fill="$IK" fill-opacity="0.75"/>',
    // 3: Hypnotic Vortex Square Spiral
    '<rect x="-34" y="-34" width="68" height="68" fill="none" stroke="$A2" stroke-width="1.8"/><rect x="-26" y="-26" width="52" height="52" transform="rotate(14)" fill="none" stroke="$A1" stroke-width="1.8"/><rect x="-18" y="-18" width="36" height="36" transform="rotate(28)" fill="none" stroke="$A3" stroke-width="1.8"/><rect x="-10" y="-10" width="20" height="20" transform="rotate(42)" fill="$GA"/>',
    // 4: Escher Tumbling Blocks
    '<polygon points="0,-32 18,-22 0,-12 -18,-22" fill="$IK" fill-opacity="0.7"/><polygon points="-18,-22 0,-12 0,10 -18,0" fill="$A1" fill-opacity="0.65"/><polygon points="18,-22 0,-12 0,10 18,0" fill="$A2" fill-opacity="0.55"/><polygon points="0,10 18,0 32,10 14,22" fill="$A3" fill-opacity="0.65"/><polygon points="0,10 -18,0 -32,10 -14,22" fill="$A1" fill-opacity="0.35"/>',
    // 5: Radial Speed-Line Sunburst
    '<g stroke="$GA" stroke-width="2"><line x1="0" y1="-38" x2="0" y2="-16"/><line x1="27" y1="-27" x2="11" y2="-11"/><line x1="38" y1="0" x2="16" y2="0"/><line x1="27" y1="27" x2="11" y2="11"/><line x1="0" y1="38" x2="0" y2="16"/><line x1="-27" y1="27" x2="-11" y2="11"/><line x1="-38" y1="0" x2="-16" y2="0"/><line x1="-27" y1="-27" x2="-11" y2="-11"/></g><circle cx="0" cy="0" r="10" fill="$IK"/>',
    // 6: Tilted Isometric Stair Cascade
    '<polyline points="-34,26 -34,12 -18,12 -18,-2 -2,-2 -2,-16 14,-16 14,-30 34,-30" fill="none" stroke="$GA" stroke-width="3.5"/><polyline points="-24,32 -24,18 -8,18 -8,4 8,4 8,-10 24,-10 24,-24" fill="none" stroke="$A3" stroke-opacity="0.65" stroke-width="2"/>',
    // 7: Twisted Ribbon Column
    '<path d="M-18,-36 C24,-18 -24,0 18,18 C-14,30 -18,36 -18,36" fill="none" stroke="$A1" stroke-width="4" stroke-linecap="round"/><path d="M18,-36 C-24,-18 24,0 -18,18 C14,30 18,36 18,36" fill="none" stroke="$A3" stroke-width="4" stroke-linecap="round"/>',
    // 8: Concentric Shrinking Diamonds
    '<polygon points="0,-36 36,0 0,36 -36,0" fill="none" stroke="$A2" stroke-width="1.8"/><polygon points="0,-24 24,0 0,24 -24,0" fill="none" stroke="$A1" stroke-width="2"/><polygon points="0,-12 12,0 0,12 -12,0" fill="$GA"/>',
    // 9: Double-Wave Interference Mesh
    '<path d="M-36,-16 Q0,16 36,-16 M-36,-4 Q0,28 36,-4 M-36,16 Q0,-16 36,16 M-36,4 Q0,-28 36,4" fill="none" stroke="$GA" stroke-width="2"/>',
    // 10: Split-Circle Counter-Shift
    '<path d="M-32,-2 A32,32 0 0,1 32,-2 Z" fill="$A1" fill-opacity="0.72" transform="translate(-5 0)"/><path d="M-32,2 A32,32 0 0,0 32,2 Z" fill="$A3" fill-opacity="0.72" transform="translate(5 0)"/>',
    // 11: Chevron Optical Ripple
    '<polyline points="-26,-16 0,-34 26,-16" fill="none" stroke="$A1" stroke-width="3" stroke-linecap="round"/><polyline points="-26,0 0,-18 26,0" fill="none" stroke="$A2" stroke-width="2.6" stroke-linecap="round"/><polyline points="-26,16 0,-2 26,16" fill="none" stroke="$A3" stroke-width="2.2" stroke-linecap="round"/><polyline points="-26,32 0,14 26,32" fill="none" stroke="$IK" stroke-opacity="0.55" stroke-width="1.8" stroke-linecap="round"/>',
    // 12: Kinetic Pinwheel Blades
    '<path d="M0,0 L0,-34 A18,18 0 0,1 18,-16 Z" fill="$A1" fill-opacity="0.75"/><path d="M0,0 L34,0 A18,18 0 0,1 16,18 Z" fill="$A2" fill-opacity="0.75"/><path d="M0,0 L0,34 A18,18 0 0,1 -18,16 Z" fill="$A3" fill-opacity="0.75"/><path d="M0,0 L-34,0 A18,18 0 0,1 -16,-18 Z" fill="$IK" fill-opacity="0.65"/>',
    // 13: Depth-Stacked Ellipses
    '<ellipse cx="0" cy="-22" rx="32" ry="8" fill="none" stroke="$A1" stroke-width="2"/><ellipse cx="0" cy="-8" rx="28" ry="8" fill="none" stroke="$A2" stroke-width="2"/><ellipse cx="0" cy="6" rx="24" ry="8" fill="none" stroke="$A3" stroke-width="2"/><ellipse cx="0" cy="20" rx="20" ry="8" fill="none" stroke="$IK" stroke-width="2"/>',
    // 14: Halftone Bulge Grid
    '<g fill="$A1"><circle cx="-24" cy="-24" r="2.2"/><circle cx="0" cy="-24" r="4"/><circle cx="24" cy="-24" r="2.2"/><circle cx="-24" cy="0" r="4"/><circle cx="0" cy="0" r="7.5" fill="$GA"/><circle cx="24" cy="0" r="4"/><circle cx="-24" cy="24" r="2.2"/><circle cx="0" cy="24" r="4"/><circle cx="24" cy="24" r="2.2"/></g>',
    // 15: Parallelogram Louver Stack
    '<polygon points="-30,-26 18,-26 30,-14 -18,-14" fill="$A1" fill-opacity="0.72"/><polygon points="-30,-6 18,-6 30,6 -18,6" fill="$A2" fill-opacity="0.68"/><polygon points="-30,14 18,14 30,26 -18,26" fill="$A3" fill-opacity="0.64"/>'
  );

  // Family 10: m_mechanical (16)
  CFam10Mechanical: array[0..15] of String = (
    // 0: Interlocking Clockwork Gears
    '<circle cx="-12" cy="-8" r="18" fill="none" stroke="$A1" stroke-width="4.5" stroke-dasharray="6 4"/><circle cx="-12" cy="-8" r="7" fill="$A1"/><circle cx="16" cy="14" r="14" fill="none" stroke="$A3" stroke-width="4" stroke-dasharray="5 3.5"/><circle cx="16" cy="14" r="5" fill="$IK"/>',
    // 1: Precision Watch Escapement
    '<circle cx="0" cy="0" r="32" fill="none" stroke="$GA" stroke-width="2"/><circle cx="0" cy="0" r="24" fill="none" stroke="$A2" stroke-width="2" stroke-dasharray="2 6"/><line x1="0" y1="0" x2="0" y2="-20" stroke="$IK" stroke-width="2.6" stroke-linecap="round"/><line x1="0" y1="0" x2="14" y2="10" stroke="$A1" stroke-width="2.2" stroke-linecap="round"/><circle cx="0" cy="0" r="4" fill="$A3"/>',
    // 2: Drafting Compass Calipers
    '<circle cx="0" cy="-28" r="6" fill="$A1"/><line x1="0" y1="-22" x2="-24" y2="34" stroke="$IK" stroke-width="2.8" stroke-linecap="round"/><line x1="0" y1="-22" x2="24" y2="34" stroke="$IK" stroke-width="2.8" stroke-linecap="round"/><path d="M-16,14 A22,22 0 0,0 16,14" fill="none" stroke="$A3" stroke-width="2"/>',
    // 3: Deep-Space Radio Dish
    '<path d="M-26,-24 A32,32 0 0,0 20,22 Z" fill="$GA" fill-opacity="0.28" stroke="$GA" stroke-width="2.2"/><line x1="-2" y1="0" x2="22" y2="-24" stroke="$IK" stroke-width="2.4"/><circle cx="22" cy="-24" r="4" fill="$A1"/><line x1="-10" y1="16" x2="-10" y2="34" stroke="$A2" stroke-width="3"/><line x1="-24" y1="34" x2="6" y2="34" stroke="$A2" stroke-width="2.6"/>',
    // 4: Orbital Solar Satellite
    '<rect x="-10" y="-10" width="20" height="20" rx="3" fill="$GA" stroke="$IK" stroke-width="1.6"/><rect x="-38" y="-14" width="22" height="28" fill="$A1" fill-opacity="0.28" stroke="$A1" stroke-width="1.8"/><rect x="16" y="-14" width="22" height="28" fill="$A3" fill-opacity="0.28" stroke="$A3" stroke-width="1.8"/><line x1="-16" y1="0" x2="-10" y2="0" stroke="$IK" stroke-width="2"/><line x1="10" y1="0" x2="16" y2="0" stroke="$IK" stroke-width="2"/>',
    // 5: Warm Vacuum Tube Valve
    '<path d="M-16,22 L-16,-14 A16,16 0 0,1 16,-14 L16,22 Z" fill="$GA" fill-opacity="0.18" stroke="$GA" stroke-width="2.2"/><circle cx="0" cy="-6" r="8" fill="$G1"/><path d="M-6,12 L-6,-6 Q0,-14 6,-6 L6,12" fill="none" stroke="$A1" stroke-width="2"/><rect x="-20" y="22" width="40" height="8" rx="2" fill="$A2"/>',
    // 6: Printed Circuit Trace Node
    '<path d="M-34,-20 H-10 L0,-10 V14 L12,26 H34 M-34,12 H-14 L-6,4 M10,-26 V-8 L22,4 H34" fill="none" stroke="$GA" stroke-width="2.2" stroke-linecap="round"/><circle cx="-34" cy="-20" r="3.5" fill="$A1"/><circle cx="34" cy="26" r="3.5" fill="$A3"/><circle cx="0" cy="0" r="5" fill="$IK"/>',
    // 7: Turbine Impeller Blades
    '<circle cx="0" cy="0" r="34" fill="none" stroke="$A2" stroke-width="2"/><path d="M0,0 Q14,-16 0,-32 M0,0 Q16,14 32,0 M0,0 Q-14,16 0,32 M0,0 Q-16,-14 -32,0" fill="none" stroke="$A1" stroke-width="3.2" stroke-linecap="round"/><circle cx="0" cy="0" r="7" fill="$IK"/>',
    // 8: Gyroscope Gimbal Rings
    '<circle cx="0" cy="0" r="34" fill="none" stroke="$A2" stroke-width="2"/><circle cx="0" cy="0" r="22" fill="none" stroke="$A1" stroke-width="2"/><line x1="-34" y1="0" x2="34" y2="0" stroke="$A3" stroke-width="1.8"/><line x1="0" y1="-22" x2="0" y2="22" stroke="$IK" stroke-width="1.8"/><circle cx="0" cy="0" r="6" fill="$GA"/>',
    // 9: Analog Tachometer Dial
    '<path d="M-28,18 A34,34 0 1,1 28,18" fill="none" stroke="$GA" stroke-width="3.2" stroke-linecap="round"/><line x1="0" y1="6" x2="20" y2="-16" stroke="$IK" stroke-width="2.8" stroke-linecap="round"/><circle cx="0" cy="6" r="5.5" fill="$A1"/>',
    // 10: Pendulum Metronome
    '<polygon points="-24,32 -10,-32 10,-32 24,32" fill="$A2" fill-opacity="0.20" stroke="$GA" stroke-width="2.2"/><line x1="0" y1="24" x2="18" y2="-24" stroke="$IK" stroke-width="2.6"/><rect x="8" y="-14" width="10" height="8" rx="1.5" fill="$A1"/>',
    // 11: Precision Crosshair Reticle
    '<circle cx="0" cy="0" r="22" fill="none" stroke="$A3" stroke-width="1.8"/><line x1="-34" y1="0" x2="-10" y2="0" stroke="$A1" stroke-width="2"/><line x1="10" y1="0" x2="34" y2="0" stroke="$A1" stroke-width="2"/><line x1="0" y1="-34" x2="0" y2="-10" stroke="$A2" stroke-width="2"/><line x1="0" y1="10" x2="0" y2="34" stroke="$A2" stroke-width="2"/><circle cx="0" cy="0" r="3.5" fill="$IK"/>',
    // 12: Camera Aperture Iris
    '<circle cx="0" cy="0" r="32" fill="none" stroke="$GA" stroke-width="2.2"/><polygon points="0,-16 14,-8 14,8 0,16 -14,8 -14,-8" fill="$A1" fill-opacity="0.24" stroke="$IK" stroke-width="1.6"/><path d="M0,-16 L18,-26 M14,-8 L30,4 M14,8 L14,28 M0,16 L-18,26 M-14,8 L-30,-4 M-14,-8 L-14,-28" stroke="$A3" stroke-width="1.6"/>',
    // 13: Telescope Optical Lens Barrel
    '<circle cx="0" cy="0" r="34" fill="$B0" fill-opacity="0.5" stroke="$A2" stroke-width="2.2"/><circle cx="0" cy="0" r="24" fill="$GA" fill-opacity="0.24" stroke="$A1" stroke-width="2"/><circle cx="0" cy="0" r="14" fill="$A3" fill-opacity="0.32"/><circle cx="-8" cy="-8" r="4" fill="$IK" fill-opacity="0.85"/>',
    // 14: Acoustic Gramophone Horn
    '<path d="M-24,20 Q-16,-14 14,-28 L28,12 Q-4,8 -24,20 Z" fill="$GA" fill-opacity="0.30" stroke="$GA" stroke-width="2.2"/><ellipse cx="21" cy="-8" rx="9" ry="21" transform="rotate(-18 21 -8)" fill="$A1" fill-opacity="0.25" stroke="$IK" stroke-width="1.8"/><rect x="-32" y="20" width="38" height="12" rx="2" fill="$A2"/>',
    // 15: Sonar Parabolic Sweep
    '<circle cx="0" cy="0" r="32" fill="none" stroke="$A1" stroke-opacity="0.45" stroke-width="1.6"/><circle cx="0" cy="0" r="18" fill="none" stroke="$A3" stroke-opacity="0.55" stroke-width="1.6"/><path d="M0,0 L28,-16 A32,32 0 0,1 32,0 Z" fill="$A1" fill-opacity="0.55"/><circle cx="14" cy="-14" r="3.5" fill="$IK"/>'
  );

  // Family 11: m_cosmic_portal (16)
  CFam11CosmicPortal: array[0..15] of String = (
    // 0: Wormhole Perspective Funnel
    '<ellipse cx="0" cy="-22" rx="34" ry="12" fill="none" stroke="$A1" stroke-width="2.2"/><ellipse cx="0" cy="-6" rx="24" ry="8" fill="none" stroke="$A2" stroke-width="2"/><ellipse cx="0" cy="10" rx="14" ry="5" fill="none" stroke="$A3" stroke-width="2"/><path d="M-34,-22 Q-12,6 -6,32 M34,-22 Q12,6 6,32" fill="none" stroke="$IK" stroke-opacity="0.55" stroke-width="1.6"/>',
    // 1: Stargate Chevron Ring
    '<circle cx="0" cy="0" r="34" fill="$GA" fill-opacity="0.16" stroke="$GA" stroke-width="3"/><circle cx="0" cy="0" r="24" fill="none" stroke="$A3" stroke-width="1.8" stroke-dasharray="6 6"/><polygon points="0,-38 5,-30 -5,-30" fill="$IK"/><polygon points="38,0 30,5 30,-5" fill="$IK"/><polygon points="0,38 5,30 -5,30" fill="$IK"/><polygon points="-38,0 -30,5 -30,-5" fill="$IK"/>',
    // 2: Dimensional Split Doorway
    '<rect x="-24" y="-34" width="22" height="68" fill="$A1" fill-opacity="0.28" stroke="$A1" stroke-width="2"/><rect x="2" y="-34" width="22" height="68" fill="$A2" fill-opacity="0.28" stroke="$A3" stroke-width="2"/><line x1="0" y1="-38" x2="0" y2="38" stroke="$IK" stroke-width="2.4"/>',
    // 3: Floating Monolith over Horizon
    '<polygon points="-14,-34 14,-34 14,14 -14,14" fill="$GA" fill-opacity="0.82" stroke="$IK" stroke-width="1.6"/><ellipse cx="0" cy="28" rx="32" ry="7" fill="none" stroke="$A3" stroke-width="1.8"/><line x1="-38" y1="22" x2="38" y2="22" stroke="$A2" stroke-opacity="0.5" stroke-width="1.4"/>',
    // 4: Levitating Crystal Shard
    '<polygon points="0,-38 20,-6 0,38 -20,-6" fill="$GA" fill-opacity="0.34" stroke="$GA" stroke-width="2.2"/><polygon points="0,-38 20,-6 0,4" fill="$IK" fill-opacity="0.24"/><line x1="0" y1="-38" x2="0" y2="38" stroke="$IK" stroke-opacity="0.55" stroke-width="1.4"/>',
    // 5: Energy Ring Cascade
    '<ellipse cx="0" cy="0" rx="38" ry="12" fill="none" stroke="$A1" stroke-width="2"/><ellipse cx="0" cy="0" rx="38" ry="12" transform="rotate(45)" fill="none" stroke="$A2" stroke-width="1.8"/><ellipse cx="0" cy="0" rx="38" ry="12" transform="rotate(90)" fill="none" stroke="$A3" stroke-width="2"/><ellipse cx="0" cy="0" rx="38" ry="12" transform="rotate(135)" fill="none" stroke="$IK" stroke-opacity="0.5" stroke-width="1.5"/><circle cx="0" cy="0" r="7" fill="$GA"/>',
    // 6: Black-Hole Accretion Disk
    '<ellipse cx="0" cy="0" rx="42" ry="11" transform="rotate(-14)" fill="$GA" fill-opacity="0.35" stroke="$A1" stroke-width="2.4"/><circle cx="0" cy="0" r="16" fill="$B0" stroke="$IK" stroke-width="2.2"/><ellipse cx="0" cy="0" rx="32" ry="7" transform="rotate(-14)" fill="none" stroke="$A3" stroke-width="1.6"/>',
    // 7: Astral Beam Pillar
    '<rect x="-12" y="-38" width="24" height="76" fill="$GA" fill-opacity="0.26"/><line x1="-12" y1="-38" x2="-12" y2="38" stroke="$A1" stroke-width="2"/><line x1="12" y1="-38" x2="12" y2="38" stroke="$A3" stroke-width="2"/><circle cx="0" cy="0" r="14" fill="none" stroke="$IK" stroke-width="2"/>',
    // 8: Shattered Prism Burst
    '<polygon points="-28,-14 -4,-34 2,-8" fill="$A1" fill-opacity="0.55"/><polygon points="8,-30 34,-12 10,4" fill="$A3" fill-opacity="0.55"/><polygon points="-32,12 -6,4 -12,34" fill="$A2" fill-opacity="0.55"/><polygon points="4,10 30,22 6,36" fill="$IK" fill-opacity="0.45"/>',
    // 9: Floating Stair to Portal
    '<path d="M-22,22 L-22,-10 A22,22 0 0,1 22,-10 L22,22" fill="none" stroke="$GA" stroke-width="2.4"/><polyline points="-14,34 -14,26 -4,26 -4,18 6,18 6,10 16,10" fill="none" stroke="$IK" stroke-width="2.2"/>',
    // 10: Quantum Orbital Shells
    '<circle cx="0" cy="0" r="6" fill="$IK"/><ellipse cx="0" cy="0" rx="34" ry="14" transform="rotate(30)" fill="none" stroke="$A1" stroke-width="1.8"/><ellipse cx="0" cy="0" rx="34" ry="14" transform="rotate(-30)" fill="none" stroke="$A3" stroke-width="1.8"/><ellipse cx="0" cy="0" rx="34" ry="14" transform="rotate(90)" fill="none" stroke="$A2" stroke-width="1.8"/>',
    // 11: Hypercube Tesseract Projection
    '<rect x="-32" y="-32" width="64" height="64" fill="none" stroke="$A2" stroke-width="2"/><rect x="-16" y="-16" width="32" height="32" fill="$GA" fill-opacity="0.22" stroke="$A1" stroke-width="2"/><line x1="-32" y1="-32" x2="-16" y2="-16" stroke="$IK" stroke-width="1.6"/><line x1="32" y1="-32" x2="16" y2="-16" stroke="$IK" stroke-width="1.6"/><line x1="-32" y1="32" x2="-16" y2="16" stroke="$IK" stroke-width="1.6"/><line x1="32" y1="32" x2="16" y2="16" stroke="$IK" stroke-width="1.6"/>',
    // 12: Mirror-World Split Sphere
    '<path d="M0,-34 A34,34 0 0,0 0,34 Z" fill="$A1" fill-opacity="0.65"/><path d="M0,-34 A34,34 0 0,1 0,34 Z" fill="none" stroke="$A3" stroke-width="2.2" stroke-dasharray="4 4"/><line x1="0" y1="-38" x2="0" y2="38" stroke="$IK" stroke-width="2"/>',
    // 13: Void-Eclipse Halo Portal
    '<circle cx="0" cy="0" r="34" fill="$G1"/><circle cx="0" cy="0" r="22" fill="$B0" stroke="$GA" stroke-width="3"/><circle cx="0" cy="0" r="10" fill="none" stroke="$A3" stroke-width="1.6"/>',
    // 14: Prism Diagonal Light Beams
    '<polygon points="-36,34 10,-36 26,-36 -20,34" fill="$GA" fill-opacity="0.28"/><polygon points="-12,34 34,-36 42,-36 -4,34" fill="$A3" fill-opacity="0.20"/><line x1="-28" y1="34" x2="18" y2="-36" stroke="$IK" stroke-opacity="0.55" stroke-width="1.6"/>',
    // 15: Dimensional Hourglass Gate
    '<polygon points="-28,-34 28,-34 0,0" fill="$A1" fill-opacity="0.32" stroke="$GA" stroke-width="2.2"/><polygon points="-28,34 28,34 0,0" fill="$A3" fill-opacity="0.32" stroke="$GB" stroke-width="2.2"/><circle cx="0" cy="0" r="4.5" fill="$IK"/>'
  );

  // Family 12: m_instrument_icon (16)
  CFam12InstrumentIcon: array[0..15] of String = (
    // 0: Acoustic Guitar Soundhole Rosette
    '<circle cx="0" cy="0" r="28" fill="none" stroke="$GA" stroke-width="3.2"/><circle cx="0" cy="0" r="20" fill="$B0" fill-opacity="0.72" stroke="$A3" stroke-width="1.6"/><line x1="-10" y1="-36" x2="-10" y2="36" stroke="$IK" stroke-opacity="0.6" stroke-width="1.1"/><line x1="-3" y1="-36" x2="-3" y2="36" stroke="$IK" stroke-opacity="0.6" stroke-width="1.1"/><line x1="4" y1="-36" x2="4" y2="36" stroke="$IK" stroke-opacity="0.6" stroke-width="1.1"/><line x1="11" y1="-36" x2="11" y2="36" stroke="$IK" stroke-opacity="0.6" stroke-width="1.1"/>',
    // 1: Electric Guitar Headstock Silhouette
    '<path d="M-8,36 L-8,-12 L-16,-32 L12,-36 L14,4 L8,14 L8,36 Z" fill="$GA" fill-opacity="0.30" stroke="$GA" stroke-width="2.2"/><circle cx="-16" cy="-24" r="3" fill="$IK"/><circle cx="-15" cy="-14" r="3" fill="$A1"/><circle cx="-13" cy="-4" r="3" fill="$A3"/>',
    // 2: Grand Piano Harp Curve
    '<path d="M-30,28 L-30,-28 L8,-28 C28,-28 34,-6 18,4 C6,12 18,20 26,28 Z" fill="$A2" fill-opacity="0.22" stroke="$GA" stroke-width="2.2"/><line x1="-20" y1="-28" x2="-20" y2="28" stroke="$A3" stroke-width="1.4"/><line x1="-10" y1="-28" x2="-10" y2="28" stroke="$A1" stroke-width="1.4"/><line x1="0" y1="-28" x2="0" y2="28" stroke="$IK" stroke-opacity="0.5" stroke-width="1.4"/>',
    // 3: Overhead Drum Kit Circles
    '<circle cx="0" cy="12" r="18" fill="$A1" fill-opacity="0.22" stroke="$A1" stroke-width="2.4"/><circle cx="-22" cy="-12" r="12" fill="$A3" fill-opacity="0.26" stroke="$A3" stroke-width="2"/><circle cx="22" cy="-12" r="12" fill="$A2" fill-opacity="0.26" stroke="$A2" stroke-width="2"/><circle cx="0" cy="-24" r="8" fill="$IK" fill-opacity="0.65"/>',
    // 4: Brass Trumpet Bell Flare
    '<line x1="-36" y1="0" x2="10" y2="0" stroke="$GA" stroke-width="4" stroke-linecap="round"/><path d="M10,0 Q26,-6 34,-22 L34,22 Q26,6 10,0 Z" fill="$GB" fill-opacity="0.72" stroke="$IK" stroke-width="1.8"/><line x1="-16" y1="-12" x2="-16" y2="6" stroke="$A1" stroke-width="2.5"/><line x1="-8" y1="-12" x2="-8" y2="6" stroke="$A3" stroke-width="2.5"/>',
    // 5: Cello F-Hole Curves
    '<path d="M-12,-28 C-24,-20 -6,20 -18,28" fill="none" stroke="$GA" stroke-width="3.6" stroke-linecap="round"/><path d="M12,-28 C24,-20 6,20 18,28" fill="none" stroke="$GB" stroke-width="3.6" stroke-linecap="round"/><line x1="-22" y1="0" x2="22" y2="0" stroke="$IK" stroke-opacity="0.55" stroke-width="1.6"/>',
    // 6: Saxophone S-Curve Silhouette
    '<path d="M-20,-30 Q-6,-30 -6,-14 L-6,16 A16,16 0 0,0 24,14 L24,0" fill="none" stroke="$GA" stroke-width="5" stroke-linecap="round"/><ellipse cx="24" cy="-2" rx="10" ry="5" fill="$A1" stroke="$IK" stroke-width="1.6"/>',
    // 7: Kalimba Tines Fan
    '<rect x="-26" y="-28" width="52" height="58" rx="14" fill="$A2" fill-opacity="0.20" stroke="$GA" stroke-width="2"/><circle cx="0" cy="8" r="9" fill="$B0" stroke="$A3" stroke-width="1.6"/><line x1="-14" y1="-22" x2="-14" y2="0" stroke="$IK" stroke-width="2.4"/><line x1="-5" y1="-22" x2="-5" y2="8" stroke="$A1" stroke-width="2.4"/><line x1="5" y1="-22" x2="5" y2="8" stroke="$A1" stroke-width="2.4"/><line x1="14" y1="-22" x2="14" y2="0" stroke="$IK" stroke-width="2.4"/>',
    // 8: Concert Harp Frame
    '<path d="M-24,34 L-24,-32 Q12,-34 26,-10 L-12,34 Z" fill="$A1" fill-opacity="0.16" stroke="$GA" stroke-width="2.6"/><line x1="-14" y1="-28" x2="-14" y2="28" stroke="$IK" stroke-opacity="0.6" stroke-width="1.3"/><line x1="-4" y1="-24" x2="-4" y2="18" stroke="$A3" stroke-width="1.3"/><line x1="6" y1="-18" x2="6" y2="8" stroke="$A1" stroke-width="1.3"/>',
    // 9: Marimba Graduated Bars
    '<rect x="-32" y="-26" width="10" height="52" rx="2" fill="$A1"/><rect x="-18" y="-22" width="10" height="44" rx="2" fill="$A2"/><rect x="-4" y="-18" width="10" height="36" rx="2" fill="$A3"/><rect x="10" y="-14" width="10" height="28" rx="2" fill="$GA"/><rect x="24" y="-10" width="10" height="20" rx="2" fill="$IK" fill-opacity="0.78"/>',
    // 10: Eurorack Synth Module
    '<rect x="-24" y="-36" width="48" height="72" rx="4" fill="$A2" fill-opacity="0.16" stroke="$GA" stroke-width="2"/><circle cx="-10" cy="-20" r="6" fill="$A1"/><circle cx="10" cy="-20" r="6" fill="$A3"/><circle cx="0" cy="-2" r="9" fill="none" stroke="$IK" stroke-width="2.2"/><circle cx="-12" cy="20" r="4" fill="none" stroke="$A1" stroke-width="2"/><circle cx="0" cy="20" r="4" fill="none" stroke="$A2" stroke-width="2"/><circle cx="12" cy="20" r="4" fill="none" stroke="$A3" stroke-width="2"/>',
    // 11: Guitar Effects Stompbox
    '<rect x="-26" y="-34" width="52" height="68" rx="6" fill="$GA" fill-opacity="0.22" stroke="$GA" stroke-width="2.2"/><circle cx="-12" cy="-18" r="5" fill="$A1"/><circle cx="12" cy="-18" r="5" fill="$A3"/><circle cx="0" cy="-4" r="3" fill="$IK"/><rect x="-18" y="8" width="36" height="18" rx="3" fill="$A2" fill-opacity="0.55"/>',
    // 12: Vintage Ribbon Mic Grille
    '<ellipse cx="0" cy="-8" rx="18" ry="26" fill="$GA" fill-opacity="0.20" stroke="$GA" stroke-width="2.2"/><line x1="-18" y1="-8" x2="18" y2="-8" stroke="$IK" stroke-width="2"/><line x1="-14" y1="-18" x2="14" y2="-18" stroke="$A3" stroke-width="1.4"/><line x1="-14" y1="2" x2="14" y2="2" stroke="$A3" stroke-width="1.4"/><rect x="-10" y="18" width="20" height="14" rx="2" fill="$A1"/>',
    // 13: Eighth Note Pair Stylized
    '<ellipse cx="-16" cy="20" rx="10" ry="7" fill="$A1"/><ellipse cx="14" cy="14" rx="10" ry="7" fill="$A3"/><path d="M-6,20 V-22 L24,-28 V14" fill="none" stroke="$GA" stroke-width="3.6" stroke-linejoin="round"/>',
    // 14: Treble Wave Clef Abstract
    '<path d="M4,34 V-32 C22,-22 18,-4 -4,4 C-22,12 -14,26 4,22 C18,18 18,4 4,4" fill="none" stroke="$GA" stroke-width="3.2" stroke-linecap="round"/>',
    // 15: Piano Key Chord Triad
    '<rect x="-30" y="-26" width="16" height="52" rx="2" fill="$A1" fill-opacity="0.72"/><rect x="-8" y="-26" width="16" height="52" rx="2" fill="$A3" fill-opacity="0.72"/><rect x="14" y="-26" width="16" height="52" rx="2" fill="$A2" fill-opacity="0.72"/><circle cx="-22" cy="14" r="4" fill="$IK"/><circle cx="0" cy="14" r="4" fill="$IK"/><circle cx="22" cy="14" r="4" fill="$IK"/>'
  );

  // Family 13: m_abstract_fluid (16)
  CFam13AbstractFluid: array[0..15] of String = (
    // 0: Organic Contour Blob Rings
    '<path d="M-24,-20 C-4,-40 34,-26 30,4 C26,34 -18,36 -30,14 C-40,-4 -36,-10 -24,-20 Z" fill="$GA" fill-opacity="0.22" stroke="$GA" stroke-width="2.2"/><path d="M-14,-10 C0,-24 18,-14 16,4 C14,20 -10,22 -18,8 C-24,-4 -20,-4 -14,-10 Z" fill="none" stroke="$A3" stroke-width="1.8"/>',
    // 1: Liquid Ink Splash Arcs
    '<path d="M-32,10 C-26,-26 16,-34 28,-6 C34,8 14,32 -8,28 C-22,26 -34,20 -32,10 Z" fill="$GB" fill-opacity="0.34"/><circle cx="-28" cy="-24" r="5" fill="$A1"/><circle cx="32" cy="20" r="4" fill="$IK"/><circle cx="24" cy="-26" r="3.5" fill="$A3"/>',
    // 2: Marbled Wave Ribbons
    '<path d="M-38,-22 C-12,-34 12,4 38,-14 M-38,-4 C-12,-16 12,22 38,4 M-38,14 C-12,2 12,40 38,22" fill="none" stroke="$GA" stroke-width="3" stroke-linecap="round"/>',
    // 3: Flowing Silk Veil Curves
    '<path d="M-34,30 C-14,-34 14,-34 34,30" fill="$GA" fill-opacity="0.18" stroke="$A1" stroke-width="2.4"/><path d="M-24,30 C-8,-20 8,-20 24,30" fill="none" stroke="$A3" stroke-width="2"/>',
    // 4: Lava Lamp Twin Blobs
    '<ellipse cx="-10" cy="-14" rx="18" ry="20" fill="$A1" fill-opacity="0.58"/><ellipse cx="14" cy="14" rx="22" ry="16" fill="$A2" fill-opacity="0.58"/><circle cx="-14" cy="-20" r="5" fill="$IK" fill-opacity="0.6"/>',
    // 5: Incense Smoke Wisp Curl
    '<path d="M0,36 C-22,18 22,4 0,-12 C-18,-24 14,-34 6,-38" fill="none" stroke="$GA" stroke-width="3.2" stroke-linecap="round"/><path d="M8,32 C-12,18 24,8 10,-8" fill="none" stroke="$A3" stroke-opacity="0.6" stroke-width="1.8" stroke-linecap="round"/>',
    // 6: Watercolor Bloom Concentric
    '<circle cx="-8" cy="-6" r="24" fill="$A1" fill-opacity="0.22"/><circle cx="12" cy="8" r="26" fill="$A2" fill-opacity="0.22"/><circle cx="4" cy="-12" r="18" fill="$A3" fill-opacity="0.24"/>',
    // 7: Calligraphic Brushstroke Swoop
    '<path d="M-36,18 Q-8,-32 36,-10 Q6,-4 -26,28 Z" fill="$GA" fill-opacity="0.82"/><circle cx="28" cy="14" r="5" fill="$IK"/>',
    // 8: Swirling Ocean Eddy
    '<path d="M-32,0 A32,32 0 1,1 24,22 A22,22 0 1,1 -16,-16 A12,12 0 1,1 10,8" fill="none" stroke="$GA" stroke-width="2.8" stroke-linecap="round"/>',
    // 9: Molten Drop Cascade
    '<path d="M0,-36 C16,-12 22,6 22,14 A22,22 0 0,1 -22,14 C-22,6 -16,-12 0,-36 Z" fill="$GA" fill-opacity="0.34" stroke="$GA" stroke-width="2.2"/><circle cx="-6" cy="12" r="5" fill="$IK" fill-opacity="0.65"/>',
    // 10: Layered Topo Island Blobs
    '<ellipse cx="0" cy="0" rx="36" ry="22" transform="rotate(-18)" fill="$A2" fill-opacity="0.20" stroke="$A2" stroke-width="1.8"/><ellipse cx="4" cy="-2" rx="22" ry="13" transform="rotate(-18)" fill="$A1" fill-opacity="0.26" stroke="$A1" stroke-width="1.8"/><ellipse cx="6" cy="-4" rx="10" ry="6" transform="rotate(-18)" fill="$A3"/>',
    // 11: Aura Flame Wisp
    '<path d="M0,-36 C24,-10 26,22 0,34 C-26,22 -24,-10 0,-36 Z" fill="$GB" fill-opacity="0.35" stroke="$A1" stroke-width="2.2"/><path d="M0,-14 C12,0 12,18 0,26 C-12,18 -12,0 0,-14 Z" fill="$IK" fill-opacity="0.72"/>',
    // 12: Glass Refraction Ribbons
    '<path d="M-36,-20 Q0,-4 36,-20 L36,0 Q0,16 -36,0 Z" fill="$GA" fill-opacity="0.32"/><path d="M-36,8 Q0,24 36,8 L36,24 Q0,40 -36,24 Z" fill="$A3" fill-opacity="0.28"/>',
    // 13: Balanced Pebble Cairn
    '<ellipse cx="0" cy="22" rx="28" ry="11" fill="$A2" fill-opacity="0.65"/><ellipse cx="-2" cy="4" rx="20" ry="9" fill="$A1" fill-opacity="0.72"/><ellipse cx="2" cy="-12" rx="14" ry="7" fill="$A3" fill-opacity="0.80"/><circle cx="0" cy="-24" r="6" fill="$IK"/>',
    // 14: Zen Sand-Garden Raked Arcs
    '<path d="M-36,24 A44,44 0 0,1 36,24 M-30,12 A36,36 0 0,1 30,12 M-22,0 A26,26 0 0,1 22,0 M-14,-12 A16,16 0 0,1 14,-12" fill="none" stroke="$GA" stroke-width="2.2" stroke-linecap="round"/>',
    // 15: Abstract Ribbon Fold
    '<path d="M-32,-24 L10,-24 C28,-24 28,2 10,2 L-10,2 C-28,2 -28,26 -10,26 L32,26" fill="none" stroke="$GA" stroke-width="5" stroke-linecap="round"/>'
  );

  // Family 14: m_brutalist_slab (16)
  CFam14BrutalistSlab: array[0..15] of String = (
    // 0: Swiss Diagonal Wedge
    '<polygon points="-34,-34 34,-34 -34,34" fill="$GA" fill-opacity="0.58"/><polygon points="34,-34 34,34 -34,34" fill="$A3" fill-opacity="0.18" stroke="$A3" stroke-width="1.8"/>',
    // 1: Split Semicircle Duet
    '<path d="M-32,0 A32,32 0 0,1 32,0 Z" fill="$A1" fill-opacity="0.76"/><path d="M-32,12 A32,32 0 0,0 32,12 Z" fill="$A3" fill-opacity="0.76"/>',
    // 2: Bauhaus Primary Composition
    '<rect x="-32" y="-32" width="36" height="64" fill="$A2" fill-opacity="0.34"/><circle cx="12" cy="-10" r="20" fill="$A1" fill-opacity="0.78"/><polygon points="-6,32 34,32 14,4" fill="$A3" fill-opacity="0.82"/>',
    // 3: Quarter-Circle Tiling Fan
    '<path d="M-28,28 L-28,-28 A56,56 0 0,1 28,28 Z" fill="$GB" fill-opacity="0.22" stroke="$A1" stroke-width="2"/><path d="M-28,28 A38,38 0 0,1 10,28" fill="none" stroke="$A2" stroke-width="1.8"/><path d="M-28,-10 A38,38 0 0,1 10,28" fill="none" stroke="$A3" stroke-width="2"/>',
    // 4: Offset Shadow Monolith
    '<rect x="-18" y="-26" width="44" height="58" fill="$A2" fill-opacity="0.34"/><rect x="-26" y="-34" width="44" height="58" fill="$GA" fill-opacity="0.78" stroke="$IK" stroke-width="1.6"/>',
    // 5: Grid-Punched Swiss Card
    '<rect x="-32" y="-32" width="64" height="64" rx="4" fill="$A1" fill-opacity="0.24" stroke="$GA" stroke-width="2"/><circle cx="-14" cy="-14" r="7" fill="$B1"/><circle cx="14" cy="-14" r="7" fill="$B1"/><circle cx="-14" cy="14" r="7" fill="$B1"/><circle cx="14" cy="14" r="7" fill="$IK"/>',
    // 6: Intersecting Bold Bars
    '<rect x="-36" y="-10" width="72" height="20" fill="$A1" fill-opacity="0.72"/><rect x="-10" y="-36" width="20" height="72" fill="$A3" fill-opacity="0.72"/><rect x="-10" y="-10" width="20" height="20" fill="$IK"/>',
    // 7: Corner-Notched Brutalist Frame
    '<polygon points="-22,-34 34,-34 34,22 22,34 -34,34 -34,-22" fill="$A2" fill-opacity="0.22" stroke="$GA" stroke-width="2.4"/><rect x="-12" y="-12" width="24" height="24" fill="$A1" fill-opacity="0.72"/>',
    // 8: Staggered Brick Rhythm
    '<rect x="-34" y="-24" width="38" height="12" fill="$A1"/><rect x="8" y="-24" width="26" height="12" fill="$A2" fill-opacity="0.5"/><rect x="-22" y="-6" width="44" height="12" fill="$A3"/><rect x="-34" y="12" width="26" height="12" fill="$IK" fill-opacity="0.7"/><rect x="-4" y="12" width="38" height="12" fill="$GA"/>',
    // 9: Split-Capsule Pill Stack
    '<rect x="-34" y="-28" width="68" height="14" rx="7" fill="$A1" fill-opacity="0.78"/><rect x="-22" y="-7" width="56" height="14" rx="7" fill="$A3" fill-opacity="0.78"/><rect x="-34" y="14" width="48" height="14" rx="7" fill="$A2" fill-opacity="0.78"/>',
    // 10: Bold Chevron Arrow Trio
    '<polygon points="-32,-18 0,-34 32,-18 32,-6 0,-22 -32,-6" fill="$A1"/><polygon points="-32,2 0,-14 32,2 32,14 0,-2 -32,14" fill="$A2"/><polygon points="-32,22 0,6 32,22 32,34 0,18 -32,34" fill="$A3"/>',
    // 11: Nested L-Bracket Cascade
    '<path d="M-32,32 V-32 H32 M-18,32 V-18 H32 M-4,32 V-4 H32" fill="none" stroke="$GA" stroke-width="4.5" stroke-linejoin="miter"/>',
    // 12: Diagonal Slash Shutter
    '<line x1="-34" y1="34" x2="10" y2="-34" stroke="$A1" stroke-width="8"/><line x1="-10" y1="34" x2="34" y2="-34" stroke="$A3" stroke-width="8"/><line x1="-22" y1="34" x2="22" y2="-34" stroke="$IK" stroke-width="2"/>',
    // 13: Perforated Dot-Punch Slab
    '<rect x="-32" y="-24" width="64" height="48" fill="$GA" fill-opacity="0.28" stroke="$GA" stroke-width="2"/><g fill="$B1"><circle cx="-18" cy="-10" r="4"/><circle cx="0" cy="-10" r="4"/><circle cx="18" cy="-10" r="4"/><circle cx="-18" cy="10" r="4"/><circle cx="0" cy="10" r="4"/><circle cx="18" cy="10" r="4"/></g>',
    // 14: Isometric Floating Slab
    '<polygon points="0,-24 38,-6 0,12 -38,-6" fill="$GA" fill-opacity="0.78"/><polygon points="-38,-6 0,12 0,24 -38,6" fill="$A2" fill-opacity="0.62"/><polygon points="38,-6 0,12 0,24 38,6" fill="$A3" fill-opacity="0.48"/>',
    // 15: Minimalist Stepped Cross
    '<path d="M-12,-34 H12 V-12 H34 V12 H12 V34 H-12 V12 H-34 V-12 H-12 Z" fill="$GA" fill-opacity="0.28" stroke="$GA" stroke-width="2.2"/><circle cx="0" cy="0" r="7" fill="$IK"/>'
  );

  // =========================================================================
  // PASS 2: 7 FAMILIES x 11 = 77 REUSABLE DETAIL / ACCENT / FRAME ELEMENTS
  // Centered at (0,0) in compact accent space
  // =========================================================================

  // Detail 0: d_constellation (11)
  CDet00Constellation: array[0..10] of String = (
    '<circle cx="0" cy="0" r="3.5" fill="$IK"/><circle cx="0" cy="0" r="7.5" fill="none" stroke="$A1" stroke-width="1.2"/>',
    '<polygon points="0,-6 6,0 0,6 -6,0" fill="$A1"/><circle cx="0" cy="0" r="10" fill="none" stroke="$A3" stroke-dasharray="2 3" stroke-width="1.2"/>',
    '<line x1="-14" y1="0" x2="14" y2="0" stroke="$A3" stroke-width="1.2"/><circle cx="-14" cy="0" r="2.5" fill="$IK"/><circle cx="14" cy="0" r="2.5" fill="$A1"/><circle cx="0" cy="0" r="3.5" fill="$A2"/>',
    '<polyline points="-12,10 0,-10 14,6" fill="none" stroke="$IK" stroke-opacity="0.6" stroke-width="1.2"/><circle cx="-12" cy="10" r="2.4" fill="$A1"/><circle cx="0" cy="-10" r="3" fill="$IK"/><circle cx="14" cy="6" r="2.4" fill="$A3"/>',
    '<polygon points="0,-10 9,6 -9,6" fill="none" stroke="$A1" stroke-width="1.3"/><circle cx="0" cy="-10" r="2.2" fill="$IK"/><circle cx="9" cy="6" r="2.2" fill="$A3"/><circle cx="-9" cy="6" r="2.2" fill="$A2"/>',
    '<rect x="-5" y="-5" width="10" height="10" transform="rotate(45)" fill="none" stroke="$IK" stroke-width="1.4"/><circle cx="0" cy="0" r="2.2" fill="$A1"/>',
    '<line x1="-12" y1="-12" x2="12" y2="12" stroke="$A2" stroke-dasharray="2 3" stroke-width="1.3"/><circle cx="-12" cy="-12" r="2.8" fill="$IK"/><circle cx="12" cy="12" r="2.8" fill="$A1"/>',
    '<circle cx="-8" cy="-4" r="2.5" fill="$A1"/><circle cx="8" cy="4" r="2.5" fill="$A3"/><line x1="-8" y1="-4" x2="8" y2="4" stroke="$IK" stroke-opacity="0.7" stroke-width="1.2"/>',
    '<circle cx="0" cy="0" r="12" fill="none" stroke="$A2" stroke-opacity="0.45" stroke-width="1"/><circle cx="12" cy="0" r="2.5" fill="$IK"/><circle cx="-12" cy="0" r="2.5" fill="$A1"/>',
    '<path d="M-12,0 Q0,-12 12,0" fill="none" stroke="$A3" stroke-width="1.4"/><circle cx="-12" cy="0" r="2" fill="$IK"/><circle cx="12" cy="0" r="2" fill="$A1"/>',
    '<circle cx="0" cy="-8" r="2.2" fill="$A1"/><circle cx="8" cy="4" r="2.2" fill="$A2"/><circle cx="-8" cy="4" r="2.2" fill="$A3"/><circle cx="0" cy="0" r="1.5" fill="$IK"/>'
  );

  // Detail 1: d_orbit_sat (11)
  CDet01OrbitSat: array[0..10] of String = (
    '<ellipse cx="0" cy="0" rx="46" ry="16" fill="none" stroke="$IK" stroke-opacity="0.38" stroke-width="1.3" stroke-dasharray="3 4"/><circle cx="42" cy="-6" r="4.2" fill="$A3"/><circle cx="-34" cy="10" r="2.8" fill="$A1"/>',
    '<circle cx="0" cy="0" r="36" fill="none" stroke="$A1" stroke-opacity="0.35" stroke-width="1.3"/><circle cx="36" cy="0" r="4.5" fill="$IK"/><circle cx="-25" cy="-25" r="3" fill="$A2"/>',
    '<ellipse cx="0" cy="0" rx="44" ry="12" transform="rotate(24)" fill="none" stroke="$A3" stroke-opacity="0.5" stroke-width="1.4"/><circle cx="34" cy="16" r="4" fill="$A1"/>',
    '<ellipse cx="0" cy="0" rx="40" ry="20" transform="rotate(-20)" fill="none" stroke="$A2" stroke-opacity="0.4" stroke-width="1.2" stroke-dasharray="5 5"/><polygon points="36,-10 41,-5 36,0 31,-5" fill="$IK"/>',
    '<path d="M-40,14 A42,20 0 0,1 40,-14" fill="none" stroke="$A1" stroke-opacity="0.55" stroke-width="1.5"/><circle cx="40" cy="-14" r="4" fill="$IK"/>',
    '<circle cx="0" cy="0" r="28" fill="none" stroke="$IK" stroke-opacity="0.28" stroke-width="1.2" stroke-dasharray="2 5"/><circle cx="0" cy="-28" r="4" fill="$A3"/><circle cx="0" cy="28" r="3" fill="$A1"/>',
    '<ellipse cx="0" cy="0" rx="48" ry="10" fill="none" stroke="$A1" stroke-opacity="0.42" stroke-width="1.2"/><circle cx="-48" cy="0" r="3.5" fill="$IK"/><circle cx="48" cy="0" r="3.5" fill="$A3"/>',
    '<path d="M-32,-22 A38,38 0 0,1 32,-22" fill="none" stroke="$A3" stroke-opacity="0.55" stroke-width="1.5"/><circle cx="0" cy="-38" r="4" fill="$A1"/>',
    '<circle cx="0" cy="0" r="32" fill="none" stroke="$A2" stroke-opacity="0.35" stroke-width="1.2"/><circle cx="23" cy="-23" r="4.5" fill="$A1" stroke="$B1" stroke-width="1.4"/>',
    '<ellipse cx="0" cy="0" rx="38" ry="16" transform="rotate(-40)" fill="none" stroke="$IK" stroke-opacity="0.34" stroke-width="1.2"/><circle cx="24" cy="-22" r="3.5" fill="$A3"/><circle cx="-24" cy="22" r="3.5" fill="$A2"/>',
    '<path d="M-36,0 A36,14 0 1,1 36,0" fill="none" stroke="$GA" stroke-opacity="0.65" stroke-width="1.8"/><circle cx="-36" cy="0" r="3.5" fill="$IK"/>'
  );

  // Detail 2: d_halftone (11)
  CDet02Halftone: array[0..10] of String = (
    '<g><circle cx="-12" cy="-12" r="2" fill="$A3" fill-opacity="0.5"/><circle cx="0" cy="-12" r="2.4" fill="$A1" fill-opacity="0.6"/><circle cx="12" cy="-12" r="1.8" fill="$A2" fill-opacity="0.45"/><circle cx="-12" cy="0" r="2.2" fill="$A1" fill-opacity="0.55"/><circle cx="0" cy="0" r="2.8" fill="$IK" fill-opacity="0.65"/><circle cx="12" cy="0" r="2" fill="$A3" fill-opacity="0.5"/><circle cx="-12" cy="12" r="1.8" fill="$A2" fill-opacity="0.45"/><circle cx="0" cy="12" r="2" fill="$A1" fill-opacity="0.52"/><circle cx="12" cy="12" r="1.5" fill="$A3" fill-opacity="0.4"/></g>',
    '<g fill="$A1" fill-opacity="0.52"><circle cx="-18" cy="0" r="1.5"/><circle cx="-9" cy="0" r="2.4"/><circle cx="0" cy="0" r="3.2"/><circle cx="9" cy="0" r="2.4"/><circle cx="18" cy="0" r="1.5"/></g>',
    '<g fill="$A3" fill-opacity="0.48"><rect x="-14" y="-14" width="4" height="4"/><rect x="-2" y="-14" width="4" height="4"/><rect x="10" y="-14" width="4" height="4"/><rect x="-8" y="-2" width="4" height="4"/><rect x="4" y="-2" width="4" height="4"/><rect x="-14" y="10" width="4" height="4"/><rect x="-2" y="10" width="4" height="4"/></g>',
    '<g stroke="$IK" stroke-opacity="0.38" stroke-width="1.2"><line x1="-14" y1="-10" x2="14" y2="-10"/><line x1="-14" y1="-3" x2="14" y2="-3"/><line x1="-14" y1="4" x2="14" y2="4"/><line x1="-14" y1="11" x2="14" y2="11"/></g>',
    '<g stroke="$A1" stroke-opacity="0.45" stroke-width="1.4"><line x1="-14" y1="14" x2="0" y2="-14"/><line x1="-6" y1="14" x2="8" y2="-14"/><line x1="2" y1="14" x2="16" y2="-14"/></g>',
    '<g fill="$A2" fill-opacity="0.5"><circle cx="-12" cy="-8" r="2.8"/><circle cx="0" cy="-8" r="2.2"/><circle cx="12" cy="-8" r="1.6"/><circle cx="-12" cy="4" r="2.2"/><circle cx="0" cy="4" r="1.6"/><circle cx="-12" cy="14" r="1.6"/></g>',
    '<g fill="$IK" fill-opacity="0.45"><polygon points="-10,-10 -6,-10 -8,-6"/><polygon points="2,-10 6,-10 4,-6"/><polygon points="-4,2 0,2 -2,6"/><polygon points="8,2 12,2 10,6"/></g>',
    '<g stroke="$A3" stroke-opacity="0.42" stroke-width="1.2"><line x1="-12" y1="-12" x2="-12" y2="12"/><line x1="-4" y1="-12" x2="-4" y2="12"/><line x1="4" y1="-12" x2="4" y2="12"/><line x1="12" y1="-12" x2="12" y2="12"/></g>',
    '<g fill="$A1" fill-opacity="0.5"><circle cx="0" cy="-14" r="2"/><circle cx="12" cy="-7" r="2"/><circle cx="12" cy="7" r="2"/><circle cx="0" cy="14" r="2"/><circle cx="-12" cy="7" r="2"/><circle cx="-12" cy="-7" r="2"/></g>',
    '<path d="M-16,-12 H16 M-12,-4 H12 M-8,4 H8 M-4,12 H4" stroke="$A2" stroke-opacity="0.55" stroke-width="2" stroke-linecap="round"/>',
    '<g fill="$IK" fill-opacity="0.48"><rect x="-14" y="-6" width="8" height="3" rx="1.5"/><rect x="0" y="-6" width="14" height="3" rx="1.5"/><rect x="-14" y="4" width="14" height="3" rx="1.5"/><rect x="4" y="4" width="10" height="3" rx="1.5"/></g>'
  );

  // Detail 3: d_spark_star (11)
  CDet03SparkStar: array[0..10] of String = (
    '<path d="M0,-12 L2.6,-2.6 L12,0 L2.6,2.6 L0,12 L-2.6,2.6 L-12,0 L-2.6,-2.6 Z" fill="$IK" fill-opacity="0.90"/>',
    '<path d="M0,-14 L2,-2 L14,0 L2,2 L0,14 L-2,2 L-14,0 L-2,-2 Z" fill="$A1"/><circle cx="11" cy="-9" r="2" fill="$IK"/>',
    '<g stroke="$IK" stroke-width="1.8" stroke-linecap="round"><line x1="0" y1="-10" x2="0" y2="10"/><line x1="-10" y1="0" x2="10" y2="0"/><line x1="-6" y1="-6" x2="6" y2="6"/><line x1="6" y1="-6" x2="-6" y2="6"/></g>',
    '<polygon points="0,-11 3,-3 11,-3 4,2 7,10 0,5 -7,10 -4,2 -11,-3 -3,-3" fill="$A3" fill-opacity="0.86"/>',
    '<path d="M0,-10 L2,-2 L10,0 L2,2 L0,10 L-2,2 L-10,0 L-2,-2 Z" fill="$A1"/><path d="M12,-12 L13.2,-9.2 L16,-8 L13.2,-6.8 L12,-4 L10.8,-6.8 L8,-8 L10.8,-9.2 Z" fill="$IK"/>',
    '<circle cx="0" cy="0" r="4" fill="$IK"/><circle cx="0" cy="0" r="10" fill="none" stroke="$A1" stroke-width="1.4" stroke-dasharray="2 4"/>',
    '<polygon points="0,-10 8,0 0,10 -8,0" fill="$IK" fill-opacity="0.82"/><polygon points="0,-5 4,0 0,5 -4,0" fill="$A1"/>',
    '<path d="M-8,-2 A6,6 0 1,0 2,8 A5,5 0 1,1 -8,-2 Z" fill="$IK"/>',
    '<line x1="-9" y1="0" x2="9" y2="0" stroke="$A1" stroke-width="2"/><line x1="0" y1="-9" x2="0" y2="9" stroke="$A3" stroke-width="2"/><circle cx="0" cy="0" r="2.5" fill="$IK"/>',
    '<polygon points="0,-11 10,8 -10,8" fill="none" stroke="$IK" stroke-width="1.6"/><circle cx="0" cy="2" r="2.2" fill="$A1"/>',
    '<path d="M0,-12 L3,-3 L12,0 L3,3 L0,12 L-3,3 L-12,0 L-3,-3 Z" fill="none" stroke="$A3" stroke-width="1.6"/><circle cx="0" cy="0" r="2.5" fill="$IK"/>'
  );

  // Detail 4: d_tick_arc (11)
  CDet04TickArc: array[0..10] of String = (
    '<path d="M-16,-16 L-5,-16 M-16,-16 L-16,-5" stroke="$IK" stroke-opacity="0.65" stroke-width="1.8" stroke-linecap="round"/><circle cx="-10" cy="-10" r="1.8" fill="$A1"/>',
    '<path d="M-18,-18 H-6 M-18,-18 V-6 M18,18 H6 M18,18 V6" stroke="$A1" stroke-opacity="0.72" stroke-width="1.8"/>',
    '<path d="M-16,-10 A18,18 0 0,1 10,-16" fill="none" stroke="$A3" stroke-width="2" stroke-linecap="round"/>',
    '<g stroke="$IK" stroke-opacity="0.62" stroke-width="1.6"><line x1="-14" y1="0" x2="-6" y2="0"/><line x1="6" y1="0" x2="14" y2="0"/><line x1="0" y1="-14" x2="0" y2="-6"/><line x1="0" y1="6" x2="0" y2="14"/></g>',
    '<rect x="-14" y="-14" width="28" height="28" fill="none" stroke="$A2" stroke-opacity="0.48" stroke-width="1.2" stroke-dasharray="4 4"/>',
    '<path d="M-16,-12 L-16,12 M-16,-12 H-10 M-16,12 H-10 M16,-12 L16,12 M16,-12 H10 M16,12 H10" fill="none" stroke="$IK" stroke-opacity="0.58" stroke-width="1.6"/>',
    '<g fill="$A1" fill-opacity="0.68"><rect x="-14" y="-14" width="6" height="2"/><rect x="-4" y="-14" width="6" height="2"/><rect x="6" y="-14" width="6" height="2"/></g>',
    '<polyline points="-14,-6 -14,-14 -6,-14" fill="none" stroke="$A3" stroke-width="2.2"/><polyline points="-8,0 -8,-8 0,-8" fill="none" stroke="$A1" stroke-width="1.6"/>',
    '<circle cx="0" cy="0" r="14" fill="none" stroke="$IK" stroke-opacity="0.45" stroke-width="1.4" stroke-dasharray="2 6"/>',
    '<path d="M-14,10 L10,-14" stroke="$A1" stroke-opacity="0.65" stroke-width="1.6"/><circle cx="-14" cy="10" r="2.2" fill="$A3"/><circle cx="10" cy="-14" r="2.2" fill="$IK"/>',
    '<g stroke="$IK" stroke-opacity="0.58" stroke-width="1.5"><line x1="-12" y1="-8" x2="12" y2="-8"/><line x1="-12" y1="-2" x2="4" y2="-2"/><line x1="-12" y1="4" x2="8" y2="4"/></g>'
  );

  // Detail 5: d_echo_halo (11)
  CDet05EchoHalo: array[0..10] of String = (
    '<circle cx="0" cy="0" r="34" fill="none" stroke="$A3" stroke-opacity="0.34" stroke-width="1.6"/>',
    '<circle cx="0" cy="0" r="26" fill="none" stroke="$A1" stroke-opacity="0.42" stroke-width="1.4"/><circle cx="0" cy="0" r="38" fill="none" stroke="$A2" stroke-opacity="0.24" stroke-width="1.2"/>',
    '<circle cx="0" cy="0" r="32" fill="none" stroke="$IK" stroke-opacity="0.32" stroke-width="1.6" stroke-dasharray="8 6"/>',
    '<ellipse cx="0" cy="0" rx="38" ry="22" fill="none" stroke="$A1" stroke-opacity="0.38" stroke-width="1.5"/>',
    '<polygon points="0,-34 34,0 0,34 -34,0" fill="none" stroke="$A3" stroke-opacity="0.34" stroke-width="1.4"/>',
    '<polygon points="0,-32 28,-16 28,16 0,32 -28,16 -28,-16" fill="none" stroke="$A2" stroke-opacity="0.36" stroke-width="1.4"/>',
    '<path d="M-30,-16 A34,34 0 0,1 30,-16 M-30,16 A34,34 0 0,0 30,16" fill="none" stroke="$A1" stroke-opacity="0.46" stroke-width="1.8" stroke-linecap="round"/>',
    '<circle cx="0" cy="0" r="28" fill="$G1" fill-opacity="0.35"/><circle cx="0" cy="0" r="28" fill="none" stroke="$IK" stroke-opacity="0.28" stroke-width="1.2"/>',
    '<rect x="-28" y="-28" width="56" height="56" rx="12" fill="none" stroke="$A3" stroke-opacity="0.32" stroke-width="1.4"/>',
    '<circle cx="0" cy="0" r="30" fill="none" stroke="$A1" stroke-opacity="0.42" stroke-width="2.4" stroke-dasharray="2 10"/>',
    '<path d="M-26,-26 A36,36 0 0,1 26,26" fill="none" stroke="$IK" stroke-opacity="0.36" stroke-width="1.5" stroke-dasharray="4 4"/>'
  );

  // Detail 6: d_micro_dust (11)
  CDet06MicroDust: array[0..10] of String = (
    '<g><circle cx="-18" cy="-10" r="1.6" fill="$IK" fill-opacity="0.60"/><circle cx="14" cy="-18" r="1.3" fill="$A1" fill-opacity="0.72"/><circle cx="20" cy="12" r="1.8" fill="$A3" fill-opacity="0.62"/><circle cx="-12" cy="18" r="1.3" fill="$A2" fill-opacity="0.68"/><circle cx="3" cy="-4" r="1.1" fill="$IK" fill-opacity="0.48"/></g>',
    '<g fill="$A1" fill-opacity="0.65"><circle cx="-20" cy="0" r="2"/><circle cx="-8" cy="-14" r="1.4"/><circle cx="10" cy="-6" r="2.2"/><circle cx="18" cy="14" r="1.5"/><circle cx="-4" cy="16" r="1.8"/></g>',
    '<g fill="$IK" fill-opacity="0.58"><rect x="-14" y="-12" width="3" height="3" transform="rotate(45 -12 -10)"/><rect x="10" y="-14" width="2.5" height="2.5"/><rect x="14" y="10" width="3" height="3" transform="rotate(45 15 11)"/><rect x="-10" y="12" width="2.5" height="2.5"/></g>',
    '<g stroke="$A3" stroke-opacity="0.62" stroke-width="1.4" stroke-linecap="round"><line x1="-16" y1="-10" x2="-10" y2="-10"/><line x1="8" y1="-14" x2="14" y2="-14"/><line x1="-8" y1="12" x2="-2" y2="12"/><line x1="12" y1="8" x2="18" y2="8"/></g>',
    '<g><circle cx="-14" cy="-6" r="2.6" fill="none" stroke="$A1" stroke-width="1.2"/><circle cx="12" cy="8" r="3" fill="none" stroke="$A3" stroke-width="1.2"/><circle cx="2" cy="-14" r="1.6" fill="$IK"/></g>',
    '<g fill="$A2" fill-opacity="0.62"><circle cx="-16" cy="12" r="1.4"/><circle cx="-8" cy="4" r="1.8"/><circle cx="0" cy="-4" r="2.2"/><circle cx="8" cy="-12" r="1.8"/><circle cx="16" cy="-18" r="1.2"/></g>',
    '<g fill="$IK" fill-opacity="0.55"><polygon points="-12,-14 -9,-8 -15,-8"/><polygon points="12,6 15,12 9,12"/><circle cx="6" cy="-10" r="1.8"/></g>',
    '<g stroke="$A1" stroke-opacity="0.58" stroke-width="1.3"><line x1="-14" y1="-14" x2="-10" y2="-10"/><line x1="10" y1="-12" x2="14" y2="-8"/><line x1="-12" y1="10" x2="-8" y2="14"/></g>',
    '<g><circle cx="-18" cy="-16" r="1.8" fill="$A3"/><circle cx="16" cy="-12" r="2" fill="$A1"/><circle cx="-14" cy="14" r="2" fill="$A2"/><circle cx="18" cy="16" r="1.6" fill="$IK"/><circle cx="0" cy="0" r="1.4" fill="$IK"/></g>',
    '<g fill="$A3" fill-opacity="0.58"><rect x="-16" y="-2" width="4" height="1.8" rx="0.9"/><rect x="-4" y="-12" width="1.8" height="4" rx="0.9"/><rect x="10" y="6" width="4" height="1.8" rx="0.9"/><rect x="-8" y="12" width="1.8" height="4" rx="0.9"/></g>',
    '<g><circle cx="-10" cy="-12" r="1.5" fill="$IK"/><circle cx="12" cy="-6" r="2.4" fill="$A1" fill-opacity="0.6"/><circle cx="-6" cy="10" r="2.2" fill="$A3" fill-opacity="0.6"/><circle cx="10" cy="14" r="1.4" fill="$IK"/></g>'
  );

function ExpandArtSvgTemplate(const ATemplate, APrefix: String;
  const APal: TArtPalette): String;
begin
  Result := ATemplate;
  if Pos('$GA', Result) > 0 then
    Result := StringReplace(Result, '$GA', 'url(#' + APrefix + '_ga)', [rfReplaceAll]);
  if Pos('$GB', Result) > 0 then
    Result := StringReplace(Result, '$GB', 'url(#' + APrefix + '_gb)', [rfReplaceAll]);
  if Pos('$G1', Result) > 0 then
    Result := StringReplace(Result, '$G1', 'url(#' + APrefix + '_glow1)', [rfReplaceAll]);
  if Pos('$G2', Result) > 0 then
    Result := StringReplace(Result, '$G2', 'url(#' + APrefix + '_glow2)', [rfReplaceAll]);
  if Pos('$A1', Result) > 0 then
    Result := StringReplace(Result, '$A1', APal.Acc1, [rfReplaceAll]);
  if Pos('$A2', Result) > 0 then
    Result := StringReplace(Result, '$A2', APal.Acc2, [rfReplaceAll]);
  if Pos('$A3', Result) > 0 then
    Result := StringReplace(Result, '$A3', APal.Acc3, [rfReplaceAll]);
  if Pos('$IK', Result) > 0 then
    Result := StringReplace(Result, '$IK', APal.Ink, [rfReplaceAll]);
  if Pos('$B0', Result) > 0 then
    Result := StringReplace(Result, '$B0', APal.Bg0, [rfReplaceAll]);
  if Pos('$B1', Result) > 0 then
    Result := StringReplace(Result, '$B1', APal.Bg1, [rfReplaceAll]);
  if Pos('$B2', Result) > 0 then
    Result := StringReplace(Result, '$B2', APal.Bg2, [rfReplaceAll]);
end;

function ArtAtmosphereSvg(const AIndex: Integer; const APrefix: String;
  const APal: TArtPalette): String;
var
  LIdx: Integer;
begin
  LIdx := ((AIndex mod ArtAtmosphereElementCount) + ArtAtmosphereElementCount) mod ArtAtmosphereElementCount;
  Result := ExpandArtSvgTemplate(CAtmosphereTemplates[LIdx], APrefix, APal);
end;

function ArtMotifSvg(const AFamilyIndex, AVariantIndex: Integer;
  const APrefix: String; const APal: TArtPalette): String;
var
  LFam, LVar: Integer;
  LTpl: String;
begin
  LFam := ((AFamilyIndex mod ArtMotifFamilyCount) + ArtMotifFamilyCount) mod ArtMotifFamilyCount;
  LVar := ((AVariantIndex mod ArtMotifsPerFamily) + ArtMotifsPerFamily) mod ArtMotifsPerFamily;
  case LFam of
    0: LTpl := CFam00VinylAudio[LVar];
    1: LTpl := CFam01Celestial[LVar];
    2: LTpl := CFam02SynthRetro[LVar];
    3: LTpl := CFam03Architecture[LVar];
    4: LTpl := CFam04Botanical[LVar];
    5: LTpl := CFam05SacredGeo[LVar];
    6: LTpl := CFam06Landscape[LVar];
    7: LTpl := CFam07Waveform[LVar];
    8: LTpl := CFam08TypographyEmblem[LVar];
    9: LTpl := CFam09OpticalIllusion[LVar];
    10: LTpl := CFam10Mechanical[LVar];
    11: LTpl := CFam11CosmicPortal[LVar];
    12: LTpl := CFam12InstrumentIcon[LVar];
    13: LTpl := CFam13AbstractFluid[LVar];
  else
    LTpl := CFam14BrutalistSlab[LVar];
  end;
  Result := ExpandArtSvgTemplate(LTpl, APrefix, APal);
end;

function ArtMotifKeepUpright(const AFamilyIndex, AVariantIndex: Integer): Boolean;
var
  LFam: Integer;
begin
  LFam := ((AFamilyIndex mod ArtMotifFamilyCount) + ArtMotifFamilyCount) mod ArtMotifFamilyCount;
  // Architectural, landscape, emblem, synth-retro, botanical, and instrument icons stay upright
  // (plus specific upright audio/portal elements) while geometric, optical, fluid, celestial rotate organically.
  case LFam of
    2, 3, 4, 6, 8, 12: Result := True;
    0: Result := (AVariantIndex in [2, 3, 4, 5, 6, 10, 11, 14, 15]);
    7: Result := (AVariantIndex in [1, 2, 4, 5, 8, 10, 13, 14]);
    10: Result := (AVariantIndex in [2, 3, 5, 9, 10, 14]);
    11: Result := (AVariantIndex in [0, 2, 3, 7, 9, 15]);
  else
    Result := False;
  end;
end;

function ArtDetailSvg(const AFamilyIndex, AVariantIndex: Integer;
  const APrefix: String; const APal: TArtPalette): String;
var
  LFam, LVar: Integer;
  LTpl: String;
begin
  LFam := ((AFamilyIndex mod ArtDetailFamilyCount) + ArtDetailFamilyCount) mod ArtDetailFamilyCount;
  LVar := ((AVariantIndex mod ArtDetailsPerFamily) + ArtDetailsPerFamily) mod ArtDetailsPerFamily;
  case LFam of
    0: LTpl := CDet00Constellation[LVar];
    1: LTpl := CDet01OrbitSat[LVar];
    2: LTpl := CDet02Halftone[LVar];
    3: LTpl := CDet03SparkStar[LVar];
    4: LTpl := CDet04TickArc[LVar];
    5: LTpl := CDet05EchoHalo[LVar];
  else
    LTpl := CDet06MicroDust[LVar];
  end;
  Result := ExpandArtSvgTemplate(LTpl, APrefix, APal);
end;

end.
