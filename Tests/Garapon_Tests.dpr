program Garapon_Tests;

{$APPTYPE CONSOLE}
{$POINTERMATH ON}

uses
  System.SysUtils, System.Math, System.Diagnostics, Winapi.Windows,
  Vcl.Imaging.pngimage,
  AviUtl2FilterTypes in '..\Source\Lib\AviUtl2FilterTypes.pas',
  Garapon_Timeline in '..\Source\Common\Garapon_Timeline.pas',
  Garapon_Camera in '..\Source\Common\Garapon_Camera.pas';

type
  TInitialize = function(Version: Cardinal): Byte; cdecl;
  TRequiredVersion = function: Cardinal; cdecl;
  TUninitialize = procedure; cdecl;
  TGetTable = function: PFILTER_PLUGIN_TABLE; cdecl;
  TPixels = TArray<TPIXEL_RGBA>;
  TChannels = array[0..1] of TArray<Single>;
  PItem = ^TItem;
  TItem = record Kind, Name: PWideChar end;
  PItemList = ^TItemList;
  TItemList = array[0..99] of Pointer;
  PEffectList = ^TEffectList;
  TEffectList = array[0..Ord(High(TGaraponViewMode)) + 1] of TFILTER_ITEM_SELECT_ITEM;

var
  Table: PFILTER_PLUGIN_TABLE;
  Obj: TOBJECT_INFO;
  Video: TFILTER_PROC_VIDEO;
  Frame: TPixels;
  W, H: Integer;
  CapturedAudio: TChannels;

procedure Check(Condition: Boolean; const Failure: string);
begin
  if not Condition then raise Exception.Create(Failure);
end;

procedure SetImage(Buffer: PPIXEL_RGBA; Width, Height: Integer); cdecl;
begin
  W := Width;
  H := Height;
  SetLength(Frame, W * H);
  Move(Buffer^, Frame[0], Length(Frame) * SizeOf(TPIXEL_RGBA));
end;

function Render(Seconds: Double; ExpectedWidth: Integer = 1920; ExpectedHeight: Integer = 1080): TPixels;
begin
  Obj.Time := Seconds;
  Check(Table^.Func_Proc_Video(@Video) = 1, Format('Video callback failed at %.4f s', [Seconds]));
  Check((W = ExpectedWidth) and (H = ExpectedHeight),
    Format('Wrong object image size: %dx%d instead of %dx%d', [W, H, ExpectedWidth, ExpectedHeight]));
  Result := Copy(Frame);
end;

function SameFrame(const A, B: TPixels): Boolean;
begin
  Result := (Length(A) = Length(B)) and CompareMem(@A[0], @B[0], Length(A) * SizeOf(TPIXEL_RGBA));
end;

function Item(const Name, Kind: string): Pointer;
var
  I: Integer;
begin
  I := 0;
  while (I <= High(TItemList)) and (PItemList(Table^.Items)^[I] <> nil) do
  begin
    Result := PItemList(Table^.Items)^[I];
    if PItem(Result)^.Name = Name then
    begin
      Check(PItem(Result)^.Kind = Kind, 'Wrong item kind for ' + Name);
      Exit;
    end;
    Inc(I);
  end;
  raise Exception.Create('Missing item ' + Name);
end;

procedure SavePNG(const Pixels: TPixels; const FileName: string);
var
  PNG: TPngImage;
  Row: PByte;
  X, Y: Integer;
  Pixel: TPIXEL_RGBA;
begin
  PNG := TPngImage.CreateBlank(COLOR_RGBALPHA, 8, W, H);
  try
    for Y := 0 to H - 1 do
    begin
      Row := PNG.Scanline[Y];
      for X := 0 to W - 1 do
      begin
        Pixel := Pixels[Y * W + X];
        Row[3 * X] := Pixel.B;
        Row[3 * X + 1] := Pixel.G;
        Row[3 * X + 2] := Pixel.R;
        PNG.AlphaScanline[Y]^[X] := Pixel.A;
      end;
    end;
    PNG.SaveToFile(FileName);
  finally
    PNG.Free;
  end;
end;

function SceneIndex(X, Y: Double): Integer;
begin
  Result := Floor((Y - GARAPON_TOP) * H / GARAPON_HEIGHT) * W +
    Floor((X - GARAPON_LEFT) * W / GARAPON_WIDTH);
end;

function BallLumaSpan(const Pixels: TPixels; Slot: Integer): Integer;
var
  X, Y, CX, CY, Luma, Lowest, Highest: Integer;
  Pixel: TPIXEL_RGBA;
begin
  CX := Round(TRAY_BALL_X + Slot * BALL_PITCH);
  CY := Round(TRAY_BALL_Y + GARAPON_SCENE_Y_OFFSET);
  Lowest := 255;
  Highest := 0;
  // 静止球の内側を採り、輪郭のアンチエイリアスと受け皿の縁を除外する。
  for Y := CY - 5 to CY + 5 do
    for X := CX - 5 to CX + 5 do
    begin
      if Sqr(X - CX) + Sqr(Y - CY) > 25 then Continue;
      Pixel := Pixels[SceneIndex(X, Y)];
      Luma := (54 * Pixel.R + 183 * Pixel.G + 19 * Pixel.B) shr 8;
      Lowest := Min(Lowest, Luma);
      Highest := Max(Highest, Luma);
    end;
  Result := Highest - Lowest;
end;

procedure TestReleaseSpeed(const Timeline: TGaraponTimeline);
var
  I: Integer;
  Release, Departure, Step, Previous, Angle, Advance, Cruise: Double;
begin
  Release := Timeline.StartWait + Timeline.ReleaseTime;
  Departure := Release + Timeline.MouthTime;
  Step := Timeline.MouthTime / 8;
  Cruise := EvaluateFrame(Timeline, Release - Step).Angle -
    EvaluateFrame(Timeline, Release - 2 * Step).Angle;
  Check(Cruise > 0, 'Drum is stationary before release');
  Previous := EvaluateFrame(Timeline, Release).Angle;
  for I := 1 to 8 do
  begin
    Angle := EvaluateFrame(Timeline, Release + I * Step).Angle;
    Check(Abs((Angle - Previous) - Cruise) < 1E-8, 'Drum changed speed before the ball cleared the outlet');
    Previous := Angle;
  end;
  Advance := Cruise;
  for I := 1 to 8 do
  begin
    Angle := EvaluateFrame(Timeline, Departure + I * Step).Angle;
    Check((Angle > Previous) and (Angle - Previous < Advance),
      'Drum did not start decelerating immediately after the ball cleared the outlet');
    Advance := Angle - Previous;
    Previous := Angle;
  end;
end;

procedure TestBallMotion;
var
  Timeline: TGaraponTimeline;
  A, B, C: TGaraponBall;
  State: TGaraponFrame;
  FlightSpan, RollSpan: Double;

  function BallAt(Age: Double): TGaraponBall;
  begin
    Result := EvaluateFrame(Timeline, Timeline.ReleaseTime + Age).Incoming;
  end;

begin
  Timeline.StartWait := 0;
  Timeline.SetTiming(1, 0, 3);
  Timeline.Grades := ParseGrades('5', 5);
  FlightSpan := Timeline.LandingAge - Timeline.MouthTime;
  A := BallAt(Timeline.MouthTime + FlightSpan * 0.25);
  B := BallAt(Timeline.MouthTime + FlightSpan * 0.50);
  C := BallAt(Timeline.MouthTime + FlightSpan * 0.75);
  Check((B.X > A.X) and (Abs(C.X - 2 * B.X + A.X) < 1E-7), 'Flight did not preserve rightward velocity');
  Check((B.Y > A.Y) and (C.Y - B.Y > B.Y - A.Y), 'Gravity did not accelerate the fall');
  A := BallAt(Timeline.LandingAge);
  B := BallAt((Timeline.LandingAge + Timeline.ReboundAge) / 2);
  C := BallAt((Timeline.ReboundAge + Timeline.RollingAge) / 2);
  Check((Abs(A.Y - TRAY_BALL_Y) < 1E-7) and (B.X > A.X) and (B.Y < A.Y - 4),
    'Ball did not bounce forward from the tray');
  Check((C.X > B.X) and (C.Y > B.Y) and (C.Y < TRAY_BALL_Y), 'Second bounce did not lose energy');

  RollSpan := Timeline.SettledAge - Timeline.RollingAge;
  A := BallAt(Timeline.RollingAge + RollSpan * 0.25);
  B := BallAt(Timeline.RollingAge + RollSpan * 0.50);
  C := BallAt(Timeline.RollingAge + RollSpan * 0.75);
  Check((A.Y = TRAY_BALL_Y) and (B.Y = A.Y) and (C.Y = B.Y) and
    (C.X > B.X) and (B.X - A.X > C.X - B.X), 'Rolling resistance did not slow the ball on the tray');
  State := EvaluateFrame(Timeline, Timeline.ReleaseTime + Timeline.SettledAge + 0.01);
  Check((not State.Flying) and (State.Count = 1) and (State.Tray[0].X = TRAY_BALL_X),
    'Ball did not stop at the end of the roll');
end;

procedure TestTimeline;
var
  Timeline: TGaraponTimeline;
  State, FinalState: TGaraponFrame;
  I, J, DrawIndex, DetachedFrames: Integer;
  Age, Time, PreviousAngle, FirstRelease, NextSpin, Sine, Cosine, MouthX, MouthY: Double;
begin
  Timeline.GradeCount := 10;
  Timeline.Grades := ParseGrades('1,2,3,4,5,6,7,8,9,10,2,3', 10);
  Timeline.StartWait := 1;
  Timeline.SetTiming(1, 0, 3);
  FirstRelease := Timeline.StartWait + Timeline.ReleaseTime;
  NextSpin := Timeline.StartWait + Timeline.CycleTime;
  TestReleaseSpeed(Timeline);
  State := EvaluateFrame(Timeline, 0);
  SinCos(State.Angle, Sine, Cosine);
  MouthX := EXIT_X;
  MouthY := EXIT_Y;
  RotateDrumPoint(MouthX, MouthY, Sine, Cosine);
  Check(MouthX < DRUM_X - 100, 'Outlet did not point left while waiting');
  Check(MouthY > DRUM_Y + 100, 'Outlet did not point down while waiting');
  PreviousAngle := -1;
  for I := 0 to 299 do
  begin
    State := EvaluateFrame(Timeline, 1 + I / 100);
    Check(State.Angle > PreviousAngle, 'Spin is not clockwise and increasing');
    PreviousAngle := State.Angle;
  end;
  Check(Abs(PreviousAngle - (DRUM_IDLE_ANGLE + 6 * Pi)) < 0.01, 'Spin did not complete three revolutions');
  Check(Abs(FirstRelease - 3.44253) < 1E-5, 'Unexpected default release timing');
  Check(not EvaluateFrame(Timeline, FirstRelease - 0.001).Flying, 'Ball appeared before release');
  State := EvaluateFrame(Timeline, FirstRelease + Timeline.MouthTime * 0.25);
  Check(State.Flying and State.AtMouth and (State.Angle > 0), 'Ball did not release before the drum stopped');
  SinCos(-State.Angle, Sine, Cosine);
  RotateDrumPoint(State.Incoming.X, State.Incoming.Y, Sine, Cosine);
  MouthX := State.Incoming.X - EXIT_X;
  MouthY := State.Incoming.Y - EXIT_Y;
  Check((Abs((MouthX + MouthY) * EXIT_NORMAL_COMPONENT - EXIT_RIM_DEPTH) < BALL_RADIUS / 2) and
    (Abs((MouthY - MouthX) * EXIT_NORMAL_COMPONENT) < BALL_RADIUS),
    'Ball did not pass through the rotating outlet');
  State := EvaluateFrame(Timeline, FirstRelease + Timeline.MouthTime);
  Check(State.Flying and not State.AtMouth and (Abs(State.Angle - (DRUM_RELEASE_ANGLE + 6 * Pi)) < 1E-8),
    'Ball did not clear the right-facing outlet at braking onset');
  DetachedFrames := 0;
  for I := 105 to 119 do
  begin
    State := EvaluateFrame(Timeline, I / 30);
    if not (State.Flying and not State.AtMouth and (State.Angle > 0) and
      (State.Angle < DRUM_IDLE_ANGLE + 6 * Pi - Pi / 120)) then Continue;
    SinCos(State.Angle, Sine, Cosine);
    MouthX := EXIT_X + EXIT_RIM_DEPTH * EXIT_NORMAL_COMPONENT;
    MouthY := EXIT_Y + EXIT_RIM_DEPTH * EXIT_NORMAL_COMPONENT;
    RotateDrumPoint(MouthX, MouthY, Sine, Cosine);
    Check(Hypot(State.Incoming.X - MouthX, State.Incoming.Y - MouthY) > BALL_RADIUS + 13,
      'Airborne ball still intersects the outlet');
    Inc(DetachedFrames);
  end;
  Check(DetachedFrames >= 3, 'Too few 30 fps frames show a separated ball and visible rotation');
  State := EvaluateFrame(Timeline, 4);
  Check(State.Angle = DRUM_IDLE_ANGLE, 'Drum did not stop at the initial angle');
  Check(Timeline.Locate(NextSpin, DrawIndex, Age) and (DrawIndex = 1) and
    (Abs(Age + Timeline.ReleaseTime) < 1E-8), 'Start wait was repeated');
  Check(EvaluateFrame(Timeline, NextSpin).Angle = DRUM_IDLE_ANGLE, 'Next draw did not start at rest');
  for I := 0 to Ceil(Timeline.SettledAge * 1000) do
  begin
    Time := I / 1000;
    State := EvaluateFrame(Timeline, FirstRelease + 10 * Timeline.CycleTime + Time);
    if Time < Timeline.LandingAge - 0.00001 then Check(State.Count = 10, 'Tray lost a ball before contact')
    else if Time > Timeline.LandingAge + 0.00001 then
    begin
      Check(State.Count + Ord(State.Flying) = 10, 'Tray exceeded retention limit');
      Check((not State.Flying) or (State.Tray[0].X - State.Incoming.X >= 2 * BALL_RADIUS - 1E-7),
        'Incoming ball intersects the row');
    end;
    for J := 1 to State.Count - 1 do
      Check(State.Tray[J].X - State.Tray[J - 1].X >= 2 * BALL_RADIUS - 1E-7, 'Balls overlap');
    Check(State.Tray[State.Count - 1].X + BALL_RADIUS < 734, 'Ball escaped the tray');
  end;
  for I := 0 to MAX_TRAY_BALLS - 2 do
  begin
    Time := FirstRelease + 10 * Timeline.CycleTime + Timeline.ContactAge(I);
    State := EvaluateFrame(Timeline, Time - 0.001);
    Check(State.Tray[I].X = TRAY_BALL_X + I * BALL_PITCH, 'Ball moved before contact');
    State := EvaluateFrame(Timeline, Time + 0.001);
    Check(State.Tray[I].X > TRAY_BALL_X + I * BALL_PITCH, 'Ball did not move on contact');
  end;
  FinalState := EvaluateFrame(Timeline, 1000);
  Check((FinalState.Count = 10) and (FinalState.Tray[0].Grade = 3) and
    (FinalState.Tray[9].Grade = 3) and (FinalState.Tray[8].Grade = 4), 'FIFO order is incorrect');
  for I := 1 to FinalState.Count - 1 do
    Check(FinalState.Tray[I].X > FinalState.Tray[I - 1].X, 'Older balls were not placed to the right');
  Check(not EvaluateFrame(Timeline, Infinity).Flying, 'Non-finite time released a ball');
  Timeline.SetTiming(0.01, 0, 1);
  TestReleaseSpeed(Timeline);
  State := EvaluateFrame(Timeline, Timeline.StartWait + Timeline.ReleaseTime);
  Check(State.Flying and (State.Angle >= 2 * Pi - Pi / 10 - 1E-8) and (State.Angle < 2 * Pi),
    'Fast release did not align with the tray');
  State := EvaluateFrame(Timeline, Timeline.StartWait + Timeline.ReleaseTime +
    (Timeline.MouthTime + Timeline.ReleaseLead) / 2);
  Check(State.Flying and not State.AtMouth and (State.Angle > 2 * Pi), 'Fast release stayed attached until stop');
  Timeline.SetTiming(60, 2, 1);
  State := EvaluateFrame(Timeline, Timeline.StartWait + Timeline.ReleaseTime + Timeline.SettledAge + 1);
  Check((State.Count = 1) and (not State.Flying) and (State.Angle <> DRUM_IDLE_ANGLE),
    'Settled ball was not shown through a longer stop');
  Check(Abs(Timeline.CycleTime - 62) < 1E-8, 'Next draw did not wait for the previous spin to stop');
  Writeln('Timeline: left-down rest, right-down release at constant speed, braking and FIFO capacity OK.');
end;

procedure TestCamera;
var
  Timeline: TGaraponTimeline;
  Mode: TGaraponViewMode;
  Release, StopTime, NextSpin, LastRelease: Double;
  Before, After: TGaraponCamera;

  function Shot(Seconds: Double; ViewMode: TGaraponViewMode): TGaraponCamera;
  begin
    Result := EvaluateCamera(Timeline, EvaluateFrame(Timeline, Seconds), ViewMode);
  end;

begin
  Timeline.StartWait := 1;
  Timeline.SetTiming(1, 0, 3);
  Timeline.Grades := ParseGrades('5,1', 5);
  Release := Timeline.StartWait + Timeline.ReleaseTime;
  NextSpin := Timeline.StartWait + Timeline.CycleTime;
  Before := Shot(Release - 0.15, gvmTrayZoom);
  Check((Before.Step > 1 / 2.1) and (Before.Step < 1), 'Close-up did not ease in');
  Check(Shot(Release, gvmTrayZoom).Step < 0.64, 'Release was not shown close up');
  Check(Abs(Shot(Release + 0.16, gvmTrayZoom).Step - 1 / 2.1) < 1E-8, 'Flight was not shown close up');
  Check(Shot(NextSpin - 0.001, gvmTrayZoom).Step > 0.99, 'Close-up did not ease out with zero delay');

  Before := Shot(Release + 0.06, gvmFollowBall);
  After := Shot(Release + 0.26, gvmFollowBall);
  Check((After.CenterX > Before.CenterX) and (After.CenterY > Before.CenterY), 'Camera did not follow the ball');
  Check(Shot(Release + Timeline.LandingAge + 0.27, gvmFollowBall).CenterX = 585,
    'Follow shot did not reveal the tray');

  Before := Shot(Release - 0.001, gvmDrumThenTray);
  After := Shot(Release, gvmDrumThenTray);
  Check((Before.CenterX < DRUM_X + 20) and (After.CenterX = 585), 'Drum shot did not cut to tray on release');

  for Mode := gvmTrayZoom to gvmDrumThenTray do
  begin
    Check(Shot(0.99, Mode).IsWide and Shot(NextSpin, Mode).IsWide, 'Camera did not start wide');
    Check(Shot(1000, Mode).CenterX = 585, 'Final result did not stay close');
  end;

  LastRelease := Release + Timeline.CycleTime;
  Check(Shot(Release + Timeline.LandingAge + 0.10, gvmFinalTray).IsWide and
    Shot(LastRelease - 0.43, gvmFinalTray).IsWide, 'Final-tray zoom started before the last draw approached release');
  Before := Shot(LastRelease - 0.30, gvmFinalTray);
  After := Shot(LastRelease - 0.05, gvmFinalTray);
  Check((Before.Step < 1) and (After.Step < Before.Step) and (After.CenterX > Before.CenterX),
    'Final-tray zoom did not ease in before release');
  Check(Shot(LastRelease + 0.13, gvmFinalTray).CenterX = 585, 'Final tray was not framed as the ball fell');
  Check(Shot(1000, gvmFinalTray).CenterX = 585, 'Final-tray zoom did not hold the result');
  StopTime := Release + Timeline.ReleaseLead;
  Check(Shot(Release, gvmObliqueTray).IsWide and
    Shot(StopTime - 0.001, gvmObliqueTray).IsWide and Shot(StopTime, gvmObliqueTray).Oblique,
    'Oblique cut did not wait until the drum stopped');
  Check(Shot(NextSpin - 0.001, gvmObliqueTray).Oblique and Shot(NextSpin, gvmObliqueTray).IsWide,
    'Oblique cut did not return to wide for the next spin');
  Check(Shot(1000, gvmObliqueTray).Oblique, 'Oblique shot did not hold the final result');
  Timeline.SetTiming(0.01, 0, 1);
  Release := Timeline.StartWait + Timeline.ReleaseTime;
  StopTime := Release + Timeline.ReleaseLead;
  Check(Shot(Timeline.StartWait, gvmObliqueTray).IsWide and Shot(Release, gvmObliqueTray).IsWide and
    Shot(StopTime, gvmObliqueTray).Oblique and EvaluateFrame(Timeline, StopTime).Flying,
    'A short spin did not cut while the ball was still in flight after the stop');
  Timeline.Grades := nil;
  for Mode := Low(TGaraponViewMode) to High(TGaraponViewMode) do
    Check(Shot(1000, Mode).IsWide, 'Empty results changed composition');
  Writeln('Camera: legacy zoom, ball tracking, drum-to-tray cut and final-tray zoom OK.');
end;

procedure SetSamples(Buffer: System.PSingle; Channel: Integer); cdecl;
begin
  Move(Buffer^, CapturedAudio[Channel][0], Length(CapturedAudio[Channel]) * SizeOf(Single));
end;

function RenderAudio(Start: Int64; Count, Rate: Integer; Channels: Integer = 2): TChannels;
var
  Scene: TSCENE_INFO;
  AudioObject: TOBJECT_INFO;
  Audio: TFILTER_PROC_AUDIO;
  I: Integer;
begin
  Scene := Default(TSCENE_INFO);
  Scene.SampleRate := Rate;
  AudioObject := Default(TOBJECT_INFO);
  AudioObject.SampleIndex := Start;
  AudioObject.SampleNum := Count;
  AudioObject.ChannelNum := Channels;
  Audio := Default(TFILTER_PROC_AUDIO);
  Audio.Scene := @Scene;
  Audio.Object_ := @AudioObject;
  Audio.SetSampleData := SetSamples;
  Audio.UserData := Video.UserData;
  for I := 0 to High(CapturedAudio) do SetLength(CapturedAudio[I], Count);
  Check(Table^.Func_Proc_Audio(@Audio) = 1, 'Audio callback failed');
  for I := 0 to High(Result) do Result[I] := Copy(CapturedAudio[I]);
end;

function Peak(const Samples: TArray<Single>): Single;
var
  Sample: Single;
begin
  Result := 0;
  for Sample in Samples do
  begin
    Check(not IsNan(Sample) and not IsInfinite(Sample), 'Non-finite audio sample');
    Result := Max(Result, Abs(Sample));
  end;
end;

procedure TestAudio(ExpectSilent: Boolean);
const
  Rate = 48000;
  Count = 4096;
var
  Original, Seeked, Other: TChannels;
  ResultsItem: PFILTER_ITEM_STRING;
  TurnTime, TurnCount: PFILTER_ITEM_TRACK;
  Start, LastSpin, LandingStart, Settled: Int64;
  I: Integer;
  SpinPeak: Single;
  Timing: TGaraponTimeline;
begin
  Timing.SetTiming(1, 2, 3);
  ResultsItem := Item('抽選結果', 'string');
  TurnTime := Item('1回転の時間', 'track');
  TurnCount := Item('回転数', 'track');
  LandingStart := Ceil((1 + Timing.ReleaseTime + Timing.LandingAge) * Rate);
  Start := Rate * 3 div 2;
  Original := RenderAudio(Start, Count, Rate);
  SpinPeak := Max(Peak(Original[0]), Peak(Original[1]));
  if ExpectSilent then
  begin
    Other := RenderAudio(LandingStart, Count, Rate);
    Check((SpinPeak = 0) and (Peak(Other[0]) = 0) and (Peak(Other[1]) = 0),
      'Unavailable WAV files did not fall back to silence');
    Writeln('Audio: unavailable WAV files fall back to silence.');
    Exit;
  end;

  Check((SpinPeak > 0.03) and (SpinPeak < 1), 'Rotation sound is absent or clipping');
  Check(not CompareMem(@Original[0][0], @Original[1][0], Count * SizeOf(Single)),
    'Rotation audio lost its stereo width');
  Other := RenderAudio(Rate - Count, Count, Rate);
  Check((Peak(Other[0]) = 0) and (Peak(Other[1]) = 0), 'Initial wait is not silent');
  Other := RenderAudio(Rate, 240, Rate);
  Check((Peak(Other[0]) < 0.04) and (Peak(Other[1]) < 0.04), 'Rotation did not fade in');
  Other := RenderAudio(LandingStart, Count, Rate);
  Check((Peak(Other[0]) < 1) and (Peak(Other[1]) < 1), 'Overlapping rotation and landing clipped');
  Other := RenderAudio(Round(4.5 * Rate), Count, Rate);
  Check((Peak(Other[0]) = 0) and (Peak(Other[1]) = 0), 'Wait after settling is not silent');
  LastSpin := Round((1 + Timing.CycleTime * 5 + 0.5) * Rate);
  Other := RenderAudio(LastSpin, Count, Rate);
  Check(Peak(Other[0]) > 0.03, 'Subsequent draws did not play the loop');
  Other := RenderAudio(LastSpin + 4 * Rate, Count, Rate);
  Check((Peak(Other[0]) = 0) and (Peak(Other[1]) = 0), 'Sound continued after the final draw');

  Seeked := RenderAudio(Start + 1024, Count - 1024, Rate);
  for I := 0 to 1 do
    Check(CompareMem(@Original[I][1024], @Seeked[I][0], (Count - 1024) * SizeOf(Single)),
      'Rotation audio changed after a backward seek or audio block split');
  Other := RenderAudio(Start, Count, Rate, 1);
  for I := 0 to Count - 1 do
    Check(Abs(Other[0][I] - 0.5 * (Original[0][I] + Original[1][I])) < 1E-7,
      'Mono output did not fold down both channels');
  TurnTime^.Value := 4;
  Other := RenderAudio(44100 * 10, Count, 44100);
  Check(Peak(Other[0]) > 0.03, 'Loop did not repeat or resample during a long rotation');
  Other := RenderAudio(13 * Rate - 480, 480, Rate);
  Check((Peak(Other[0]) < 0.04) and (Peak(Other[1]) < 0.04), 'Rotation did not fade out');
  Other := RenderAudio(13 * Rate, Count, Rate);
  Check((Peak(Other[0]) = 0) and (Peak(Other[1]) = 0), 'Rotation sound continued past the stop');

  // 最短回転では胴が止まってから接地するため、着地の音だけを取り出せる。
  TurnTime^.Value := 0.01;
  TurnCount^.Value := 1;
  Timing.SetTiming(0.01, 2, 1);
  LandingStart := Ceil((1 + Timing.ReleaseTime + Timing.LandingAge) * Rate);
  Settled := Ceil((1 + Timing.ReleaseTime + Timing.SettledAge) * Rate);
  Other := RenderAudio(LandingStart - Count, Count, Rate);
  Check((Peak(Other[0]) = 0) and (Peak(Other[1]) = 0), 'Landing audio played before contact');
  Original := RenderAudio(LandingStart, 1440, Rate);
  Check((Peak(Original[0]) > 0.03) and (Peak(Original[1]) > 0.03), 'Contact did not trigger the landing sound');
  Other := RenderAudio(LandingStart + Rate div 4, Count, Rate);
  // 高い反射音を抑えた後も、接地の0.25秒後に低い転がり音が残る。
  Check(Peak(Other[0]) > 0.01, 'Rolling audio stopped early');
  Other := RenderAudio(Settled, Count, Rate);
  Check((Peak(Other[0]) = 0) and (Peak(Other[1]) = 0), 'Landing audio continued after the ball stopped');
  Seeked := RenderAudio(LandingStart, 1440, Rate);
  for I := 0 to 1 do
    Check(CompareMem(@Original[I][0], @Seeked[I][0], Length(Original[I]) * SizeOf(Single)),
      'Landing audio changed after a backward seek');

  TurnTime^.Value := 1;
  TurnCount^.Value := 3;
  ResultsItem^.Value := 'invalid';
  Other := RenderAudio(Start, Count, Rate);
  Check((Peak(Other[0]) = 0) and (Peak(Other[1]) = 0), 'Empty results produced rotation audio');
  ResultsItem^.Value := '5,5,3,5,1,2';
  Writeln('Audio: stereo spin loop, single landing and roll, seek, mono, 44.1 kHz and empty results OK.');
end;

procedure TestVenue(const OutputDirectory: string);
var
  Background, Effect: PFILTER_ITEM_SELECT;
  Options: PEffectList;
  Transparent, Venue, CloseTray, CloseDrum: TPixels;
  Pixel: TPIXEL_RGBA;

  function HalfSizeSampleMatches(X, Y: Integer): Boolean;
  var
    Index: Integer;
    A, B, C, D, Actual: TPIXEL_RGBA;
  begin
    Index := SceneIndex(X, Y);
    A := Transparent[Index];
    B := Transparent[Index + 1];
    C := Transparent[Index + W];
    D := Transparent[Index + W + 1];
    Actual := Venue[SceneIndex(195 + X / 2, 232 + Y / 2)];
    Result := (A.A = 255) and (B.A = 255) and (C.A = 255) and (D.A = 255) and
      (Actual.R = ((A.R + B.R + 1) div 2 + (C.R + D.R + 1) div 2 + 1) div 2) and
      (Actual.G = ((A.G + B.G + 1) div 2 + (C.G + D.G + 1) div 2 + 1) div 2) and
      (Actual.B = ((A.B + B.B + 1) div 2 + (C.B + D.B + 1) div 2 + 1) div 2);
  end;

begin
  Background := Item('背景', 'select');
  Effect := Item('演出', 'select');
  Options := PEffectList(Background^.List);
  Check((Background^.Value = 0) and
    (Options^[0].Name = 'なし') and (Options^[0].Value = 0) and
    (Options^[1].Name = 'あり') and (Options^[1].Value = 1) and (Options^[2].Name = nil),
    'Unexpected background options');
  Transparent := Render(80);
  Background^.Value := 1;
  Venue := Render(80);
  for Pixel in Venue do Check(Pixel.A = 255, 'Background must fill the canvas');
  Check(HalfSizeSampleMatches(290, 230), 'The drum is not at the expected half-size position');
  Check(HalfSizeSampleMatches(532, 446), 'The balls were not scaled with the drum');
  Check(HalfSizeSampleMatches(590, 460), 'The tray was not scaled with the drum');
  Check((Venue[SceneIndex(85, 486)].G > 150) and (Venue[SceneIndex(145, 486)].G < 120),
    'Table covering is missing the red and white stripes');
  Check((Venue[SceneIndex(144, 516)].G > 200) and (Venue[SceneIndex(147, 516)].G < 120),
    'The front prize label did not fill its enlarged card');
  Check(SameFrame(Venue, Render(80)) and not SameFrame(Venue, Render(2.5)),
    'Background did not preserve the animation');
  Background^.Value := -1;
  Check(SameFrame(Transparent, Render(80)), 'Unknown background value did not restore transparency');
  Background^.Value := 1;
  Check(SameFrame(Venue, Render(80)), 'Background changed after toggling');
  Effect^.Value := Ord(gvmTrayZoom);
  CloseTray := Render(80);
  Check(not SameFrame(CloseTray, Venue), 'The venue lost the tray zoom');
  Check(CloseTray[SceneIndex(120, 500)].G > 200, 'The tray close-up clipped the lower part of the prize labels');
  Effect^.Value := Ord(gvmDrumThenTray);
  CloseDrum := Render(2.5);
  Check(SameFrame(CloseTray, Render(80)) and not SameFrame(CloseDrum, Render(2.5 + 0.1)),
    'The venue lost the camera cut or rotation');
  Effect^.Value := Ord(gvmWide);
  Background^.Value := 0;
  Check(SameFrame(Transparent, Render(80)), 'Disabling the background did not restore transparency');
  if OutputDirectory <> '' then
  begin
    SavePNG(Venue, IncludeTrailingPathDelimiter(OutputDirectory) + '18_venue.png');
    SavePNG(CloseTray, IncludeTrailingPathDelimiter(OutputDirectory) + '19_venue_tray_zoom.png');
    SavePNG(CloseDrum, IncludeTrailingPathDelimiter(OutputDirectory) + '20_venue_drum_zoom.png');
  end;
  Writeln('Venue: half-size assembly, camera, background selection, animation and transparency restored OK.');
end;

procedure TestObliqueCut(const OutputDirectory: string; ReleaseTime, StopTime: Double);
const
  AudioRate = 48000;
var
  Effect, Background: PFILTER_ITEM_SELECT;
  Results: PFILTER_ITEM_STRING;
  OriginalResults: PWideChar;
  WideFlight, WideBraking, AtStop, AfterStop, VenueBefore, WithVenue, FinalVenue: TPixels;
  Pixel: TPIXEL_RGBA;
  Mode: TGaraponViewMode;
  AudioStart: Int64;
  WideAudio, ShotAudio: TChannels;
  Y, Index, Channel: Integer;
begin
  Effect := Item('演出', 'select');
  Background := Item('背景', 'select');
  Results := Item('抽選結果', 'string');
  OriginalResults := Results^.Value;
  Results^.Value := '1,2,3,5';
  AudioStart := Floor((ReleaseTime - 0.20) * AudioRate);
  WideAudio := RenderAudio(AudioStart, AudioRate, AudioRate);
  for Mode := Succ(gvmWide) to High(TGaraponViewMode) do
  begin
    Effect^.Value := Ord(Mode);
    ShotAudio := RenderAudio(AudioStart, AudioRate, AudioRate);
    for Channel := 0 to 1 do
      Check(CompareMem(@WideAudio[Channel][0], @ShotAudio[Channel][0], AudioRate * SizeOf(Single)),
        'Audio timing changed with the camera mode');
  end;

  Effect^.Value := Ord(gvmWide);
  WideFlight := Render(ReleaseTime + 0.16);
  WideBraking := Render(StopTime - 0.001);
  Effect^.Value := Ord(gvmObliqueTray);
  Check(SameFrame(WideFlight, Render(ReleaseTime + 0.16)) and
    SameFrame(WideBraking, Render(StopTime - 0.001)), 'Oblique mode changed the shot before the stop');
  AtStop := Render(StopTime);
  AfterStop := Render(StopTime + 0.45);
  Check(not SameFrame(AtStop, WideBraking) and not SameFrame(AtStop, AfterStop),
    'The cut or the ball motion after the stop was missing');
  for Y := 20 to 310 do
  begin
    Index := SceneIndex(40, Y);
    Check(CompareMem(@AtStop[Index], @AfterStop[Index], 250 * GARAPON_BASE_DENSITY * SizeOf(TPIXEL_RGBA)),
      'The drum moved in the oblique shot');
  end;
  Check(SameFrame(AtStop, Render(StopTime)) and (AtStop[0].A = 0),
    'Oblique shot did not restore on seek or lost transparency');
  Check(AtStop[SceneIndex(361, 397)].A = 0, 'The tray still shares the drum base');

  Background^.Value := 1;
  VenueBefore := Render(StopTime - 0.001);
  WithVenue := Render(StopTime);
  FinalVenue := Render(80);
  Check(SameFrame(FinalVenue, Render(1000)) and not SameFrame(WithVenue, FinalVenue),
    'Oblique shot did not hold the final tray');
  for Pixel in WithVenue do Check(Pixel.A = 255, 'Oblique venue must fill the screen');
  Check(WithVenue[SceneIndex(600, 300)].G < 150,
    'The countertop edge is outside the expected range behind the tray');
  Check((WithVenue[SceneIndex(736, 360)].G > 205) and (WithVenue[SceneIndex(749, 360)].G < 135) and
    (WithVenue[SceneIndex(695, 430)].G > 205) and (WithVenue[SceneIndex(709, 430)].G < 135),
    'The top stripes did not lean to the right in the oblique shot');
  if OutputDirectory <> '' then
  begin
    SavePNG(AtStop, IncludeTrailingPathDelimiter(OutputDirectory) + '21_oblique_stop.png');
    SavePNG(WithVenue, IncludeTrailingPathDelimiter(OutputDirectory) + '22_oblique_venue.png');
    SavePNG(FinalVenue, IncludeTrailingPathDelimiter(OutputDirectory) + '23_oblique_final.png');
    SavePNG(VenueBefore, IncludeTrailingPathDelimiter(OutputDirectory) + '24_oblique_before_stop.png');
  end;
  Background^.Value := 0;
  Effect^.Value := Ord(gvmWide);
  Results^.Value := OriginalResults;
  Writeln('Oblique cut: drum stop, common audio timing, release, settling, seek and final hold OK.');
end;

procedure TestOutputScale(const OutputDirectory: string; StopTime: Double);
var
  Scale: PFILTER_ITEM_TRACK;
  Effect, Background: PFILTER_ITEM_SELECT;
  Wide, Enlarged, Other: TPixels;
  SoftEdges, EnlargedEdges: Integer;

  function SoftSilhouettePixels(const Pixels: TPixels): Integer;
  var
    I: Integer;
  begin
    Result := 0;
    for I := 0 to SceneIndex(GARAPON_LEFT, 150) - 1 do
      if (Pixels[I].A > 0) and (Pixels[I].A < 255) then Inc(Result);
  end;

begin
  Scale := Item('描画拡大率 (%)', 'track');
  Effect := Item('演出', 'select');
  Background := Item('背景', 'select');
  Check((Scale^.Value = 100) and (Scale^.S = 25) and (Scale^.E = 400) and
    (Scale^.Step = 1), 'Wrong output scale setting');
  Wide := Render(0);
  SoftEdges := SoftSilhouettePixels(Wide);
  Scale^.Value := 200;
  Enlarged := Render(0, 3840, 2160);
  EnlargedEdges := SoftSilhouettePixels(Enlarged);
  // 輪郭の長さは約2倍。元画素を引き伸ばすと半透明の縁も厚くなる。
  Check((EnlargedEdges > SoftEdges) and (EnlargedEdges < SoftEdges * 3),
    Format('Enlargement did not preserve a narrow antialiased edge (%d to %d pixels)',
      [SoftEdges, EnlargedEdges]));
  Check((Enlarged[0].A = 0) and (Enlarged[SceneIndex(DRUM_X, DRUM_Y + GARAPON_SCENE_Y_OFFSET)].A = 255),
    'Enlargement changed the transparent canvas or drum position');
  if OutputDirectory <> '' then
    SavePNG(Enlarged, IncludeTrailingPathDelimiter(OutputDirectory) + '25_waiting_200pct.png');

  Effect^.Value := Ord(gvmTrayZoom);
  Background^.Value := 1;
  Other := Render(80, 3840, 2160);
  Check((Other[0].A = 255) and (Other[SceneIndex(120, 500)].G > 200),
    'The scaled tray close-up lost the background or the prize labels');
  if OutputDirectory <> '' then
    SavePNG(Other, IncludeTrailingPathDelimiter(OutputDirectory) + '26_venue_tray_zoom_200pct.png');
  Effect^.Value := Ord(gvmObliqueTray);
  Other := Render(StopTime, 3840, 2160);
  Check((Other[0].A = 255) and not SameFrame(Other, Render(StopTime + 0.45, 3840, 2160)),
    'The scaled oblique shot lost the background or the ball motion');
  Check(SameFrame(Other, Render(StopTime, 3840, 2160)), 'Scaled oblique shot changed on seek');
  if OutputDirectory <> '' then
    SavePNG(Other, IncludeTrailingPathDelimiter(OutputDirectory) + '27_oblique_venue_200pct.png');
  Background^.Value := 0;
  Effect^.Value := Ord(gvmWide);
  Check(SameFrame(Enlarged, Render(0, 3840, 2160)), 'Changing view altered the cached output');

  Scale^.Value := 150;
  Other := Render(0, 2880, 1620);
  Check((Other[0].A = 0) and (Other[SceneIndex(DRUM_X, DRUM_Y + GARAPON_SCENE_Y_OFFSET)].A = 255), 'Fractional scale lost coverage');
  Scale^.Value := 25;
  Other := Render(0, 480, 270);
  Check((Other[0].A = 0) and (Other[SceneIndex(DRUM_X, DRUM_Y + GARAPON_SCENE_Y_OFFSET)].A = 255), 'Reduced scale lost coverage');
  Scale^.Value := 500;
  Other := Render(0, 7680, 4320);
  Check((Other[0].A = 0) and (Other[SceneIndex(DRUM_X, DRUM_Y + GARAPON_SCENE_Y_OFFSET)].A = 255), 'Maximum scale lost coverage');
  Scale^.Value := NaN;
  Check(SameFrame(Wide, Render(0)), 'Invalid scale did not restore the default');
  Scale^.Value := 100;
  Writeln(Format('Output scale: 25-400%% size, alpha, seek and native silhouette (%d to %d pixels) OK.',
    [SoftEdges, EnlargedEdges]));
end;

procedure TestPlugin(const OutputDirectory: string; ExpectSilent: Boolean);
const
  DefaultResults = '5,5,3,5,1,2';
  TestResults = '1,2,3,4,5,6,7,8,9,10,2,3';
  MenuOrder: array[0..Ord(High(TGaraponViewMode))] of TGaraponViewMode =
    (gvmWide, gvmTrayZoom, gvmFinalTray, gvmFollowBall, gvmDrumThenTray, gvmObliqueTray);
var
  ResultsItem: PFILTER_ITEM_STRING;
  GradeCount, TurnTime, TurnCount: PFILTER_ITEM_TRACK;
  Body, Handle: PFILTER_ITEM_COLOR;
  Effect: PFILTER_ITEM_SELECT;
  Start, Turning, Falling, FinalFrame, Mixed, Clean: TPixels;
  CloseMouth, CloseFalling, CloseFinal, AirborneWide, StoppedWide: TPixels;
  FollowShot, DrumShot, TrayShot, FinalTrayShot, EarlyWide, BeforeFinalZoom, FinalWide: TPixels;
  GoldGlint, SilverGlint, WhiteBall, GoldPreview, SilverPreview, MetalLineup: TPixels;
  ColorBefore: Byte;
  I: Integer;
  Timing: TGaraponTimeline;
  FirstRelease, LastRelease, AtOutletTime, FinalZoomTime, GlintTime: Double;
  MouthX, MouthY, Sine, Cosine: Double;
  Clock: TStopwatch;
begin
  Timing.SetTiming(1, 2, 3);
  FirstRelease := 1 + Timing.ReleaseTime;
  AtOutletTime := FirstRelease + Timing.MouthTime * 0.32;
  Check((Table^.Name = '福引き演出') and (Table^.Label_ = 'SYNC'), 'Registration name is incorrect');
  Check(Table^.Flag = FILTER_FLAG_INPUT or FILTER_FLAG_VIDEO or FILTER_FLAG_AUDIO or FILTER_FLAG_USERDATA,
    'Registration is not an audio and video media object');
  Check(Assigned(Table^.Func_Proc_Audio), 'Audio callback is missing');
  I := 0;
  while PItemList(Table^.Items)^[I] <> nil do
  begin
    with PItem(PItemList(Table^.Items)^[I])^ do
      Check((Name <> '効果音') and (Name <> '音量'), 'Audio setting is still registered');
    Inc(I);
  end;
  ResultsItem := Item('抽選結果', 'string');
  GradeCount := Item('等級数', 'track');
  Body := Item('抽選器本体', 'color');
  Handle := Item('ハンドル', 'color');
  Effect := Item('演出', 'select');
  Check((ResultsItem^.Value = DefaultResults) and (GradeCount^.Value = 5),
    'Incorrect default settings');
  Check((GradeCount^.S = 5) and (GradeCount^.E = 10), 'Invalid setting bounds');
  Check(PFILTER_ITEM_TRACK(Item('開始待ち時間', 'track'))^.Value = 1, 'Wrong initial wait');
  TurnTime := Item('1回転の時間', 'track');
  TurnCount := Item('回転数', 'track');
  Check((TurnTime^.Value = 1) and (TurnTime^.Step = 0.01), 'Wrong revolution timing');
  Check(TurnCount^.Value = 3, 'Wrong initial turns');
  Check(PFILTER_ITEM_TRACK(Item('排出後待ち時間', 'track'))^.Value = 2, 'Wrong initial post-draw wait');
  Check((Effect^.Value = 0) and (Effect^.List^.Name = 'なし'), 'Close-up is enabled by default');
  for I := Low(MenuOrder) to High(MenuOrder) do
    with PEffectList(Effect^.List)^[I] do
      Check((Name <> nil) and (Value = Ord(MenuOrder[I])), 'Camera option order or stored value is incorrect');
  Check(PEffectList(Effect^.List)^[Ord(High(TGaraponViewMode)) + 1].Name = nil, 'Camera menu is not terminated');
  Check(PEffectList(Effect^.List)^[2].Name = '最後に受け皿アップ', 'Final tray is not beside the regular zoom');
  Check(Handle^.B > Handle^.R, 'Handle does not default to a cool metal color');

  TestAudio(ExpectSilent);
  Start := Render(0);
  Turning := Render(2.5);
  Falling := Render(FirstRelease + 0.27);
  AirborneWide := Render(FirstRelease + 0.13);
  StoppedWide := Render(4.00);
  FinalFrame := Render(80);
  Check((AirborneWide[SceneIndex(483, 356)].A = 255) and (StoppedWide[SceneIndex(483, 356)].A = 0),
    'Rendered ball was not visible outside the outlet before the drum stopped');
  SinCos(DRUM_IDLE_ANGLE, Sine, Cosine);
  MouthX := EXIT_X;
  MouthY := EXIT_Y;
  RotateDrumPoint(MouthX, MouthY, Sine, Cosine);
  I := SceneIndex(MouthX, MouthY + GARAPON_SCENE_Y_OFFSET);
  Check((Start[I].A = 255) and (Start[I].R < 80) and
    CompareMem(@Start[I], @StoppedWide[I], SizeOf(TPIXEL_RGBA)),
    'Recessed outlet did not return to the left-down position');
  Check(Start[SceneIndex(157, 369)].A = 0, 'Outlet extends beyond the drum rim');
  I := SceneIndex(270, 384);
  Check((Start[I].A = 255) and (Start[I].B > Start[I].R) and
    CompareMem(@Start[I], @Turning[I], SizeOf(TPIXEL_RGBA)),
    'Front metal support was not fixed in front of the rotating drum');
  Check(Start[0].A = 0, 'Background is not transparent');
  Check((Start[SceneIndex(600, 444)].A = 0) and (Start[SceneIndex(600, 449)].A = 255) and
    (Start[SceneIndex(472, 449)].A = 0) and (Start[SceneIndex(600, 459)].A = 255),
    'The tray must have a shallow floor with tapered sides');
  I := SceneIndex(TRAY_BALL_X, 449);
  Check(not CompareMem(@Start[I], @FinalFrame[I], SizeOf(TPIXEL_RGBA)),
    'The final ball must be drawn in front of the tray floor');
  I := SceneIndex(TRAY_BALL_X, 455);
  Check(CompareMem(@Start[I], @FinalFrame[I], SizeOf(TPIXEL_RGBA)),
    'The front rim must cover the lower edge of the final ball');
  Check(SameFrame(Start, Render(0.99)) and not SameFrame(Start, Turning), 'Start waiting or rotation failed');
  Check(SameFrame(Turning, Render(2.5)) and SameFrame(Falling, Render(FirstRelease + 0.27)),
    'Reverse seeking changed image');
  Check(SameFrame(FinalFrame, Render(4000)), 'Final frame is not held');
  Check(not SameFrame(FinalFrame, Start), 'Balls are missing from final tray');
  ResultsItem^.Value := ' , 5,, invalid, 02，0,10,999999999999999999999999, 3 ';
  Mixed := Render(80);
  ResultsItem^.Value := '5,2,3';
  Clean := Render(80);
  Check(SameFrame(Mixed, Clean), 'Malformed result tokens changed valid results');
  ResultsItem^.Value := nil;
  Check(SameFrame(Start, Render(80)), 'Empty result list animated');
  ResultsItem^.Value := TestResults;
  GradeCount^.Value := 10;
  Mixed := Render(80);
  ResultsItem^.Value := '3,4,5,6,7,8,9,10,2,3';
  Check(SameFrame(Mixed, Render(80)), 'Oldest balls are still visible');
  ResultsItem^.Value := '1,2,3,4,5,6,7,8,9,10';
  Clean := Render(80);
  ColorBefore := Body^.G;
  Body^.G := 220;
  Check(not SameFrame(Clean, Render(80)), 'Changing a paint color did not invalidate the cache');
  Body^.G := ColorBefore;
  Check(SameFrame(Clean, Render(80)), 'Restoring colors did not restore the picture');
  Effect^.Value := 1;
  CloseMouth := Render(AtOutletTime);
  CloseFalling := Render(FirstRelease + 0.13);
  CloseFinal := Render(80);
  Check(not SameFrame(CloseFalling, Falling) and not SameFrame(Clean, CloseFinal), 'Close-up did not reframe image');
  Check(SameFrame(Start, Render(0.99)) and SameFrame(CloseMouth, Render(AtOutletTime)),
    'Changing frames disturbed framing or early release');
  Check(SameFrame(CloseFinal, Render(4000)), 'Final close-up is not held');
  Effect^.Value := 0;
  Check(SameFrame(Clean, Render(80)), 'Turning the effect off did not restore wide framing');
  LastRelease := FirstRelease + 9 * Timing.CycleTime;
  FinalZoomTime := LastRelease - 0.045;
  EarlyWide := Render(FirstRelease + Timing.LandingAge + 0.10);
  BeforeFinalZoom := Render(LastRelease - 0.48);
  FinalWide := Render(FinalZoomTime);

  Effect^.Value := Ord(gvmFollowBall);
  FollowShot := Render(FirstRelease + 0.13);
  Check(not SameFrame(CloseFalling, FollowShot) and SameFrame(CloseFinal, Render(80)),
    'Ball tracking did not follow the ball and reveal the final tray');
  Check(SameFrame(FollowShot, Render(FirstRelease + 0.13)), 'Tracking changed on reverse seek');
  Effect^.Value := Ord(gvmDrumThenTray);
  DrumShot := Render(2.5);
  TrayShot := Render(AtOutletTime);
  Check(not SameFrame(DrumShot, Turning) and not SameFrame(TrayShot, CloseMouth),
    'Drum-to-tray option did not alter rotation and release framing');
  Effect^.Value := Ord(gvmFinalTray);
  FinalTrayShot := Render(FinalZoomTime);
  Check(SameFrame(EarlyWide, Render(FirstRelease + Timing.LandingAge + 0.10)) and
    SameFrame(BeforeFinalZoom, Render(LastRelease - 0.48)) and
    not SameFrame(FinalWide, FinalTrayShot), 'Final-tray zoom did not begin before the last release');
  Check(SameFrame(CloseFinal, Render(80)) and SameFrame(FinalTrayShot, Render(FinalZoomTime)),
    'Final-tray zoom changed on seek or failed to hold the last result');
  Effect^.Value := -1;
  Check(SameFrame(Clean, Render(80)), 'Unknown effect did not fall back to wide');
  Effect^.Value := Ord(gvmWide);

  GlintTime := FirstRelease + Timing.LandingAge + 0.055;
  ResultsItem^.Value := '1';
  GoldGlint := Render(GlintTime);
  ResultsItem^.Value := '2';
  SilverGlint := Render(GlintTime);
  ResultsItem^.Value := '10';
  WhiteBall := Render(GlintTime);
  // 玉の輪郭の外へ広がる着地の光を調べる。
  I := SceneIndex(502, 430);
  Check((GoldGlint[I].R > WhiteBall[I].R + 8) and (SilverGlint[I].B > WhiteBall[I].B + 8),
    'Landing glint did not appear exclusively for the metallic balls');
  ResultsItem^.Value := '1';
  Check(SameFrame(GoldGlint, Render(GlintTime)), 'Landing glint changed on reverse seek');
  // 静止時の左から白、銀、金、黄を同じ照明・位置関係で比較する。
  ResultsItem^.Value := '6,1,2,10';
  MetalLineup := Render(80);
  Check(BallLumaSpan(MetalLineup, 2) > BallLumaSpan(MetalLineup, 3) + 25,
    'Gold lacks stronger reflection contrast than yellow');
  Check(BallLumaSpan(MetalLineup, 1) > BallLumaSpan(MetalLineup, 0) + 25,
    'Silver lacks stronger reflection contrast than white');
  ResultsItem^.Value := '1';

  if OutputDirectory <> '' then
  begin
    ForceDirectories(OutputDirectory);
    SavePNG(Start, IncludeTrailingPathDelimiter(OutputDirectory) + '01_waiting.png');
    SavePNG(Turning, IncludeTrailingPathDelimiter(OutputDirectory) + '02_turning.png');
    SavePNG(Falling, IncludeTrailingPathDelimiter(OutputDirectory) + '03_falling.png');
    SavePNG(FinalFrame, IncludeTrailingPathDelimiter(OutputDirectory) + '04_finished.png');
    SavePNG(Clean, IncludeTrailingPathDelimiter(OutputDirectory) + '05_all_colors.png');
    SavePNG(CloseMouth, IncludeTrailingPathDelimiter(OutputDirectory) + '06_close_release.png');
    SavePNG(CloseFalling, IncludeTrailingPathDelimiter(OutputDirectory) + '07_close_falling.png');
    SavePNG(CloseFinal, IncludeTrailingPathDelimiter(OutputDirectory) + '08_close_finished.png');
    SavePNG(AirborneWide, IncludeTrailingPathDelimiter(OutputDirectory) + '09_before_stop.png');
    SavePNG(StoppedWide, IncludeTrailingPathDelimiter(OutputDirectory) + '10_after_stop.png');
    SavePNG(FollowShot, IncludeTrailingPathDelimiter(OutputDirectory) + '11_follow_ball.png');
    SavePNG(DrumShot, IncludeTrailingPathDelimiter(OutputDirectory) + '12_drum.png');
    SavePNG(TrayShot, IncludeTrailingPathDelimiter(OutputDirectory) + '13_cut_to_tray.png');
    SavePNG(FinalTrayShot, IncludeTrailingPathDelimiter(OutputDirectory) + '14_zoom_before_final_release.png');
    Effect^.Value := Ord(gvmTrayZoom);
    GoldPreview := Render(GlintTime);
    ResultsItem^.Value := '2';
    SilverPreview := Render(GlintTime);
    SavePNG(GoldPreview, IncludeTrailingPathDelimiter(OutputDirectory) + '15_gold_glint.png');
    SavePNG(SilverPreview, IncludeTrailingPathDelimiter(OutputDirectory) + '16_silver_glint.png');
    ResultsItem^.Value := '6,1,2,10';
    SavePNG(Render(80), IncludeTrailingPathDelimiter(OutputDirectory) + '17_metal_comparison.png');
    Effect^.Value := Ord(gvmWide);
  end;
  GradeCount^.Value := 5;
  ResultsItem^.Value := DefaultResults;
  TestVenue(OutputDirectory);
  TestObliqueCut(OutputDirectory, FirstRelease, 1 + Timing.SpinTime);
  TestOutputScale(OutputDirectory, 1 + Timing.SpinTime);
  Writeln('AUF2 image callbacks: transparent output, seek, invalid input, palette changes and final tray OK.');

  Clock := TStopwatch.StartNew;
  for I := 0 to 119 do
  begin
    Obj.Time := 1.2 + I / 80;
    Check(Table^.Func_Proc_Video(@Video) = 1, 'Benchmark frame failed');
  end;
  Clock.Stop;
  Writeln(Format('CPU frame probe (120 spinning frames incl. image copy): %.2f ms/frame',
    [Clock.Elapsed.TotalMilliseconds / 120]));
  Effect^.Value := 1;
  Clock := TStopwatch.StartNew;
  for I := 0 to 119 do
  begin
    Obj.Time := FirstRelease - 0.30 + I / 120;
    Check(Table^.Func_Proc_Video(@Video) = 1, 'Close-up benchmark frame failed');
  end;
  Clock.Stop;
  Writeln(Format('CPU frame probe (120 zoom and release frames incl. image copy): %.2f ms/frame',
    [Clock.Elapsed.TotalMilliseconds / 120]));
end;

var
  LibraryHandle: HMODULE;
  Initialize: TInitialize;
  RequiredVersion: TRequiredVersion;
  Uninitialize: TUninitialize;
  GetTable: TGetTable;
  Audio: TFILTER_PROC_AUDIO;
begin
  try
    Check(ParamCount >= 1, 'Pass the path to SYNC_Garapon.auf2.');
    Check((SizeOf(TFILTER_PROC_VIDEO) = 328) and
      (NativeUInt(@Video.UserData) - NativeUInt(@Video) = 280), 'Video ABI layout is incorrect');
    Check((SizeOf(TFILTER_PROC_AUDIO) = 96) and
      (NativeUInt(@Audio.UserData) - NativeUInt(@Audio) = 72), 'Audio ABI layout is incorrect');
    TestTimeline;
    TestBallMotion;
    TestCamera;
    LibraryHandle := LoadLibrary(PWideChar(ParamStr(1)));
    if LibraryHandle = 0 then RaiseLastOSError;
    try
      @Initialize := GetProcAddress(LibraryHandle, 'InitializePlugin');
      @RequiredVersion := GetProcAddress(LibraryHandle, 'RequiredVersion');
      @GetTable := GetProcAddress(LibraryHandle, 'GetFilterPluginTable');
      @Uninitialize := GetProcAddress(LibraryHandle, 'UninitializePlugin');
      Check(Assigned(Initialize) and Assigned(RequiredVersion) and Assigned(GetTable) and
        Assigned(Uninitialize), 'Plugin exports missing');
      Check((RequiredVersion = 2011600) and (Initialize(2011500) = 0) and (Initialize(2011600) = 1),
        'Version negotiation failed');
      Table := GetTable;
      Check(Table <> nil, 'Missing registration table');
      Video.Object_ := @Obj;
      Video.SetImageData := SetImage;
      Video.UserData := Table^.Func_Create(1);
      Check(Video.UserData <> nil, 'Instance allocation failed');
      try
        if ParamStr(2) = '--silent-audio' then TestPlugin('', True)
        else TestPlugin(ParamStr(2), False);
      finally
        Table^.Func_Destroy(1, Video.UserData);
        Uninitialize;
      end;
    finally
      FreeLibrary(LibraryHandle);
    end;
  except
    on E: Exception do
    begin
      Writeln(E.ClassName, ': ', E.Message);
      Halt(1);
    end;
  end;
end.
