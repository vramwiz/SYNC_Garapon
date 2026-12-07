unit Garapon_Oblique;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 排出カット用の固定アングル。机上の横・奥行き・高さを画面上の座標へ射影する。

interface

uses System.Types, Garapon_Raster, Garapon_Timeline;

const
  OBLIQUE_X_SCALE = 0.94;
  OBLIQUE_X_SLOPE = 0.27;
  OBLIQUE_Y_TILT = OBLIQUE_X_SLOPE / OBLIQUE_X_SCALE;
  OBLIQUE_BALL_RADIUS = 9;

// 奥へ進むとき、画面上で上へ1画素進むごとに右へ進む画素数を返す。
function ObliqueDepthTilt: Double;
// 台座・静止した胴・受け皿を呼出側のサーフェスに描く。色は0xRRGGBB。
procedure DrawObliqueAssembly(Surface: TGaraponSurface; Body, Trim, Base, Handle, Tray: Cardinal);
// 離脱後の玉を斜めカットの画素座標へ移し、受け皿の中央へ落ちる軌道に合わせる。
function ProjectObliqueBall(const Ball: TGaraponBall): TPointF;

implementation

uses System.Math;

const
  FloorY = 461;
  HeightScale = 0.74;
  DepthStepY = 0.56;
  FrontDepth = 8;
  RearDepth = 96;
  RearMountDepth = RearDepth - 9;
  OutletDepth = 24;
  TrayCenterDepth = 34;
  TrayHalfDepth = 32;
  BaseLeft = 119;
  BaseRight = 425;
  BaseDepth = 100;
  PlankHeight = 15;
  TrayBedHeight = 9;
  TrayRimHeight = TrayBedHeight + 1;

function ObliqueDepthTilt: Double;
const
  BaseStripeLean = 0.08;
  ExtraStripeDegrees = 10;
begin
  Result := Tan(ArcTan(OBLIQUE_Y_TILT + BaseStripeLean) + DegToRad(ExtraStripeDegrees));
end;

// X・奥行き・高さはシーンの画素単位で、原点は机の上の胴の接地位置。
function Project(X, Depth, Height: Double): TPointF; inline;
var
  DepthY: Double;
begin
  X := X - DRUM_X;
  DepthY := Depth * DepthStepY;
  Result := PointF(203 + X * OBLIQUE_X_SCALE + DepthY * ObliqueDepthTilt,
    373 + X * OBLIQUE_X_SLOPE - DepthY - Height * HeightScale);
end;

function ProjectSide(X, Y, Depth: Double): TPointF; inline;
begin
  Result := Project(X, Depth, FloorY - Y);
end;

function ProjectObliqueBall(const Ball: TGaraponBall): TPointF;
var
  FallProgress, Depth: Double;
begin
  FallProgress := EnsureRange((Ball.Y - EXIT_Y) / (TRAY_BALL_Y - EXIT_Y), 0.0, 1.0);
  Depth := OutletDepth + (TrayCenterDepth - OutletDepth) * FallProgress;
  Result := ProjectSide(Ball.X, Ball.Y + PlankHeight * FallProgress, Depth);
end;

procedure DrawPlank(Surface: TGaraponSurface; Base: Cardinal);
begin
  Surface.Polygon([Project(BaseLeft, 0, 0), Project(BaseRight, 0, 0),
    Project(BaseRight, BaseDepth, 0), Project(BaseLeft, BaseDepth, 0)], Solid(Tint(Base, -0.45)));
  Surface.Polygon([Project(BaseRight, 0, 0), Project(BaseRight, BaseDepth, 0),
    Project(BaseRight, BaseDepth, PlankHeight), Project(BaseRight, 0, PlankHeight)],
    Gradient(Tint(Base, -0.12), Tint(Base, -0.63), True, -1 / ObliqueDepthTilt));
  Surface.Polygon([Project(BaseLeft, 0, 0), Project(BaseRight, 0, 0),
    Project(BaseRight, 0, PlankHeight), Project(BaseLeft, 0, PlankHeight)],
    Gradient(Tint(Base, 0.06), Tint(Base, -0.48), True, OBLIQUE_Y_TILT));
  Surface.Polygon([Project(BaseLeft, 0, PlankHeight), Project(BaseRight, 0, PlankHeight),
    Project(BaseRight, BaseDepth, PlankHeight), Project(BaseLeft, BaseDepth, PlankHeight)],
    Gradient(Tint(Base, 0.40), Tint(Base, 0.13), True, OBLIQUE_Y_TILT));
  Surface.Stroke(Project(BaseLeft + 2, 1, PlankHeight), Project(BaseRight - 2, 1, PlankHeight),
    0.8, Solid(Tint(Base, 0.42)));
end;

procedure DrawTray(Surface: TGaraponSurface; Tray, Handle: Cardinal);
var
  Rim, Inlay: Cardinal;

  procedure Capsule(RadiusX, RadiusDepth, Height: Double; const Paint: TPaint);
  var
    Outline: array[0..15] of TPointF;
    I: Integer;
    Sine, Cosine: Double;
  begin
    for I := 0 to 7 do
    begin
      SinCos(-Pi / 2 + I * Pi / 7, Sine, Cosine);
      Outline[I] := Project(716 + RadiusX * Cosine, TrayCenterDepth + RadiusDepth * Sine, Height);
      Outline[I + 8] := Project(496 - RadiusX * Cosine, TrayCenterDepth - RadiusDepth * Sine, Height);
    end;
    Surface.Polygon(Outline, Paint);
  end;

begin
  Rim := MixColor(Handle, $DDD0B4, 0.27);
  Inlay := MixColor(Tray, $68282B, 0.51);
  Capsule(26, TrayHalfDepth, 0, Solid(Tint(Tray, -0.48)));
  Capsule(25, TrayHalfDepth - 1, TrayRimHeight, Gradient(Tint(Rim, 0.58), Tint(Rim, -0.28)));
  Capsule(21, TrayHalfDepth - 5, TrayBedHeight, Gradient(Tint(Inlay, -0.35), Tint(Inlay, 0.24)));
  Surface.Stroke(Project(495, TrayCenterDepth - TrayHalfDepth + 3, TrayRimHeight),
    Project(716, TrayCenterDepth - TrayHalfDepth + 3, TrayRimHeight),
    0.85, Solid(Tint(Rim, 0.53)));
end;

procedure DrawDrum(Surface: TGaraponSurface; Body, Trim: Cardinal);
type
  TOctagon = array[0..7] of TPointF;
var
  Front, Back, Inner, Face: TOctagon;
  MouthOutline: array[0..15] of TPointF;
  I, Next: Integer;
  Sine, Cosine, X, Y, Lighting, SideGrainTilt: Double;
  BoltCenter: TPointF;

  procedure DrawMouthOval(HalfWidth, HalfDepth: Double; const Paint: TPaint);
  var
    J: Integer;
    Along, Across: Double;
  begin
    for J := Low(MouthOutline) to High(MouthOutline) do
    begin
      SinCos(J * 2 * Pi / Length(MouthOutline), Along, Across);
      MouthOutline[J] := ProjectSide(
        EXIT_X + EXIT_NORMAL_COMPONENT * (Across * HalfDepth - Along * HalfWidth),
        EXIT_Y + EXIT_NORMAL_COMPONENT * (Across * HalfDepth + Along * HalfWidth), OutletDepth);
    end;
    Surface.Polygon(MouthOutline, Paint);
  end;

begin
  for I := 0 to 7 do
  begin
    SinCos(Pi / 8 + I * Pi / 4, Sine, Cosine);
    X := DRUM_X + Cosine * 169;
    Y := DRUM_Y + Sine * 169;
    Front[I] := ProjectSide(X, Y, FrontDepth);
    Back[I] := ProjectSide(X, Y, RearDepth);
    Inner[I] := ProjectSide(DRUM_X + Cosine * 156, DRUM_Y + Sine * 156, FrontDepth);
    Face[I] := ProjectSide(DRUM_X + Cosine * 149, DRUM_Y + Sine * 149, FrontDepth);
  end;
  SideGrainTilt := -1 / ObliqueDepthTilt;
  for I := Low(Front) to High(Front) do
  begin
    Next := (I + 1) mod Length(Front);
    if (Front[Next].X - Front[I].X) * (Back[I].Y - Front[I].Y) -
      (Front[Next].Y - Front[I].Y) * (Back[I].X - Front[I].X) >= 0 then Continue;
    Lighting := -0.10 - 0.32 * Sin(Pi / 4 + I * Pi / 4);
    Surface.Polygon([Front[I], Back[I], Back[Next], Front[Next]],
      Gradient(Tint(Body, Lighting + 0.30), Tint(Body, Lighting - 0.02), True, SideGrainTilt));
    Surface.Stroke(Back[I], Back[Next], 0.7, Solid(Tint(Body, Lighting - 0.13)));
    Surface.Stroke(Front[I], Back[I], 0.8, Solid(Tint(Body, Lighting - 0.18)));
  end;
  Surface.Polygon(Front, Gradient(Tint(Trim, 0.34), Tint(Trim, -0.55)));
  Surface.Polygon(Inner, Gradient(Tint(Trim, -0.38), Tint(Trim, 0.27)));
  Surface.Polygon(Face, Gradient(Tint(Body, 0.30), Tint(Body, -0.29), True, OBLIQUE_Y_TILT));
  for I := 0 to 7 do
  begin
    SinCos(Pi / 8 + I * Pi / 4, Sine, Cosine);
    BoltCenter := ProjectSide(DRUM_X + Cosine * 162, DRUM_Y + Sine * 162, FrontDepth);
    Surface.Ellipse(BoltCenter.X, BoltCenter.Y, 2.2, 1.8,
      Gradient(Tint(Trim, 0.58), Tint(Trim, -0.49)));
  end;

  // 出口を、手前と側板の境にある斜面へ埋め込む。
  DrawMouthOval(11.5, 4.7, Gradient($343535, $BBA58F));
  DrawMouthOval(9.3, 3.4, Gradient($171A1C, $393331));
end;

procedure DrawSupport(Surface: TGaraponSurface; Handle: Cardinal);
var
  Pivot, Knob, Foot: TPointF;
  Light, Shade: Cardinal;
  I: Integer;
begin
  Light := MixColor(Handle, $F2F6F7, 0.70);
  Shade := MixColor(Handle, $273238, 0.62);
  Pivot := ProjectSide(DRUM_X, DRUM_Y, 1);
  Surface.Polygon([Project(DRUM_X - 17, 1, 238), Project(DRUM_X + 13, 1, 217),
    Project(DRUM_X - 52, 1, PlankHeight), Project(DRUM_X - 76, 1, PlankHeight)],
    Gradient(Light, Shade));
  Surface.Polygon([Project(DRUM_X - 11, 1, 217), Project(DRUM_X + 20, 1, 238),
    Project(DRUM_X + 75, 1, PlankHeight), Project(DRUM_X + 50, 1, PlankHeight)],
    Gradient(Light, Shade));
  // 脚の間を空けた支持金具。左右の脚で反射の強さを変える。
  Surface.Polygon([Project(DRUM_X - 18, 1, 226), Project(DRUM_X - 6, 1, 214),
    Project(DRUM_X - 43, 1, 32), Project(DRUM_X - 65, 1, 24)], Gradient(Light, Handle));
  for I := 0 to 1 do
  begin
    Foot := Project(DRUM_X - 61 + I * 123, 1, 21);
    Surface.Ellipse(Foot.X, Foot.Y, 5, 3.4, Gradient(Shade, Light));
  end;
  Surface.Ellipse(Pivot.X, Pivot.Y, 20, 17.4, Gradient(Shade, Handle));
  Surface.Ellipse(Pivot.X - 1, Pivot.Y - 1, 15, 13, Gradient(Light, Shade));
  Knob := ProjectSide(DRUM_X - 54, DRUM_Y - 79, -4);
  Surface.Stroke(Pivot, Knob, 7, Gradient(Shade, Light));
  Surface.Stroke(PointF(Pivot.X - 1, Pivot.Y - 2), PointF(Knob.X - 1, Knob.Y - 2),
    1.6, Solid(Light));
  Surface.Stroke(Knob, PointF(Knob.X - 19, Knob.Y + 5), 8.5, Gradient(Light, Shade));
  Surface.Ellipse(Knob.X - 19, Knob.Y + 5, 7, 7, Gradient(Handle, Shade));
  Surface.Ellipse(Pivot.X, Pivot.Y, 5.4, 5.1, Gradient(Light, Shade));
end;

procedure DrawObliqueAssembly(Surface: TGaraponSurface; Body, Trim, Base, Handle, Tray: Cardinal);
begin
  DrawPlank(Surface, Base);
  DrawTray(Surface, Tray, Handle);
  Surface.Polygon([Project(DRUM_X - 29, RearMountDepth, PlankHeight),
    Project(DRUM_X + 48, RearMountDepth, PlankHeight), Project(DRUM_X + 14, RearMountDepth - 2, 197)],
    Gradient(Tint(Base, 0.21), Tint(Base, -0.63)));
  DrawDrum(Surface, Body, Trim);
  DrawSupport(Surface, Handle);
end;

end.
