# Launchkey-LUNA-Bridge 開発引き継ぎ

## 再開地点

確認版は **v0.1.0 実験版**。基準は `main` の `0907373accecc6dfb4898c7afc2679da5e236751`。再開時に `git fetch origin --tags` と `git status -sb` で更新を確認する。版表記とコミットは別に管理する。

## 保存内容と機能

Launchkey MK4からCoreMIDI仮想ポート経由でLUNAへMCU操作を送信

## 環境・依存関係・ビルド

macOS 12+、Xcode Command Line Tools、USB接続のMK4、MCU対応LUNA。bash scripts/build.sh

## テスト手順

bash scripts/check.sh。実機で再生・停止とポート設定を確認

今回の検証範囲は「静的確認のみ。ビルド・動作試験は未実施」。元の端末にある作業差分は対象外。

## 既知の問題・制約・未実装の確認範囲

キーボード操作にはアクセシビリティ許可が必要。実機での全割り当ては要検証

記載のない不具合や未実装項目の有無は未確定。未検証項目は再現後に判定する。

## 次の作業案

再接続時の重複入力と操作対応表を実機で検証する

元環境では全worktreeで未追跡ファイルを含む状態、ローカル専用ブランチ、stash、タグを照合する。機密設定は安全な保管先から復元し、値を文書やGitに残さない。
