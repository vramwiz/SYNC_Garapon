unit Garapon_Camera;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 抽選の現在フレームから表示範囲と斜めカットを選ぶ。タイムラインは変更しない。

interface

uses Garapon_Timeline;

const
  // 既存の部品座標と構図の中心を保ち、外側に16:9の描画範囲を取る。
  GARAPON_WIDTH = 960;
  GARAPON_HEIGHT = 540;
  GARAPON_LEFT = -90;
  GARAPON_TOP = -10;
  GARAPON_RIGHT = GARAPON_LEFT + GARAPON_WIDTH;
  GARAPON_BOTTOM = GARAPON_TOP + GARAPON_HEIGHT;
  GARAPON_CENTER_X = GARAPON_LEFT + GARAPON_WIDTH div 2;
  GARAPON_CENTER_Y = GARAPON_TOP + GARAPON_HEIGHT div 2;
  GARAPON_BASE_DENSITY = 2;
  GARAPON_OUTPUT_WIDTH = GARAPON_WIDTH * GARAPON_BASE_DENSITY;
  GARAPON_OUTPUT_HEIGHT = GARAPON_HEIGHT * GARAPON_BASE_DENSITY;
  GARAPON_SCENE_Y_OFFSET = 20;

type
  TGaraponViewMode = (gvmWide, gvmTrayZoom, gvmFollowBall, gvmDrumThenTray, gvmFinalTray, gvmObliqueTray);
  TGaraponCamera = record
    CenterX, CenterY, Step: Double;
    Oblique: Boolean; // 真なら中心・画素間隔の代わりに斜め専用の描画を使う。
    // 全景の表示範囲なら元の画素をそのまま出力できる。
    function IsWide: Boolean;
    // 全景から受け皿へ寄るにつれて、会場の手前を含める割合（0..1）を返す。
    function TrayFraming: Double;
  end;

// 指定フレームの画面中心・画素間隔と、固定の斜めカットを使うかを返す。
function EvaluateCamera(const Timeline: TGaraponTimeline; const State: TGaraponFrame;
  Mode: TGaraponViewMode): TGaraponCamera;

implementation

uses System.Math;

const
  WideView: TGaraponCamera = (CenterX: GARAPON_CENTER_X; CenterY: GARAPON_CENTER_Y; Step: 1; Oblique: False);
  TrayView: TGaraponCamera = (CenterX: 585; CenterY: 380; Step: 1 / 2.1; Oblique: False);
  OutletView: TGaraponCamera = (CenterX: 476; CenterY: 313; Step: 0.49; Oblique: False);
  DrumView: TGaraponCamera = (CenterX: 295; CenterY: 235; Step: 0.78; Oblique: False);

function TGaraponCamera.IsWide: Boolean;
begin
  Result := not Oblique and (Step = WideView.Step) and
    (CenterX = WideView.CenterX) and (CenterY = WideView.CenterY);
end;

function SmoothProgress(T: Double): Double; inline;
begin
  T := EnsureRange(T, 0.0, 1.0);
  Result := T * T * (3 - 2 * T);
end;

function TGaraponCamera.TrayFraming: Double;
begin
  Result := SmoothProgress((CenterY - WideView.CenterY) / (TrayView.CenterY - WideView.CenterY));
end;

function BlendView(const A, B: TGaraponCamera; Weight: Double): TGaraponCamera;
begin
  if Weight = 0 then Exit(A);
  if Weight = 1 then Exit(B);
  Result.CenterX := A.CenterX + (B.CenterX - A.CenterX) * Weight;
  Result.CenterY := A.CenterY + (B.CenterY - A.CenterY) * Weight;
  Result.Step := A.Step + (B.Step - A.Step) * Weight;
  Result.Oblique := False;
end;

function ReturnToWide(const Timeline: TGaraponTimeline; const State: TGaraponFrame): Double;
var
  ReturnEnd, ReturnStart: Double;
begin
  if State.DrawIndex = High(Timeline.Grades) then Exit(0);
  // 待ちが0秒でも、次の抽選までに全景に戻る。
  ReturnEnd := Min(Timeline.SettledAge + 0.55, Timeline.CycleTime - Timeline.ReleaseTime);
  ReturnStart := Max(Timeline.RollingAge + 0.08, ReturnEnd - 0.30);
  Result := SmoothProgress((State.Age - ReturnStart) / (ReturnEnd - ReturnStart));
end;

function FollowBall(const Timeline: TGaraponTimeline; const State: TGaraponFrame): TGaraponCamera;
var
  View, BallView: TGaraponCamera;
  Approach, TrayBlend: Double;
begin
  View := OutletView;
  TrayBlend := SmoothProgress((State.SinceLanding + 0.05) / 0.30);
  if State.Flying and (TrayBlend < 1) then
  begin
    BallView := OutletView;
    BallView.CenterX := State.Incoming.X + 24;
    BallView.CenterY := EnsureRange(State.Incoming.Y + GARAPON_SCENE_Y_OFFSET + 24, 305.0, 402.0);
    View := BlendView(OutletView, BallView, SmoothProgress(State.Age / 0.13));
  end;
  // 着地の前後で横の余白を広げ、衝突と受け皿全体が見える位置へ移る。
  View := BlendView(View, TrayView, TrayBlend);
  Approach := Min(0.28, Timeline.ReleaseTime);
  Result := BlendView(WideView, View, SmoothProgress((State.Age + Approach) / (Approach + 0.05)));
end;

function EvaluateCamera(const Timeline: TGaraponTimeline; const State: TGaraponFrame;
  Mode: TGaraponViewMode): TGaraponCamera;
var
  Approach, Focus, Retreat: Double;
begin
  Result := WideView;
  if Mode = gvmWide then Exit;
  if Mode = gvmObliqueTray then
  begin
    // 横からの描画と同じ停止状態を使う。回転開始時の待機角は切り替えの対象外。
    if State.ActiveDraw then
      Result.Oblique := (State.Age >= 0) and (State.Angle = DRUM_IDLE_ANGLE)
    else Result.Oblique := State.DrawIndex > 0;
    Exit;
  end;
  if not State.ActiveDraw then
  begin
    if State.DrawIndex > 0 then Result := TrayView;
    Exit;
  end;

  if Mode = gvmFinalTray then
  begin
    // 最後の排出前に寄り始め、落下中に受け皿全体が収まる構図へ移る。
    if State.DrawIndex = High(Timeline.Grades) then
    begin
      Approach := Min(0.42, Timeline.ReleaseTime);
      Focus := SmoothProgress((State.Age + Approach) / (Approach + 0.12));
      Result := BlendView(WideView, TrayView, Focus);
    end;
    Exit;
  end;

  Retreat := ReturnToWide(Timeline, State);
  if Mode = gvmTrayZoom then
  begin
    Approach := Min(0.30, Timeline.ReleaseTime);
    Focus := SmoothProgress((State.Age + Approach) / (Approach + 0.15));
    if Retreat > 0 then Focus := 1 - Retreat;
    Exit(BlendView(WideView, TrayView, Focus));
  end;

  if Mode = gvmFollowBall then
    Result := FollowBall(Timeline, State)
  else if State.Age < 0 then
  begin
    Approach := Min(0.26, Timeline.ReleaseTime * 0.45);
    Focus := SmoothProgress((State.Age + Timeline.ReleaseTime) / Approach);
    Result := BlendView(WideView, DrumView, Focus);
  end
  else
    Result := TrayView;
  if Retreat > 0 then Result := BlendView(Result, WideView, Retreat);
end;

end.
