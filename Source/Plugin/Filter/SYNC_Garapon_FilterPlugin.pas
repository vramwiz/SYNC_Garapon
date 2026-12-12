unit SYNC_Garapon_FilterPlugin;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only
// 福引き演出をメディアオブジェクトとして登録し、映像と音声をホストへ渡す。

interface

uses AviUtl2FilterTypes;

const
  GARAPON_REQUIRED_VERSION = 2011600;

// DLL 所有のテーブルを返す。呼出側で解放しない。
function GetGaraponFilterTable: PFILTER_PLUGIN_TABLE;

implementation

uses
  System.Math, System.SysUtils, System.SyncObjs, Winapi.Windows, PluginFilterTable,
  Garapon_Timeline, Garapon_Camera, Garapon_Renderer, Garapon_Audio, Garapon_Parameters;

type
  TGaraponSession = class
  private
    FLock: TCriticalSection;
    FRenderer: TGaraponRenderer;
    FRenderDensity: Integer;
  public
    // 1エフェクトのロックと、描画時に必要な解像度で生成する描画器の寿命を管理する。
    constructor Create;
    destructor Destroy; override;
    // 今回のホスト呼び出しへ画像を渡す。ホストのポインターは呼び出し中だけ借用する。
    function Render(Video: PFILTER_PROC_VIDEO): Byte;
  end;

var
  TableReady: Boolean;

constructor TGaraponSession.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
end;

destructor TGaraponSession.Destroy;
begin
  FRenderer.Free;
  FLock.Free;
  inherited;
end;

function TGaraponSession.Render(Video: PFILTER_PROC_VIDEO): Byte;
var
  Timeline: TGaraponTimeline;
  Palette: TGaraponPalette;
  State: TGaraponFrame;
  Camera: TGaraponCamera;
  ShowBackground: Boolean;
  OutputScale: Double;
  Density, Width, Height: Integer;
  Pixels: PPIXEL_RGBA;
begin
  Timeline := ReadTimeline;
  Palette := ReadPalette;
  State := EvaluateFrame(Timeline, Video^.Object_^.Time);
  Camera := EvaluateCamera(Timeline, State, ReadViewMode);
  ShowBackground := ReadShowBackground;
  OutputScale := ReadOutputScale;
  Width := Round(GARAPON_OUTPUT_WIDTH * OutputScale);
  Height := Round(GARAPON_OUTPUT_HEIGHT * OutputScale);
  // 部品の解像度は4K相当までの整数倍とし、倍率の変化で再生成する頻度とメモリ使用量を抑える。
  Density := Min(2 * GARAPON_BASE_DENSITY, Ceil(GARAPON_BASE_DENSITY * OutputScale));
  FLock.Acquire;
  try
    if (FRenderer = nil) or (FRenderDensity <> Density) then
    begin
      FreeAndNil(FRenderer);
      FRenderer := TGaraponRenderer.Create(Density);
      FRenderDensity := Density;
    end;
    Pixels := FRenderer.Render(Palette, State, Camera, Timeline.GradeCount, ShowBackground,
      Width, Height);
    // ホストのコピーが終わるまで、同じ描画器によるバッファの上書きを防ぐ。
    Video^.SetImageData(Pixels, Width, Height);
    Result := 1;
  finally
    FLock.Release;
  end;
end;

function GaraponVideo(Video: PFILTER_PROC_VIDEO): Byte; cdecl;
begin
  Result := 0;
  if (Video = nil) or (Video^.Object_ = nil) or (Video^.UserData = nil) or
    not Assigned(Video^.SetImageData) then Exit;
  try
    Result := TGaraponSession(Video^.UserData).Render(Video);
  except
    on E: Exception do OutputDebugString(PWideChar('SYNC_Garapon video: ' + E.Message));
  end;
end;

function GaraponAudio(Audio: PFILTER_PROC_AUDIO): Byte; cdecl;
begin
  Result := 0;
  if (Audio = nil) or (Audio^.Object_ = nil) or not Assigned(Audio^.SetSampleData) then Exit;
  try
    Result := RenderGaraponAudio(Audio, ReadTimeline);
  except
    on E: Exception do OutputDebugString(PWideChar('SYNC_Garapon audio: ' + E.Message));
  end;
end;

function CreateGarapon(EffectID: Int64): Pointer; cdecl;
begin
  Result := nil;
  try
    Result := TGaraponSession.Create;
  except
    on E: Exception do OutputDebugString(PWideChar('SYNC_Garapon create: ' + E.Message));
  end;
end;

procedure DestroyGarapon(EffectID: Int64; UserData: Pointer); cdecl;
begin
  try
    TGaraponSession(UserData).Free;
  except
    on E: Exception do OutputDebugString(PWideChar('SYNC_Garapon destroy: ' + E.Message));
  end;
end;

function GetGaraponFilterTable: PFILTER_PLUGIN_TABLE;
begin
  if not TableReady then
  begin
    SetupPluginTable(FILTER_FLAG_VIDEO or FILTER_FLAG_AUDIO or FILTER_FLAG_INPUT or
      FILTER_FLAG_USERDATA, '福引き演出', 'SYNC', '福引き演出 / SYNC_Garapon v1.0.3',
      GaraponVideo, GaraponAudio);
    RegisterGaraponParameters;
    GetPluginTable^.Func_Create := CreateGarapon;
    GetPluginTable^.Func_Destroy := DestroyGarapon;
    TableReady := True;
  end;
  Result := GetPluginTable;
end;

end.
