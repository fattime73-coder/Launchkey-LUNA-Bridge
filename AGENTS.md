# Launchkey-LUNA-Bridge

## 開発再開時の確認

- [開発引き継ぎ](DEVELOPMENT_HANDOVER.md) を読み、基準ブランチ `main` の最新差分と作業ツリーを確認する。
- Launchkey MK4からCoreMIDI仮想ポート経由でLUNAへMCU操作を送信。依頼範囲外の仕様変更や既存の未保存作業の上書きを避ける。
- 検証の目安は以下の通り。実行できない試験は理由を記録する。

bash scripts/check.sh。実機で再生・停止とポート設定を確認

認証情報、署名鍵、証明書、個人データは追加しない。コミット前にステージした差分と公開範囲を確認する。
