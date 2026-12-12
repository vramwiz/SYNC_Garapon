unit Garapon_Parameters;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// AviUtl2 の設定項目を登録し、コールバック内で妥当な値へ変換する。

interface

uses Garapon_Timeline, Garapon_Renderer, Garapon_Camera;

// DLL 所有の設定項目を表示順に登録する。
procedure RegisterGaraponParameters;
// ホストの設定値を検査し、抽選に必要な時刻と等級列を複製する。
function ReadTimeline: TGaraponTimeline;
// 描画用の部品色を 0xRRGGBB に変換する。
function ReadPalette: TGaraponPalette;
// 登録済みの構図種別を返す。未知の値は全景として扱う。
function ReadViewMode: TGaraponViewMode;
// 背景の選択値を読む。未指定・未知の値は透明背景として扱う。
function ReadShowBackground: Boolean;
// 画像出力の倍率を返す。100% は 1.0。
function ReadOutputScale: Double;

implementation

uses System.Math, AviUtl2FilterTypes, PluginFilterTable;

type
  TTrackId = (tiGrades, tiStart, tiTurnTime, tiTurns, tiPause, tiOutputScale);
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
    (Name: '描画拡大率 (%)'; Initial: 100; Lowest: 25; Highest: 400; Step: 1)
  );
  ColorNames: array[TGaraponPart] of PWideChar =
    ('抽選器本体', '本体の縁・装飾', '台座', 'ハンドル', '受け皿');
  DefaultPalette: TGaraponPalette = ($BC7D47, $9A602F, $845133, $AABBC9, $925933);
  EffectOptions: array[0..Ord(High(TGaraponViewMode)) + 1] of TFILTER_ITEM_SELECT_ITEM = (
    (Name: 'なし'; Value: Ord(gvmWide)),
    (Name: '玉と受け皿にズーム'; Value: Ord(gvmTrayZoom)),
    (Name: '最後に受け皿アップ'; Value: Ord(gvmFinalTray)),
    (Name: '玉を追う'; Value: Ord(gvmFollowBall)),
    (Name: '回転から受け皿へ'; Value: Ord(gvmDrumThenTray)),
    (Name: '受け皿を斜め上から'; Value: Ord(gvmObliqueTray)),
    (Name: nil; Value: 0)
  );

  BackgroundOptions: array[0..2] of TFILTER_ITEM_SELECT_ITEM = (
    (Name: 'なし'; Value: 0),
    (Name: 'あり'; Value: 1),
    (Name: nil; Value: 0)
  );

var
  ResultsItem: TFILTER_ITEM_STRING;
  EffectItem, BackgroundItem: TFILTER_ITEM_SELECT;
  Tracks: array[TTrackId] of TFILTER_ITEM_TRACK;
  Colors: array[TGaraponPart] of TFILTER_ITEM_COLOR;
  TimeGroup, ColorGroup: TFILTER_ITEM_GROUP;

procedure RegisterTrack(Id: TTrackId);
begin
  with TrackDefinition[Id] do AddTrack(Tracks[Id], Name, Initial, Lowest, Highest, Step);
end;

procedure RegisterGaraponParameters;
var
  Track: TTrackId;
  Part: TGaraponPart;
  Color: Cardinal;
begin
  AddString(ResultsItem, '抽選結果', '5,5,3,5,1,2');
  RegisterTrack(tiGrades);
  AddSelect(EffectItem, '演出', Ord(gvmWide), @EffectOptions[0]);
  AddSelect(BackgroundItem, '背景', 0, @BackgroundOptions[0]);
  RegisterTrack(tiOutputScale);
  AddGroup(TimeGroup, '時間設定', 1);
  for Track := tiStart to tiPause do RegisterTrack(Track);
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

function ReadViewMode: TGaraponViewMode;
var
  Value: Integer;
begin
  Value := EffectItem.Value;
  if (Value < Ord(Low(TGaraponViewMode))) or (Value > Ord(High(TGaraponViewMode))) then
    Exit(gvmWide);
  Result := TGaraponViewMode(Value);
end;

function ReadShowBackground: Boolean;
begin
  Result := BackgroundItem.Value = 1;
end;

function ReadOutputScale: Double;
begin
  Result := ReadTrack(tiOutputScale) / 100;
end;

end.
