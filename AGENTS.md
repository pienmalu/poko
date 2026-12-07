# Poko

押して話し、もう一度押すと貼り付ける音声入力アプリ（Dock とメニューバーに表示。録音中だけ入力欄の近くにバーを表示。macOS 14+、Apple Silicon）。使い方と構成は README.md。

- ビルド `./scripts/build-app.sh`（`--install` で `~/Applications` に配置）、テスト `./scripts/test.sh`、メニューバーのアイコン確認 `./tools/render-icon.sh`（PNG を確認）
- SwiftPM は使わず `swiftc` で直接ビルドする。`-target arm64-apple-macosx14.0` を維持し、macOS 14 にない API は使わない
- 認識は speech.cpp の `speech asr <Haas> --vad <Silero> -` を録音ごとに起動して PCM を流す。worker は VAD を扱えず、serve は常駐が必要なため使わない
- 固有名詞の辞書（speech.cpp の `--keywords` や推敲の用語集）は追加しない。関係のない語まで置き換わるため（「クラウド」→ Claude）
- モデルは `~/models/speech.cpp`（`SPEECH_MODEL_DIR` で変更可能）に配置し、Mogu などほかの用途と共有する。speech.cpp の既定フォルダ（`~/Library/Caches`）は macOS の掃除で消されるため使わない。リポジトリの `models/` には `setup.sh` が張るリンクだけを置く
- 音声は Mac の外に送信しない。テキストを送信するのは推敲（メニュー → 推敲）で Claude か ChatGPT を選んだときだけで、既定は Mac 内の Gemma。推敲は毎回行う。外部に送信する選択肢はメニュー名に送信先を明記する
- サブスクリプションはログイン済みの公式 CLI（`claude -p`、`codex exec`）を1回ごとに起動して使い、アプリは API キーもトークンも持たない。環境変数の API キーも CLI には渡さない（`SubscriptionLLM.environment`）。`SubscriptionLLM.complete` の `model`・`effort`・`onSession` と `environment(from:executable:)` は `LLM.swift` を一緒にコンパイルして使う別のビルド向けに公開している。Poko 自身が使っていなくても非公開にしたり名前を変えたりしない。CLI のパスはログインシェルから取得する（Dock から開いたアプリには PATH が渡らないため）
- 推敲用の Gemma（llama-server）は常駐させない。押して離した時点（ショートカットでないと決まった時点）で起動し、2 分間使わなければ停止する。llama.cpp やモデルがなくても認識と貼り付けは従来どおり動くようにし、推敲が失敗したら元の文を貼り付ける
- `Sources/Poko/LLM.swift` は別のアプリにも組み込んで使う。Poko のほかのファイルに依存させず、Poko 固有の処理も書かない
- 必要な許可はアクセシビリティとマイクの2つだけ。通知センターなど、許可を増やす機能は追加しない
- Poko が前面に出たまま残らないようにする（前面に出たらすぐ隠す）。残ると、話した文の貼り付け先がなくなる
- 履歴や設定のウィンドウは作らない。録音中のバー（`Capsule`）は前面に出さず、クリックを受け付けず、動きは Core Animation に任せる（毎フレーム描き直さない）。声の動きはバーだけに出し、メニューバーのアイコンでは見せない。認識した文はメモリ上だけに置き、ディスクには書かない
- アプリのアイコンは `Resources/AppIcon.svg`（16・32pt 用は `AppIcon-small.svg`）が元で、`./tools/render-app-icon.sh` で PNG と icns を生成する。Poko と Mogu は同じ飴のもち（墨色の地、左上からの光、同じ輪郭と素材）で、姿勢・顔・色だけを変える（Poko は青で浮き、目を開けて口を丸くし、頭に粒が出る。Mogu は杏色で座り、目を細めてもぐもぐ噛む）。デザインを変えるときは2つをそろえ、勝手に差し替えない
- 公開リポジトリのため、テストや例、画面の見本に非公開のアプリ名やサーバー名を書かない
- コメントとメッセージは日本語で書く。ユーザーが後から自分で少し手を加えられる単純さを保つ
- サンドボックス内では Metal、`say`、`iconutil`、Chrome が動かない。実際の認識を試すときとアイコンを生成するときはサンドボックスの外で動かす
