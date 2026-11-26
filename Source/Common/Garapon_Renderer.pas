unit Garapon_Renderer;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 木製八角胴と玉を透明なRGBA画像に描画する。配色ごとに部品の画素を再利用する。

interface

uses AviUtl2FilterTypes, Garapon_Timeline, Garapon_Raster, Garapon_Camera;

type
  TGaraponPart = (gpBody, gpTrim, gpBase, gpHandle, gpTray);
  TGaraponPalette = array[TGaraponPart] of Cardinal;
  TGaraponRenderer = class
  private
    FFace, FBackdrop, FStopped, FTrayLip, FFrame: TGaraponSurface;
    FPalette: TGaraponPalette;
    FReady: Boolean;
    FOutput: TGaraponPixels;
    procedure BuildDrum;
    procedure BuildBase;
    procedure DrawBall(const Ball: TGaraponBall; GradeCount: Integer;
      ClipToMouth: Boolean; DrumAngle: Double = 0; SinceLanding: Double = -1);
  public
    // エフェクト単位で画素バッファと部品キャッシュを確保・解放する。
    constructor Create;
    destructor Destroy; override;
    // 設定・抽選状態・構図を受け、780×520の非乗算RGBAを生成する。
    // 戻り値は描画器のバッファを指し、次回の Render または破棄まで有効。
    function Render(const Palette: TGaraponPalette; const State: TGaraponFrame;
      const Camera: TGaraponCamera; GradeCount: Integer): PPIXEL_RGBA;
  end;

implementation

uses System.Math, System.Types, System.SysUtils;

type
  TMetalPaint = record
    Base, Shadow, Floor, Rim, Highlight, Glow: Cardinal;
  end;

const
  Y_OFFSET = GARAPON_SCENE_Y_OFFSET;
  SPRITE_SIZE = 420;
  FACE_CENTER = SPRITE_SIZE div 2;
  DRUM_REACH = 205;
  LIP_LEFT = 465;
  LIP_TOP = 431;
  PRIZE_COLORS: array[3..9] of Cardinal =
    ($D52E32, $266CD7, $299C58, $F9E134, $884ACB, $EF7828, $ED74AF);
  METALS: array[1..2] of TMetalPaint = (
    (Base: $BE821E; Shadow: $45260C; Floor: $F2CC68; Rim: $BA8333;
      Highlight: $FFF6D3; Glow: $FFD263),
    (Base: $889BAC; Shadow: $2A3440; Floor: $D1DFEC; Rim: $98AABB;
      Highlight: $F7FCFF; Glow: $ABDAFF)
  );

function D(X, Y: Double): TPointF;
begin
  Result := PointF(FACE_CENTER + X, FACE_CENTER + Y);
end;

function P(X, Y: Double): TPointF;
begin
  Result := PointF(X, Y + Y_OFFSET);
end;

procedure Bolt(Surface: TGaraponSurface; const Center: TPointF; Color: Cardinal; Radius: Double);
begin
  Surface.Ellipse(Center.X + 0.45, Center.Y + 0.6, Radius + 0.8, Radius + 0.8,
    Solid(Tint(Color, -0.65)));
  Surface.Ellipse(Center.X, Center.Y, Radius, Radius,
    Gradient(Tint(Color, 0.74), Tint(Color, -0.35)));
  Surface.Stroke(PointF(Center.X - Radius * 0.42, Center.Y + Radius * 0.23),
    PointF(Center.X + Radius * 0.42, Center.Y - Radius * 0.23), 0.53,
    Solid(Tint(Color, -0.72)));
end;

constructor TGaraponRenderer.Create;
begin
  inherited Create;
  FFace := TGaraponSurface.Create(SPRITE_SIZE, SPRITE_SIZE);
  FBackdrop := TGaraponSurface.Create(GARAPON_WIDTH, GARAPON_HEIGHT);
  FStopped := TGaraponSurface.Create(GARAPON_WIDTH, GARAPON_HEIGHT);
  FTrayLip := TGaraponSurface.Create(281, 35);
  FFrame := TGaraponSurface.Create(GARAPON_WIDTH, GARAPON_HEIGHT);
end;

destructor TGaraponRenderer.Destroy;
begin
  FFrame.Free;
  FTrayLip.Free;
  FStopped.Free;
  FBackdrop.Free;
  FFace.Free;
  inherited;
end;

procedure TGaraponRenderer.BuildDrum;
type
  TOctagon = array[0..7] of TPointF;
var
  Outer, Inner, Face: TOctagon;
  UnitX, UnitY, Shade: Double;
  I, Next: Integer;
  Body, Trim, Grip, Brass, MetalLight, MetalShade: Cardinal;
  Center: TPointF;
begin
  FFace.Clear;
  Body := FPalette[gpBody];
  Trim := FPalette[gpTrim];
  Grip := FPalette[gpHandle];
  MetalLight := MixColor(Grip, $F6FAFF, 0.73);
  MetalShade := MixColor(Grip, $162333, 0.76);
  Brass := MixColor(Trim, $D8AA5D, 0.45);
  for I := 0 to 7 do
  begin
    SinCos(Pi / 8 + I * Pi / 4, UnitY, UnitX);
    Outer[I] := D(UnitX * 169, UnitY * 169);
    Inner[I] := D(UnitX * 153, UnitY * 153);
    Face[I] := D(UnitX * 145, UnitY * 145);
  end;
  FFace.Polygon(Outer, Gradient(Tint(Trim, 0.49), Tint(Trim, -0.77)));
  for I := 0 to 7 do
  begin
    Next := (I + 1) mod 8;
    Shade := -0.17 + 0.33 * Cos(I * Pi / 4 + Pi / 2);
    FFace.Polygon([Outer[I], Outer[Next], Inner[Next], Inner[I]],
      Gradient(Tint(Trim, Shade + 0.21), Tint(Trim, Shade - 0.14), True));
    FFace.Stroke(Outer[I], Outer[Next], 1.15, Solid(Tint(Trim, Shade - 0.30)));
  end;
  FFace.Polygon(Inner, Gradient(Tint(Trim, -0.64), Tint(Trim, 0.34)));
  FFace.Polygon(Face, Gradient(Tint(Body, 0.25), Tint(Body, -0.32), True));
  for I := 0 to 7 do
  begin
    Next := (I + 1) mod 8;
    FFace.Stroke(Face[I], Face[Next], 0.7, Solid(Tint(Body, -0.44)));
    Center := PointF((Outer[I].X * 3 + Inner[I].X * 5) / 8, (Outer[I].Y * 3 + Inner[I].Y * 5) / 8);
    Bolt(FFace, Center, Brass, 3.2);
  end;

  // 右下の排出口。奥の金具、木の導管、開口部の順に重ねる。
  FFace.Polygon([D(119, 58), D(144, 53), D(162, 64), D(163, 84), D(150, 98),
    D(126, 97), D(116, 83)], Gradient(Tint(Brass, 0.38), Tint(Trim, -0.66)));
  Bolt(FFace, D(126, 70), Brass, 3);
  Bolt(FFace, D(138, 90), Brass, 3);
  Center := D(EXIT_X - DRUM_X, EXIT_Y - DRUM_Y);
  FFace.Stroke(D(143, 72), Center, 13, Solid(Tint(Trim, -0.74)));
  FFace.Stroke(D(143, 71), PointF(Center.X, Center.Y - 1), 11,
    Gradient(Tint(Trim, 0.52), Tint(Trim, -0.42)));
  FFace.Stroke(D(146, 66), PointF(Center.X, Center.Y - 7), 2.1,
    Gradient(Tint(Trim, 0.64), Tint(Trim, 0.05)));
  FFace.Ellipse(Center.X + 1, Center.Y, 12.2, 13.3,
    Gradient(Tint(Brass, 0.40), Tint(Trim, -0.64)));
  FFace.Ellipse(Center.X + 2, Center.Y, 8.4, 9.7,
    Gradient($1A0F0B, Tint(Trim, -0.68)));

  // クランクの反射帯を明るくして木の胴から浮かせる。
  FFace.Ellipse(FACE_CENTER, FACE_CENTER, 31, 31, Solid(Tint(Body, -0.56)));
  FFace.Ellipse(FACE_CENTER, FACE_CENTER, 29, 29, Gradient(Tint(Brass, 0.53), Tint(Trim, -0.52)));
  FFace.Ellipse(FACE_CENTER, FACE_CENTER, 22, 22, Gradient(Tint(Trim, -0.32), Tint(Brass, 0.23)));
  for I := 0 to 3 do
  begin
    SinCos(I * Pi / 2 + Pi / 4, UnitY, UnitX);
    Bolt(FFace, D(UnitX * 25, UnitY * 25), Brass, 2.3);
  end;
  FFace.Stroke(D(1, 3), D(79, -50), 12, Solid(Tint(Body, -0.80)));
  FFace.Stroke(D(0, 0), D(79, -53), 10, Solid(MetalShade));
  FFace.Stroke(D(0, -1), D(79, -54), 8, Gradient(MetalLight, Grip));
  FFace.Stroke(D(3, -5), D(76, -55), 2.7, Solid(MetalLight));
  FFace.Stroke(D(7, 4), D(79, -44), 1.1, Solid(MixColor(Grip, MetalShade, 0.45)));
  Bolt(FFace, D(0, 0), Grip, 5.6);
  Center := D(84, -56);
  FFace.Ellipse(Center.X + 2, Center.Y + 3, 21, 21, Solid(Tint(Body, -0.75)));
  FFace.Ellipse(Center.X, Center.Y, 21, 21, Gradient(MetalLight, MetalShade));
  FFace.Ellipse(Center.X - 0.7, Center.Y - 0.7, 17, 17, Gradient(MetalShade, Grip));
  FFace.Ellipse(Center.X - 1, Center.Y - 2, 14.5, 14.5, Gradient(MetalLight, Grip));
  FFace.Ellipse(Center.X - 3, Center.Y - 9, 9, 3.2, Solid(MetalLight), 0.84);
  Bolt(FFace, Center, Grip, 4.1);
end;

procedure TGaraponRenderer.BuildBase;
var
  Base, Tray: Cardinal;
begin
  Base := FPalette[gpBase];
  Tray := FPalette[gpTray];
  FBackdrop.Clear;
  FTrayLip.Clear;
  FBackdrop.Ellipse(292, 462 + Y_OFFSET, 181, 8, Solid($27170F), 0.16);
  FBackdrop.Ellipse(603, 462 + Y_OFFSET, 145, 7, Solid($27170F), 0.15);

  FBackdrop.Polygon([P(267, 201), P(313, 201), P(381, 423), P(359, 443),
    P(219, 443), P(199, 423)], Gradient(Tint(Base, 0.28), Tint(Base, -0.50), True));
  FBackdrop.Polygon([P(278, 219), P(300, 219), P(355, 415), P(224, 415)],
    Gradient(Tint(Base, 0.05), Tint(Base, 0.22), True));
  FBackdrop.Polygon([P(251, 370), P(329, 370), P(344, 412), P(235, 412)],
    Gradient(Tint(Base, -0.31), Tint(Base, -0.64)));
  FBackdrop.Stroke(P(257, 371), P(323, 371), 1.1, Solid(Tint(Base, 0.37)));
  FBackdrop.Polygon([P(150, 421), P(427, 421), P(448, 434), P(437, 443),
    P(136, 443), P(130, 435)], Gradient(Tint(Base, 0.44), Tint(Base, -0.29), True));
  FBackdrop.Polygon([P(130, 435), P(448, 435), P(448, 451), P(438, 461),
    P(140, 461), P(130, 452)], Gradient(Tint(Base, 0.11), Tint(Base, -0.56), True));
  FBackdrop.Stroke(P(140, 436), P(439, 436), 1, Solid(Tint(Base, 0.47)));
  FBackdrop.Stroke(P(146, 455), P(431, 455), 1, Solid(Tint(Base, -0.53)));
  Bolt(FBackdrop, P(157, 447), Base, 3.3);
  Bolt(FBackdrop, P(420, 447), Base, 3.3);

  // 内側の底を球の接地面へ揃え、手前の縁だけ球の上へ合成する。
  FBackdrop.Polygon([P(468, 415), P(479, 404), P(730, 404), P(743, 415),
    P(734, 442), P(720, 453), P(491, 453), P(476, 442)],
    Gradient(Tint(Tray, 0.38), Tint(Tray, -0.60)));
  FBackdrop.Polygon([P(479, 416), P(488, 410), P(725, 410), P(734, 416),
    P(729, 435), P(484, 435)], Gradient(Tint(Tray, -0.49), Tint(Tray, 0.19), True));
  FBackdrop.Stroke(P(487, 407), P(726, 407), 1, Solid(Tint(Tray, 0.56)));
  FTrayLip.Polygon([PointF(1, 2), PointF(279, 2), PointF(272, 16), PointF(258, 26),
    PointF(23, 26), PointF(9, 16)], Gradient(Tint(Tray, 0.21), Tint(Tray, -0.64), True));
  FTrayLip.Stroke(PointF(5, 3), PointF(275, 3), 1.1, Solid(Tint(Tray, 0.55)));
  FTrayLip.Stroke(PointF(23, 19), PointF(258, 19), 0.85, Solid(Tint(Tray, -0.50)));
end;

function ReflectionBlend(Value: Double): Double; inline;
begin
  Value := EnsureRange(Value, 0.0, 1.0);
  Result := Value * Value * (3 - 2 * Value);
end;

function LightPanel(X, Y, HalfWidth, HalfHeight: Double): Double; inline;
begin
  Result := 1 - ReflectionBlend((Max(Abs(X) / HalfWidth, Abs(Y) / HalfHeight) - 0.73) / 0.27);
end;

function ShadeMetal(const Paint: TMetalPaint; U, V, Z: Double): Cardinal;
var
  RX, RY, RZ, Horizon, Front, DarkBand, KeyLight, SideLight: Double;
  Upper, Lower: Cardinal;
begin
  // 視線を球面の法線で反射させ、照明と床の色を方向ごとに映す。
  RX := 2 * U * Z;
  RY := 2 * V * Z;
  RZ := 2 * Z * Z - 1;
  Horizon := RY + 0.13 * RX;
  Front := ReflectionBlend((RZ + 0.20) / 0.48);
  Upper := MixColor(Paint.Shadow, Paint.Base, 0.40 - 0.30 * RY - 0.18 * RX + 0.22 * RZ);
  Lower := MixColor(Paint.Base, Paint.Floor, 0.49 + 0.48 * RY + 0.16 * RZ);
  Result := MixColor(Upper, Lower, ReflectionBlend((Horizon + 0.04) / 0.26));
  DarkBand := (1 - ReflectionBlend((Abs(Horizon + 0.055) - 0.045) / 0.15)) * Front;
  Result := MixColor(Result, Paint.Shadow, 0.68 * DarkBand);
  Result := MixColor(Result, Paint.Rim, 0.55 * Sqr(1 - Z));
  KeyLight := LightPanel(RX + 0.28 + 0.10 * RY, RY + 0.49, 0.58, 0.36);
  SideLight := LightPanel(RX - 0.72 - 0.08 * RY, RY + 0.19, 0.12, 0.40);
  Result := MixColor(Result, Paint.Highlight, Front * Max(KeyLight * 0.98, SideLight * 0.74));
end;

procedure DrawLandingGlint(Surface: TGaraponSurface; X, Y, SinceLanding: Double;
  const Paint: TMetalPaint);
const
  Duration = 0.26;
var
  PX, PY: Integer;
  T, Pulse, RX, RY, DX, DY, AlongX, AlongY, Horizontal, Vertical: Double;
begin
  if (SinceLanding <= 0) or (SinceLanding >= Duration) then Exit;
  T := SinceLanding / Duration;
  Pulse := Min(1.0, T * 7) * Sqr(1 - T);
  RX := 5.0 + 4.0 * Pulse;
  RY := 7.6 + 4.8 * Pulse;
  Surface.Ellipse(X, Y, 5.2 + 2.5 * Pulse, 5.2 + 2.5 * Pulse, Solid(Paint.Glow), 0.18 * Pulse);
  for PY := Floor(Y - RY) to Ceil(Y + RY) do
  begin
    DY := Abs(PY + 0.5 - Y);
    AlongY := Max(0.0, 1 - DY / RY);
    for PX := Floor(X - RX) to Ceil(X + RX) do
    begin
      DX := Abs(PX + 0.5 - X);
      AlongX := Max(0.0, 1 - DX / RX);
      Horizontal := AlongX * EnsureRange(1.7 * AlongX + 0.4 - DY, 0.0, 1.0);
      Vertical := AlongY * EnsureRange(1.8 * AlongY + 0.4 - DX, 0.0, 1.0);
      Surface.Blend(PX, PY, Paint.Highlight, Max(Horizontal, Vertical) * Pulse);
    end;
  end;
  Surface.Ellipse(X, Y, 1.85, 1.85, Solid(Paint.Highlight), Pulse);
end;

procedure TGaraponRenderer.DrawBall(const Ball: TGaraponBall; GradeCount: Integer;
  ClipToMouth: Boolean; DrumAngle, SinceLanding: Double);
var
  X, Y: Integer;
  YCenter, U, V, Z, LengthSquared, Lighting, Gloss, Alpha: Double;
  Sine, Cosine, MouthX, MouthY, NormalX, NormalY: Double;
  Color: Cardinal;
  Metallic: Boolean;
  Paint: TMetalPaint;
begin
  YCenter := Ball.Y + Y_OFFSET;
  Metallic := (Ball.Grade >= Low(METALS)) and (Ball.Grade <= High(METALS));
  if Metallic then Paint := METALS[Ball.Grade]
  else
  begin
    Paint.Base := $F2F1E9;
    if (Ball.Grade >= Low(PRIZE_COLORS)) and (Ball.Grade < GradeCount) then
      Paint.Base := PRIZE_COLORS[Ball.Grade];
    Paint.Shadow := MixColor(Paint.Base, $12233C, 0.72);
  end;
  if ClipToMouth then
  begin
    SinCos(DrumAngle, Sine, Cosine);
    MouthX := EXIT_X + 1;
    MouthY := EXIT_Y;
    RotateDrumPoint(MouthX, MouthY, Sine, Cosine);
    MouthY := MouthY + Y_OFFSET;
    NormalX := 0.81 * Cosine - 0.58 * Sine;
    NormalY := 0.81 * Sine + 0.58 * Cosine;
  end
  else
  begin
    MouthX := 0;
    MouthY := 0;
    NormalX := 0;
    NormalY := 0;
  end;
  if Ball.Y > TRAY_BALL_Y - 15 then
    FFrame.Ellipse(Ball.X + 0.8, TRAY_BALL_Y + Y_OFFSET + BALL_RADIUS - 1.1,
      BALL_RADIUS * 1.03, 2.7, Solid($24160F), 0.13 + 0.22 * (Ball.Y - TRAY_BALL_Y + 15) / 15);
  for Y := Floor(YCenter - BALL_RADIUS - 1) to Ceil(YCenter + BALL_RADIUS) do
    for X := Floor(Ball.X - BALL_RADIUS - 1) to Ceil(Ball.X + BALL_RADIUS) do
    begin
      U := (X + 0.5 - Ball.X) / BALL_RADIUS;
      V := (Y + 0.5 - YCenter) / BALL_RADIUS;
      LengthSquared := U * U + V * V;
      Alpha := Min(1.0, (1 - Sqrt(LengthSquared)) * BALL_RADIUS + 0.5);
      if ClipToMouth then
        Alpha := Min(Alpha, (X + 0.5 - MouthX) * NormalX +
          (Y + 0.5 - MouthY) * NormalY + 0.5);
      if Alpha <= 0 then Continue;
      Z := Sqrt(Max(0.0, 1 - LengthSquared));
      if Metallic then Color := ShadeMetal(Paint, U, V, Z)
      else
      begin
        Lighting := EnsureRange(-0.45 * U - 0.56 * V + 0.69 * Z, 0.0, 1.0);
        Gloss := 0.61 * Exp(-34 * (Sqr(U + 0.32) + Sqr(V + 0.45)));
        Color := MixColor(MixColor(Paint.Shadow, Paint.Base, 0.42 + 0.58 * Lighting), $FFFCF6, Gloss);
      end;
      FFrame.Blend(X, Y, Color, Alpha);
    end;
  if Metallic then DrawLandingGlint(FFrame, Ball.X - 3.8, YCenter - 4.1, SinceLanding, Paint);
end;

function TGaraponRenderer.Render(const Palette: TGaraponPalette; const State: TGaraponFrame;
  const Camera: TGaraponCamera; GradeCount: Integer): PPIXEL_RGBA;
var
  I: Integer;
begin
  if not FReady or not CompareMem(@Palette[Low(TGaraponPart)], @FPalette[Low(TGaraponPart)],
    SizeOf(TGaraponPalette)) then
  begin
    FReady := False;
    FPalette := Palette;
    BuildDrum;
    BuildBase;
    FStopped.CopyFrom(FBackdrop);
    FStopped.Rotated(FFace, DRUM_X, DRUM_Y + Y_OFFSET, DRUM_REACH, DRUM_IDLE_ANGLE);
    FReady := True;
  end;
  if State.Angle = DRUM_IDLE_ANGLE then FFrame.CopyFrom(FStopped)
  else
  begin
    FFrame.CopyFrom(FBackdrop);
    FFrame.Rotated(FFace, DRUM_X, DRUM_Y + Y_OFFSET, DRUM_REACH, State.Angle);
  end;
  for I := State.Count - 1 downto 0 do DrawBall(State.Tray[I], GradeCount, False);
  if State.Flying then
    DrawBall(State.Incoming, GradeCount, State.AtMouth, State.Angle, State.SinceLanding);
  FFrame.Blit(FTrayLip, LIP_LEFT, LIP_TOP + Y_OFFSET);
  if Camera.IsWide then FFrame.ExportPixels(FOutput)
  else FFrame.ExportView(FOutput, Camera.CenterX, Camera.CenterY, Camera.Step);
  Result := @FOutput[0];
end;

end.
