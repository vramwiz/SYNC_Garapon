unit Garapon_Parameters;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// AviUtl2 の設定項目を登録し、コールバック内で妥当な値へ変換する。

interface

uses Garapon_Timeline, Garapon_Renderer;

// DLL 所有の設定項目を表示順に登録する。
procedure RegisterGaraponParameters;
// ホストの現在値を複製する。文字列項目のポインターは保持しない。
function ReadTimeline: TGaraponTimeline;
function ReadPalette: TGaraponPalette;
function ReadVolume: Double;
function ReadFocusTray: Boolean;

implementation

uses System.Math, AviUtl2FilterTypes, PluginFilterTable;

type
  TTrackId = (tiGrades, tiStart, tiTurnTime, tiTurns, tiPause, tiVolume);
  TTrackDefinition = record
    Name: PWideChar;
    Initial, Lowest, Highest, Step: Double;
  end;

const
  TrackDefinition: array[TTrackId] of TTrackDefinition = (
    (Name: '等級数'; Initial: 5; Lowest: 5; Highest: 10; Step: 1),
    (Name: '開始待ち時間'; Initial: 1; Lowest: 0; Highest: 600; Step: 0.01),
    (Name: '1回転の時間'; Initial: 1; Lowest: 0.01; Highest: 60; Step: 0.01),
    (Name: '回転数'; Initial: 3; Lowest: 1; Highest: 100; Step: 1),
    (Name: '排出後待ち時間'; Initial: 2; Lowest: 0; Highest: 600; Step: 0.01),
    (Name: '音量'; Initial: 40; Lowest: 0; Highest: 100; Step: 0.01)
  );
  ColorNames: array[TGaraponPart] of PWideChar =
    ('抽選器本体', '本体の縁・装飾', '台座', 'ハンドル', '受け皿');
  DefaultPalette: TGaraponPalette = ($BC7D47, $9A602F, $845133, $AABBC9, $925933);
  EFFECT_NONE = 0;
  EFFECT_CLOSE_UP = 1;
  EffectOptions: array[0..2] of TFILTER_ITEM_SELECT_ITEM = (
    (Name: 'なし'; Value: EFFECT_NONE),
    (Name: '玉と受け皿にズーム'; Value: EFFECT_CLOSE_UP),
    (Name: nil; Value: 0)
  );

var
  ResultsItem: TFILTER_ITEM_STRING;
  EffectItem: TFILTER_ITEM_SELECT;
  Tracks: array[TTrackId] of TFILTER_ITEM_TRACK;
  Colors: array[TGaraponPart] of TFILTER_ITEM_COLOR;
  TimeGroup, SoundGroup, ColorGroup: TFILTER_ITEM_GROUP;

procedure RegisterTrack(Id: TTrackId);
begin
  with TrackDefinition[Id] do AddTrack(Tracks[Id], Name, Initial, Lowest, Highest, Step);
end;

procedure RegisterGaraponParameters;
var
  Part: TGaraponPart;
  Color: Cardinal;
begin
  AddString(ResultsItem, '抽選結果', '5,5,3,5,1,2');
  RegisterTrack(tiGrades);
  AddSelect(EffectItem, '演出', EFFECT_NONE, @EffectOptions[0]);
  AddGroup(TimeGroup, '時間設定', 1);
  RegisterTrack(tiStart);
  RegisterTrack(tiTurnTime);
  RegisterTrack(tiTurns);
  RegisterTrack(tiPause);
  AddGroup(SoundGroup, '効果音', 1);
  RegisterTrack(tiVolume);
  AddGroup(ColorGroup, '抽選器の配色', 0);
  for Part := Low(TGaraponPart) to High(TGaraponPart) do
  begin
    Color := DefaultPalette[Part];
    AddColor(Colors[Part], ColorNames[Part], Byte(Color and $FF),
      Byte((Color shr 8) and $FF), Byte(Color shr 16));
  end;
end;

function ReadTrack(Id: TTrackId): Double;
begin
  Result := Tracks[Id].Value;
  with TrackDefinition[Id] do
    if IsNan(Result) or IsInfinite(Result) then Result := Initial
    else Result := EnsureRange(Result, Lowest, Highest);
end;

function ReadTimeline: TGaraponTimeline;
begin
  Result.GradeCount := Round(ReadTrack(tiGrades));
  Result.Grades := ParseGrades(ResultsItem.Value, Result.GradeCount);
  Result.StartWait := ReadTrack(tiStart);
  Result.SetTiming(ReadTrack(tiTurnTime), ReadTrack(tiPause), Round(ReadTrack(tiTurns)));
end;

function ReadPalette: TGaraponPalette;
var
  Part: TGaraponPart;
begin
  for Part := Low(TGaraponPart) to High(TGaraponPart) do
    with Colors[Part] do Result[Part] := (Cardinal(R) shl 16) or (Cardinal(G) shl 8) or B;
end;

function ReadVolume: Double;
begin
  Result := ReadTrack(tiVolume) / 100;
end;

function ReadFocusTray: Boolean;
begin
  Result := EffectItem.Value = EFFECT_CLOSE_UP;
end;

end.
