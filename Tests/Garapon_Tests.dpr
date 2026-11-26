program Garapon_Tests;

{$APPTYPE CONSOLE}
{$POINTERMATH ON}

uses
  System.SysUtils, System.Math, System.Diagnostics, System.Hash, Winapi.Windows,
  Vcl.Imaging.pngimage,
  AviUtl2FilterTypes in '..\Source\Lib\AviUtl2FilterTypes.pas',
  Garapon_Timeline in '..\Source\Common\Garapon_Timeline.pas';

type
  TInitialize = function(Version: Cardinal): Byte; cdecl;
  TRequiredVersion = function: Cardinal; cdecl;
  TUninitialize = procedure; cdecl;
  TGetTable = function: PFILTER_PLUGIN_TABLE; cdecl;
  TPixels = TArray<TPIXEL_RGBA>;
  TSamples = TArray<Single>;
  PItem = ^TItem;
  TItem = record Kind, Name: PWideChar end;
  PItemList = ^TItemList;
  TItemList = array[0..99] of Pointer;

var
  Table: PFILTER_PLUGIN_TABLE;
  Scene: TSCENE_INFO;
  Obj: TOBJECT_INFO;
  Video: TFILTER_PROC_VIDEO;
  Audio: TFILTER_PROC_AUDIO;
  Frame: TPixels;
  Stereo: array[0..1] of TSamples;
  W, H: Integer;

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

procedure SetSamples(Buffer: System.PSingle; Channel: Integer); cdecl;
begin
  SetLength(Stereo[Channel], Obj.SampleNum);
  Move(Buffer^, Stereo[Channel][0], Obj.SampleNum * SizeOf(Single));
end;

function Render(Seconds: Double): TPixels;
begin
  Obj.Time := Seconds;
  Check(Table^.Func_Proc_Video(@Video) = 1, Format('Video callback failed at %.4f s', [Seconds]));
  Check((W = 780) and (H = 520), 'Wrong object image size');
  Result := Copy(Frame);
end;

function Sound(Index, Count: Integer): TSamples;
begin
  Obj.SampleIndex := Index;
  Obj.SampleNum := Count;
  Check(Table^.Func_Proc_Audio(@Audio) = 1, 'Audio callback failed');
  Check(CompareMem(@Stereo[0][0], @Stereo[1][0], Count * SizeOf(Single)), 'Channels disagree');
  Result := Copy(Stereo[0]);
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

function Peak(const Samples: TSamples; StartTime, EndTime: Double): Double;
var
  I: Integer;
begin
  Result := 0;
  for I := Round(StartTime * Scene.SampleRate) to Round(EndTime * Scene.SampleRate) - 1 do
    Result := Max(Result, Abs(Samples[I]));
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
  PreviousAngle := -1;
  for I := 0 to 299 do
  begin
    State := EvaluateFrame(Timeline, 1 + I / 100);
    Check(State.Angle > PreviousAngle, 'Spin is not clockwise and increasing');
    PreviousAngle := State.Angle;
  end;
  Check(Abs(PreviousAngle - 6 * Pi) < 0.01, 'Spin did not complete three revolutions');
  Check(Abs(FirstRelease - 3.75) < 1E-8, 'Unexpected default release timing');
  Check(not EvaluateFrame(Timeline, FirstRelease - 0.001).Flying, 'Ball appeared before release');
  State := EvaluateFrame(Timeline, FirstRelease + 0.06);
  Check(State.Flying and State.AtMouth and (State.Angle > 0), 'Ball did not release before the drum stopped');
  SinCos(-State.Angle, Sine, Cosine);
  RotateDrumPoint(State.Incoming.X, State.Incoming.Y, Sine, Cosine);
  Check((State.Incoming.X > EXIT_X) and (Abs(State.Incoming.Y - EXIT_Y) < 10),
    'Ball did not pass through the rotating outlet');
  DetachedFrames := 0;
  for I := 112 to 119 do
  begin
    State := EvaluateFrame(Timeline, I / 30);
    if not (State.Flying and not State.AtMouth and (State.Angle > 0) and
      (State.Angle < 6 * Pi - Pi / 120)) then Continue;
    SinCos(State.Angle, Sine, Cosine);
    MouthX := EXIT_X + 1;
    MouthY := EXIT_Y;
    RotateDrumPoint(MouthX, MouthY, Sine, Cosine);
    Check(Hypot(State.Incoming.X - MouthX, State.Incoming.Y - MouthY) > BALL_RADIUS + 13,
      'Airborne ball still intersects the outlet');
    Inc(DetachedFrames);
  end;
  Check(DetachedFrames >= 4, 'Too few 30 fps frames show a separated ball and visible rotation');
  State := EvaluateFrame(Timeline, 4);
  Check(State.Flying and not State.AtMouth and (State.Angle = 0),
    'Drum did not stop with the detached ball in flight');
  Check(Timeline.Locate(NextSpin, DrawIndex, Age) and (DrawIndex = 1) and
    (Abs(Age + Timeline.ReleaseTime) < 1E-8), 'Start wait was repeated');
  State := EvaluateFrame(Timeline, FirstRelease - 0.15, True);
  Check((State.Focus > 0) and (State.Focus < 1), 'Close-up did not ease in');
  Check(EvaluateFrame(Timeline, FirstRelease, True).Focus > 0.8, 'Release was not shown close up');
  Check(EvaluateFrame(Timeline, FirstRelease + 0.09, True).Focus = 1, 'Flight was not shown close up');
  Check(EvaluateFrame(Timeline, FirstRelease + LAND_TIME, True).Focus = 1, 'Close-up ended before landing');
  Check(EvaluateFrame(Timeline, NextSpin - 0.001, True).Focus < 0.01, 'Close-up did not ease out with zero delay');
  Check(EvaluateFrame(Timeline, NextSpin, True).Focus = 0, 'Next draw did not start wide');
  for I := 0 to 940 do
  begin
    Time := I / 1000;
    State := EvaluateFrame(Timeline, FirstRelease + 10 * Timeline.CycleTime + Time);
    if Time < LAND_TIME - 0.00001 then Check(State.Count = 10, 'Tray lost a ball before contact')
    else if Time > LAND_TIME + 0.00001 then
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
    Time := FirstRelease + 10 * Timeline.CycleTime + ContactTime(I);
    State := EvaluateFrame(Timeline, Time - 0.001);
    Check(State.Tray[I].X = TRAY_BALL_X + I * BALL_PITCH, 'Ball moved before contact');
    State := EvaluateFrame(Timeline, Time + 0.001);
    Check(State.Tray[I].X > TRAY_BALL_X + I * BALL_PITCH, 'Ball did not move on contact');
  end;
  FinalState := EvaluateFrame(Timeline, 1000);
  Check((FinalState.Count = 10) and (FinalState.Tray[0].Grade = 3) and
    (FinalState.Tray[9].Grade = 3) and (FinalState.Tray[8].Grade = 4), 'FIFO order is incorrect');
  Check(EvaluateFrame(Timeline, 1000, True).Focus = 1, 'Final result did not stay close');
  Check(not EvaluateFrame(Timeline, Infinity).Flying, 'Non-finite time released a ball');
  Timeline.SetTiming(0.01, 0, 1);
  State := EvaluateFrame(Timeline, Timeline.StartWait + Timeline.ReleaseTime, True);
  Check(State.Flying and (State.Angle >= 2 * Pi - 26 * Pi / 180 - 1E-8) and (State.Angle < 2 * Pi),
    'Fast release did not align with the tray');
  State := EvaluateFrame(Timeline, Timeline.StartWait + Timeline.ReleaseTime +
    (Timeline.MouthTime + Timeline.ReleaseLead) / 2);
  Check(State.Flying and not State.AtMouth and (State.Angle > 0), 'Fast release stayed attached until stop');
  Timeline.Grades := nil;
  Check(EvaluateFrame(Timeline, 1000, True).Focus = 0, 'Empty results changed composition');
  Writeln('Timeline: early release, close-up, collisions and FIFO capacity OK.');
end;

procedure TestPlugin(const OutputDirectory: string);
const
  DefaultResults = '5,5,3,5,1,2';
  TestResults = '1,2,3,4,5,6,7,8,9,10,2,3';
  FirstRelease = 3.75;
  SecondRelease = 9.44;
var
  ResultsItem: PFILTER_ITEM_STRING;
  GradeCount, Volume: PFILTER_ITEM_TRACK;
  Body, Handle: PFILTER_ITEM_COLOR;
  Effect: PFILTER_ITEM_SELECT;
  Start, Turning, Falling, FinalFrame, Mixed, Clean: TPixels;
  CloseMouth, CloseFalling, CloseFinal, AirborneWide, StoppedWide: TPixels;
  A, B, C, Muted: TSamples;
  ColorBefore: Byte;
  I, ContactSample, FirstSample, SecondSample: Integer;
  Hash: THashSHA2;
  Clock: TStopwatch;
begin
  Check((Table^.Name = '福引き演出') and (Table^.Label_ = 'SYNC'), 'Registration name is incorrect');
  Check(Table^.Flag = FILTER_FLAG_INPUT or FILTER_FLAG_VIDEO or FILTER_FLAG_AUDIO or
    FILTER_FLAG_USERDATA, 'Registration is not a media object');
  ResultsItem := Item('抽選結果', 'string');
  GradeCount := Item('等級数', 'track');
  Volume := Item('音量', 'track');
  Body := Item('抽選器本体', 'color');
  Handle := Item('ハンドル', 'color');
  Effect := Item('演出', 'select');
  Check((ResultsItem^.Value = DefaultResults) and (GradeCount^.Value = 5) and (Volume^.Value = 40),
    'Incorrect default settings');
  Check((GradeCount^.S = 5) and (GradeCount^.E = 10) and (Volume^.Step = 0.01), 'Invalid setting bounds');
  Check(PFILTER_ITEM_TRACK(Item('開始待ち時間', 'track'))^.Value = 1, 'Wrong initial wait');
  Check(PFILTER_ITEM_TRACK(Item('1回転の時間', 'track'))^.Step = 0.01, 'Wrong revolution step');
  Check(PFILTER_ITEM_TRACK(Item('回転数', 'track'))^.Value = 3, 'Wrong initial turns');
  Check(PFILTER_ITEM_TRACK(Item('排出後待ち時間', 'track'))^.Value = 2, 'Wrong initial post-draw wait');
  Check((Effect^.Value = 0) and (Effect^.List^.Name = 'なし'), 'Close-up is enabled by default');
  Check(Handle^.B > Handle^.R, 'Handle does not default to a cool metal color');

  Start := Render(0);
  Turning := Render(2.5);
  Falling := Render(FirstRelease + 0.27);
  AirborneWide := Render(3.85);
  StoppedWide := Render(4.00);
  FinalFrame := Render(80);
  Check((AirborneWide[304 * W + 494].A = 255) and (StoppedWide[304 * W + 494].A = 0),
    'Rendered ball was not visible outside the outlet before the drum stopped');
  Check(Start[0].A = 0, 'Background is not transparent');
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
  CloseMouth := Render(FirstRelease + 0.05);
  CloseFalling := Render(3.85);
  CloseFinal := Render(80);
  Check(not SameFrame(CloseFalling, Falling) and not SameFrame(Clean, CloseFinal), 'Close-up did not reframe image');
  Check(SameFrame(Start, Render(0.99)) and SameFrame(CloseMouth, Render(FirstRelease + 0.05)),
    'Changing frames disturbed framing or early release');
  Check(SameFrame(CloseFinal, Render(4000)), 'Final close-up is not held');
  Effect^.Value := 0;
  Check(SameFrame(Clean, Render(80)), 'Turning the effect off did not restore wide framing');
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
  end;
  GradeCount^.Value := 5;
  ResultsItem^.Value := DefaultResults;
  Writeln('AUF2 image callbacks: transparent output, seek, invalid input, palette changes and final tray OK.');

  A := Sound(0, Scene.SampleRate * 12);
  Check((Peak(A, 0.0, 0.99) = 0) and (Peak(A, 1.2, 3.8) > 0.015), 'Rattle activity is misplaced');
  Check((Peak(A, FirstRelease, FirstRelease + 0.07) > 0.03) and
    (Peak(A, FirstRelease + LAND_TIME, FirstRelease + LAND_TIME + 0.07) > 0.06), 'Early eject or impact missing');
  Check(Peak(A, FirstRelease + SETTLE_TIME + 0.03, FirstRelease + SETTLE_TIME + 1.97) = 0,
    'Post-draw waiting is not silent');
  ContactSample := Round(ContactTime(0) * Scene.SampleRate);
  FirstSample := Round(FirstRelease * Scene.SampleRate);
  SecondSample := Round(SecondRelease * Scene.SampleRate);
  for I := Round(0.25 * Scene.SampleRate) to ContactSample - 1 do
    Check(Abs(A[FirstSample + I] - A[SecondSample + I]) < 0.000001,
      'Previous ball affected the sound before contact');
  Check(not CompareMem(@A[FirstSample + ContactSample], @A[SecondSample + ContactSample],
    1000 * SizeOf(Single)), 'Contact with a previous ball did not produce sound');
  Hash := THashSHA2.Create;
  Hash.Update(A[0], Length(A) * SizeOf(Single));
  Writeln('Default waveform SHA-256: ', Hash.HashAsString);
  B := Sound(FirstSample, 30000);
  Check(CompareMem(@A[FirstSample], @B[0], Length(B) * SizeOf(Single)),
    'PCM changed after seeking to a different block boundary');
  Volume^.Value := 100;
  C := Sound(FirstSample, Length(B));
  for I := 0 to High(B) do
    Check(Abs(B[I] - 0.4 * C[I]) < 0.000001, 'Volume is not linear');
  Volume^.Value := 0;
  Muted := Sound(FirstSample, Length(B));
  for I := 0 to High(Muted) do Check(Muted[I] = 0, 'Mute did not produce silence');
  Writeln('AUF2 audio callbacks: channel data, timing, block independence, volume and mute OK.');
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
begin
  try
    Check(ParamCount >= 1, 'Pass the path to SYNC_Garapon.auf2.');
    Check((SizeOf(TFILTER_PROC_AUDIO) = 96) and
      (NativeUInt(@Audio.UserData) - NativeUInt(@Audio) = 72), 'Audio ABI layout is incorrect');
    TestTimeline;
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
      Scene.SampleRate := 48000;
      Obj.ChannelNum := 2;
      Video.Scene := @Scene;
      Video.Object_ := @Obj;
      Video.SetImageData := SetImage;
      Video.UserData := Table^.Func_Create(1);
      Check(Video.UserData <> nil, 'Instance allocation failed');
      Audio.Scene := @Scene;
      Audio.Object_ := @Obj;
      Audio.SetSampleData := SetSamples;
      try
        TestPlugin(ParamStr(2));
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
