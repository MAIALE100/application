# Camera local test installer

[導入ZIPをダウンロード](https://github.com/MAIALE100/application/raw/refs/heads/feat/reusable-street-camera/tools/camera-local-install/flecity-camera-local-install.zip)

GitHubへログインしたブラウザーでダウンロードし、**すべて展開**してから
中の `camera-install.cmd` を実行してください。このディレクトリーのスクリプトは
レビュー用のコピーです。配置にはZIPに同梱されたカメラ本体が必要です。

導入先は今回ユーザーが確認した
`D:\FiveM_Test_Server\txData\Qbox_D233FD.base\resources\flecity_camera`。
既存カメラ全体をresources外へバックアップし、既存config.luaを保持します。
`screenshot-basic`がない場合やチェックサム不一致、重複リソース、リンクのある
配置先では書込み前に停止します。server.cfgや他のリソースは変更せず、
サーバー／txAdminの操作も行いません。

配置後、txAdminで次を実行します。

```text
refresh
ensure screenshot-basic
ensure flecity_camera
```

既存カメラの更新で既に起動している場合は、最後に `restart flecity_camera`。
ゲーム内で徒歩の状態から `/streetcam` を使います。

## 検証

PowerShell 7.5.4/Linuxの使い捨てフォルダーで11ケースPASS:
読み取り確認、新規配置の10ファイル検証、バックアップとconfigのバイト単位保持、
依存不足、重複、破損ファイル、不正なチェックサムパス、リンク拒否、
空白と角括弧を含むパス、初回／更新時の最終検証失敗からの復元。
Windows PowerShell 5.1互換の構文を使用していますが、Windows上での実行は未実施。
利用者PCへの実配置とFiveM実機の画質・撮影も未実施です。

カメラ本体は固定コミット `6cce342ac8ab890f22225543b5fc0f5619f77871`。
後からGitHubの変更を自動取得するものではありません。
これはローカルテスト用の導入物で、運営提出・本番リリース用ZIPではありません。
