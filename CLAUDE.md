# プロジェクト概要: Pure Dartのテキストパス生成パッケージ

- 対話やエージェントドキュメントなど開発に必要なコミュニケーションは全て日本語を使用すること。
- コードコメント・DocCommentや、パッケージに含めるREADME.mdなどは英語を使用すること。

## 目標
Flutter (`dart:ui`) などの特定のフレームワークに依存しない、Pure Dartなフォント解析およびテキストパス生成パッケージを作成する。
フォントファイル（.ttf / .otf）を解析し、任意の文字列を「パス描画コマンドのリスト」という汎用的な中間形式に変換する。

## 開発手法: Kent BeckのTDD (Test-Driven Development)
本プロジェクトは、Kent BeckのTDDサイクル（Red -> Green -> Refactor）を厳格に守って進行してください。
1. **Red:** 実装前に、失敗するテスト（振る舞いや仕様を定義するテスト）を必ず書くこと。
2. **Green:** テストを通過するための、最もシンプルで最小限のコードを書くこと。
3. **Refactor:** テストが通った後で、コードの重複を排除し、設計を洗練させること。
※いきなり巨大なパーサーを書くのではなく、「ByteDataから1つのUint16を読むテスト」「フォントディレクトリをパースするテスト」「cmapテーブルをパースするテスト」のように、極小のステップでインクリメンタルに進めてください。

## アーキテクチャ方針
- **Core (Pure Dart):** バイナリ解析から汎用データ構造(`TextPathResult`)の生成までを担当。
- **Exporters (Separated):** 生成された中間データをSVG文字列や、Flutterの `ui.Path` などに変換する拡張メソッド群。

## 入力仕様とAPIのイメージ
Flutterユーザーが直感的に利用できるよう、入力は `ByteData` または `Uint8List` とします。Flutterの `rootBundle.load()` やDartの `File.readAsBytes()` から直接渡せる仕様です。

**【想定される利用側のコード (仕様のゴール)】**
```dart
// 1. フォントバイナリの読み込み (Flutterの例)
final byteData = await rootBundle.load('assets/fonts/MyFont.ttf');
final Uint8List fontBytes = byteData.buffer.asUint8List();

// 2. パッケージによるフォントのパース (コストが高いのでインスタンス化して保持)
final font = FontParser.parse(fontBytes);

// 3. テキストからパスデータの生成
final textPathResult = font.generatePath('Hello Dart', fontSize: 24.0);

// 4. Flutterの ui.Path に変換 (Exporterを利用)
final uiPath = textPathResult.toUiPath();
```

## コア・データ構造 (Dart 3仕様)
実装の基盤となる中間フォーマットの仕様です。sealed class を使用して型安全に定義してください。

```Dart
/// パスコマンドの基底クラス
sealed class PathCommand {}

class MoveTo extends PathCommand {
  final double x, y;
  MoveTo(this.x, this.y);
}

class LineTo extends PathCommand {
  final double x, y;
  LineTo(this.x, this.y);
}

class QuadTo extends PathCommand {
  final double controlX, controlY, x, y;
  QuadTo(this.controlX, this.controlY, this.x, this.y);
}

class CubicTo extends PathCommand {
  final double control1X, control1Y, control2X, control2Y, x, y;
  CubicTo(this.control1X, this.control1Y, this.control2X, this.control2Y, this.x, this.y);
}

class ClosePath extends PathCommand {}

/// テキスト文字列全体を解析した最終出力
class TextPathResult {
  final List<PathCommand> commands;
  final double unitsPerEm;
  final double ascender;
  final double descender;

  TextPathResult({
    required this.commands,
    required this.unitsPerEm,
    required this.ascender,
    required this.descender,
  });
}
```
