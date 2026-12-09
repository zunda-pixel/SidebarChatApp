# 別PCで再開するエージェントへのプロンプト

このリポジトリの中断作業を引き継いでください。まず AGENTS.md と本書を読み、現在の main を取得してください。ユーザーは中断時点のコミット・push を依頼しました。作業完了や全検証合格を意味するコミットではありません。

## 目的と制約

UIViewController.updateProperties() へ適切なタイトル・ボタン状態更新を移し、既存の見た目とアニメーションを維持する。さらに未合格のネイティブ検証と最古メッセージの検証について、アプリ側とテスト側を切り分け、修正ごとにコミットし、元の基準で合格まで確認する。

参照画像・画像名・crop・precision (0.99/0.98)、callback 50 ms / 最低3観測、幾何1 pt、coverage90%などを緩めない。FrameRecord.time を別時計で書き換えない。inconclusive、観測不足、0件実行を合格と扱わない。シミュレーター操作は sim-use。UIKit private API は公開タグ固定の UIKitCorePrivate に集約し、新規APIは先に独立実験する。現状新規private APIなし。UIKitCorePrivate 0.0.21 / AnimationTesting 0.2.0 / SnapshotTesting 1.19.7 を維持。

## 既にコミットされた修正

- e02658f: updateProperties 移行（ChatDetail / ChatList / ChatSplit / ConversationSelection）。
- d7a6a4a: 最古メッセージのタイトル下クリアランス。目標39.7±1 pt。
- 8d8792a: 最古位置でのリサイズ時に見える行を保持。実際の44 ptジャンプを修正。representedMessageID と display lifetime の観測も修正。
- 2e550ca: timing capture だけ MTC / RPAC を無効化し、実際のロード画像も確認。
- 495b6c7: timing capture の自動XCTest動画だけ無効化。通常UI / hinge / snapshotは変更しない。
- 2c32910: callback時刻を書き換える誤った計測変更。今回の中断コミットでこの方式を削除。復活させない。
- 174f417: scenario完了後のUUID付きreadyを待ち、古い/初期suiteを誤読しない。
- 77d97c6: minimum-width検証がドラッグした列幅を戻す。今回の追加変更はAX丸めで失われる小数幅も実レンダリングのdivider pixelで復元する。

## 中断コミットの未完了変更

これらはWIPであり、完成した修正として扱わない。

- AnimationMeasurements.swift / measurement.py: geometryとevent-only cadenceを同じproduction scenarioで別実行。元時計・元callback仕様を維持し、callback結果だけ差し替える。ビルド、scenario、環境、Slow状態の不一致やcadence欠落を拒否し、geometry失敗を消さない。元の両traceとreportを保存する。
- Native autostart実験: 起動完了後10秒で実行開始、20秒後までAX問い合わせを遅延。clock guardは通ったが最低3観測に対して2観測の失敗は解決しなかった。効果がないため削除も検討する。関連箇所は AnimationTestingSupport / AnimationIntegrationTests / AnimationMeasurements.nativeStartupDelay, nativeReadDelay。
- Nativeの4 scenario（open-conversation / contact-title / contact-title-expanded / reselect-during-close）を維持。欠落防止Pythonテストあり。
- CLI --expect-slow-animations が実測calibrationで状態を検証。--time-scaleだけではSlowは有効にならない。
- CLI --video-scale オプションは未検証の実験。0.75で収録負荷を減らせるか未確認。参照画像やスクリーンショットの縮小には使わない。
- tests/verify.py の列幅復元は実divider pixel一致を要求し、AXは補助。10 ptのnative touch deadzoneをfeedbackで補償。単体テストあり、最終端末検証が必要。

## ネイティブ検証：未合格

短いopening selection windowでcallbackが2観測しか取れず、元の最低3観測を満たさないことがある。checkを緩めず原因を解決する。

minimumPrimaryColumnWidthを常時 min(sidebarWidth,listWidth) に固定する実験は native light/dark と20 normal opensに合格したが、元の厳密snapshotに不合格だったので**却下し、コードを元に戻した**。ceil全体幅、preferredだけround、secondary -1 ptも却下。size-button画像の重複setter guardも根本原因でなかった。追加geometry変更を根拠なく繰り返さない。

最後の同一状態A/Bは元アプリ snapshot成功(exit0)、固定minimum実験 snapshot失敗(exit65)。一時的にconversation各frameをJSON添付した結果bundleが旧PCにある。診断用テスト変更は中断前に削除済み。新PCで必要なら再現する。

元レイアウトを保つアプリで native全scenario両appearance、120 ms injected stallが元50 ms checkで失敗するnegative control、20 normal opens、関連interrupted/close/reselect/hingeを再検証する。裸のparameterized test名指定は0件実行になることがあるので、runnerの正規化と実行件数を確認する。

## 最古メッセージ：アプリ修正済み、最終検証に未完了あり

d7a6a4a / 8d8792a は実際のクリアランスと44 ptジャンプを修正。normalの全20functional checksと動画sync4点は合格した。実Slowでも全functionalとsync4点に合格したrunがあるが、実動画は疎（median85 ms、restoreで最大465 ms）で60fpsの連続レビュー要件を満たせない。別runはmarker欠落でsync不合格。60fps指定だけを60fps実測の証拠にしない。補間や複製frameで埋めない。

正しいSlow設定（シミュレーターUUIDは新PCで取得）:

```sh
xcrun simctl spawn "$SIM_USE_DEVICE" notifyutil -s com.apple.UIKit.SimulatorSlowMotionAnimationState 1
xcrun simctl spawn "$SIM_USE_DEVICE" notifyutil -p com.apple.UIKit.SimulatorSlowMotionAnimationState
# runner: --expect-slow-animations enabled --time-scale 10
# 終了時は state 0 にして同じ通知をpostし、元状態を復元する
```

SimulatorSlowAnimations等の似た通知名は無効だった。traceの実測speed≈0.1を必ず確認。sim-use stream-videoの上限30fpsは60fps証拠に使わない。record-videoのnative portrait動画はlandscape表示のためtranspose=clockでレビューする。

## 見た目・テスト側の切り分け

元レイアウトの全34 snapshot（portrait/landscape × light/dark）は以前合格。ただし今回WIPを含む最終matrixは未合格/未完了なので再実行する。minimum-width検証が280 ptの列幅を残すと元アプリでもsnapshotに失敗することを再現したため、テスト側の復元修正が必要だった。AXが小数幅を丸めるので1 pt以内だけでは厳密snapshotが変わる。

通常コマンド:

```sh
python3 -m unittest discover -s tests -p 'test_*.py'
python3 -m unittest discover -s tests/animation -p 'test_*.py'
python3 tests/ui_snapshots.py --help
python3 tests/animation/run.py --help
python3 tests/verify.py --help
```

runnerで新PCのdeviceを明示し、同一deviceを共有するテストを並行実行しない。元の参照画像は変更していない。元画像checksumとPackage.resolvedを確認してから最終判定する。

## 別PCへの注意・旧PCの証拠

`/tmp/sidebar-regressions` と DerivedData / xcresult / 動画は旧PCローカルで、Gitには含まれない。新PCで過去の合格を再検証済みとみなさず、新しく結果を採取する。主な旧PCの結果名:

- screens-delivery-final: 元UIの全34 snapshot合格。
- native-stable-primary / open-final-20: timingは合格、外観不合格の却下実験。最終証拠にしない。
- native-delivery-final, hinge-stable-primary-final: hinge両appearance合格（異なる実験状態なので再実行）。
- final-delay-control / native-delay-control/policy: injected120msを元50msで拒否。
- oldest-final-normal/run-01: normal全checksとsync合格。
- oldest-final-isolated-slow/run-01: 実Slow全checksとsync合格だが動画疎。
- oldest-final-actual-slow: functional合格、sync欠落。不合格として保持。
- oldest-final-slow / oldest-final-slow-enabled: 通知を間違えたnormal。Slow証拠として使わない。
- body-geometry-original/result.xcresult: 最後の元レイアウトA/B成功。
- body-geometry-stable-floor/result.xcresult: 最後の却下floor実験A/B失敗。

ユーザーが許可した他処理の一時停止はすべて解除済み（Proxyman含む）。新PCで他の作業を勝手に停止しない。旧PCのUUID/絶対パスを流用せず、自分のsim-use対象を確認する。物理端末を操作しない。

最終的にアプリ原因とテスト原因、各修正commit、実際に合格した検証と残る制限を日本語で報告する。現在は中断であり、依頼全体は完了していない。

## 再開後の検証結果（2026-12-09、新PC、iPhone Duo 1 / iOS 27.3）

コード変更なし（診断用の一時計測は元に戻した）。Package版数・参照画像checksumは不変。

- Python単体テスト: tests 31件・tests/animation 12件合格（新PCではffmpeg導入が必要だった）。
- 全snapshot matrix: 36/36 job合格（AppScreenSnapshotTests 計34件、portrait/landscape × light/dark）。参照画像は変更なし。
- Native AnimationIntegrationTests: light/dark とも5件＋4 scenario引数すべて合格、hinge 3角度もlight/dark合格。
- Negative control: 120 ms注入stallを元の50 ms checkが拒否（最長136.6 ms）。
- open-conversation 20回、関連12 scenario×3回: 合格。rotate-during-openのみ `conversation-kept-after-rotation` がinconclusive（前提イベント不足）。updateProperties移行前（986fe97）でも同じで既存の問題。合格扱いにしない。
- `verify.py --split-minimum-width --record`: 合格。実divider位置は元と一致。その直後のlandscape snapshotもlight/dark合格。
- 最古メッセージ（実Slow、計測speed 0.0996）: functional全合格、sync 4点（誤差≤39 ms）。録画はmedian 16.7 ms・最大35 msで密。

### 選択中callback最低3観測の原因（未解消の余裕不足）

選択stepから最初のcallbackまでのメインスレッド停止はCLIで約90–105 ms、XCTest下で約136 ms。移行前（986fe97）も中央値91 msで同程度なので、updateProperties移行の退行ではない。内訳はタイトル/メッセージの事前レイアウト約30–40 ms、`minimumPrimaryColumnWidth` setterの同期レイアウト約18 ms、Core Animation commit。setter順序の入替えは両setterが各約18 ms払い悪化（CLIで2観測を再現）したため却下。新PCのnativeでは合格するが、window終了までの余裕は約7 ms。ユーザー判断により現状で合格扱いとし、この余裕不足を制限として残す。
