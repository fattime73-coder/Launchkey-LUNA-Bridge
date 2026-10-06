# Launchkey LUNA Bridge

Novation Launchkey MK4 の DAW 操作を UAD LUNA に送る、macOS 用の MIDI ブリッジです。CoreMIDI の仮想ポートで MCU（Mackie Control Universal）に変換し、クオンタイズなどはキーボードショートカットで操作します。

**非公式の実験版です。Novation / Universal Audio の公式製品ではありません。ビルドとインストール準備の確認済みですが、実機と LUNA を組み合わせた全操作、および LUNA 再起動後の設定保持は未検証です。**

## ダウンロード

[Releases](https://github.com/fattime73-coder/Launchkey-LUNA-Bridge/releases) から `Launchkey-LUNA-Bridge-v0.1.0-macOS-universal.zip` をダウンロードしてください。Apple Silicon / Intel 両対応の実行ファイルとインストーラーを同梱しています。配布 ZIP からのインストールに開発ツールは不要です。

## 必要なもの

- macOS 12 以降（実行確認は Apple Silicon の Mac のみ）
- Novation Launchkey MK4 と USB 接続
- MCU コントロールサーフェスに対応した UAD LUNA
- キーボード操作を使う場合は macOS のアクセシビリティ許可

## インストール

1. 配布 ZIP を展開します。
2. `install.command` をダブルクリックします。実行ファイルがユーザーのライブラリにコピーされ、ログイン時の自動起動が登録されます。管理者パスワードは不要です。
3. Launchkey を接続して、LUNA を開きます。
4. LUNA の Settings / Preferences > Controllers を開きます。
5. 同じ MIDI Control Surface 行の Input Device と Output Device に、どちらも `Launchkey LUNA Bridge` を選びます。
6. On を有効にします。
7. LUNA を終了して再度開き、設定が残っていることを確認します。

ブリッジはログイン中に常駐し、LUNA より先に同じ識別子の仮想 MIDI ポートを用意します。Launchkey が未接続でも終了せず、接続を待ちます。インストール後は展開した配布フォルダーを移動・削除しても自動起動先は変わりません。

Launchkey の通常の MIDI 入力は、演奏用として別に使えます。LUNA のコントローラー欄だけをブリッジのポートに設定してください。

この配布は Apple の公証を受けていません。ダウンロードしたファイルを macOS がブロックする場合は、システム設定 > プライバシーとセキュリティに表示される許可操作で開いてください。

## 操作の割り当て

次の表はコードに実装している変換内容です。実機のキー数や LUNA の設定により利用できる操作が異なります。

| Launchkey の操作 | 送信する操作 |
| --- | --- |
| Play | MCU Play |
| Stop | MCU Stop。短時間に2回押すと Return キーも送信 |
| Record | MCU Record |
| Loop | MCU Cycle |
| Metronome | MCU Click |
| Quantise | Command + U |
| Shift + Quantise | Command + Shift + U |
| Undo | MCU Undo |
| Shift + Undo | Command + Shift + Z |
| Track 左 / 右 | MCU のチャンネル移動 |
| フェーダー 1–8 | MCU のチャンネルフェーダー |
| フェーダー 9 | MCU のマスターフェーダー |
| フェーダーボタン 1–8 | MCU のトラック選択 |
| エンコーダー 1–8 | MCU V-Pot への変換（実機で要確認） |

Capture MIDI は未割り当てです。録音対象トラックの準備は LUNA 側で行ってください。LUNA のショートカットを変更している場合、キーを送る操作の割り当ても合わせる必要があります。

Quantise、Redo、Stop の2回押しなどにはアクセシビリティ許可が必要です。システム設定 > プライバシーとセキュリティ > アクセシビリティで、次の実行ファイルを追加してください。ファイル選択画面では Command + Shift + G で場所を指定できます。

```text
~/Library/Application Support/LaunchkeyLunaBridge/launchkey-luna-bridge
```

ショートカットを送る前に LUNA を前面にします。LUNA が前面にならない場合は送信を中止します。

## 解除

`uninstall.command` をダブルクリックすると、自動起動とインストール済み実行ファイルを削除します。ログと設定ファイルのバックアップは残します。LUNA の Controllers 欄も必要に応じて無効にしてください。

## 困ったとき

ログは `~/Library/Logs/LaunchkeyLunaBridge/bridge.log` と `bridge-error.log` に出ます。MIDI ポート一覧の確認は Terminal で次を実行します。

```sh
"$HOME/Library/Application Support/LaunchkeyLunaBridge/launchkey-luna-bridge" --list
```

自動起動の状態は次で確認できます。

```sh
launchctl print "gui/$(id -u)/com.codex.launchkey-luna-autostart"
```

Launchkey の DAW ポートが選ばれない場合は `--source "ポート名"` / `--destination "ポート名"` で指定できます。その他のオプションは `--help` を参照してください。手動起動する前に自動起動中のブリッジを停止し、二重起動を避けてください。

`--learn` は入力 MIDI を表示する確認モード、`--keyboard-only` は仮想 MCU を使わない確認モードです。keyboard-only では PC 側から再生・停止するとブリッジ内部の再生状態がずれることがあります。

## ソースからビルド

Xcode Command Line Tools と Swift コンパイラーが必要です。リポジトリを取得して、そのフォルダーで実行します。

```sh
./scripts/build.sh
./scripts/check.sh
./install.command
```

`bin/launchkey-luna-bridge` に macOS 12 以降向けの Universal 実行ファイルを生成します。配布 ZIP の生成は `./scripts/package.sh 0.1.0` です。ソースのみの取得時は、インストーラーがビルドを実行します。

ログイン項目のラベルは以前のローカル版と同じ `com.codex.launchkey-luna-autostart` です。再インストール時はその設定を置き換え、既存の設定ファイルを `.backup` として保存します。

## 参考資料

- [Universal Audio: MCU コントロールサーフェスの設定](https://help.uaudio.com/hc/en-us/articles/4406796987540-Using-MCU-Control-Surfaces-with-LUNA)
- [Universal Audio: macOS の標準ショートカット](https://help.uaudio.com/hc/en-us/articles/360041651392-Default-LUNA-Keyboard-Shortcuts-and-Menu-Reference-macOS)
- [Novation: Launchkey MK4 の DAW モード仕様](https://userguides.novationmusic.com/hc/en-gb/articles/23754923378066-Launchkey-Programmer-s-DAW-mode)

ライセンスは未設定です。リポジトリの公開は、再配布・改変のライセンスを別途付与するものではありません。
