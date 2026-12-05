# Flecity Camera — 0.1.0-dev

街中の撮影用の独立カメラと、ほかのカメラへ流用する映像調整エンジン。
開発・レビュー用です。FiveM実機での画質検証は未実施。本番導入・運営提出は行いません。

## 最初にできること

- 手持ち位置のカメラ、画角20〜85°、マウスで構図・ホイールでズーム。
- ピント距離0.3〜100m、中央の被写体に一度合わせるオートフォーカス、
  ぼかし量とくっきりする範囲。追従AFではありません。
- 明るさ、鮮やかさ、暖色／寒色、ナチュラル・ウォーム・クール・フィルム・モノクロ。
- 調整はゲーム側のカメラとtimecycleに適用。NUIのCSSで映像を加工する方式ではありません。
- screenshot-basicでJPEG撮影。撮影UIを隠した確認後にキャプチャし、
  NUIのIndexedDBへ保存。この端末に最大12枚、上限では最古の写真を置換。
  アルバムで拡大・確認付き削除。リソース再起動後も同じ端末で閲覧できます。
- カメラ終了時に画角・timecycleを復元。プレイヤーの座標・所持品・お金は変更しません。
  フリーカメラ、無敵化、サーバーの時刻／天候変更も行いません。

## テストサーバーで使う

1. このPRの `flecity_camera` フォルダーだけをテスト用resourcesへ配置。
   BASE用の `base-update.cmd` はこのリソースを導入するものではありません。
2. 撮影には別途 [screenshot-basic](https://github.com/citizenfx/screenshot-basic) が必要です。
   既存リソースを勝手にインストール・置換せず、構成を確認してください。
3. txAdminコンソールで `refresh` → `ensure screenshot-basic` → `ensure flecity_camera`。
   継続導入するserver.cfgの編集・本番での操作は今回の範囲外です。
4. 徒歩で、電話やほかのカメラを閉じ、チャットで `/streetcam`。

操作:

| 操作 | 動作 |
| --- | --- |
| マウス | 構図を動かす |
| ホイール | ズーム |
| F | 画面中央の被写体にピントを合わせる |
| Tab | 調整パネルを開き、カーソル操作へ |
| 「構図に戻る」 | パネルを閉じてマウスで構図を操作 |
| Enter / シャッターボタン | 撮影 |
| Esc / 「終了」 / 再度streetcam | カメラ終了 |

調整パネル内ではTabは通常のキーボードフォーカス移動です。
車内・死亡中・別カメラ使用中・ほかのNUI操作中は開始しません。
開いている間は移動と攻撃を無効にし、プレイヤーを各フレームでローカル非表示にします。
死亡・キャラクター変更・ポーズ・別カメラへの切替・リソース停止で終了します。

写真はこの端末／サーバーのNUI保存領域だけにあります。電話ギャラリーや別端末には同期せず、
外部アップロード・サーバー保存・画像のサーバーイベント送信をしません。
NUIキャッシュ消去で失われることがあり、永続バックアップではありません。
容量不足・保存禁止時は成功表示せずエラーを出します。
設定はセッション内のみ保持し、写真に撮影時の設定を添付します。

## 共通部分をほかのカメラへ流用する

構成:

| ファイル | 責務 |
| --- | --- |
| shared/settings.lua | 設定の型・範囲・プリセット。副作用なし |
| client/effects.lua | 既存scripted cameraへDoF・画角・色調を適用する共通エンジン |
| client/standalone.lua | 独立カメラの作成・操作・撮影・終了 |
| web/ | 独立版UIと端末アルバム |

LB Phone/PuriPhotoなどの既存アプリはまだ変更していません。
それぞれのカメラ開始／終了処理に小さなアダプターを加える方針です。
共通エンジンはカメラを作成・描画・破棄しません。受け取るのは
`DoesCamExist` で確認できる **scripted camera handle** です。
通常のゲームプレイカメラや、ハンドル非公開の電話APIへ直接対応したという意味ではありません。
電話側がハンドルを公開しない場合は、対応APIを確認してから接続方法を決めます。

クライアントexports（サーバーAPIではありません）:

```lua
-- 呼出元リソースが作成したカメラを渡す。
local token, settingsOrError = exports.flecity_camera:Acquire(cam, {
    filter='film', fov=45, focus=6, focusWidth=2, blur=0.5,
    exposure=0.25, saturation=1, warmth=0
})
if not token then
    -- CAMERA_BUSY / INVALID_CAMERA / INVALID_SETTINGS / EFFECT_UNAVAILABLE
    return
end
local settings, err = exports.flecity_camera:Update(token, {exposure=0.5})
-- 呼出元がカメラを閉じるとき、DestroyCamより先に呼ぶ。
exports.flecity_camera:Release(token)
```

- パッチは全項目を検証してから適用。不正値・NaN・無限大・未知の項目・任意のnative名を拒否。
- Acquire/Updateは成功時にトークン／設定コピー、失敗時にnilとエラーコード。
  Releaseは成功時true、所有者／トークン不一致ではfalseとINVALID_SESSION。
- クライアントごとに1セッション。所有リソース名とトークンが一致する呼出しだけUpdate/Release可能。
- レンダリング中のカメラへ接続し、ほかのカメラ制御と重ねないでください。
- `flecity_camera:released(token, ownerResource, reason)` はローカルイベント。
  アダプターは自身のトークンのみ照合し、所有するUI・カメラを終了してください。
  Update失敗時もエラーを確認し、終了が必要なら自分の描画を片付けます。
- 呼出元停止／コア停止／ハンドル消失／timecycle競合で解放。
  自分のtimecycleが現行のときだけ以前の名前・強度を戻し、
  ほかのリソースが上書きした効果を消しません。競合するweather/薬物/カメラリソースとは実機で確認が必要です。
- 共通エンジンはDoFを管理し、Release時にshallow DoFをOFFにします。
  接続前から独自のDoFがあるアダプターは、Release後に自身のDoFを再設定してください。
- 色調はクライアント全体のtimecycle枠を一時使用します。
  元のtimecycleは複製し、セッション中は強度1で適用、終了時に元の強度へ復帰します。
  元の強度が1未満の場合、セッション中の既存効果の見え方も変わり得ます。

## 検証

リポジトリルートで:

```sh
find flecity_camera -name '*.lua' -print0 | xargs -0 -r -n1 luac5.4 -p
lua5.4 flecity_camera/tests/runtime.lua
node --check flecity_camera/web/app.js
node --check flecity_camera/web/gallery.js
node flecity_camera/tests/browser.mjs
```

ブラウザテストはNode 22+とChromiumが必要。Chromeなら `CHROMIUM_BIN=google-chrome` を指定。
npm依存はありません。`Camera CI` にも同じチェックを追加しています。
既存BASEの調査記録ではActionsの課金／支出上限が開始前ブロッカーと確認されているため、
ホステッドCIの成功を前提にせず、ローカル結果を優先します。課金設定は変更しません。

今回のローカル結果:

- PASS: 6ファイルのLua 5.4構文、78 assertionsの実行テスト。
  CLIが未導入のため、導入済み `liblua5.4.so.0` を一時Python ctypesランナーで実行。
  文字どおりの `luac5.4` / `lua5.4` コマンドはNOT RUN。
- PASS: JS構文、Chromium 154で1920×1080 / 1280×720 / 960×600の画面内収まり、
  設定操作、撮影前UI非表示の確認、IndexedDB保存・再読込・12枚制限・削除・拡大・終了処理。
- Luaテストは実際のコア／独立版コードをモックnativeで実行。
  所有者照合、二重開始、無効パッチ、効果復元、競合、停止、撮影タイムアウト、
  撮影後の遅延コールバック、終了後の写真混入、依存リソース未起動を検証。
- NOT RUN: FiveM/LB Phoneの実機、DoF・色調の実描画、screenshot-basic実撮影。

実機で残る最小チェック:

1. 上記のテストサーバー手順で起動し、全スライダーと5フィルターを確認。
   設定なしの画質とナチュラルの差、暖色／寒色・露出の強さも確認する。
2. 近い人物と遠い背景で中央ピント・ぼかし量・くっきり範囲を確認。
   GTA描画設定のPost FXが低いとDoFが見えない場合があるため、画質設定も記録する。
3. 撮影写真に調整UIが入らず、色味とぼかしが映ることを確認。
   他HUDリソースが独自描画するUIは別途そのリソースとの調整が必要。
4. 撮影中の終了、死亡、リソース再起動で操作・カメラ・画角・色調が残らないこと。
5. 再接続して写真が残ること、保存領域禁止時に成功表示しないこと。

## 技術参照

実装に使用したCfx公式API:
[runtime timecycle変数](https://github.com/citizenfx/fivem/blob/master/ext/native-decls/SetTimecycleModifierVar.md)、
[複製](https://github.com/citizenfx/fivem/blob/master/ext/native-decls/CloneTimecycleModifier.md)、
[強度取得](https://github.com/citizenfx/fivem/blob/master/ext/native-decls/GetTimecycleModifierStrength.md)、
[screenshot-basic](https://github.com/citizenfx/screenshot-basic)。
独自timecycleを作成できるFiveMクライアントが必要です。
