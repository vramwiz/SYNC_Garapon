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
  EXIT_X = 424.0;
  EXIT_Y = 294.0;
  EXIT_NORMAL_COMPONENT = 0.7071067811865476; // 胴の斜面に垂直な単位ベクトルのX・Y成分
  EXIT_RIM_DEPTH = 4.5; // 開口中心から金属の縁の外端までの画面上の距離
  DRUM_IDLE_ANGLE = 105 * Pi / 180; // 排出口は左斜め下
  DRUM_RELEASE_ANGLE = 0.0;         // 排出口は受け皿側の右斜め下

type
  TGaraponTimeline = record
  private
    FRampIn, FBrakeTime, FCruiseSpeed, FStopAngle: Double;
    function AngleAt(Elapsed: Double): Double;
  public
    Grades: TArray<Byte>;
    GradeCount, Turns: Integer;
    StartWait, SpinTime, ReleaseTime, ReleaseLead, MouthTime, CycleTime: Double;
    LandingAge, ReboundAge, RollingAge, SettledAge: Double;
    // 検査済みの回転秒数・待ち秒数・回転数から抽選の時刻を初期化する。
    // LandingAge などの Age は排出開始を起点とする秒数。
    procedure SetTiming(TurnSeconds, PauseSeconds: Double; TurnCount: Integer);
    // 有効な抽選番号と、排出を基準とした秒数。初回待ちと完了後は False。
    function Locate(Seconds: Double; out DrawIndex: Integer; out Age: Double): Boolean;
    // 回転開始からの秒数で、等速時を1とした回転速度の比率を返す。
    function SpinGain(Elapsed: Double): Double;
    // 排出を基準に、受け皿の左から Slot 番目に衝突が伝わる時刻を秒で返す。
    function ContactAge(Slot: Integer): Double;
  end;
  TGaraponBall = record
    Grade: Byte;
    X, Y: Double;
  end;
  TGaraponFrame = record
    Angle, Age, SinceLanding: Double;
    DrawIndex, Count: Integer;
    ActiveDraw: Boolean;
    Tray: array[0..MAX_TRAY_BALLS - 1] of TGaraponBall;
    Flying, AtMouth: Boolean;
    Incoming: TGaraponBall;
  end;

// コンマ区切りの十進整数を元の順序で取り出す。無効な項目は読み飛ばす。
function ParseGrades(const Text: string; GradeCount: Integer): TArray<Byte>;
// オブジェクト内の経過秒から可視球と状態を直接求める。前のフレームは参照しない。
function EvaluateFrame(const Timeline: TGaraponTimeline; Seconds: Double): TGaraponFrame;
// 胴に固定された点を、同じ回転角でシーン内の座標へ変換する。
procedure RotateDrumPoint(var X, Y: Double; Sine, Cosine: Double);
implementation

uses System.Math, System.Character;

const
  // 胴に沿う押し出しが済んだ点。ここから従来の落下軌道へつなぐ。
  LAUNCH_X = 476.0;
  LAUNCH_Y = 318.0;
  LAUNCH_VX = 118.0;
  LAUNCH_VY = 58.0;
  GRAVITY = 3980.0;
  RESTITUTION = 0.22;
  IMPACT_FRICTION = 0.032;
  BALL_DIAMETER = 2 * BALL_RADIUS;
  BALL_GAP = BALL_PITCH - BALL_DIAMETER;
  CONTACT_X = TRAY_BALL_X - BALL_DIAMETER;
  BRAKE_ARC = DRUM_IDLE_ANGLE - DRUM_RELEASE_ANGLE;

type
  TBallFlight = record
    StartTime, X, Y, VX, VY: Double;
  end;
  TBallMotion = record
    Flight: array[0..2] of TBallFlight;
    RollStart, RollX, RollDuration: Double;
  end;

var
  Motion: TBallMotion;

function BuildBallMotion: TBallMotion;
var
  I: Integer;
  X, Y, VX, ImpactVY, ReboundVY, Span, Time, Sine, Cosine: Double;
begin
  // 座標は px、速度は px/s。出口の正面から右下へ初速を与える。
  X := LAUNCH_X;
  Y := LAUNCH_Y;
  SinCos(DRUM_RELEASE_ANGLE, Sine, Cosine);
  RotateDrumPoint(X, Y, Sine, Cosine);
  Result.Flight[0].StartTime := 0;
  Result.Flight[0].X := X;
  Result.Flight[0].Y := Y;
  Result.Flight[0].VX := LAUNCH_VX;
  Result.Flight[0].VY := LAUNCH_VY;
  ImpactVY := Sqrt(Sqr(LAUNCH_VY) + 2 * GRAVITY * (TRAY_BALL_Y - Y));
  Time := (ImpactVY - LAUNCH_VY) / GRAVITY;
  VX := LAUNCH_VX;
  X := X + VX * Time;

  for I := 1 to High(Result.Flight) do
  begin
    // 法線方向の反発で跳ね、衝突時の摩擦で右向きの速度を落とす。
    ReboundVY := RESTITUTION * ImpactVY;
    VX := VX - IMPACT_FRICTION * (ImpactVY + ReboundVY);
    Result.Flight[I].StartTime := Time;
    Result.Flight[I].X := X;
    Result.Flight[I].Y := TRAY_BALL_Y;
    Result.Flight[I].VX := VX;
    Result.Flight[I].VY := -ReboundVY;
    Span := 2 * ReboundVY / GRAVITY;
    X := X + VX * Span;
    Time := Time + Span;
    ImpactVY := ReboundVY;
  end;

  // 次の反発は1画素に満たないため、接地後は一定の転がり抵抗で静止まで進める。
  VX := VX - IMPACT_FRICTION * ImpactVY;
  Result.RollStart := Time;
  Result.RollX := X;
  Result.RollDuration := 2 * (TRAY_BALL_X - X) / VX;
end;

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
  PushArcLimit = 18 * Pi / 180;
begin
  Turns := TurnCount;
  SpinTime := TurnSeconds * Turns;
  FRampIn := Min(0.16, SpinTime * 0.17);
  FStopAngle := DRUM_IDLE_ANGLE + 2 * Pi * Turns;
  // 加速と減速の平均角速度は等速区間の半分。指定秒数で整数回転するように解く。
  FCruiseSpeed := (2 * Pi * Turns + BRAKE_ARC) / (SpinTime - FRampIn / 2);
  FBrakeTime := 2 * BRAKE_ARC / FCruiseSpeed;
  // 速い設定でも押し出しは排出口が右下を向く範囲に収める。
  MouthTime := Min(0.04, PushArcLimit / FCruiseSpeed);
  ReleaseLead := MouthTime + FBrakeTime;
  ReleaseTime := SpinTime - ReleaseLead;
  LandingAge := MouthTime + Motion.Flight[1].StartTime;
  ReboundAge := MouthTime + Motion.Flight[2].StartTime;
  RollingAge := MouthTime + Motion.RollStart;
  SettledAge := RollingAge + Motion.RollDuration;
  CycleTime := Max(SpinTime, ReleaseTime + SettledAge) + PauseSeconds;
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
  if Abs(Age) < 1E-9 then Age := 0
  else if Abs(Age - MouthTime) < 1E-9 then Age := MouthTime;
  Result := True;
end;

function TGaraponTimeline.SpinGain(Elapsed: Double): Double;
begin
  if (Elapsed <= 0) or (Elapsed >= SpinTime) then Exit(0);
  Result := Min(1.0, Min(Elapsed / FRampIn, (SpinTime - Elapsed) / FBrakeTime));
end;

function TGaraponTimeline.AngleAt(Elapsed: Double): Double;
var
  T, Remaining: Double;
begin
  T := EnsureRange(Elapsed, 0.0, SpinTime);
  Remaining := SpinTime - T;
  if T < FRampIn then
    Result := DRUM_IDLE_ANGLE + FCruiseSpeed * Sqr(T) / (2 * FRampIn)
  else if Remaining < FBrakeTime then
    // 玉が完全に離れた瞬間から速度を下げる。角速度は境界で連続する。
    Result := FStopAngle - BRAKE_ARC * Sqr(Remaining / FBrakeTime)
  else
    Result := DRUM_IDLE_ANGLE + FCruiseSpeed * (T - FRampIn / 2);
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

function TGaraponTimeline.ContactAge(Slot: Integer): Double;
var
  RestGap, B, Compressed, ContactX: Double;
begin
  // 列の Slot 番目が動き始める押し込み量を求め、転がりの式を逆算する。
  RestGap := Slot * BALL_GAP;
  B := BALL_DIAMETER + RestGap;
  Compressed := (2 * RestGap) / (B + Sqrt(Sqr(B) + 4 * BALL_GAP * RestGap));
  ContactX := CONTACT_X + Compressed * BALL_DIAMETER;
  Result := SettledAge - Motion.RollDuration * Sqrt((TRAY_BALL_X - ContactX) /
    (TRAY_BALL_X - Motion.RollX));
end;

procedure PlaceAtOutlet(var Ball: TGaraponBall; Progress, Angle: Double);
var
  Sine, Cosine, Inset: Double;
begin
  Inset := (BALL_RADIUS + 1) * EXIT_NORMAL_COMPONENT;
  Ball.X := Linear(EXIT_X - Inset, LAUNCH_X, Progress);
  Ball.Y := Linear(EXIT_Y - Inset, LAUNCH_Y, Progress);
  SinCos(Angle, Sine, Cosine);
  RotateDrumPoint(Ball.X, Ball.Y, Sine, Cosine);
end;

procedure MoveIncoming(const Timeline: TGaraponTimeline; var Ball: TGaraponBall;
  Age, Angle: Double);
var
  T: Double;
  Phase: Integer;
  Flight: TBallFlight;
begin
  if Age < Timeline.MouthTime then
  begin
    PlaceAtOutlet(Ball, Age / Timeline.MouthTime, Angle);
    Exit;
  end;
  if Age >= Timeline.RollingAge then
  begin
    T := (Age - Timeline.RollingAge) / Motion.RollDuration;
    Ball.X := Linear(Motion.RollX, TRAY_BALL_X, T * (2 - T));
    Ball.Y := TRAY_BALL_Y;
    Exit;
  end;
  T := Age - Timeline.MouthTime;
  Phase := High(Motion.Flight);
  while (Phase > 0) and (T < Motion.Flight[Phase].StartTime) do Dec(Phase);
  Flight := Motion.Flight[Phase];
  T := T - Flight.StartTime;
  Ball.X := Flight.X + Flight.VX * T;
  Ball.Y := Min(TRAY_BALL_Y, Flight.Y + (Flight.VY + 0.5 * GRAVITY * T) * T);
end;

function EvaluateFrame(const Timeline: TGaraponTimeline; Seconds: Double): TGaraponFrame;
var
  DrawIndex, Completed, I: Integer;
  Age, Push, Compression: Double;
begin
  Result := Default(TGaraponFrame);
  Result.Angle := DRUM_IDLE_ANGLE;
  Result.ActiveDraw := Timeline.Locate(Seconds, DrawIndex, Age);
  Result.DrawIndex := DrawIndex;
  Result.Age := Age;
  Result.SinceLanding := Age - Timeline.LandingAge;
  if Result.ActiveDraw then
  begin
    if Age < Timeline.ReleaseLead - 1E-9 then
      Result.Angle := Timeline.AngleAt(Age + Timeline.ReleaseTime);
    if (Age >= 0) and (Age < Timeline.SettledAge) then
    begin
      Result.Flying := True;
      Result.AtMouth := Age < Timeline.MouthTime;
      Result.Incoming.Grade := Timeline.Grades[DrawIndex];
      MoveIncoming(Timeline, Result.Incoming, Age, Result.Angle);
    end
    else if Age >= Timeline.SettledAge then Inc(DrawIndex);
  end;
  Completed := Max(0, DrawIndex);
  Result.Count := Min(Completed, MAX_TRAY_BALLS);
  Push := 0;
  Compression := 0;
  if Result.Flying and (Age >= Timeline.LandingAge) then
  begin
    // 接地時に右端の最古球を外す。左から順に接触が伝わり、古い玉が右に残る。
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

initialization
  Motion := BuildBallMotion;

end.
