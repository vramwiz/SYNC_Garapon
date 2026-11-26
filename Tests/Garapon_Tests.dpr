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
  I, J, DrawIndex: Integer;
  Age, Time, PreviousAngle: Double;
begin
  Timeline.GradeCount := 10;
  Timeline.Grades := ParseGrades('1,2,3,4,5,6,7,8,9,10,2,3', 10);
  Timeline.StartWait := 1;
  Timeline.Turns := 3;
  Timeline.SpinTime := 3;
  Timeline.CycleTime := 3 + SETTLE_TIME;
  PreviousAngle := -1;
  for I := 0 to 299 do
  begin
    State := EvaluateFrame(Timeline, 1 + I / 100);
    Check(State.Angle > PreviousAngle, 'Spin is not clockwise and increasing');
    PreviousAngle := State.Angle;
  end;
  Check(Abs(PreviousAngle - 6 * Pi) < 0.01, 'Spin did not complete three revolutions');
  State := EvaluateFrame(Timeline, 4);
  Check(State.Flying and State.AtMouth and (State.Angle = 0), 'Ball does not release at rest');
  Check(Timeline.Locate(1 + Timeline.CycleTime, DrawIndex, Age) and (DrawIndex = 1) and
    (Abs(Age + Timeline.SpinTime) < 1E-8), 'Start wait was repeated');
  for I := 0 to 940 do
  begin
    Time := I / 1000;
    State := EvaluateFrame(Timeline, 4 + 10 * Timeline.CycleTime + Time);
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
    Time := 4 + 10 * Timeline.CycleTime + ContactTime(I);
    State := EvaluateFrame(Timeline, Time - 0.001);
    Check(State.Tray[I].X = TRAY_BALL_X + I * BALL_PITCH, 'Ball moved before contact');
    State := EvaluateFrame(Timeline, Time + 0.001);
    Check(State.Tray[I].X > TRAY_BALL_X + I * BALL_PITCH, 'Ball did not move on contact');
  end;
  FinalState := EvaluateFrame(Timeline, 1000);
  Check((FinalState.Count = 10) and (FinalState.Tray[0].Grade = 3) and
    (FinalState.Tray[9].Grade = 3) and (FinalState.Tray[8].Grade = 4), 'FIFO order is incorrect');
  Check(not EvaluateFrame(Timeline, Infinity).Flying, 'Non-finite time released a ball');
  Writeln('Timeline: clockwise revolutions, phase timing, collisions and FIFO capacity OK.');
end;

procedure TestPlugin(const OutputDirectory: string);
const
  DefaultResults = '5,5,3,5,1,2';
  TestResults = '1,2,3,4,5,6,7,8,9,10,2,3';
var
  ResultsItem: PFILTER_ITEM_STRING;
  GradeCount, Volume: PFILTER_ITEM_TRACK;
  Body: PFILTER_ITEM_COLOR;
  Start, Turning, Falling, FinalFrame, Mixed, Clean: TPixels;
  A, B, C, Muted: TSamples;
  ColorBefore: Byte;
  I, ContactSample, SecondRelease: Integer;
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
  Check((ResultsItem^.Value = DefaultResults) and (GradeCount^.Value = 5) and (Volume^.Value = 40),
    'Incorrect default settings');
  Check((GradeCount^.S = 5) and (GradeCount^.E = 10) and (Volume^.Step = 0.01), 'Invalid setting bounds');
  Check(PFILTER_ITEM_TRACK(Item('開始待ち時間', 'track'))^.Value = 1, 'Wrong initial wait');
  Check(PFILTER_ITEM_TRACK(Item('1回転の時間', 'track'))^.Step = 0.01, 'Wrong revolution step');
  Check(PFILTER_ITEM_TRACK(Item('回転数', 'track'))^.Value = 3, 'Wrong initial turns');
  Check(PFILTER_ITEM_TRACK(Item('排出後待ち時間', 'track'))^.Value = 2, 'Wrong initial post-draw wait');

  Start := Render(0);
  Turning := Render(2.5);
  Falling := Render(4.28);
  FinalFrame := Render(80);
  Check(Start[0].A = 0, 'Background is not transparent');
  Check(SameFrame(Start, Render(0.99)) and not SameFrame(Start, Turning), 'Start waiting or rotation failed');
  Check(SameFrame(Turning, Render(2.5)) and SameFrame(Falling, Render(4.28)), 'Reverse seeking changed image');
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
  if OutputDirectory <> '' then
  begin
    ForceDirectories(OutputDirectory);
    SavePNG(Start, IncludeTrailingPathDelimiter(OutputDirectory) + '01_waiting.png');
    SavePNG(Turning, IncludeTrailingPathDelimiter(OutputDirectory) + '02_turning.png');
    SavePNG(Falling, IncludeTrailingPathDelimiter(OutputDirectory) + '03_falling.png');
    SavePNG(FinalFrame, IncludeTrailingPathDelimiter(OutputDirectory) + '04_finished.png');
    SavePNG(Clean, IncludeTrailingPathDelimiter(OutputDirectory) + '05_all_colors.png');
  end;
  GradeCount^.Value := 5;
  ResultsItem^.Value := DefaultResults;
  Writeln('AUF2 image callbacks: transparent output, seek, invalid input, palette changes and final tray OK.');

  A := Sound(0, Scene.SampleRate * 12);
  Check((Peak(A, 0.0, 0.99) = 0) and (Peak(A, 1.2, 3.8) > 0.015), 'Rattle activity is misplaced');
  Check((Peak(A, 4.0, 4.14) > 0.03) and (Peak(A, 4.41, 4.48) > 0.06), 'Eject or impact missing');
  Check(Peak(A, 5.0, 6.90) = 0, 'Post-draw waiting is not silent');
  ContactSample := Round(ContactTime(0) * Scene.SampleRate);
  SecondRelease := Round(9.94 * Scene.SampleRate);
  for I := 0 to ContactSample - 1 do
    Check(Abs(A[4 * Scene.SampleRate + I] - A[SecondRelease + I]) < 0.000001,
      'Previous ball affected the sound before contact');
  Check(not CompareMem(@A[4 * Scene.SampleRate + ContactSample], @A[SecondRelease + ContactSample],
    1000 * SizeOf(Single)), 'Contact with a previous ball did not produce sound');
  Hash := THashSHA2.Create;
  Hash.Update(A[0], Length(A) * SizeOf(Single));
  Writeln('Default waveform SHA-256: ', Hash.HashAsString);
  B := Sound(Scene.SampleRate * 4, 30000);
  Check(CompareMem(@A[Scene.SampleRate * 4], @B[0], Length(B) * SizeOf(Single)),
    'PCM changed after seeking to a different block boundary');
  Volume^.Value := 100;
  C := Sound(Scene.SampleRate * 4, Length(B));
  for I := 0 to High(B) do
    Check(Abs(B[I] - 0.4 * C[I]) < 0.000001, 'Volume is not linear');
  Volume^.Value := 0;
  Muted := Sound(Scene.SampleRate * 4, Length(B));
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
