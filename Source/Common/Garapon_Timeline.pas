unit Garapon_Timeline;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 抽選の時刻、玉の軌道、受け皿内の列をオブジェクトの経過秒から求める。

interface

const
  MAX_TRAY_BALLS = 10;
  BALL_RADIUS = 9.5;
  BALL_PITCH = 21.0;
  TRAY_BALL_X = 532.0;
  TRAY_BALL_Y = 427.0;
  DRUM_X = 290;
  DRUM_Y = 214;
  EXIT_X = 455.0;
  EXIT_Y = 307.0;
  LAND_TIME = 0.41;
  BOUNCE_TIME = 0.55;
  ROLL_TIME = 0.61;
  SETTLE_TIME = 0.94;

type
  TGaraponTimeline = record
  private
    FRampIn, FRampOut, FTravelTime, FDepartureAngle: Double;
    function AngleAt(Elapsed: Double): Double;
  public
    Grades: TArray<Byte>;
    GradeCount, Turns: Integer;
    StartWait, SpinTime, ReleaseTime, ReleaseLead, MouthTime, CycleTime: Double;
    // 1回転と待ちの秒数から、1抽選内の回転・先行排出・終了時刻を設定する。
    procedure SetTiming(TurnSeconds, PauseSeconds: Double; TurnCount: Integer);
    // 有効な抽選番号と、排出を基準とした秒数。初回待ちと完了後は False。
    function Locate(Seconds: Double; out DrawIndex: Integer; out Age: Double): Boolean;
  end;
  TGaraponBall = record
    Grade: Byte;
    X, Y: Double;
  end;
  TGaraponFrame = record
    Angle, Focus: Double;
    Count: Integer;
    Tray: array[0..MAX_TRAY_BALLS - 1] of TGaraponBall;
    Flying, AtMouth: Boolean;
    Incoming: TGaraponBall;
  end;

// コンマ区切りの十進整数を元の順序で取り出す。無効な項目は読み飛ばす。
function ParseGrades(const Text: string; GradeCount: Integer): TArray<Byte>;
// 指定時刻の回転角、全可視球、寄りの強さ（0..1）を返す。
function EvaluateFrame(const Timeline: TGaraponTimeline; Seconds: Double;
  FocusTray: Boolean = False): TGaraponFrame;
// 胴に固定された点を、同じ回転角でシーン内の座標へ変換する。
procedure RotateDrumPoint(var X, Y: Double; Sine, Cosine: Double);
// 排出を基準に、受け皿の列（手前から0始まり）で接触が起こる秒数を返す。
function ContactTime(Slot: Integer): Double;

implementation

uses System.Math, System.Character;

const
  LAND_X = 503.0;
  ROLL_X = 507.0;
  BALL_DIAMETER = 2 * BALL_RADIUS;
  BALL_GAP = BALL_PITCH - BALL_DIAMETER;
  CONTACT_X = TRAY_BALL_X - BALL_DIAMETER;

function ParseGrades(const Text: string; GradeCount: Integer): TArray<Byte>;
var
  I, First, Last, Value, Count, Cursor: Integer;
begin
  Result := nil;
  First := 1;
  Count := 0;
  for I := 1 to Length(Text) + 1 do
  begin
    if (I <= Length(Text)) and (Text[I] <> ',') and
      (Text[I] <> '，') then Continue;
    Last := I - 1;
    while (First <= Last) and Text[First].IsWhiteSpace do Inc(First);
    while (Last >= First) and Text[Last].IsWhiteSpace do Dec(Last);
    if First <= Last then
    begin
      Value := 0;
      for Cursor := First to Last do
      begin
        if (Text[Cursor] < '0') or (Text[Cursor] > '9') then
        begin
          Value := 0;
          Break;
        end;
        Value := Value * 10 + Ord(Text[Cursor]) - Ord('0');
        if Value > GradeCount then Break;
      end;
      if (Value >= 1) and (Value <= GradeCount) then
      begin
        if Count = Length(Result) then SetLength(Result, Max(8, 2 * Count));
        Result[Count] := Value;
        Inc(Count);
      end;
    end;
    First := I + 1;
  end;
  SetLength(Result, Count);
end;

procedure TGaraponTimeline.SetTiming(TurnSeconds, PauseSeconds: Double; TurnCount: Integer);
const
  MaxLead = 0.25;
  MaxMouthTime = 0.08;
  MaxExitAngle = 26 * Pi / 180;
begin
  Turns := TurnCount;
  SpinTime := TurnSeconds * Turns;
  FRampIn := Min(0.16, SpinTime * 0.17);
  FRampOut := Min(0.50, SpinTime * 0.33);
  FTravelTime := SpinTime - (FRampIn + FRampOut) / 2;
  // 排出口が受け皿へ向き、胴にまだ回転量が残る位置で玉を押し出す。
  ReleaseLead := Min(Min(MaxLead, FRampOut),
    Sqrt(2 * FRampOut * FTravelTime * MaxExitAngle / (2 * Pi * Turns)));
  ReleaseTime := SpinTime - ReleaseLead;
  MouthTime := Min(MaxMouthTime, ReleaseLead * 0.5);
  FDepartureAngle := AngleAt(ReleaseTime + MouthTime);
  CycleTime := ReleaseTime + SETTLE_TIME + PauseSeconds;
end;

function TGaraponTimeline.Locate(Seconds: Double; out DrawIndex: Integer;
  out Age: Double): Boolean;
var
  Elapsed: Double;
begin
  DrawIndex := -1;
  Age := 0;
  Result := False;
  if IsNan(Seconds) or IsInfinite(Seconds) then Exit;
  Elapsed := Seconds - StartWait;
  if Elapsed < -1E-9 then Exit;
  if Elapsed >= Length(Grades) * CycleTime - 1E-9 then
  begin
    DrawIndex := Length(Grades);
    Exit;
  end;
  DrawIndex := Trunc((Elapsed + 1E-9) / CycleTime);
  Age := Elapsed - DrawIndex * CycleTime - ReleaseTime;
  if Abs(Age) < 1E-9 then Age := 0;
  Result := True;
end;

function TGaraponTimeline.AngleAt(Elapsed: Double): Double;
var
  Travel, T: Double;
begin
  T := EnsureRange(Elapsed, 0.0, SpinTime);
  if T < FRampIn then
    Travel := Sqr(T) / (2 * FRampIn)
  else if T > SpinTime - FRampOut then
    Travel := FTravelTime - Sqr(SpinTime - T) / (2 * FRampOut)
  else
    Travel := T - FRampIn / 2;
  Result := Travel * (2 * Pi * Turns) / FTravelTime;
end;

function Linear(A, B, U: Double): Double; inline;
begin
  Result := A + (B - A) * U;
end;

procedure RotateDrumPoint(var X, Y: Double; Sine, Cosine: Double);
var
  DX, DY: Double;
begin
  DX := X - DRUM_X;
  DY := Y - DRUM_Y;
  X := DRUM_X + DX * Cosine - DY * Sine;
  Y := DRUM_Y + DX * Sine + DY * Cosine;
end;

function SmoothProgress(T: Double): Double; inline;
begin
  T := EnsureRange(T, 0.0, 1.0);
  Result := T * T * (3 - 2 * T);
end;

function TrayFocus(const Timeline: TGaraponTimeline; DrawIndex: Integer; Age: Double): Double;
var
  Approach, ReturnEnd, ReturnStart: Double;
begin
  Approach := Min(0.30, Timeline.ReleaseTime);
  // 早い段階の排出口を画面上端に収め、玉が離れたところで寄り切る。
  Result := SmoothProgress((Age + Approach) / (Approach + Timeline.MouthTime));
  if DrawIndex = High(Timeline.Grades) then Exit;
  // 次の回転までに全景へ戻す。待ちが0秒なら玉が転がる終盤に戻り始める。
  ReturnEnd := Min(SETTLE_TIME + 0.55, Timeline.CycleTime - Timeline.ReleaseTime);
  ReturnStart := Max(ROLL_TIME + 0.08, ReturnEnd - 0.30);
  if Age > ReturnStart then
    Result := 1 - SmoothProgress((Age - ReturnStart) / (ReturnEnd - ReturnStart));
end;

function ContactTime(Slot: Integer): Double;
var
  RestGap, B, Compressed, ContactX: Double;
begin
  // 列の Slot 番目が動き始める押し込み量を求め、転がりの式を逆算する。
  RestGap := Slot * BALL_GAP;
  B := BALL_DIAMETER + RestGap;
  Compressed := (2 * RestGap) / (B + Sqrt(Sqr(B) + 4 * BALL_GAP * RestGap));
  ContactX := CONTACT_X + Compressed * BALL_DIAMETER;
  Result := Linear(ROLL_TIME, SETTLE_TIME,
    ArcCos(1 - 2 * (ContactX - ROLL_X) / (TRAY_BALL_X - ROLL_X)) / Pi);
end;

procedure PlaceAtOutlet(var Ball: TGaraponBall; Progress, Angle: Double);
var
  Sine, Cosine: Double;
begin
  Ball.X := Linear(EXIT_X - 5, EXIT_X + 21, Progress);
  Ball.Y := Linear(EXIT_Y - 3, EXIT_Y + 11, Progress);
  SinCos(Angle, Sine, Cosine);
  RotateDrumPoint(Ball.X, Ball.Y, Sine, Cosine);
end;

procedure MoveIncoming(const Timeline: TGaraponTimeline; var Ball: TGaraponBall;
  Age, Angle: Double);
var
  T: Double;
begin
  if Age < Timeline.MouthTime then
    PlaceAtOutlet(Ball, Age / Timeline.MouthTime, Angle)
  else if Age < LAND_TIME then
  begin
    // 離れた位置と落下先を結び、その時々の胴の角度からは独立させる。
    PlaceAtOutlet(Ball, 1, Timeline.FDepartureAngle);
    T := (Age - Timeline.MouthTime) / (LAND_TIME - Timeline.MouthTime);
    Ball.X := Linear(Ball.X, LAND_X, T);
    Ball.Y := Linear(Ball.Y, TRAY_BALL_Y, T * (0.6 + 0.4 * T));
  end
  else if Age < BOUNCE_TIME then
  begin
    T := (Age - LAND_TIME) / (BOUNCE_TIME - LAND_TIME);
    Ball.X := Linear(LAND_X, 506, T);
    Ball.Y := TRAY_BALL_Y - 46 * T * (1 - T);
  end
  else if Age < ROLL_TIME then
  begin
    T := (Age - BOUNCE_TIME) / (ROLL_TIME - BOUNCE_TIME);
    Ball.X := Linear(506, ROLL_X, T);
    Ball.Y := TRAY_BALL_Y - 11 * T * (1 - T);
  end
  else
  begin
    T := (Age - ROLL_TIME) / (SETTLE_TIME - ROLL_TIME);
    Ball.X := Linear(ROLL_X, TRAY_BALL_X, (1 - Cos(Pi * T)) * 0.5);
    Ball.Y := TRAY_BALL_Y;
  end;
end;

function EvaluateFrame(const Timeline: TGaraponTimeline; Seconds: Double;
  FocusTray: Boolean): TGaraponFrame;
var
  DrawIndex, Completed, I: Integer;
  Age, Push, Compression: Double;
begin
  Result := Default(TGaraponFrame);
  if Timeline.Locate(Seconds, DrawIndex, Age) then
  begin
    if FocusTray then Result.Focus := TrayFocus(Timeline, DrawIndex, Age);
    if Age < Timeline.ReleaseLead - 1E-9 then
      Result.Angle := Timeline.AngleAt(Age + Timeline.ReleaseTime);
    if (Age >= 0) and (Age < SETTLE_TIME) then
    begin
      Result.Flying := True;
      Result.AtMouth := Age < Timeline.MouthTime;
      Result.Incoming.Grade := Timeline.Grades[DrawIndex];
      MoveIncoming(Timeline, Result.Incoming, Age, Result.Angle);
    end
    else if Age >= SETTLE_TIME then Inc(DrawIndex);
  end
  else if FocusTray and (DrawIndex > 0) then Result.Focus := 1;
  Completed := Max(0, DrawIndex);
  Result.Count := Min(Completed, MAX_TRAY_BALLS);
  Push := 0;
  Compression := 0;
  if Result.Flying and (Age >= LAND_TIME) then
  begin
    // 接地時点で最古球を外す。先頭から順に隙間が詰まり、最後に1枠分右へ揃う。
    Result.Count := Min(Result.Count, MAX_TRAY_BALLS - 1);
    if Result.Incoming.X > CONTACT_X then
    begin
      Compression := (Result.Incoming.X - CONTACT_X) / BALL_DIAMETER;
      Push := Result.Incoming.X - CONTACT_X + BALL_GAP * Sqr(Compression);
    end;
  end;
  for I := 0 to Result.Count - 1 do
  begin
    Result.Tray[I].Grade := Timeline.Grades[Completed - 1 - I];
    Result.Tray[I].X := TRAY_BALL_X + I * BALL_PITCH +
      Max(0.0, Push - I * BALL_GAP * (1 - Compression));
    Result.Tray[I].Y := TRAY_BALL_Y;
  end;
end;

end.
