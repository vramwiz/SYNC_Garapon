# SYNC_Garapon の配布ZIP

配布対象の Win64 Release を用意し、使用するタグとカタログの末尾バージョンを合わせます。v1.0.1 の配布 ZIP には、回転音と着地音の WAV を同梱します。公開日はカタログの `release_date` に設定します。

ハッシュには [xxHash 公式 Windows 64ビット版 v0.8.4](https://github.com/Cyan4973/xxHash/releases/download/v0.8.4/xxhsum_win64_v0_8_4.zip) の xxhsum.exe を使用します。Win64\Dependencies\xxHash-0.8.4 に置くか、PATH に登録します。

~~~bat
Setup\make_release_zip.bat
~~~

通常は C:\ProgramData\aviutl2\Plugin\SYNC_Garapon から本体を読み込みます。別の場所を指定する場合は次のように実行します。

~~~bat
Setup\make_release_zip.bat -ReleaseDirectory "D:\Release\SYNC_Garapon" -XxhsumPath "D:\Tools\xxhsum.exe"
~~~

Release の出力フォルダーには `SYNC_Garapon.auf2`、`Garapon_Spin.wav`、`Garapon_Landing.wav` が必要です。
`Setup` に SYNC_Garapon.zip を作成し、SYNC_Garapon.catalog.json に梱包済みAUF2の XXH3-128 を記録します。

## ZIPの内容

~~~text
SYNC_Garapon/
  SYNC_Garapon.auf2
  Garapon_Spin.wav
  Garapon_Landing.wav
  README.md
  LICENSE
  COMPONENT_NOTICES.md
~~~

同梱READMEはリポジトリのREADMEから生成し、画像はリポジトリの main ブランチにある表示例を参照します。GitHubのリリースには、ZIPとカタログJSONの両方を添付します。
