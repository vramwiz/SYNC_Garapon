# ライセンスと共通基盤の由来

福引き演出（SYNC_Garapon） Copyright (c) 2026 VRAMの魔術師

本体は GNU General Public License v3.0（GPL-3.0-only）です。[ライセンス全文](LICENSE)

## AviUtl ExEdit2 Plugin SDK

- Copyright (c) 2025 Kenkun
- ライセンスは MIT。対象は `Source/Lib/AviUtl2FilterTypes.pas` の SDK 型定義とコールバックの ABI 定義。[MIT ライセンス全文](ThirdParty/LICENSE.AviUtl2-SDK.txt)

## 継承元

- SYNC_WeatherFX から Delphi の Win64 プロジェクト設定、DLL の公開関数、SDK 型、フィルターテーブルの共通登録処理を継承しています。
- SYNC_Sanpai の配布 ZIP 作成手順を、SYNC_Garapon の構成に合わせて使用しています。
- 共通登録処理の由来は SYNC_AquaFX、SYNC_ParticleFX、SYNC_Mine、Syncroh2 / SYNC_Lyrics です。Win64 のビルド設定とビルドイベントは SYNC_PhotoShot に由来します。
