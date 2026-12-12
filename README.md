# hyouri

[![紹介動画（42秒）](docs/video-poster.png)](https://sugahidehiro.github.io/hyouri/hyouri-intro.mp4)

いいことは戒めて、悪いことはポジティブにしてくれる日記アプリです。

P2HACKS 2026 にはエントリーせず、同じお題で勝手に作る「闇ハッカソン」として作りました。お題は「！」です。プログラムでは「!」は否定（NOT）を表すので、そこから、書いた日記を裏返して返すアプリを考えました。

- 紹介動画（42秒、音なし）：[ブラウザで再生する](https://sugahidehiro.github.io/hyouri/hyouri-intro.mp4)
- 紹介資料（PDF）：[docs/hyouri-slides.pdf](docs/hyouri-slides.pdf)

## 使い方

1. 寝る前に、今日のことを話します。文字で書いても構いません。
2. 書いた日記は、次の夜まで読めません。
3. 次の夜の 21:00 に「！」が届きます。開くと、日記が裏返っています。いいことには戒めを、悪いことには前向きな一言を書き足してあります。

![書く、待つ、届く、開くの4画面](docs/screens.png)

アプリ名は「表裏」と書いて hyouri と読みます。ロゴの最後の i は、「！」を逆さにした形です。

## 裏返し方

- Gemini API で日記全体を書き直します。書き足した所は、アプリがもとの日記と見比べて色を付けます。
- APIキーがない日や Gemini に届かない日は、iPhone の中で裏返します。文中の言葉から嬉しいことか嫌なことかを判断し、用意した文を書き足します。
- 死別や重い病気を書いた日は、裏返さずにそのまま残します。自分を傷つけたい気持ちや暴力の被害を書いた日は、裏返さずに相談先を出します。どちらも AI に渡す前にプログラムで見分けます。

日記の本文は、裏返すときだけ Gemini API に送ります。無料の APIキーでは、送った日記が Google のサービス改善に使われ、人が読むことがあります。

## 動かし方

Xcode 26 以降と [XcodeGen](https://github.com/yonaskolb/XcodeGen) が要ります。iOS 26 以降の iPhone が対象です。

```sh
cd amanojaku-ios
xcodegen generate
open AmanojakuDiary.xcodeproj
```

シミュレータでは、そのまま実行できます。iPhone に入れるときは、`amanojaku-ios/project.yml` の `DEVELOPMENT_TEAM` に自分のチームを入れます。あわせて、バンドルID `local.p2hacks.amanojaku` と App Group `group.local.p2hacks.amanojaku` を自分のものに置き換え、`xcodegen generate` をやり直します。

Gemini の APIキーは [Google AI Studio](https://aistudio.google.com/api-keys) で作り、初回の案内かアプリの設定で入れます。

次の夜まで待たずに試すときは、設定の「デモ」にある「いますぐ届ける」を押します。

## テスト

```sh
# 裏返し方・見比べ・言葉の判定
cd amanojaku-ios/Packages/AmanojakuCore
swift test

# 画面の通し（シミュレータ）
cd amanojaku-ios
xcodebuild test -project AmanojakuDiary.xcodeproj -scheme AmanojakuDiary \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro'
```

## 構成

| 場所 | 中身 |
|---|---|
| `amanojaku-ios/AmanojakuDiary` | アプリ本体（SwiftUI、SwiftData） |
| `amanojaku-ios/HyouriWidget` | ホーム画面とロック画面のウィジェット、コントロールセンターのボタン |
| `amanojaku-ios/Packages/AmanojakuCore` | Gemini への指示文、返事の検証、もとの日記との見比べ、言葉の判定 |
| `amanojaku-ios/AmanojakuDiaryUITests` | 画面の通しのテスト |
| `brand` | ロゴとアイコン |
| `docs` | 紹介動画、紹介資料、画面 |

## ライセンス

コードは [MIT License](LICENSE) です。同梱のフォント（Shippori Mincho、Newsreader）は SIL Open Font License 1.1 で、ライセンス文は `amanojaku-ios/AmanojakuDiary/Resources/Fonts/` にあります。
