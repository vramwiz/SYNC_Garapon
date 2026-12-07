unit Garapon_Audio;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// AUF2 と同じフォルダーの WAV を読み込み、胴の回転と玉の着地に同期して再生する。

interface

uses AviUtl2FilterTypes, Garapon_Timeline;

// プラグイン初期化時に WAV を読み込む。欠落・非対応の音源だけ無音にする。
// PCM は DLL が所有し、音声コールバックでは読み取り専用。
procedure LoadGaraponSounds;
// ホストが音声処理を終えた後に DLL 所有の PCM を解放する。
procedure ClearGaraponSounds;
// 検査済みのホストポインターに、抽選時刻から計算した float PCM をチャンネル別に渡す。
// バッファはコールバック内だけ有効。ホストポインターは保持しない。
function RenderGaraponAudio(Audio: PFILTER_PROC_AUDIO; const Timeline: TGaraponTimeline): Byte;

implementation

uses System.Classes, System.Math, System.SysUtils;

const
  SpinSoundFileName = 'Garapon_Spin.wav';
  LandingSoundFileName = 'Garapon_Landing.wav';
  MaxWaveSize = 16 * 1024 * 1024;
  RiffId = $46464952;   // RIFF
  WaveId = $45564157;   // WAVE
  FormatId = $20746D66; // fmt (末尾は空白)
  DataId = $61746164;   // data

type
  TWaveHeader = packed record
    Riff, Size, Form: Cardinal;
  end;
  TWaveChunk = packed record
    Id, Size: Cardinal;
  end;
  TWaveFormat = packed record
    Encoding, Channels: Word;
    SampleRate, BytesPerSecond: Cardinal;
    BlockAlign, BitsPerSample: Word;
  end;
  TStereoFrame = record
    Left, Right: Single;
  end;
  TWaveSound = record
    SampleRate: Integer;
    Frames: TArray<TStereoFrame>;
  end;

var
  SpinSound, LandingSound: TWaveSound;

// RIFF の範囲を検査し、対応する16-bit PCMだけをDLL所有のサンプル配列へ複製する。
function ReadWaveSound(const FileName: string): TWaveSound;
var
  Stream: TFileStream;
  Header: TWaveHeader;
  Chunk: TWaveChunk;
  WaveFormat: TWaveFormat;
  WaveEnd, NextChunk, DataStart: Int64;
  DataSize: Cardinal;
  PCM: TArray<SmallInt>;
  I, Channels: Integer;
begin
  Result := Default(TWaveSound);
  Stream := TFileStream.Create(FileName, fmOpenRead or fmShareDenyWrite);
  try
    if (Stream.Size < SizeOf(Header)) or (Stream.Size > MaxWaveSize) then Exit;
    Stream.ReadBuffer(Header, SizeOf(Header));
    WaveEnd := Int64(Header.Size) + 8;
    if (Header.Riff <> RiffId) or (Header.Form <> WaveId) or (WaveEnd > Stream.Size) then Exit;

    WaveFormat := Default(TWaveFormat);
    DataStart := 0;
    DataSize := 0;
    while Stream.Position + SizeOf(Chunk) <= WaveEnd do
    begin
      Stream.ReadBuffer(Chunk, SizeOf(Chunk));
      NextChunk := Stream.Position + Int64(Chunk.Size) + (Chunk.Size and 1);
      if NextChunk > WaveEnd then Exit;
      case Chunk.Id of
        FormatId:
          if Chunk.Size >= SizeOf(WaveFormat) then
            Stream.ReadBuffer(WaveFormat, SizeOf(WaveFormat));
        DataId:
          begin
            DataStart := Stream.Position;
            DataSize := Chunk.Size;
          end;
      end;
      if (WaveFormat.Encoding <> 0) and (DataStart <> 0) then Break;
      Stream.Position := NextChunk;
    end;

    Channels := WaveFormat.Channels;
    if (WaveFormat.Encoding <> 1) or (WaveFormat.BitsPerSample <> 16) or
      (Channels < 1) or (Channels > 2) or (WaveFormat.SampleRate < 8000) or
      (WaveFormat.SampleRate > 192000) or (WaveFormat.BlockAlign <> Channels * SizeOf(SmallInt)) then Exit;
    if (DataSize < 2 * WaveFormat.BlockAlign) or (DataSize mod WaveFormat.BlockAlign <> 0) then Exit;

    SetLength(PCM, DataSize div SizeOf(SmallInt));
    Stream.Position := DataStart;
    Stream.ReadBuffer(PCM[0], DataSize);
    SetLength(Result.Frames, Length(PCM) div Channels);
    for I := 0 to High(Result.Frames) do
    begin
      Result.Frames[I].Left := PCM[I * Channels] / 32768.0;
      Result.Frames[I].Right := PCM[I * Channels + Channels - 1] / 32768.0;
    end;
    Result.SampleRate := WaveFormat.SampleRate;
  finally
    Stream.Free;
  end;
end;

function ReadOptionalSound(const FileName: string): TWaveSound;
begin
  Result := Default(TWaveSound);
  if not FileExists(FileName) then Exit;
  try
    Result := ReadWaveSound(FileName);
  except
    on EStreamError do Result := Default(TWaveSound);
  end;
end;

procedure LoadGaraponSounds;
var
  Directory: string;
begin
  ClearGaraponSounds;
  Directory := ExtractFilePath(GetModuleName(HInstance));
  if Directory = '' then Exit;
  SpinSound := ReadOptionalSound(Directory + SpinSoundFileName);
  LandingSound := ReadOptionalSound(Directory + LandingSoundFileName);
end;

procedure ClearGaraponSounds;
begin
  SpinSound := Default(TWaveSound);
  LandingSound := Default(TWaveSound);
end;

function SampleAt(const Sound: TWaveSound; Seconds: Double; RepeatSound: Boolean): TStereoFrame;
var
  Position, Fraction: Double;
  Index, Next, FrameCount: Integer;
  Whole: Int64;
  Following: TStereoFrame;
begin
  Result := Default(TStereoFrame);
  Position := Seconds * Sound.SampleRate;
  Whole := Trunc(Position);
  Fraction := Position - Whole;
  FrameCount := Length(Sound.Frames);
  if RepeatSound then Whole := Whole mod FrameCount
  else if Whole >= FrameCount then Exit;
  Index := Whole;
  Next := Index + 1;
  if RepeatSound and (Next = FrameCount) then Next := 0;
  Following := Default(TStereoFrame);
  if Next < FrameCount then Following := Sound.Frames[Next];
  Result.Left := Sound.Frames[Index].Left + (Following.Left - Sound.Frames[Index].Left) * Fraction;
  Result.Right := Sound.Frames[Index].Right + (Following.Right - Sound.Frames[Index].Right) * Fraction;
end;

function RenderGaraponAudio(Audio: PFILTER_PROC_AUDIO; const Timeline: TGaraponTimeline): Byte;
var
  Obj: POBJECT_INFO;
  Left, Right, Other: TArray<Single>;
  Rate, I, Channel, DrawIndex: Integer;
  SampleStep, StartSample, Age, Elapsed, Gain: Double;
  Frame, Contact: TStereoFrame;
  HasSpin, HasLanding: Boolean;
begin
  Result := 0;
  Obj := Audio^.Object_;
  if (Obj^.SampleNum < 0) or (Obj^.SampleNum > 1000000) or
    (Obj^.ChannelNum < 1) or (Obj^.ChannelNum > 32) then Exit;
  if Obj^.SampleNum = 0 then Exit(1);

  SetLength(Left, Obj^.SampleNum);
  if Obj^.ChannelNum > 1 then SetLength(Right, Obj^.SampleNum);
  HasSpin := Length(SpinSound.Frames) > 0;
  HasLanding := Length(LandingSound.Frames) > 0;
  if (HasSpin or HasLanding) and (Length(Timeline.Grades) > 0) and (Audio^.Scene <> nil) then
  begin
    Rate := Audio^.Scene^.SampleRate;
    if Rate > 0 then
    begin
      SampleStep := 1 / Rate;
      StartSample := Obj^.SampleIndex;
      for I := 0 to High(Left) do
      begin
        if not Timeline.Locate((StartSample + I) * SampleStep, DrawIndex, Age) then Continue;
        Frame := Default(TStereoFrame);
        if HasSpin then
        begin
          Elapsed := Age + Timeline.ReleaseTime;
          Gain := Timeline.SpinGain(Elapsed);
          if Gain > 0 then
          begin
            // 抽選ごとにループの開始位置をずらす。再生順には依存しない。
            Frame := SampleAt(SpinSound, Elapsed + DrawIndex * 0.713, True);
            Frame.Left := Frame.Left * Gain;
            Frame.Right := Frame.Right * Gain;
          end;
        end;
        if HasLanding and (Age >= Timeline.LandingAge) and (Age < Timeline.SettledAge) then
        begin
          // 胴が減速中でも、最初の接地を起点に1回だけ鳴らす。
          Contact := SampleAt(LandingSound, Age - Timeline.LandingAge, False);
          Frame.Left := EnsureRange(Frame.Left + Contact.Left, -1.0, 1.0);
          Frame.Right := EnsureRange(Frame.Right + Contact.Right, -1.0, 1.0);
        end;
        if Obj^.ChannelNum = 1 then Left[I] := (Frame.Left + Frame.Right) * 0.5
        else
        begin
          Left[I] := Frame.Left;
          Right[I] := Frame.Right;
        end;
      end;
    end;
  end;

  Audio^.SetSampleData(@Left[0], 0);
  if Obj^.ChannelNum > 1 then Audio^.SetSampleData(@Right[0], 1);
  if Obj^.ChannelNum > 2 then
  begin
    SetLength(Other, Obj^.SampleNum);
    for Channel := 2 to Obj^.ChannelNum - 1 do Audio^.SetSampleData(@Other[0], Channel);
  end;
  Result := 1;
end;

end.
