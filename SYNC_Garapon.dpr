library SYNC_Garapon;

// Copyright (c) 2026 VRAMの魔術師
// SPDX-License-Identifier: GPL-3.0-only

// 福引き演出の AviUtl2 DLL 境界。登録と終了の入口を公開する。
// Delphi 例外は C コールバックの外へ漏らさない。

{$ALIGN 8}

uses
  AviUtl2FilterTypes in 'Source\Lib\AviUtl2FilterTypes.pas',
  PluginFilterTable in 'Source\Lib\FilterTable\PluginFilterTable.pas',
  Garapon_Timeline in 'Source\Common\Garapon_Timeline.pas',
  Garapon_Audio in 'Source\Common\Garapon_Audio.pas',
  Garapon_Camera in 'Source\Common\Garapon_Camera.pas',
  Garapon_Raster in 'Source\Common\Garapon_Raster.pas',
  Garapon_Venue in 'Source\Common\Garapon_Venue.pas',
  Garapon_Oblique in 'Source\Common\Garapon_Oblique.pas',
  Garapon_Renderer in 'Source\Common\Garapon_Renderer.pas',
  Garapon_Parameters in 'Source\Plugin\Filter\Garapon_Parameters.pas',
  SYNC_Garapon_FilterPlugin in 'Source\Plugin\Filter\SYNC_Garapon_FilterPlugin.pas';

{$R *.res}

// ホストのバージョンを確認し、DLL 所有の登録テーブルと音源を初期化する。
// 非対応バージョンと初期化失敗は 0 を返す。
function InitializePlugin(Version: Cardinal): Byte; cdecl;
begin
  Result := 0;
  try
    if Version < GARAPON_REQUIRED_VERSION then Exit;
    GetGaraponFilterTable;
    LoadGaraponSounds;
    Result := 1;
  except
    // 初期化失敗は戻り値でホストへ伝える。
  end;
end;

// 共有の音源を解放する。描画資源は func_destroy でエフェクトごとに解放する。
procedure UninitializePlugin; cdecl;
begin
  ClearGaraponSounds;
end;

// 公式 SDK 形式の最低対応バージョン番号を返す。
function RequiredVersion: Cardinal; cdecl;
begin
  Result := GARAPON_REQUIRED_VERSION;
end;

// DLL 所有の登録テーブルを返す。取得失敗時は nil を返す。
function GetFilterPluginTable: PFILTER_PLUGIN_TABLE; cdecl;
begin
  Result := nil;
  try
    Result := GetGaraponFilterTable;
  except
    // 登録失敗時はテーブルを返さずホスト側へ判断を委ねる。
  end;
end;

exports
  RequiredVersion name 'RequiredVersion',
  InitializePlugin name 'InitializePlugin',
  UninitializePlugin name 'UninitializePlugin',
  GetFilterPluginTable name 'GetFilterPluginTable';

begin
end.
