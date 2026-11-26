unit Garapon_Audio;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 木の胴で玉が転がる音と排出・衝突音を、絶対サンプル位置から合成する。

interface

uses AviUtl2FilterTypes, Garapon_Timeline;

// ホストの絶対サンプル位置からチャンネル別の32-bit PCMを生成する。
// Volume は0..1。有効な要求は1を返し、ホスト所有のバッファは保持しない。
function RenderGaraponAudio(Audio: PFILTER_PROC_AUDIO; const Timeline: TGaraponTimeline;
  Volume: Double): Byte;

implementation

uses System.Math;

type
  TContactTimes = array[0..MAX_TRAY_BALLS - 2] of Double;

function Tone(Frequency, Age: Double): Double; inline;
begin
  Result := Sin(2 * Pi * Frequency * Age);
end;

function Impact(Age, Pitch, Decay: Double): Double;
var
  Envelope: Double;
begin
  Result := 0;
  if (Age < 0) or (Age >= 0.12) then Exit;
  Envelope := Min(1.0, Age * 3100) * Exp(-Age * Decay) *
    Min(1.0, (0.12 - Age) * 110);
  Result := Envelope * (0.50 * Tone(Pitch, Age) + 0.27 * Tone(Pitch * 1.62, Age) +
    0.15 * Tone(Pitch * 2.43, Age) + 0.08 * Tone(Pitch * 3.74, Age));
end;

function Variation(Index, Salt: Integer): Double; inline;
var
  Value: Int64;
begin
  Value := (Int64(Index) + 37) * 26753 + (Int64(Salt) + 19) * 53411;
  Result := ((Value * 48271 xor (Value shr 3)) mod 65521) / 65521.0;
end;

function Rattle(Elapsed, Duration, BrakeTime, Turns: Double; DrawIndex: Integer): Double;
var
  Tick, I: Integer;
  Rate, LocalTime, Pitch, Strength: Double;
begin
  Result := 0;
  Rate := EnsureRange(11 + (Turns / Duration) * 8, 11.0, 33.0);
  Tick := Floor(Elapsed * Rate);
  for I := Max(0, Tick - 4) to Tick do
  begin
    LocalTime := Elapsed - (I + 0.66 * Variation(I, DrawIndex)) / Rate;
    Pitch := 385 + 690 * Variation(I, DrawIndex + 1);
    Strength := 0.11 + 0.19 * Variation(I, DrawIndex + 2);
    Result := Result + Strength * Impact(LocalTime, Pitch, 69) +
      0.10 * Impact(LocalTime - 0.012, Pitch * 0.66, 58);
  end;
  Result := Result * Min(1.0, Elapsed * 19) * Min(1.0, (Duration - Elapsed) / BrakeTime);
end;

function SampleValue(const Timeline: TGaraponTimeline; const Contacts: TContactTimes;
  Seconds, Volume: Double): Single;
var
  DrawIndex, I: Integer;
  Age, Value: Double;
begin
  Result := 0;
  if not Timeline.Locate(Seconds, DrawIndex, Age) then Exit;
  Value := 0;
  if Age < Timeline.ReleaseLead then
    Value := Rattle(Age + Timeline.ReleaseTime, Timeline.SpinTime,
      Timeline.ReleaseLead - Timeline.MouthTime, Timeline.Turns, DrawIndex);
  if (Age >= 0) and (Age < Timeline.SettledAge) then
  begin
    Value := Value + 0.36 * Impact(Age, 745, 95) +
      0.18 * Impact(Age - Timeline.MouthTime, 1280, 91) +
      0.54 * Impact(Age - Timeline.LandingAge, 515, 57) +
      0.24 * Impact(Age - Timeline.ReboundAge, 693, 82) +
      0.08 * Impact(Age - Timeline.RollingAge, 883, 97);
    if Age >= Contacts[0] then
      for I := 0 to Min(DrawIndex, Length(Contacts)) - 1 do
        Value := Value + (0.30 / (1 + 0.47 * I)) *
          Impact(Age - Contacts[I], 1300 + I * 97, 82);
  end;
  Result := EnsureRange(Value, -1.0, 1.0) * Volume;
end;

function RenderGaraponAudio(Audio: PFILTER_PROC_AUDIO; const Timeline: TGaraponTimeline;
  Volume: Double): Byte;
var
  Obj: POBJECT_INFO;
  Channel, I, Rate: Integer;
  Samples: TArray<Single>;
  Start, Step: Double;
  Contacts: TContactTimes;
begin
  Result := 0;
  Obj := Audio^.Object_;
  if (Obj^.SampleNum < 0) or (Obj^.SampleNum > 1000000) or
    (Obj^.ChannelNum < 1) or (Obj^.ChannelNum > 32) then Exit;
  if Obj^.SampleNum = 0 then Exit(1);
  SetLength(Samples, Obj^.SampleNum);
  if (Volume > 0) and (Length(Timeline.Grades) > 0) and (Audio^.Scene <> nil) then
  begin
    Rate := Audio^.Scene^.SampleRate;
    if Rate > 0 then
    begin
      Start := Obj^.SampleIndex;
      Step := 1 / Rate;
      for I := Low(Contacts) to High(Contacts) do Contacts[I] := Timeline.ContactAge(I);
      for I := 0 to High(Samples) do
        Samples[I] := SampleValue(Timeline, Contacts, (Start + I) * Step, Volume);
    end;
  end;
  for Channel := 0 to Obj^.ChannelNum - 1 do
    Audio^.SetSampleData(@Samples[0], Channel);
  Result := 1;
end;

end.
