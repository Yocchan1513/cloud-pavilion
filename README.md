<div align="center">

# ☁️ 雲閣（CloudPavilion 日本語化フォーク）

**CloudReve V4 API** に対応したセルフホスト型クラウドストレージのクライアントアプリ（Flutter製）を、日本語化した個人利用向けフォークです。

[![license](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![platform](https://img.shields.io/badge/platform-Android-green.svg)]()

</div>

## 元プロジェクトとクレジット

このリポジトリは [Miriy-been/cloud-pavilion](https://github.com/Miriy-been/cloud-pavilion)（云阁 CloudPavilion）のフォークです。
アプリの設計と実装は、すべて元の作者 **Miriy-been** さんによるものです。優れたクライアントを公開してくださったことに、心から感謝と敬意を表します。

- ライセンスは元リポジトリの [MIT License](LICENSE)（Copyright (c) 2026 Miriy-been）を変更せずにそのまま引き継いでいます。
- 本フォークは元の作者の公式版ではありません。本フォークに関するお問い合わせは、元の作者ではなく本リポジトリの Issue へお願いします。

## 本フォークでの変更点

- UI テキストの日本語化（アプリのロケールを日本語に固定）
- アプリ名を「雲閣」に変更
- 更新チェックの確認先を本フォークに変更（下記「更新チェックについて」を参照）
- 投げ銭用 QR コードの表示をやめ、元プロジェクトへのリンクに変更
- GitHub Actions による APK の自動ビルド

## 機能

- **ファイル管理**：フォルダの閲覧（リスト / グリッド）、並べ替え、パンくずナビゲーション、ファイル詳細
- **一括操作**：複数選択してのダウンロード、共有、削除、名前変更、移動 / コピー
- **カテゴリ表示**：画像 / 動画 / 音楽 / ドキュメントの絞り込み
- **プレビュー**：画像、動画、音声、ドキュメントのオンラインプレビュー
- **音楽再生**：バックグラウンド再生、通知領域での操作、リピート、ジャケット画像のキャッシュ
- **転送管理**：アップロード / ダウンロードのバックグラウンド実行、一時停止・再開、失敗時の再試行
- **ゴミ箱**：復元、完全削除、まとめて空にする
- **共有リンク**：作成 / 編集 / 削除、URL のコピー
- **ログイン**：パスワード / 指紋認証、複数アカウントの切り替え、トークンの自動更新
- **その他**：ダーク / ライトテーマ、キャッシュの自動削除

## スクリーンショット（元版・中国語 UI）

| ストレージ | カテゴリ | 転送 |
| --- | --- | --- |
| ![](images/存储页.jpg) | ![](images/分类页.jpg) | ![](images/传输页.jpg) |

| ログイン | ユーザー | アカウント管理 |
| --- | --- | --- |
| ![](images/登录页.jpg) | ![](images/用户页.jpg) | ![](images/账户管理.jpg) |

| 画像プレビュー | 音楽プレーヤー |
| --- | --- |
| ![](images/图片预览效果.jpg) | ![](images/音乐播放器.jpg) |

## 技術スタック

- Flutter / Dart
- dio（リクエストのインターセプト、トークンの自動更新）
- just_audio + audio_service（バックグラウンド再生）
- flutter_cache_manager（サムネイル / ジャケット画像のキャッシュ）
- flutter_secure_storage（認証情報の暗号化保存）、local_auth（生体認証）

## 動作環境

- Flutter 3.44 系（CI は 3.44.9 で固定。3.47 以降は Gradle / Android Gradle Plugin の更新が必要）
- Android 7.0（API 24）以上
- Cloudreve V4 のサーバー（自分で用意したもの）

## ビルド方法（ローカル）

```bash
git clone https://github.com/Yocchan1513/cloud-pavilion.git
cd cloud-pavilion
flutter pub get
flutter build apk --release   # 出力先: build/app/outputs/flutter-apk/
```

`android/key.properties` がない場合は debug 署名でビルドされます。正式な署名を使う場合は、次の内容で作成してください（**このファイルはコミットしないでください**）。

```properties
storeFile=upload-keystore.jks   # android/ からの相対パス
storePassword=********
keyAlias=upload
keyPassword=********
```

## GitHub Actions による自動ビルド

`.github/workflows/android-apk.yml` が、main への push、`v*` タグ、PR、手動実行のタイミングで APK をビルドします。
ビルドした APK は、各実行の **Artifacts** からダウンロードできます（30 日間保持）。

正式な署名付きの APK にするには、リポジトリの Settings → Secrets and variables → Actions に次の値を登録します。

| Secret | 内容 |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | キーストアを Base64 にした文字列 |
| `ANDROID_KEYSTORE_PASSWORD` | キーストアのパスワード |
| `ANDROID_KEY_ALIAS` | 鍵のエイリアス |
| `ANDROID_KEY_PASSWORD` | 鍵のパスワード |

Base64 文字列は次のように作れます。

```powershell
# Windows (PowerShell): クリップボードにコピー
[Convert]::ToBase64String([IO.File]::ReadAllBytes("upload-keystore.jks")) | Set-Clipboard
```
```bash
# macOS / Linux
base64 -w0 upload-keystore.jks   # macOS では: base64 -i upload-keystore.jks
```

Secrets が登録されていない場合や PR のビルドでは、debug 署名の APK（Artifact 名に `debug-signed` と付きます）が作られます。debug 署名の鍵はビルドのたびに変わるため、上書きインストールによるアップデートはできません。

## 更新チェックについて

アプリは起動時（`lib/page/index/bottomBar.dart`）と設定画面から、GitHub Releases に新しいバージョンがないか確認します（`lib/util/UpdateChecker.dart`）。
本フォークでは、確認先を元リポジトリから**本フォーク**（`Yocchan1513/cloud-pavilion`）の Releases に変更しています。

- 新しいバージョンを配布するときは、`pubspec.yaml` の `version` を上げてから（日本語化版は `1.5.1-jp+2` のように末尾に `-jp` を付けます）、`v1.5.1-jp` のような形式のタグで Release を作り、APK を添付します。
- Release が1つもない間は、起動時の自動確認は何も表示しません。設定画面から手動で確認すると「アップデートを確認できませんでした」と表示されます。
- 更新チェックが不要な場合は、`bottomBar.dart` の `UpdateChecker.check(...)` の呼び出しを削除します。

なお、更新チェックで送るのは GitHub API への認証なしの GET リクエストだけです。Cloudreve のトークンなどは送信されません。

## コミットしてはいけないもの

公開リポジトリには、次のものを**絶対にコミットしないでください**。

- 署名鍵とその関連ファイル：`*.jks` / `*.keystore` / `android/key.properties` / Base64 にした鍵
- `android/local.properties`（ローカル環境のパス）
- 自分のサーバーの URL、アカウント、パスワード、トークン（スクリーンショットや Issue に写り込むのも避けてください）
- `.env` などの環境変数ファイル

サーバーの URL や認証情報は、アプリ内のログイン画面で入力します。端末内の安全な領域に保存されるため、ソースコードに書き込む必要はありません。
鍵などは `.gitignore` で除外していますが、`git add` の前に `git status` で確認する習慣をつけてください。

## 既知の制限

- ログイン画面は二段階認証（2FA）に未対応
- オンラインプレビューに対応するファイル形式は限られています

## 免責事項

- 本アプリは CloudReve の**非公式**クライアントです。CloudReve 公式とは関係ありません。
- 本アプリを使って任意のサーバーに接続したことで生じたデータや結果については、利用者が自分で責任を負うものとします。接続先のサービス規約と法令を守って利用してください。
- 元プロジェクトの免責事項は [元リポジトリの README](https://github.com/Miriy-been/cloud-pavilion#readme) を参照してください。

## ライセンス

[MIT License](LICENSE)。元の作者 Miriy-been による著作権表示を、そのまま残しています。
