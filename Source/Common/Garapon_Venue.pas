unit Garapon_Venue;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 全景の座標系で、商店街の福引き会場と抽選器を置く机を描画する。

interface

uses Garapon_Raster;

const
  GARAPON_TABLE_FRONT_Y = 484;

// 呼出側所有の16:9のシーンサーフェスを不透明な会場で塗る。
procedure DrawGaraponVenue(Surface: TGaraponSurface);
// 傾ける前の会場を呼出側のサーフェスに描く。TableDepthScale は天板の奥行き倍率。
// StepX・StepY は元画像の画素間隔、EdgeTilt・DepthTilt は出力上の机の縁と奥行きの勾配。
procedure DrawGaraponVenueForSlantedView(Surface: TGaraponSurface; TableDepthScale: Integer;
  StepX, StepY, EdgeTilt, DepthTilt: Double);

implementation

uses System.Math, System.Types, Winapi.Windows, AviUtl2FilterTypes, Garapon_Camera;

{$POINTERMATH ON}

const
  StripeCount = 12;
  CounterFrontLeft = 24;
  CounterFrontRight = 776;
  StripeWidth = (CounterFrontRight - CounterFrontLeft) / StripeCount;
  CounterDepth = 55;

procedure Box(Surface: TGaraponSurface; Left, Top, Right, Bottom: Double; const Paint: TPaint);
begin
  Surface.Polygon([PointF(Left, Top), PointF(Right, Top), PointF(Right, Bottom),
    PointF(Left, Bottom)], Paint);
end;

procedure DrawSignText(Surface: TGaraponSurface; Left, Top, Width, Height: Integer;
  const Text: string; Color: Cardinal; FontHeight: Integer = 0);
var
  DC: HDC;
  Bitmap: HBITMAP;
  Font: HFONT;
  PreviousBitmap, PreviousFont: HGDIOBJ;
  Info: TBitmapInfo;
  Bits: Pointer;
  Pixels: PCardinal;
  Bounds: TRect;
  X, Y, Density: Integer;
begin
  Density := Surface.Density;
  if FontHeight = 0 then FontHeight := Height - 10;
  Width := Width * Density;
  Height := Height * Density;
  Left := (Left - Surface.OriginX) * Density;
  Top := (Top - Surface.OriginY) * Density;
  DC := CreateCompatibleDC(0);
  if DC = 0 then Exit;
  Bitmap := 0;
  Font := 0;
  PreviousBitmap := 0;
  PreviousFont := 0;
  try
    Info := Default(TBitmapInfo);
    Info.bmiHeader.biSize := SizeOf(Info.bmiHeader);
    Info.bmiHeader.biWidth := Width;
    Info.bmiHeader.biHeight := -Height;
    Info.bmiHeader.biPlanes := 1;
    Info.bmiHeader.biBitCount := 32;
    Info.bmiHeader.biCompression := BI_RGB;
    Bitmap := CreateDIBSection(DC, Info, DIB_RGB_COLORS, Bits, 0, 0);
    if Bitmap = 0 then Exit;
    PreviousBitmap := SelectObject(DC, Bitmap);
    if PreviousBitmap = 0 then Exit;

    // DIB の白文字を被覆率として使い、背景と同じ描画色の合成を通す。
    FillChar(Bits^, Width * Height * SizeOf(Cardinal), 0);
    Font := CreateFontW(-FontHeight * Density, 0, 0, 0, FW_BOLD, 0, 0, 0, DEFAULT_CHARSET,
      OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS, ANTIALIASED_QUALITY,
      DEFAULT_PITCH or FF_SWISS, 'Yu Gothic UI');
    if Font <> 0 then PreviousFont := SelectObject(DC, Font);
    SetBkMode(DC, TRANSPARENT);
    SetTextColor(DC, RGB(255, 255, 255));
    Bounds := Rect(0, 0, Width, Height);
    DrawTextW(DC, PWideChar(Text), Length(Text), Bounds,
      DT_CENTER or DT_VCENTER or DT_SINGLELINE or DT_NOPREFIX);
    GdiFlush;

    Pixels := Bits;
    for Y := 0 to Height - 1 do
      for X := 0 to Width - 1 do
        Surface.Blend(Left + X, Top + Y, Color, (Pixels[Y * Width + X] and $FF) / 255);
  finally
    if PreviousFont <> 0 then SelectObject(DC, PreviousFont);
    if PreviousBitmap <> 0 then SelectObject(DC, PreviousBitmap);
    if Font <> 0 then DeleteObject(Font);
    if Bitmap <> 0 then DeleteObject(Bitmap);
    DeleteDC(DC);
  end;
end;

procedure DrawMiddleShop(Surface: TGaraponSurface);
var
  I, X: Integer;
begin
  // 店先をガラガラより奥の壁面に置き、木枠の明暗を抑える。
  Box(Surface, 205, 116, 459, 370, Gradient($B9AF96, $928673));
  Box(Surface, 216, 142, 448, 369, Gradient($998773, $756958));
  Box(Surface, 222, 151, 335, 330, Gradient($C1C4A5, $969E8C));
  Box(Surface, 343, 151, 442, 358, Gradient($B1B7A0, $8E9B8F));
  Box(Surface, 222, 331, 335, 359, Gradient($AA9A81, $918168));

  // 窓の映り込みと室内の棚を曇りガラス越しの色で描く。
  Surface.Polygon([PointF(228, 170), PointF(250, 170), PointF(327, 251),
    PointF(327, 272)], Solid($CCCEB6));
  Surface.Polygon([PointF(350, 173), PointF(370, 173), PointF(434, 240),
    PointF(434, 260)], Solid($BDC3AC));
  Box(Surface, 223, 279, 334, 284, Solid($8C917D));
  Box(Surface, 223, 305, 334, 310, Solid($868B78));

  // 窓に掲示する二枚のお知らせ。
  Box(Surface, 234, 194, 267, 244, Solid($898477));
  Box(Surface, 235, 193, 265, 242, Gradient($E2D7BB, $CDC2A6));
  Box(Surface, 239, 199, 261, 206, Solid($AF7D61));
  for I := 0 to 2 do
    Box(Surface, 240, 212 + I * 6, 259 - I * 2, 214 + I * 6, Solid($B3A58C));
  Box(Surface, 396, 204, 428, 249, Solid($879184));
  Box(Surface, 397, 203, 426, 247, Gradient($DDD6BE, $C2C2A7));
  Box(Surface, 401, 208, 422, 214, Solid($7C9481));
  Box(Surface, 402, 221, 421, 223, Solid($A1A58D));
  Box(Surface, 402, 228, 418, 230, Solid($A1A58D));

  Box(Surface, 222, 165, 442, 169, Solid($A39984));
  Box(Surface, 221, 359, 443, 367, Gradient($A99A80, $8B7E67));
  Surface.Stroke(PointF(434, 282), PointF(434, 303), 1.6, Solid($BDB79F));

  // 木枠より手前に短いひさしを出し、下端に影を置く。
  Surface.Polygon([PointF(213, 119), PointF(450, 119), PointF(459, 141),
    PointF(203, 141)], Gradient($899387, $68786B));
  Box(Surface, 203, 141, 459, 150, Gradient($778477, $606E62));
  for I := 1 to 3 do
  begin
    X := 214 + I * 57;
    Surface.Stroke(PointF(X, 121), PointF(X, 139), 0.7, Solid($919B8D));
  end;
end;

procedure DrawStreet(Surface: TGaraponSurface);
var
  I, X: Integer;
begin
  // 塗り境界をキャンバスの外へ置き、全景の四辺を不透明にする。
  Box(Surface, GARAPON_LEFT - 1, GARAPON_TOP - 1, GARAPON_RIGHT + 1, GARAPON_BOTTOM + 1,
    Gradient($C5C7B5, $6A766F));
  Box(Surface, GARAPON_LEFT - 2, 370, GARAPON_RIGHT + 2, GARAPON_BOTTOM + 2,
    Gradient($BCA58C, $827060));
  Surface.Polygon([PointF(GARAPON_LEFT - 2, GARAPON_TOP - 2),
    PointF(GARAPON_RIGHT + 2, GARAPON_TOP - 2), PointF(GARAPON_RIGHT + 2, 16),
    PointF(466, 89), PointF(147, 94), PointF(GARAPON_LEFT - 2, 44)], Gradient($566A63, $91A092));
  Surface.Stroke(PointF(GARAPON_LEFT - 6, 43), PointF(145, 92), 2, Solid($DBD6BF));
  Surface.Stroke(PointF(469, 88), PointF(GARAPON_RIGHT + 6, 15), 2, Solid($DED6BB));
  Surface.Stroke(PointF(147, 92), PointF(469, 88), 2, Solid($E5DFC9));
  for I := 0 to 2 do
  begin
    X := 201 + I * 100;
    Surface.Ellipse(X, 26, 34, 14, Solid($FAE7AC), 0.30);
    Surface.Stroke(PointF(X - 13, 26), PointF(X + 13, 26), 2.2, Solid($FFF0CB));
  end;

  // 奥の店先。窓と庇の明暗を抑え、抽選器の輪郭を読み取りやすくする。
  Box(Surface, GARAPON_LEFT - 2, 104, 190, 382, Gradient($BAA48A, $877562));
  Box(Surface, GARAPON_LEFT + 14, 162, 145, 353, Gradient($577769, $9DA28E));
  for I := -2 to 2 do
  begin
    X := 19 + I * 42;
    Box(Surface, X, 178, X + 37, 330, Gradient($C6D2B8, $849688));
    Surface.Stroke(PointF(X + 1, 243), PointF(X + 36, 243), 1.3, Solid($888A77));
  end;
  Surface.Polygon([PointF(GARAPON_LEFT - 2, 127), PointF(146, 127),
    PointF(167, 169), PointF(GARAPON_LEFT - 2, 169)], Gradient($789581, $4D6F5E));
  Box(Surface, GARAPON_LEFT - 2, 169, 167, 179, Gradient($627D69, $435D50));
  Box(Surface, 155, 113, 188, 369, Gradient($B9AE95, $8A8370));
  Surface.Stroke(PointF(163, 116), PointF(163, 364), 2, Solid($CAC1A7));
  DrawMiddleShop(Surface);
  for I := -1 to 6 do
    Surface.Stroke(PointF(44 + I * 131, GARAPON_BOTTOM + 1), PointF(265 + I * 42, 371), 0.8,
      Solid($908C7C));
end;

procedure DrawPrizeBox(Surface: TGaraponSurface; X, Foot, Width, Height: Integer; Color: Cardinal);
var
  Top: Integer;
begin
  Top := Foot - Height;
  Surface.Polygon([PointF(X, Top), PointF(X + 8, Top - 7), PointF(X + Width + 8, Top - 7),
    PointF(X + Width, Top)], Solid(Tint(Color, 0.35)));
  Surface.Polygon([PointF(X + Width, Top), PointF(X + Width + 8, Top - 7),
    PointF(X + Width + 8, Foot - 7), PointF(X + Width, Foot)], Solid(Tint(Color, -0.34)));
  Box(Surface, X, Top, X + Width, Foot, Gradient(Color, Tint(Color, -0.17)));
  Box(Surface, X + 3, Top + Height * 0.33, X + Width - 3, Top + Height * 0.65,
    Solid($F5E6BD));
end;

procedure DrawBooth(Surface: TGaraponSurface);
const
  BoxColors: array[0..4] of Cardinal = ($B84B3C, $38817A, $C78B31, $57679F, $A14862);
var
  I, X: Integer;
begin
  Box(Surface, 473, 121, 762, 427, Gradient($C6B99E, $9E9280));
  Box(Surface, 487, 160, 747, 423, Gradient($EEE0C2, $BEAE93));
  for I := 0 to 5 do
  begin
    X := 488 + I * 45;
    Box(Surface, X, 161, X + 2, 419, Solid($CFC1A6));
  end;
  Box(Surface, 473, 96, 482, 429, Gradient($BB8A65, $734B34));
  Box(Surface, 751, 96, 762, 429, Gradient($BB8A65, $734B34));

  Box(Surface, 480, 76, 752, 155, Gradient($A24837, $672725));
  Box(Surface, 484, 79, 748, 149, Gradient($FFF4D0, $F3CF8D));
  DrawSignText(Surface, 490, 92, 252, 48, '福引抽選会場', $922521);
  // 看板下の小さな紅白幕。
  for I := 0 to 11 do
  begin
    X := 484 + I * 22;
    Box(Surface, X, 149, X + 11, 166, Gradient($E2584D, $A22D2E));
    Box(Surface, X + 11, 149, X + 22, 166, Gradient($FFF5DC, $E4D4BB));
  end;

  Box(Surface, 510, 194, 735, 409, Gradient($A16D49, $754F35));
  Box(Surface, 516, 199, 729, 402, Gradient($D9BE98, $AC8965));
  for I := 0 to 4 do
  begin
    X := 523 + I * 39;
    DrawPrizeBox(Surface, X, 273, 30, 32 + (I mod 3) * 7, BoxColors[I]);
    DrawPrizeBox(Surface, X, 360, 32, 41 - (I mod 3) * 6, BoxColors[High(BoxColors) - I]);
  end;
  Box(Surface, 509, 270, 737, 282, Gradient($AB764E, $70442D, True));
  Box(Surface, 509, 358, 737, 372, Gradient($AB764E, $70442D, True));
  Box(Surface, 507, 402, 739, 415, Gradient($AB764E, $70442D, True));
  Box(Surface, 515, 379, 558, 397, Solid($F3E5C7));
  Box(Surface, 580, 379, 623, 397, Solid($E6BDAB));
  Box(Surface, 646, 379, 689, 397, Solid($D5D8BA));
end;

procedure DrawPrizeLabels(Surface: TGaraponSurface; SlantedView: Boolean);
const
  Ranks: array[0..4] of PWideChar = ('一等', '二等', '三等', '四等', '五等');
  Prizes: array[0..4] of PWideChar = ('商品券', 'お米', 'お菓子', 'タオル', '入浴剤');
  Width = 60;
  Height = 32;
  Top = GARAPON_TABLE_FRONT_Y + 2;
  RankBandHeight = 14;
var
  I, Center, Left: Integer;
begin
  for I := Low(Ranks) to High(Ranks) do
  begin
    if SlantedView then
      Center := 134 + I * 73 // 斜めカットの下端に五枚とも収める
    else
      Center := Round(CounterFrontLeft + (CounterFrontRight - CounterFrontLeft) *
        (1.5 + I * 2) / StripeCount);
    Left := Center - Width div 2;
    Box(Surface, Left + 2, Top + 1, Left + Width + 2, Top + Height + 1, Solid($9D5847));
    Box(Surface, Left, Top, Left + Width, Top + Height, Solid($73382E));
    Box(Surface, Left + 1, Top + 1, Left + Width - 1, Top + Height - 1, Gradient($FFF7DE, $F4E0B7));
    Box(Surface, Left + 1, Top + 1, Left + Width - 1, Top + 1 + RankBandHeight, Solid($8C302D));
    DrawSignText(Surface, Left + 2, Top + 1, Width - 4, RankBandHeight, Ranks[I], $FFF5DA, 14);
    DrawSignText(Surface, Left + 2, Top + 1 + RankBandHeight, Width - 4, Height - RankBandHeight - 2,
      Prizes[I], $3D261D, 15);
  end;
end;

procedure DrawCounter(Surface: TGaraponSurface; DepthScale: Integer; BackLeft, BackRight: Double);
const
  EdgeY = GARAPON_TABLE_FRONT_Y;
  HemY = GARAPON_BOTTOM + 2;
var
  I, BackY: Integer;
  BackX, NextBackX, FrontX, NextFrontX: Double;
  TopPaint, FrontPaint, FoldPaint: TPaint;
begin
  BackY := EdgeY - CounterDepth * DepthScale;
  // 天板の奥行きとシートの垂れを、手前の同じ縞位置でつなぐ。
  for I := -1 to StripeCount do
  begin
    BackX := BackLeft + (BackRight - BackLeft) * I / StripeCount;
    NextBackX := BackLeft + (BackRight - BackLeft) * (I + 1) / StripeCount;
    FrontX := CounterFrontLeft + StripeWidth * I;
    NextFrontX := CounterFrontLeft + StripeWidth * (I + 1);
    if Odd(I) then
    begin
      TopPaint := Gradient($F35C4F, $CA302F);
      FrontPaint := Gradient($D53632, $A21E28);
      FoldPaint := Gradient($B3282A, $791B22);
    end
    else
    begin
      TopPaint := Gradient($FFF9ED, $EEE0C7);
      FrontPaint := Gradient($FFF5E5, $DECAA9);
      FoldPaint := Gradient($E4CFAF, $B49B79);
    end;
    Surface.Polygon([PointF(BackX, BackY), PointF(NextBackX + 0.6, BackY),
      PointF(NextFrontX + 0.6, EdgeY), PointF(FrontX, EdgeY)], TopPaint);
    Box(Surface, FrontX, EdgeY - 0.4, NextFrontX + 0.6, HemY, FrontPaint);
    Surface.Polygon([PointF(NextFrontX - 6, EdgeY + 1), PointF(NextFrontX, EdgeY + 1),
      PointF(NextFrontX - 1, HemY), PointF(NextFrontX - 10, HemY)], FoldPaint);
  end;
  Surface.Stroke(PointF(CounterFrontLeft - StripeWidth + 1, EdgeY),
    PointF(CounterFrontRight + StripeWidth - 1, EdgeY),
    0.6, Solid($DAC3AD));
end;

procedure DrawVenue(Surface: TGaraponSurface; TableDepthScale: Integer; BackLeft, BackRight: Double;
  SlantedView: Boolean);
begin
  DrawStreet(Surface);
  DrawBooth(Surface);
  DrawCounter(Surface, TableDepthScale, BackLeft, BackRight);
  DrawPrizeLabels(Surface, SlantedView);
end;

procedure DrawGaraponVenue(Surface: TGaraponSurface);
begin
  DrawVenue(Surface, 1, 76, 748, False);
end;

procedure DrawGaraponVenueForSlantedView(Surface: TGaraponSurface; TableDepthScale: Integer;
  StepX, StepY, EdgeTilt, DepthTilt: Double);
var
  BackShift: Double;
begin
  // 台座と共通の奥行き方向が、傾斜と拡大を適用した画面で得られるよう逆算する。
  BackShift := CounterDepth * TableDepthScale * StepX * DepthTilt /
    (StepY * (1 + EdgeTilt * DepthTilt));
  DrawVenue(Surface, TableDepthScale, CounterFrontLeft + BackShift,
    CounterFrontRight + BackShift, True);
end;

end.
