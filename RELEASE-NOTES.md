# v0.1.0 Experimental

Launchkey MK4 の DAW 操作を LUNA に送る macOS 用 MIDI ブリッジの初回公開版です。

- Play / Stop / Record / Loop / Metronome などを MCU に変換
- Quantise / Redo などを LUNA のキーボード操作へ変換
- ログイン時の自動起動と固定識別子の仮想 MIDI ポート
- 機器が未接続でも常駐して再接続を待機
- Apple Silicon / Intel 向け Universal 実行ファイルを同梱
- `install.command` / `uninstall.command` を同梱

インストール後、LUNA の Controllers で Input / Output に `Launchkey LUNA Bridge` を一度設定してください。キーボード操作には macOS のアクセシビリティ許可が必要です。

ビルド、署名整合性、個人パスを含まないインストール準備、再インストールを確認しています。実機と LUNA を組み合わせた全操作、および LUNA 再起動後の設定保持は未検証です。Intel はビルド確認のみです。Apple の公証は受けていません。
