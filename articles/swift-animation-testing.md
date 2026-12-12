---
title: "UIKitアニメーションのデグレを防ぎたくて、swift-animation-testingを作った"
emoji: "🎞️"
type: "tech"
topics: ["swift", "uikit", "ios", "swifttesting"]
published: false
---

「会話を開ききったあとに、タイトルだけちょっと動くのを直してほしい」

AIと一緒に[SidebarChatApp](https://github.com/zunda-pixel/SidebarChatApp)というチャットアプリを作っていて、こんな細かい修正を何度もお願いしていました。

直った！ と思って今度は別のアニメーションを調整してもらうと、さっき直したところがまたおかしい。録画して、スローで見て、どのタイミングで何がズレるのかを説明して、もう一度直してもらう。これに結構な時間を使っていました。

作っていたのは、一覧で会話を選ぶと右からメッセージが出てくるUIです。**縦の仕切り線と、Alex Morganのタイトルを囲むカプセルの左端**に注目してみてください。

![会話を選ぶと、仕切り線とタイトルが一緒に左へ動く](/images/swift-animation-testing/open-conversation.gif)
*修正後の動き。録画を1/3倍速で再生しています。*

この2つの間隔を、移動中もずっと20ptに保ちたい。

こういう決まりを[AGENTS.md](https://github.com/zunda-pixel/SidebarChatApp/blob/main/AGENTS.md)に書き足していたのですが、「間隔を保つこと」と書いても、今回の変更で守れたかどうかは毎回自分で動画を見て確認していました。

ここまで具体的に書けるなら、テストにできそうですよね。

それで作ったのが、UIKitのアニメーションをテストするSwiftパッケージ [swift-animation-testing](https://github.com/zunda-pixel/swift-animation-testing) です。

## 途中の1コマだけタイトルが遅れたら？

まずは、上の録画と一緒に保存した座標で実験してみます。

会話を開くアニメーションの途中、隣り合う3回の計測結果です。座標はウィンドウの左端を基準にしています。

| 記録番号 | 仕切り線の中心 X | タイトルの左端 X | 間隔 |
| ---: | ---: | ---: | ---: |
| 30 | 698.62 pt | 719.12 pt | 20.50 pt |
| 31 | 655.23 pt | 675.73 pt | 20.50 pt |
| 32 | 610.28 pt | 630.78 pt | 20.50 pt |

記録をコピーして、**31番のタイトルのX座標だけ**を、ひとつ前の719.12ptに書き換えます。仕切り線が先に移動して、タイトルだけが一瞬取り残された状態です。最初と最後の画面は同じです。

この記録に対してテストを実行すると、こうなります。

```text
FAIL title-follows-pane (relativePosition) [0.457 s…0.819 s, 19 frames]
  title.detail.minX − divider.midX deviated by up to 43.89 pt in 1 of 19 frames.
PASS title-still-after-open (quiescence) [0.869 s…2.167 s, 75 frames]
  Nothing ran or moved after 0.869 s.
```

間隔は一瞬だけ63.89ptになり、期待値の20ptから43.89ptズレました。開ききったあとの静止チェックは通っています。元の記録では両方とも通り、移動中のズレは最大0.5ptでした。

実際に開発中に困ったのは、[仕切り線が止まってからも、タイトルだけが約300msかけて約13pt動いた](https://github.com/zunda-pixel/swift-animation-testing/blob/0.2.0/Experiments/OpenConversationPoC/NOTES.md)ことでした。こちらは、移動中のチェックだけだと見逃します。

仕切り線の位置を読んでからタイトルを動かす方法も試しましたが、それだとタイトルが1フレーム遅れることがありました。[会話を開くときの修正](https://github.com/zunda-pixel/SidebarChatApp/blob/main/tests/animation/README.md#swift-testing-integration-corrections-on-2026-12-08)では、動き出す前にタイトルの配置を準備して、会話画面と一緒に動かすようにしました。

この経緯もあって、「一緒に動く」と「一緒に止まる」を別々にテストしています。

## どうやってアニメーションをテストするのか

アプリ側で、追いかけたいViewと計測する区間を指定します。AnimationTestingは、時刻ごとの座標やアプリで起きたイベントをJSONに保存します。この記録をトレースと呼んでいます。

テスト側では、トレースを読み込んで「どの区間で、何がどうなっていてほしいか」を検証します。

ここからは[バージョン0.2.0](https://github.com/zunda-pixel/swift-animation-testing/tree/0.2.0)を使い、SidebarChatAppのコードをタイトルの検証に絞って紹介します。Swift Package Managerで、アプリに `AnimationTesting`、テストターゲットに `AnimationTesting` と `AnimationTestingSwiftTesting` を追加します。

### アプリ側で仕切り線とタイトルを追いかける

まず、会話を開く処理に開始と終了の目印をつけます。`AppInstrumentation.shared` は、[アプリ内で共有している `AnimationInstrumentation` のインスタンス](https://github.com/zunda-pixel/SidebarChatApp/blob/main/SidebarChatApp/AnimationTestingSupport.swift)です。

```swift:ChatSplitViewController.swift
let interval = AppInstrumentation.shared.begin("transition.open", animation: true)

let animator = UIViewPropertyAnimator.runningPropertyAnimator(
  withDuration: 0.3, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]
) {
  self.showConversation(id)
  self.view.layoutIfNeeded()
  self.detailNavigation?.layoutTitle()
}
animator.addCompletion { _ in
  AppInstrumentation.shared.end(interval)
}
```

次に、`AnimationProbe` に2つのViewを登録します。`track` にクロージャを渡すのは、会話を選ぶまでタイトルが存在しなかったり、途中でViewが入れ替わったりするためです。

```swift:RecordOpening.swift
import AnimationTesting
import UIKit

@MainActor
func recordOpening(chat: ChatSplitViewController, window: UIWindow) {
  let probe = AnimationProbe(
    scenario: ScenarioRecord(id: "open-conversation", driver: "in-process"),
    configuration: .init(buildConfiguration: "Debug")
  )
  probe.track("divider") { chat.separator }
  probe.track("title.detail") { chat.detail.navigationItem.titleView }

  let runner = ScenarioRunner(
    probe: probe,
    instrumentation: AppInstrumentation.shared,
    steps: [.init("select Alex Morgan", at: 0) {
      chat.toggleRowForTesting(0)
    }],
    end: .quietAfter(event: "transition.open", kind: .end, quiet: 1, timeout: 5),
    output: FileManager.default.temporaryDirectory.appending(path: "trace.json")
  )
  runner.run(in: window) { result in
    print(result)
  }
}
```

横向きで会話一覧だけが表示された状態から、この関数を呼びます。先頭の会話を選び、開ききってからさらに1秒間記録します。完了時に記録を打ち切ると、例の「タイトルだけあとから動く」が調べられません。

ここで少しハマったのが、どのViewの座標を取るかです。最初は会話画面の左端を基準にすればよさそうに思えます。ところが、このレイアウトでは会話側のNavigation ControllerのViewが、一覧の下にも広がっていました。そこで、画面上で境界に見えている仕切り線を基準にしました。

座標は、Core Animationのコミット後に `CALayer.presentation()` から取得し、ウィンドウの座標系にそろえています。これでUIKitが動かしているナビゲーションバー内のViewも追えます。実際にディスプレイに表示されたピクセルまで確認したいときは、録画と照らし合わせます。

### Swift Testingで「一緒に動く」と「一緒に止まる」を検証する

ここでは、記録が完了した `trace.json` をMacに取り出して、テストのSwiftファイルと同じディレクトリに置きます。

```swift:OpeningTests.swift
import AnimationTesting
import AnimationTestingSwiftTesting
import Foundation
import Testing

@Test func titleFollowsDivider() throws {
  let opening = TimeWindow(
    from: .event("transition.open", .begin),
    to: .event("transition.open", .end)
  )
  let afterOpening = TimeWindow(
    from: .event("transition.open", .end, offset: 0.05),
    to: .traceEnd
  )

  let suite = CheckSuite(id: "open-conversation", checks: [
    Check("title-follows-pane", .relativePosition(RelativePosition(
      subject: "title.detail", .minX,
      reference: "divider", .midX,
      expected: .value(20), tolerance: 3, window: opening
    ).sampling(leadingGap: 0.1))),
    Check("title-still-after-open", .quiescence(Quiescence(
      stillElements: "title.detail", tolerance: 0.5, window: afterOpening
    ))),
  ])

  let traceURL = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .appending(path: "trace.json")
  try AnimationSwiftTesting.expectTrace(at: traceURL, satisfies: suite)
}
```

- `relativePosition` で、開いている間の「タイトルの左端 − 仕切り線の中心」が20 ± 3ptに収まるかを調べます。
- `quiescence` で、完了の50ms後から記録の最後までに、タイトルが0.5ptを超えて動かないかを調べます。

`leadingGap: 0.1` は、区間の開始から最初のサンプルまでの空白を100msまで許容する設定です。このアプリのDebugビルドでは、開き始めてから最初の座標が取れるまでに[58〜84msかかった](https://github.com/zunda-pixel/SidebarChatApp/blob/main/tests/animation/README.md#experimental-defects-5-runs-each)ためです。

計測の途中で50msを超えてサンプルが途切れたら、前後の座標が正しくても、その間の動きはわかりません。ほかに違反が見つからなければ結果は `inconclusive`（判定不能）です。必須のチェックでこれが起きると、Swift Testingのテストも失敗します。

保存したJSONは何度でも再評価できます。「終了後も動いていたかも」とあとで気づいたときも、その区間の座標さえ残っていれば、チェックを書き足してすぐ試せます。

一方、コードを変更したら新しいビルドで取り直す必要があります。[SidebarChatAppのUIテスト](https://github.com/zunda-pixel/SidebarChatApp/blob/main/SidebarChatAppUITests/AnimationIntegrationTests.swift)では、テストごとにアプリを起動して計測し、トレースと判定結果をテスト結果に添付しています。

## 閉じている途中で、別の会話を選んだら？

自分で動かしていて特に気になったのが、操作を途中でやり直したときです。

![Alex Morganの会話を閉じる途中でJamie Chenを選び、仕切り線が引き返す](/images/swift-animation-testing/reselect-during-close.gif)
*Alex Morganの選択を解除し、120ms後にJamie Chenを選ぶシナリオ。こちらも1/3倍速です。*

この操作を手で毎回同じタイミングで再現するのは大変なので、`ScenarioRunner` に操作の順番と時刻を渡しています。

```swift
let steps: [ScenarioRunner.Step] = [
  .init("select Alex Morgan", at: 0) { chat.toggleRowForTesting(0) },
  .init("deselect Alex Morgan", at: 1.5) { chat.toggleRowForTesting(0) },
  .init("select Jamie Chen", at: 1.62) { chat.toggleRowForTesting(1) },
]
```

最後にJamie Chenが開いていても、引き返す瞬間に仕切り線が消えたり、吹き出しが上下に跳ねたりすると気になります。そこで、こんなチェックを組み合わせています。

| 気になること | チェック |
| --- | --- |
| 反転中に仕切り線が消えないか | `visibility` |
| 吹き出しのY座標が急に変わらないか | `continuity` |
| 落ち着いたあとに吹き出し同士が重なっていないか | `noOverlap` |
| 最後に選んだ会話が開いているか | `finalState` |

ひとつ注意点があります。操作を予約した時刻と、実際に操作できた時刻はズレます。「会話を開く途中に画面を回転する」というテストでは、回転が間に合わず、開ききってから縦向きになったことがありました。これではテストしたい状況を再現できていません。

そこで[回転のテスト](https://github.com/zunda-pixel/SidebarChatApp/blob/main/SidebarChatApp/AnimationScenario%2BChecks.swift)では、`EventSequence` を使って「開き始める → 縦向きになる → 開き終わる」という順序を前提条件にしています。この順番にならなければ、結果は `inconclusive` です。

一方、`UIViewPropertyAnimator` 自体を操作したいときは、`PropertyAnimatorDriver` を使えます。進捗を25%刻みで止めて位置を調べたり、再生中に逆再生して、そこからまた順再生したりできます。

## 見た目が同じでも、サイズ計算が28回から140回に増えた

テストを書けるようにする過程で、会話を開く処理を `UIView.animate` から `UIViewPropertyAnimator` に置き換えてみました。

すると、アニメーションの途中の幅でもレイアウトが走り、メッセージのサイズ計算が増えていました。

| 会話を開く方法 | サイズ計算の回数 |
| --- | ---: |
| 元の `UIView.animate` | 28回 |
| `UIViewPropertyAnimator` を作って `startAnimation()` | 140回（うち同じ入力での再計算が84回） |
| 元と同じオプションで `runningPropertyAnimator` | 28回 |

[初期の実験記録](https://github.com/zunda-pixel/swift-animation-testing/blob/0.2.0/Experiments/OpenConversationPoC/NOTES.md#property-animator-follow-up)に残している、iOS 27.3のシミュレータでの結果です。この記事の最初のコードで `runningPropertyAnimator` を使っているのは、これが理由です。

計算回数を調べるには、アプリ側で処理を `measure` で囲みます。同じメッセージでも幅が変われば計算し直す必要があるので、入力に幅も含めます。

```swift
let size = AppInstrumentation.shared.measure(
  "message.size", input: ["message": "\(id)", "width": "\(width)"]
) {
  cell.systemLayoutSizeFitting(target)
}
```

あとは `eventBudget` で、同じ入力の繰り返しを何回まで許すか指定できます。この例では重複を0回にしています。計測コードが外れて0件になったときにも気づけるよう、`minimumCount` は1にします。

```swift
let sizing = Check("sizing-no-repeats", .eventBudget(EventBudget(
  name: "message.size", window: .wholeTrace,
  maximumDuplicates: 0, minimumCount: 1
)))
```

### メインスレッドの停止とHitchは分けて調べる

実機で、アニメーション中にわざとメインスレッドを120ms止めてみました。すると、[5回ともアニメーション区間内のHitchは0件](https://github.com/zunda-pixel/swift-animation-testing/blob/0.2.0/README.md#what-is-observed-and-what-is-not)でした。Instrumentsには約121msのハングが記録されていました。メインスレッドが止まっていても、すでに始まったCore Animationのスライドはレンダーサーバー側で進められるからです。

そこで、メインスレッドが止まっていなかったかは `callbackGaps` で `CADisplayLink` のコールバック間隔を調べます。画面の更新が間に合わなかったかは、実機でInstrumentsのAnimation Hitchesを使って計測し、`animation-testing import-instruments` でトレースに取り込みます。

座標を集める処理自体にも時間がかかるので、性能を測るときは `samplesGeometry: false` にして別に実行しています。

## SwiftUIには対応している？

今のところ、SwiftUIのViewを直接指定して追いかける機能はありません。

SwiftUIだと、標準のアニメーションや `PhaseAnimator` で、どう動かしたいかを宣言的に書ける場面が多いです。それもあって、まずは自分がUIKitで困っているところをどうにかしたかった、というのがひとつ。

もうひとつは、SwiftUIで試していると、アプリのコードとSwiftUI自体の挙動のどちらに原因があるのかを切り分けるところで、だんだん悲しくなってきたからです……。

## AGENTS.mdに何を書くようになったか

今もAGENTS.mdはどんどん長くなっています。

変わったのは、「タイトルが仕切り線と一緒に動くこと」の隣に、**どのテストを実行すれば、それが崩れたとわかるか**も書くようになったことです。

「この動き、なんか変だな」と最初に気づくのは、今も動画を見ているときです。でも、一度「仕切り線が止まったあとに、タイトルだけ動いている」とわかったら、次からは `title-still-after-open` で確認できます。

同じズレをまた見つけて、また録画して、またAIに説明する。その部分をテストに任せたくて作ったライブラリです。

[swift-animation-testing](https://github.com/zunda-pixel/swift-animation-testing) / [SidebarChatAppで実際に使っているチェック一覧](https://github.com/zunda-pixel/SidebarChatApp/blob/main/SidebarChatApp/AnimationScenario%2BChecks.swift)
