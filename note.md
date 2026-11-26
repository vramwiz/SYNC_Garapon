# SYNC_Garapon 作業ノート

## プロジェクトの前提

- Delphi プロジェクト名は SYNC_Garapon、グループは SYNC、日本語プラグイン名は福引き演出。
- SYNC_WeatherFX の Win64 プロジェクト、SDK 型、設定項目の登録処理および共通の作業手順を引き継ぐ。
- 本番は SYNC_Garapon.dproj / SYNC_Garapon.auf2 の1つ。
- `setup` は SYNC_WeatherFX からファイル名と内容をそのままコピーした。配布処理とカタログは WeatherFX 向け。

## ビルド

- Delphi 37.0 / Win64。IDE では `SYNC_Garapon.dproj` を直接開く。
- プロジェクトルートで `rsvars.bat` を呼び、MSBuild で Debug / Release の両方を実行する。警告0・エラー0と AUF2 の更新を確認し、最後に Release を配置する。

```powershell
cmd /c 'call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat" && msbuild SYNC_Garapon.dproj /t:Build /p:Config=Debug /p:Platform=Win64'
cmd /c 'call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat" && msbuild SYNC_Garapon.dproj /t:Build /p:Config=Release /p:Platform=Win64'
```

全体を再ビルドしてログを残す手順

```powershell
New-Item -ItemType Directory -Path Win64\BuildLogs -Force | Out-Null
cmd /c 'call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat" && msbuild SYNC_Garapon.dproj /t:Rebuild /p:Config=Debug /p:Platform=Win64 /fl /flp:"logfile=Win64\BuildLogs\Debug.log;verbosity=normal;encoding=UTF-8"'
cmd /c 'call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat" && msbuild SYNC_Garapon.dproj /t:Rebuild /p:Config=Release /p:Platform=Win64 /fl /flp:"logfile=Win64\BuildLogs\Release.log;verbosity=normal;encoding=UTF-8"'
```

## ビルド後イベントとプロジェクト登録

- 出力先は Debug / Release 共通で `C:\ProgramData\aviutl2\Plugin\SYNC_Garapon\`。DLL を `SYNC_Garapon.auf2` へコピーし、成功後に DLL を削除する。Release では RSM も削除する。
- イベントはコピー元の一行の `copy ... && del ...` を維持する。後続コマンドが `if` の条件内へ取り込まれる `&&if errorlevel ...` の連結へ戻さない。
- DCU は `Win64\Debug\DCU` / `Win64\Release\DCU`。AUF2 の更新時刻・サイズと、DLL / Release RSM が残っていないことを確認する。
- デバッガーホストは両構成とも `D:\aviutl2_v2.1.16\aviutl2.exe`。
- ユニット追加時は `.dpr` の `in` と `.dproj` の `DCCReference` を両方更新する。現在の検索パスは `Source\Common`、`Source\Lib`、`Source\Lib\FilterTable`、`Source\Plugin\Filter`。
- 開いている `.dpr` / `.dproj` を外部更新した場合は、IDE で開き直して参照を読み込む。古い内容で保存して追加ユニットの参照を失わないようにする。
- MSBuild 成功と IDE の Code Insight・メッセージ表示は区別する。IDE 内のビルドを未確認なら、確認済みと報告しない。

## ソース配置

- `SYNC_Garapon.dpr` は DLL の初期化・終了・最低対応バージョン・エクスポートを担当する。
- `Source/Plugin/Filter` はオブジェクト登録、ホストとの画像・音声入出力、設定項目を担当する。
- `Source/Common/Garapon_Timeline.pas` は抽選結果の解析、回転角、玉の位置と衝突時刻を求める。映像はオブジェクト内経過秒、音声はオブジェクト内サンプル位置から同じタイムラインを評価する。
- `Source/Common/Garapon_Raster.pas` は RGBA サーフェスを扱う。 `Garapon_Renderer.pas` は配色に応じて胴・台座・受け皿を描き、フレームごとに回転と玉を合成する。 `Garapon_Audio.pas` は各動作に対応する PCM を生成する。
- `Source/Lib` の共通登録処理は WeatherFX から継承した。SDK 型は音声用 ABI を追加した。[AviUtl ExEdit2 Plugin SDK のヘッダー](https://github.com/aviutl2/aviutl2_sdk_mirror/blob/main/include/aviutl2_sdk/filter2.h)

## コメント・分割・文字コード

- ユニット先頭に目的と責務を書く。
- 公開処理には入力、出力、重要な副作用を記載する。必要に応じて値の単位、状態の有効範囲、所有権、保存対象も明記する。
- ホストの画像・テーブル・項目ポインター、描画バッファ、キャッシュは、誰が保持・解放するかを書く。コードをそのまま言い換えるコメントは避ける。
- 日本語を含む `.pas` / `.dpr` / Windows PowerShell 用 `.ps1` は UTF-8 BOM 付きとし、改行は CRLF にする。
- 1ユニットは約1,500行を目安に責務で分割する。UI・描画・データ処理を分け、フォームの `.pas` と `.dfm` は同じフォルダーへ置く。
- SDK 型の順序・サイズ・配置を変更する場合は公式定義と照合する。ホスト所有ポインターをコールバックの外へ保存せず、DLL 境界へ例外を漏らさない。

## 検査とアプリ操作

- 通常のビルド・検査では AviUtl2 と IDE を起動・操作しない。画面操作はユーザーから明示依頼がある場合に行う。
- 本体を検査する場合は同じ本番 AUF2 を読み込む。検査用の別プラグインは追加しない。
- コピー元プロジェクト、ユーザーの AUP2、他のプラグインは変更しない。

本番 AUF2 の映像・音声コールバックを検査する。 `-ImageDirectory` を指定するとシークや最終状態の検査画像も保存する。

```powershell
.\Tests\run_tests.ps1 -ImageDirectory Win64\Verification\Images
```

2026-11-26 初版の検査記録

- Win64 Debug と Release を既定の出力先へビルドし、警告0・エラー0を確認した。
- 検査 EXE で不正な入力、逆シーク、11個目以降の入れ替え、玉の接触、音量と無音を確認した。Debug と Release の検査画像5枚と、初期設定の音声12秒分が一致した。
- Release の画像処理は回転中の120フレームで平均約3.2 ms/フレーム。検査 EXE でホストへの画像コピーを含めて計測した。
- 配置済みの Release AUF2 は 1,709,056 バイト。画面上の操作と動画書き出しは未確認。

2026-11-26 排出タイミングとズーム演出の調整

- 排出口が停止位置の15度以内に入った後、停止より最大0.11秒前に玉と排出音を出す。胴が回転している間は玉の座標と開口のマスクを回転に追従させる。
- レバーを銀色の金属調にした。「演出」は初期値が「なし」。ズームを選ぶと排出前から玉と受け皿へ寄り、最後の結果を拡大して保持する。出力画像の寸法は全景・ズームともに780×520。
- Win64 Debug / Release は警告0・エラー0。両構成の検査画像8枚と音声12秒分が一致した。Release のズーム・排出区間は画像コピー込みで平均4.66 ms/フレーム。既定フォルダーの Release AUF2 は 1,712,640 バイトに更新した。

2026-11-26 回転中に玉が完全に離れるよう調整

- 既定の排出開始を停止0.25秒前、排出口からの離脱を停止0.17秒前にした。離脱点から受け皿までは胴の角度と独立した軌道で落下する。回転が短い場合は押し出し時間も縮める。
- 停止までの減速区間を延ばし、排出口の向きと回転量を確保した。ズームでは早い段階の排出口が上端で切れないよう、玉が離れる時点で寄り切る。
- Win64 Debug / Release は警告0・エラー0。既定設定の30 fpsで、玉が離れて胴がまだ停止位置の1.5度以上手前にある映像が4フレーム以上あることを確認した。両構成で検査画像10枚と音声12秒分が一致した。既定フォルダーの Release AUF2 は 1,713,152 バイト。

## AviUtl2カタログ登録時の共通ルール

1. **概要は35文字以内。** `Setup/*.catalog.json` の `summary` は、JSONのエスケープ表記ではなく実際の表示文字列を数える。機能の詳細や補足は概要に詰め込まず、説明・READMEに記載する。
2. **既存タグを優先する。** [公開カタログの `index.json`](https://github.com/Neosku/aviutl2-catalog-data/blob/main/index.json) で、同じ製品や近い用途に使われているタグの表記を確認し、用途を表すものだけを選ぶ。同義語を重ねたり、製品ごとに新しいタグを量産したりしない。
3. **配布専用フォルダー単位で導入・削除する。** ZIP内を製品専用フォルダーにまとめ、ダウンロード・展開後の配置はフォルダーの `copy` 1件、アンインストールはその専用フォルダーだけを指定する `delete` 1件を基本とする。共有フォルダーや、ユーザー素材・設定を含むフォルダーは一括削除しない。既存パッケージで変更する際は、配布ZIPの配置とセットアップスクリプトの検証条件も確認し、整合しない場合は既存の手順を維持する。
