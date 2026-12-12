unit Garapon_Raster;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 手続き描画用のRGBAサーフェス。合成中はアルファ乗算済み、SDK出力時は非乗算。

interface

uses System.Types, AviUtl2FilterTypes;

type
  TGaraponPixels = TArray<TPIXEL_RGBA>;
  TPaint = record
    Top, Bottom: Cardinal;
    Grain: Boolean;
    GrainTilt: Double;
  end;
  TGaraponSurface = class
  private
    FWidth, FHeight, FDensity, FOriginX, FOriginY: Integer;
    FPixels: TGaraponPixels;
    procedure Put(X, Y: Integer; const Pixel: TPIXEL_RGBA); inline;
    procedure ExportPixels(var Pixels: TGaraponPixels);
  public
    // 基準寸法を Density 倍の画素数で確保する。Origin は左上に対応する基準座標。
    // バッファはサーフェスが所有する。
    constructor Create(Width, Height, Density: Integer; OriginX: Integer = 0; OriginY: Integer = 0);
    property Density: Integer read FDensity;
    property OriginX: Integer read FOriginX;
    property OriginY: Integer read FOriginY;
    // 同じ寸法の画像から画素だけを複製する。参照元の所有権は呼出側に残る。
    procedure CopyFrom(Source: TGaraponSurface);
    // 同じ Density の元画像を、基準座標 CenterY と画素間隔の比 StepX・StepY で再サンプルし、
    // 出力で右へ1画素進むごとに像を下へ Tilt 画素ずらす。元画像は呼出側が所有する。
    procedure CopySlantedView(Source: TGaraponSurface; CenterY, StepX, StepY, Tilt: Double);
    // 確保済みの画素を透明に戻す。
    procedure Clear;
    // ラスター上の実画素にRGBと被覆率（0..1）を source-over 合成する。
    procedure Blend(X, Y: Integer; Color: Cardinal; Alpha: Double); inline;
    // 基準座標で指定された形状を、Density 倍の解像度でラスタライズする。
    procedure Polygon(const Points: array of TPointF; const Paint: TPaint);
    procedure Ellipse(CX, CY, RX, RY: Double; const Paint: TPaint; Opacity: Double = 1);
    procedure Stroke(const A, B: TPointF; Radius: Double; const Paint: TPaint);
    // 同じ Density の画像を、基準座標で指定した左上に置く。
    procedure Blit(Source: TGaraponSurface; Left, Top: Integer);
    // 同じ Density の元画像を半分に縮め、基準座標で指定した左上に合成する。
    procedure BlitHalfSize(Source: TGaraponSurface; Left, Top: Integer);
    // 同じ Density の元画像を基準座標 CX,CY を中心に、ラジアンで時計回りに回転して合成する。
    procedure Rotated(Source: TGaraponSurface; CX, CY, Radius, Angle: Double);
    // 指定の画角を Width×Height の非乗算RGBAで呼出側所有の配列へ書き出す。中心と間隔は基準座標。
    procedure ExportView(var Pixels: TGaraponPixels; Width, Height: Integer;
      CenterX, CenterY, Step: Double);
  end;

// 0xRRGGBB の単色または上下2色から描画色を作る。Grain は木目の有無。
function Solid(Color: Cardinal): TPaint; inline;
// GrainTilt は木目が画面の右へ1画素進むときの下方向の画素数。
function Gradient(Top, Bottom: Cardinal; Grain: Boolean = False; GrainTilt: Double = 0): TPaint; inline;
// U は B の割合。Tint は負の値で影色、正の値で暖色の明部へ寄せる。
function MixColor(A, B: Cardinal; U: Double): Cardinal; inline;
function Tint(Color: Cardinal; Amount: Double): Cardinal; inline;

implementation

uses System.Math;

function Solid(Color: Cardinal): TPaint;
begin
  Result := Gradient(Color, Color);
end;

function Gradient(Top, Bottom: Cardinal; Grain: Boolean; GrainTilt: Double): TPaint;
begin
  Result.Top := Top;
  Result.Bottom := Bottom;
  Result.Grain := Grain;
  Result.GrainTilt := GrainTilt;
end;

function Between(A, B, Weight: Integer): Integer; inline;
begin
  Result := (A * (256 - Weight) + B * Weight + 128) shr 8;
end;

function MixColor(A, B: Cardinal; U: Double): Cardinal;
var
  W: Integer;
begin
  W := Round(EnsureRange(U, 0.0, 1.0) * 256);
  Result := Cardinal(Between(A shr 16, B shr 16, W) shl 16) or
    Cardinal(Between((A shr 8) and 255, (B shr 8) and 255, W) shl 8) or
    Cardinal(Between(A and 255, B and 255, W));
end;

function Tint(Color: Cardinal; Amount: Double): Cardinal;
begin
  if Amount < 0 then Result := MixColor(Color, $120B08, -Amount)
  else Result := MixColor(Color, $FFF0CB, Amount);
end;

constructor TGaraponSurface.Create(Width, Height, Density, OriginX, OriginY: Integer);
begin
  inherited Create;
  FDensity := Density;
  FOriginX := OriginX;
  FOriginY := OriginY;
  FWidth := Width * Density;
  FHeight := Height * Density;
  SetLength(FPixels, FWidth * FHeight);
end;

procedure TGaraponSurface.Clear;
begin
  FillChar(FPixels[0], Length(FPixels) * SizeOf(TPIXEL_RGBA), 0);
end;

procedure TGaraponSurface.CopyFrom(Source: TGaraponSurface);
begin
  Move(Source.FPixels[0], FPixels[0], Length(FPixels) * SizeOf(TPIXEL_RGBA));
end;

procedure TGaraponSurface.Put(X, Y: Integer; const Pixel: TPIXEL_RGBA);
var
  P: PPIXEL_RGBA;
  Remaining: Integer;
begin
  if Pixel.A = 0 then Exit;
  P := @FPixels[Y * FWidth + X];
  if (Pixel.A = 255) or (P^.A = 0) then
  begin
    P^ := Pixel;
    Exit;
  end;
  Remaining := 255 - Pixel.A;
  P^.R := Pixel.R + (P^.R * Remaining + 127) div 255;
  P^.G := Pixel.G + (P^.G * Remaining + 127) div 255;
  P^.B := Pixel.B + (P^.B * Remaining + 127) div 255;
  P^.A := Pixel.A + (P^.A * Remaining + 127) div 255;
end;

procedure TGaraponSurface.Blend(X, Y: Integer; Color: Cardinal; Alpha: Double);
var
  P: TPIXEL_RGBA;
begin
  if (Alpha <= 0) or (X < 0) or (Y < 0) or (X >= FWidth) or (Y >= FHeight) then Exit;
  P.A := Round(Min(1.0, Alpha) * 255);
  P.R := ((Color shr 16) * P.A + 127) div 255;
  P.G := (((Color shr 8) and 255) * P.A + 127) div 255;
  P.B := ((Color and 255) * P.A + 127) div 255;
  Put(X, Y, P);
end;

function WoodColor(Color: Cardinal; X, Y: Double): Cardinal; inline;
var
  Bend, Grain, Seam: Double;
begin
  Bend := Y + 1.35 * Sin(X * 0.031 + Y * 0.055) + 0.55 * Sin(X * 0.064);
  Grain := 0.047 * Sin(Bend * 1.33) + 0.032 * Sin(Bend * 3.63 - X * 0.064) +
    0.040 * Sin(Bend * 0.212 + 0.45 * Sin(X * 0.043));
  Seam := Abs((Y + 9 - Floor((Y + 9) / 34) * 34) - 17);
  if Seam < 1.1 then Grain := Grain - 0.29 * (1 - Seam / 1.1);
  Result := Tint(Color, Grain);
end;

procedure TGaraponSurface.Polygon(const Points: array of TPointF; const Paint: TPaint);
var
  Normals: array[0..15] of record NX, NY, Offset: Double end;
  I, J, X, Y: Integer;
  Left, Right, Top, Bottom, Area, Side, DX, DY, Scale, Distance, YCenter, GrainX: Double;
  RowColor, Color: Cardinal;
begin
  if (Length(Points) < 3) or (Length(Points) > Length(Normals)) then Exit;
  Left := Points[0].X; Right := Left;
  Top := Points[0].Y; Bottom := Top;
  Area := 0;
  J := High(Points);
  for I := 0 to High(Points) do
  begin
    Left := Min(Left, Points[I].X);
    Right := Max(Right, Points[I].X);
    Top := Min(Top, Points[I].Y);
    Bottom := Max(Bottom, Points[I].Y);
    Area := Area + Points[J].X * Points[I].Y - Points[I].X * Points[J].Y;
    J := I;
  end;
  if Abs(Area) < 1E-6 then Exit;
  Left := (Left - FOriginX) * FDensity;
  Right := (Right - FOriginX) * FDensity;
  Top := (Top - FOriginY) * FDensity;
  Bottom := (Bottom - FOriginY) * FDensity;
  Side := 1;
  if Area < 0 then Side := -1;
  J := High(Points);
  for I := 0 to High(Points) do
  begin
    DX := Points[I].X - Points[J].X;
    DY := Points[I].Y - Points[J].Y;
    Scale := Side / Max(1E-6, Sqrt(DX * DX + DY * DY));
    Normals[I].NX := -DY * Scale;
    Normals[I].NY := DX * Scale;
    Normals[I].Offset := (-Normals[I].NX * (Points[J].X - FOriginX) -
      Normals[I].NY * (Points[J].Y - FOriginY)) * FDensity;
    J := I;
  end;
  for Y := Max(0, Floor(Top - 1)) to Min(FHeight - 1, Ceil(Bottom)) do
  begin
    YCenter := Y + 0.5;
    RowColor := MixColor(Paint.Top, Paint.Bottom, (YCenter - Top) / (Bottom - Top));
    for X := Max(0, Floor(Left - 1)) to Min(FWidth - 1, Ceil(Right)) do
    begin
      Distance := 0.5;
      for I := 0 to High(Points) do
      begin
        with Normals[I] do Distance := Min(Distance, NX * (X + 0.5) + NY * YCenter + Offset);
        if Distance <= -0.5 then Break;
      end;
      if Distance <= -0.5 then Continue;
      Color := RowColor;
      if Paint.Grain then
      begin
        GrainX := (X + 0.5) / FDensity + FOriginX;
        Color := WoodColor(Color, GrainX, YCenter / FDensity + FOriginY - GrainX * Paint.GrainTilt);
      end;
      Blend(X, Y, Color, Distance + 0.5);
    end;
  end;
end;

procedure TGaraponSurface.Ellipse(CX, CY, RX, RY: Double; const Paint: TPaint; Opacity: Double);
var
  X, Y: Integer;
  U, V, Dist, EdgeScale, GrainX: Double;
  RowColor, Color: Cardinal;
begin
  CX := (CX - FOriginX) * FDensity;
  CY := (CY - FOriginY) * FDensity;
  RX := RX * FDensity;
  RY := RY * FDensity;
  EdgeScale := Min(RX, RY);
  for Y := Max(0, Floor(CY - RY - 1)) to Min(FHeight - 1, Ceil(CY + RY)) do
  begin
    V := (Y + 0.5 - CY) / RY;
    RowColor := MixColor(Paint.Top, Paint.Bottom, (V + 1) / 2);
    for X := Max(0, Floor(CX - RX - 1)) to Min(FWidth - 1, Ceil(CX + RX)) do
    begin
      U := (X + 0.5 - CX) / RX;
      Dist := 0.5 + (1 - Sqrt(U * U + V * V)) * EdgeScale;
      if Dist <= 0 then Continue;
      Color := RowColor;
      if Paint.Grain then
      begin
        GrainX := (X + 0.5) / FDensity + FOriginX;
        Color := WoodColor(Color, GrainX, (Y + 0.5) / FDensity + FOriginY - GrainX * Paint.GrainTilt);
      end;
      Blend(X, Y, Color, Min(1.0, Dist) * Opacity);
    end;
  end;
end;

procedure TGaraponSurface.Stroke(const A, B: TPointF; Radius: Double; const Paint: TPaint);
var
  X, Y: Integer;
  AX, AY, Left, Right, DX, DY, TX, TY, U, Top, Bottom, Span, Dist: Double;
  Color: Cardinal;
begin
  AX := (A.X - FOriginX) * FDensity;
  AY := (A.Y - FOriginY) * FDensity;
  Radius := Radius * FDensity;
  DX := (B.X - A.X) * FDensity;
  DY := (B.Y - A.Y) * FDensity;
  Span := Max(1E-6, DX * DX + DY * DY);
  Top := (Min(A.Y, B.Y) - FOriginY) * FDensity - Radius;
  Bottom := (Max(A.Y, B.Y) - FOriginY) * FDensity + Radius;
  Left := (Min(A.X, B.X) - FOriginX) * FDensity - Radius;
  Right := (Max(A.X, B.X) - FOriginX) * FDensity + Radius;
  for Y := Max(0, Floor(Top - 1)) to Min(FHeight - 1, Ceil(Bottom)) do
  begin
    TY := Y + 0.5 - AY;
    Color := MixColor(Paint.Top, Paint.Bottom, (Y + 0.5 - Top) / (Bottom - Top));
    for X := Max(0, Floor(Left - 1)) to Min(FWidth - 1, Ceil(Right)) do
    begin
      TX := X + 0.5 - AX;
      U := EnsureRange((DX * TX + DY * TY) / Span, 0.0, 1.0);
      Dist := Sqrt(Sqr(TX - U * DX) + Sqr(TY - U * DY));
      Blend(X, Y, Color, Radius + 0.5 - Dist);
    end;
  end;
end;

procedure TGaraponSurface.Blit(Source: TGaraponSurface; Left, Top: Integer);
var
  X, Y, LastX, LastY, FirstX, P: Integer;
begin
  Left := (Left - FOriginX) * FDensity;
  Top := (Top - FOriginY) * FDensity;
  FirstX := Max(0, -Left);
  LastX := Min(Source.FWidth, FWidth - Left) - 1;
  LastY := Min(Source.FHeight, FHeight - Top) - 1;
  for Y := Max(0, -Top) to LastY do
  begin
    P := Y * Source.FWidth + FirstX;
    for X := FirstX to LastX do
    begin
      Put(X + Left, Y + Top, Source.FPixels[P]);
      Inc(P);
    end;
  end;
end;

function Sample(const P00, P10, P01, P11: TPIXEL_RGBA; FX, FY: Integer): TPIXEL_RGBA; inline;
begin
  Result.A := Between(Between(P00.A, P10.A, FX), Between(P01.A, P11.A, FX), FY);
  if Result.A = 0 then Exit(Default(TPIXEL_RGBA));
  Result.R := Between(Between(P00.R, P10.R, FX), Between(P01.R, P11.R, FX), FY);
  Result.G := Between(Between(P00.G, P10.G, FX), Between(P01.G, P11.G, FX), FY);
  Result.B := Between(Between(P00.B, P10.B, FX), Between(P01.B, P11.B, FX), FY);
end;

procedure TGaraponSurface.BlitHalfSize(Source: TGaraponSurface; Left, Top: Integer);
var
  X, Y, FirstX, LastX, LastY, P, Below: Integer;
begin
  Left := (Left - FOriginX) * FDensity;
  Top := (Top - FOriginY) * FDensity;
  FirstX := Max(0, -Left);
  LastX := Min(Source.FWidth div 2, FWidth - Left) - 1;
  LastY := Min(Source.FHeight div 2, FHeight - Top) - 1;
  for Y := Max(0, -Top) to LastY do
  begin
    P := (Y * Source.FWidth + FirstX) * 2;
    for X := FirstX to LastX do
    begin
      Below := P + Source.FWidth;
      Put(X + Left, Y + Top, Sample(Source.FPixels[P], Source.FPixels[P + 1],
        Source.FPixels[Below], Source.FPixels[Below + 1], 128, 128));
      Inc(P, 2);
    end;
  end;
end;

procedure TGaraponSurface.Rotated(Source: TGaraponSurface; CX, CY, Radius, Angle: Double);
var
  X, Y, FirstX, IX, IY, FX, FY, P: Integer;
  R2, OffsetY, Reach, C, S, PX, PY, BaseX, BaseY: Double;
begin
  if Angle = 0 then
  begin
    Blit(Source, Round(CX) - Source.FWidth div (2 * FDensity),
      Round(CY) - Source.FHeight div (2 * FDensity));
    Exit;
  end;
  CX := (CX - FOriginX) * FDensity;
  CY := (CY - FOriginY) * FDensity;
  Radius := Radius * FDensity;
  SinCos(Angle, S, C);
  R2 := Sqr(Radius);
  for Y := Max(0, Floor(CY - Radius)) to Min(FHeight - 1, Ceil(CY + Radius)) do
  begin
    OffsetY := Y + 0.5 - CY;
    Reach := Sqrt(Max(0.0, R2 - Sqr(OffsetY)));
    FirstX := Max(0, Floor(CX - Reach));
    BaseX := Source.FWidth / 2 - 0.5 + S * OffsetY;
    BaseY := Source.FHeight / 2 - 0.5 + C * OffsetY;
    for X := FirstX to Min(FWidth - 1, Ceil(CX + Reach)) do
    begin
      PX := BaseX + C * (X + 0.5 - CX);
      PY := BaseY - S * (X + 0.5 - CX);
      IX := Floor(PX);
      IY := Floor(PY);
      if (IX < 0) or (IY < 0) or (IX >= Source.FWidth - 1) or (IY >= Source.FHeight - 1) then
        Continue;
      P := IY * Source.FWidth + IX;
      if (Source.FPixels[P].A or Source.FPixels[P + 1].A or
        Source.FPixels[P + Source.FWidth].A or Source.FPixels[P + Source.FWidth + 1].A) = 0 then Continue;
      FX := Trunc((PX - IX) * 256);
      FY := Trunc((PY - IY) * 256);
      Put(X, Y, Sample(Source.FPixels[P], Source.FPixels[P + 1],
        Source.FPixels[P + Source.FWidth], Source.FPixels[P + Source.FWidth + 1], FX, FY));
    end;
  end;
end;

procedure ToStraightAlpha(var Pixel: TPIXEL_RGBA); inline;
var
  A: Integer;
begin
  A := Pixel.A;
  if (A = 0) or (A = 255) then Exit;
  Pixel.R := (Pixel.R * 255 + A div 2) div A;
  Pixel.G := (Pixel.G * 255 + A div 2) div A;
  Pixel.B := (Pixel.B * 255 + A div 2) div A;
end;

procedure TGaraponSurface.ExportPixels(var Pixels: TGaraponPixels);
var
  I: Integer;
begin
  SetLength(Pixels, Length(FPixels));
  Move(FPixels[0], Pixels[0], Length(FPixels) * SizeOf(TPIXEL_RGBA));
  for I := 0 to High(Pixels) do ToStraightAlpha(Pixels[I]);
end;

type
  TSampleAxis = record
    Index, Weight: Integer;
  end;

function AxisSample(Coordinate: Double; Size: Integer): TSampleAxis;
begin
  Coordinate := EnsureRange(Coordinate, 0.0, Double(Size - 1));
  Result.Index := Min(Trunc(Coordinate), Size - 2);
  Result.Weight := Round((Coordinate - Result.Index) * 256);
end;

procedure TGaraponSurface.CopySlantedView(Source: TGaraponSurface; CenterY, StepX, StepY, Tilt: Double);
var
  X, Y, Src: Integer;
  OffsetX, RowCenter: Double;
  Column, Row: TSampleAxis;
begin
  for X := 0 to FWidth - 1 do
  begin
    OffsetX := X + 0.5 - FWidth / 2;
    Column := AxisSample((Source.FWidth - 1) / 2 + OffsetX * StepX, Source.FWidth);
    RowCenter := (CenterY - Source.FOriginY) * FDensity - 0.5 - (FHeight / 2 + Tilt * OffsetX - 0.5) * StepY;
    for Y := 0 to FHeight - 1 do
    begin
      Row := AxisSample(RowCenter + Y * StepY, Source.FHeight);
      Src := Row.Index * Source.FWidth + Column.Index;
      FPixels[Y * FWidth + X] := Sample(Source.FPixels[Src], Source.FPixels[Src + 1],
        Source.FPixels[Src + Source.FWidth], Source.FPixels[Src + Source.FWidth + 1],
        Column.Weight, Row.Weight);
    end;
  end;
end;

type
  TAreaAxis = record
    First, Last: Integer;
    FirstWeight, LastWeight: Double;
    function Weight(Index: Integer): Double; inline;
  end;

function TAreaAxis.Weight(Index: Integer): Double;
begin
  if Index = First then Exit(FirstWeight);
  if Index = Last then Exit(LastWeight);
  Result := 1;
end;

function AreaAxis(Start, Step: Double; Size: Integer): TAreaAxis;
var
  Stop: Double;
begin
  Stop := Start + Step;
  Result.First := EnsureRange(Floor(Start), 0, Size - 1);
  Result.Last := EnsureRange(Ceil(Stop) - 1, 0, Size - 1);
  // 画面外の面積は端の画素に加え、斜め背景と同じ端の扱いにする。
  Result.FirstWeight := Step;
  Result.LastWeight := 0;
  if Result.First <> Result.Last then
  begin
    Result.FirstWeight := Result.First + 1 - Start;
    Result.LastWeight := Stop - Result.Last;
  end;
end;

procedure TGaraponSurface.ExportView(var Pixels: TGaraponPixels; Width, Height: Integer;
  CenterX, CenterY, Step: Double);
var
  Columns: TArray<TSampleAxis>;
  Areas: TArray<TAreaAxis>;
  Row: TSampleAxis;
  RowArea: TAreaAxis;
  X, Y, Src, Dst, RowOffset, SX, SY: Integer;
  Left, Top, CenterPixelX, CenterPixelY, StepX, StepY, Area, Weight, R, G, B, A: Double;
  Pixel: TPIXEL_RGBA;
begin
  CenterPixelX := (CenterX - FOriginX) * FDensity;
  CenterPixelY := (CenterY - FOriginY) * FDensity;
  if (Width = FWidth) and (Height = FHeight) and (Step = 1) and
    (CenterPixelX = FWidth / 2) and (CenterPixelY = FHeight / 2) then
  begin
    ExportPixels(Pixels);
    Exit;
  end;
  SetLength(Pixels, Width * Height);
  StepX := Step * FWidth / Width;
  StepY := Step * FHeight / Height;
  Left := CenterPixelX - (Width - 1) * StepX * 0.5 - 0.5;
  Top := CenterPixelY - (Height - 1) * StepY * 0.5 - 0.5;
  Dst := 0;
  if (StepX > 1) or (StepY > 1) then
  begin
    // 縮小時は出力1画素が覆う範囲を面積で平均し、細線と輪郭のちらつきを抑える。
    SetLength(Areas, Width);
    Left := Left + (1 - StepX) * 0.5;
    Top := Top + (1 - StepY) * 0.5;
    for X := 0 to Width - 1 do Areas[X] := AreaAxis(Left + X * StepX, StepX, FWidth);
    Area := StepX * StepY;
    for Y := 0 to Height - 1 do
    begin
      RowArea := AreaAxis(Top + Y * StepY, StepY, FHeight);
      for X := 0 to Width - 1 do
      begin
        R := 0;
        G := 0;
        B := 0;
        A := 0;
        for SY := RowArea.First to RowArea.Last do
        begin
          Src := SY * FWidth + Areas[X].First;
          for SX := Areas[X].First to Areas[X].Last do
          begin
            Weight := Areas[X].Weight(SX) * RowArea.Weight(SY);
            Pixel := FPixels[Src];
            R := R + Pixel.R * Weight;
            G := G + Pixel.G * Weight;
            B := B + Pixel.B * Weight;
            A := A + Pixel.A * Weight;
            Inc(Src);
          end;
        end;
        Pixel.R := Round(R / Area);
        Pixel.G := Round(G / Area);
        Pixel.B := Round(B / Area);
        Pixel.A := Round(A / Area);
        ToStraightAlpha(Pixel);
        Pixels[Dst] := Pixel;
        Inc(Dst);
      end;
    end;
    Exit;
  end;

  SetLength(Columns, Width);
  for X := 0 to Width - 1 do Columns[X] := AxisSample(Left + X * StepX, FWidth);
  for Y := 0 to Height - 1 do
  begin
    Row := AxisSample(Top + Y * StepY, FHeight);
    RowOffset := Row.Index * FWidth;
    for X := 0 to Width - 1 do
    begin
      Src := RowOffset + Columns[X].Index;
      Pixel := Sample(FPixels[Src], FPixels[Src + 1],
        FPixels[Src + FWidth], FPixels[Src + FWidth + 1], Columns[X].Weight, Row.Weight);
      ToStraightAlpha(Pixel);
      Pixels[Dst] := Pixel;
      Inc(Dst);
    end;
  end;
end;

end.
