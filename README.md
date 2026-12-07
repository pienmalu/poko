# Poko

キーを押して話し、もう一度押すと、いま使っているアプリのカーソル位置に文字が入力される日本語の音声入力アプリ。
macOS 14 以降の Apple Silicon 搭載 Mac で動作する。

- アプリは 2.0 MB と軽く、macOS の標準機能だけで作ってあり、外部ライブラリへの依存はない。
  待機中はアプリ単体で動き、CPU 使用率は 0%、メモリ使用量は 10 時間稼働したあとで約 55 MB だった。
  音声認識の `speech asr` はキーを押したときだけ起動し、貼り付けが終わると終了する。
  長く話しても、録音を止めてから 1 秒ほどで推敲まで終わる（M4、Mac 内の Gemma 4 で推敲したとき）。
  バーの中で文章が整う様子を表示した 0.4 秒後に貼り付ける。
- 音声認識はこの Mac 内で完結し、音声データは外部に送信しない。
  必要なのは speech.cpp（66 MB）と認識モデル（0.66 GB）、推敲用の llama.cpp と Gemma 4（約 5 GB）だけで、アカウントも API キーも不要だ。
  外部と通信するのは、最初にこれらをダウンロードする `setup.sh` だけだ。
- 認識した文は毎回推敲し、「えー」「あの」などを取り除いてから貼り付ける。
  既定の推敲先は Mac 内の Gemma 4 で、テキストも外部には送信しない。
  Claude や ChatGPT のサブスクリプションに切り替えることもでき、その場合のみテキストを各社に送信する。
  その場合も Poko は API キーやトークンを持たず、ログイン済みの公式 CLI を呼び出して実行する。

名前は、話すと文字が「ぽこっ」と出ることから付けた。
メモ帳の [Mogu](https://github.com/pienmalu/mogu/tree/personal) と対になるアプリだ。
音声認識には [speech.cpp](https://github.com/nyosegawa/speech.cpp) と Haas-ja-v1.0（Q8_0）を使う。

アプリは Dock とメニューバーに表示される。ウィンドウはなく、録音中だけ入力欄のすぐ上にバーが表示される。

## 使い方

```bash
./scripts/setup.sh                        # 最初に1回実行。speech.cpp 0.10.1 とモデル（0.66 GB）、推敲用の llama.cpp と Gemma 4 E4B（約 5 GB）をダウンロードする
./scripts/build-app.sh --install --open   # アプリをビルドして ~/Applications に配置し、起動する
```

`--install` を付けると `~/Applications/Poko.app` に配置される。
起動中の Poko がある場合は先に終了してから入れ替える。
Dock に残すには起動中に Dock のアイコンを右クリックし、オプション → Dock に追加 を選ぶ。
同じメニューの「ログイン時に開く」を選べば、Mac の起動時に自動で開くようにもできる。

1. 初回は「アクセシビリティ」と「マイク」の許可を求められるので、両方許可する。
   アクセシビリティは システム設定 → プライバシーとセキュリティ → アクセシビリティ で Poko をオンにする。
2. **右⌘ を押して話し、もう一度押す**。
   認識した文がカーソル位置に貼り付けられる。
3. 使うキーは メニュー → キー で `fn` にも変更できる。
   ただし、システム設定 → キーボード の「🌐キーを押して」が「何もしない」以外だと、絵文字ウィンドウや macOS の音声入力も同時に起動する。
   そのため既定は右⌘にしている。

- 最初に押している間にほかのキーが入力されたとき（右⌘+C など）はショートカットとみなし、録音した音声を破棄する。
  録音中に右⌘+C などを使っても、停止せず録音を続ける。
- 言い終わりと同時に押しても語尾が切れないよう、停止操作のあとも 0.2 秒だけ録音を続ける。
- 1 回に録音できるのは 3 分まで。3 分経つと、もう一度押すのを待たずに認識して貼り付ける。
- 貼り付けにはクリップボードを一時的に使い、元の中身は 0.5 秒後に戻す。
- 文字を入力できる場所がなかった場合など、貼り付けられなかったときは メニュー → 最後の結果をコピー で取り出せる。
- Poko は前面に出ると（起動時や Dock アイコンをクリックしたときなど）すぐに非表示になり、直前に使っていたアプリに戻る。前面に残ると、話した文の貼り付け先がなくなるためだ。

## 推敲

認識した文は貼り付ける前に毎回推敲する。
「えー」「あの」「えっと」などのフィラーと言い直しを消し、句読点を整える。
言いたいことと文体は変えない。
どこで推敲するかは メニュー → 推敲 で選ぶ。

| 選択肢 | 実行場所 | 停止から推敲完了まで（M4 実測） | 必要なもの |
|---|---|---|---|
| Mac の中の Gemma 4（既定） | Mac 内（テキストは外部に出ない） | 1 秒ほど | `./scripts/setup.sh` でダウンロードされる |
| Claude | Anthropic にテキストを送信 | 3〜5 秒 | Claude Code（`claude`）にサブスクリプションでログインしておく |
| ChatGPT | OpenAI にテキストを送信 | 4〜5 秒 | Codex（`codex`）は `codex login` を実行し、ChatGPT アカウントでログインしておく |

- Gemma は常駐させない。キーを押して離した時点で読み込みを始め（1〜4 秒）、話している間に準備する。
  2 分間使わなければ停止し、メモリ（約 5 GB）を解放する。
  そのため、しばらく使っていない状態で 2 秒未満しか話さないと、読み込みを待つ分だけ遅れる。
  Mac で初めて動かすときは、Metal の準備に十数秒かかる。
- Claude と ChatGPT はログイン済みの公式 CLI（`claude -p`、`codex exec`）を都度起動して呼び出す。
  Poko は API キーもトークンも持たない。
  環境変数に API キー（`ANTHROPIC_API_KEY`、`OPENAI_API_KEY` など）があっても CLI には渡さない（気づかないうちに従量課金で動かないようにするため）。
  CLI のパスはターミナルと同じものを使うよう、起動時にログインシェルから取得する。
  別の実行ファイルを使わせたいときは `defaults write dev.haruka.poko codexPath /path/to/codex` を実行する（`claudePath` も同様）。
  使用するモデルは `LLM.swift` の `SubscriptionLLM` に定義してある（Claude は Sonnet、ChatGPT は gpt-6-luna の推論なし）。
- このように CLI を自分のアプリから呼び出す使い方が、各社のサブスクリプション規約で認められているかは確認していない。
- 推敲が終わって貼り付けるまでは、次の録音を始めない（貼り付ける順番が入れ替わらないようにするため）。
  その間に別の場所をクリックすると、クリックした先に貼り付けられる。
- llama.cpp や Gemma がないとき、推敲が失敗したとき、制限時間内に終わらなかったとき（Gemma は 30 秒、サブスクリプションは 10 秒）、または出力が不自然なとき（元の文より極端に長いなど、文中の質問に回答してしまったとみなせる場合）は元の文を貼り付け、理由をメニューの1行目に表示する。
- 推敲前の文は メニュー → 推敲する前の文をコピー で取り出せる。

## 録音中のバー

- キーを押して離すと、文字入力欄のすぐ上にバーが表示される。入力欄の位置がわからないアプリでは、画面下端の中央に表示される。
- 左側の波形が声に合わせて伸び、一息つくたびにその区間の文が表示される（推敲前のため薄い色）。文が長くなると、古い部分が左へ流れる。
- もう一度押すと、文の上を光が通って推敲中であることを示す。
  推敲が終わると、削除された語が縮んで消え、文が白くなって入力欄へ沈み、そのまま貼り付けられる。
- 聞き取れなかったときや失敗したときは、バーに理由を表示してから消える。
- バーはクリックを受け付けず、前面にも出ない。動きは Core Animation に任せ、録音していない間は何も動かない。
- 入力欄の位置はアクセシビリティで取得する（追加の許可は不要）。Electron アプリ（Slack、VS Code など）には、入力欄の情報を返すよう要求する。
- システム設定の「視差効果を減らす」がオンなら、動きは薄く切り替えるだけにする。

## メニューバーのアイコン

| 見た目 | 意味 |
|---|---|
| 静かな波形 | 待機中 |
| 薄い波形 | 準備未完了（許可かモデルが不足。理由はメニューの1行目に表示） |
| 点が並んで止まる | 録音中・文字起こし中（声の動きはバーに表示） |
| 一瞬跳ねて波形に戻る | 貼り付け完了 |
| 中央が「!」 | 失敗（理由はメニューの1行目に表示。4 秒で元に戻る） |

## モデルの置き場所

モデルは `~/models/speech.cpp` に配置する。
環境変数 `SPEECH_MODEL_DIR` が設定されていれば、そのフォルダに配置する。
speech.cpp の既定フォルダ（`~/Library/Caches`）は macOS の掃除で消されることがあるため使わない。
Poko 以外に speech.cpp を使うアプリやコマンドでも、同じモデルをダウンロードし直さずに共有できる。

```bash
SPEECH_MODEL_DIR=~/models/speech.cpp speech asr haas-ja-v1.0 voice.wav   # 別の場所から使う例
```

Poko はリポジトリの `models/` に張ったリンクを通してこのファイルを読む。
リンクは `setup.sh` が作成する。
リンクが切れたときは `setup.sh` を再実行する。

## 許可を再設定する

`build-app.sh` は簡易署名（ad-hoc）でアプリをビルドする。
macOS はこの署名を「別のアプリ」とみなすため、**ビルドし直すとアクセシビリティの許可が効かなくなる**。
システム設定の一覧ではオンのままでもキーに反応しない。
そのときは次を実行してから Poko を起動し直し、もう一度許可する。

```bash
tccutil reset Accessibility dev.haruka.poko
```

ビルドし直すたびにこれを実行するのが面倒なら、自己署名のコード署名用証明書を1つ作成し、その名前を渡してビルドする。
証明書は キーチェーンアクセス → 証明書アシスタント → 証明書を作成 で、種類を「コード署名」にして作成する。
署名が変わらないため、許可は1回で済む。

```bash
POKO_SIGN_IDENTITY="Poko Local" ./scripts/build-app.sh --install --open
```

## 仕組み

```
右⌘を押す ─→ マイク（AVAudioEngine）─→ 16 kHz・16 bit ─→ speech asr Haas --vad Silero -（標準入力）
                                                              │ 発話区間ごとに認識して1行ずつ返す
もう一度押す ─→ 標準入力を閉じる ─→ 最後の区間だけ認識 ─→ 行をつなぐ ─→ 推敲 ─→ ⌘V で貼り付ける
```

右⌘を押した時点で `speech asr` を起動し、録音しながら音声データを流す。
speech.cpp は Silero VAD で発話区間（最長 10 秒）を検出するたびに、その区間を認識する。
そのため、録音を止めたときに残っているのは最後の区間だけになる。
長く話しても、止めてから文字になるまでは 0.1 秒ほど（M4）。

Haas（FastConformer）は複数の文を一度に渡すと文がまるごと抜けることがあり、計算量も長さの2乗で増える。
区間に分けて認識するのはそのためだ。

区間の終わりに句読点がないときは「、」でつなぐ（`Transcript.swift`）。
区間は 0.5 秒の無音で切れ、言いよどみでも切れるため、「。」にはしない。

起動時に一度、短い雑音を VAD なしで認識させ、最初に話す前に Metal の準備を済ませておく。
初めての Mac や OS 更新後はこの準備に十数秒かかる。

モデルはファイルパスで渡すため、speech.cpp がネットからモデルを取得することはない。
Poko 自身が外部と通信するのは `setup.sh` だけだ（推敲に Claude か ChatGPT を選んだときは、それぞれの CLI が通信する）。
ネットワークを `sandbox-exec` で遮断した環境でも、アプリと同じ呼び方で認識できることを確認済みだ。

行をつないだ文は貼り付ける前に推敲に回す（`Polish.swift`）。
Gemma は `llama-server` を `127.0.0.1` のみで待ち受けさせて呼び出す。

## 構成

| ファイル | 役割 |
|---|---|
| `PokoApp.swift` | アプリの起動と各機能の連携（キー → 録音 → 認識 → 推敲 → 貼り付け）、許可の確認 |
| `PushToTalk.swift` | キーの押し離し、他キーの入力、時間上限から「録音・破棄・認識」を判定する（副作用なし） |
| `HotKey.swift` | 右⌘ と fn の押し離しを、どのアプリを使っていても受け取る |
| `Recorder.swift` | マイク入力を 16 kHz、16 bit に変換する。音量も取得する |
| `Transcription.swift` | 1 回の録音ごとに `speech asr` を1つ起動し、音声を流して区間ごとの行を届いた順に受け取る |
| `Transcript.swift` | 区間ごとの行を1つの文にまとめる |
| `Polish.swift` | 推敲先の選択、呼び出し、出力の検証。失敗時は元の文を返す |
| `LLM.swift` | テキスト LLM の呼び出し処理（Gemma の llama-server を必要なときだけ起動する部分と、claude・codex の CLI）。ほかのアプリからも使えるよう単独で動く |
| `Capsule.swift` | 録音中に入力欄の近くに表示するバー（波形、区間の文、推敲中の光、貼り付け時の動き） |
| `Focus.swift` | 前面のアプリの入力欄の位置をアクセシビリティで取得する |
| `TextDiff.swift` | 推敲前後の文を比較し、残る文字・消える文字・追加される文字に分ける（バーの動きに使う） |
| `Paster.swift` | クリップボードを一時的に使って ⌘V を送り、元に戻す |
| `StatusIcon.swift` | メニューバーのアイコン（ばねで動く5本のバー）の動きと描画 |
| `MenuBar.swift` | メニューバーの項目とメニュー |
| `Permissions.swift` | アクセシビリティとマイクの許可 |

調整したくなりそうな主な設定値は次のとおり。

| 設定値 | 定義箇所 | 既定値 |
|---|---|---|
| 1 回に録音できる長さ | `Poko.longest` | 180 秒 |
| 停止操作のあとに録音を続ける長さ | `Poko.tail` | 0.2 秒 |
| クリップボードを戻すまでの時間 | `Paster.restoreDelay` | 0.5 秒 |
| 区間のつなぎ方 | `Transcript.join` | 句読点がなければ「、」 |
| バーに表示する文の幅 | `Capsule.maxText` | 440 pt |
| Gemma を停止するまでの待機時間 | `LocalLLM.idleLimit` | 2 分 |
| 推敲のタイムアウト | `Polisher.localTimeout` / `subscriptionTimeout` | 30 秒 / 10 秒 |
| 推敲の指示 | `PolishPrompt.system` | フィラーと言い直しを消し、句読点を整える |
| VAD の閾値など | `Transcription` の `process.arguments` に `--threshold` `--min-silence-duration-ms` などを追加 | speech.cpp の既定 |

## 開発

```bash
./scripts/test.sh                       # 単体テスト（押し離しの判定、行の結合、推敲前後の比較、アイコンの動き）
POKO_HOME=$PWD POKO_TEST_WAV=voice.wav ./scripts/test.sh   # 実際の speech.cpp を使った認識テストも実行する（16 kHz、16 bit、モノラルの WAV）
POKO_HOME=$PWD POKO_TEST_WAV=voice.wav POKO_TEST_AUDIO=voice48k.wav ./scripts/test.sh  # マイク形式からの変換も確認する
POKO_HOME=$PWD POKO_TEST_LLM=local,claude,chatgpt ./scripts/test.sh   # 実際の LLM で推敲する（claude と chatgpt はテキストを外部に送信する）
./tools/render-icon.sh                  # メニューバーのアイコンの全状態をコマ送りで build/icon-frames.png に出力する（明暗、1x と 2x）
./tools/render-app-icon.sh              # アプリのアイコン Resources/AppIcon.icns を、元の Resources/AppIcon.svg から作り直す（Chrome を使う）
```

- ビルドは SwiftPM を使わず `swiftc` で直接行う。`Package.swift` は Xcode で開くためのもの。
- アプリはビルドしたフォルダ（`Info.plist` の `PokoHome`）にある `vendor/speech` と `models/` を参照する。
  `~/Applications` に配置したアプリも同様で、フォルダを移動したらビルドし直す。
  `POKO_HOME=<フォルダ>` を指定して起動すれば、別の場所を参照できる。
- speech.cpp のバージョンを上げるときは、`scripts/setup.sh` の `VERSION` を変更して再実行する。
- アプリのアイコンは [Mogu](https://github.com/pienmalu/mogu/tree/personal) と同じ飴のもちをモチーフにしている。
  Poko は青色で浮き上がり、「ぽ」と口を丸くして、頭に粒がぽこっと出ている。16・32pt には顔を太く描いた `AppIcon-small.svg` を使う。

## ライセンス

Poko は MIT License で公開している（[LICENSE](LICENSE)）。

`setup.sh` でダウンロードするものは Poko には含まれず、それぞれのライセンスに従う。

| 対象 | ライセンス |
|---|---|
| [speech.cpp](https://github.com/nyosegawa/speech.cpp) | MIT |
| [Haas-ja-v1.0](https://huggingface.co/sakasegawa/Haas-ja-v1.0-GGUF) | Apache-2.0 |
| [Silero VAD](https://huggingface.co/sakasegawa/silero-vad-GGUF) | MIT |
| [llama.cpp](https://github.com/ggml-org/llama.cpp) | MIT |
| [Gemma 4 E4B](https://huggingface.co/unsloth/gemma-4-E4B-it-GGUF) | Apache-2.0 |
