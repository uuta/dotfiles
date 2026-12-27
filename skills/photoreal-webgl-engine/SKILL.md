---
name: photoreal-webgl-engine
description: 超軽量（<60KB gzip・依存ゼロ）なフォトリアルWebGL2描画＆構造破壊・粉塵エンジン（~/Source/photoreal-webgl-engine）を使って、Web 3Dゲーム・破壊物理ステージ・カスタムシェーダーを構築・改善・計測するときに使う。Three.js等の重い外部3Dライブラリを使わず高速・リアルな3D Webゲームを短期制作するときや、レンダリング品質・破壊物理・粉塵表現のR&D改善ループを回すときに使用する。2DのみのUI制作やBlenderオフライン動画レンダリング単体には使わない。
---

# Photoreal WebGL2 Engine

依存ゼロの WebGL2 6パス描画パイプライン・構造破壊／粉塵ソルバ・ヘッドレス品質計測ハーネス（`~/Source/photoreal-webgl-engine`）を使い、軽さと実写級の見た目を両立した 3D Web ゲームを構築・改善する。

## 正本の場所と原則

1. **エンジン正本**: `~/Source/photoreal-webgl-engine`（`src/`, `tools/measure_frame.py`, `tests/self_check.mjs`）。コードや計測ツールはこのリポジトリを正本とし、この skill 内にコードを二重持ちしない。見つからない端末では場所をユーザーに確認し、勝手にゼロからエンジンを作り直して埋め合わせない。
2. **アーキテクチャ・バッファ仕様・品質ゲート詳細**: [references/architecture-and-gates.md](references/architecture-and-gates.md) を最初に読む。

## ゲーム側からの組み込み方（ビルド不要・ネイティブESM）

ゲーム側リポジトリ（例: `~/Source/weapon-puzzle-game`）からは、バンドラ無しでそのままブラウザ `<script type="module">` と `new Worker(..., { type: 'module' })` が動くようシンボリックリンク＋`file:` 依存で参照する。

```bash
mkdir -p vendor
ln -sfn ../../photoreal-webgl-engine vendor/photoreal-webgl-engine
```

- **レンダラ (`PhotorealWebGLRenderer`)**: 空・太陽光シャドウ・PBR建築/破片・`f/2.0` ボケキャッシュ・半解像度ソフト深度VFX/粉塵・ACES合成を担当。一人称の手元デバイス・銃器・コックピット等の近景オブジェクトは `onRenderForeground(gl, cam)` フックで合成後に描画する（遠景の煙が近景デバイスに被るのを防ぐため）。
- **ステージ定義 (`stageConfig`)**: ゲーム側は `buildWorld(sim)`（静的プロップ＋`sim.addDestructibleBuilding(cfg)`）と `spawnBarrage(sim, ...)` / `sim.spawnProjectile(...)` だけを記述する（1ステージ約150〜250行）。
- **物理 Web Worker (`createSimWorkerHost`)**: ゲーム側の `physics-worker.js` は `createSimWorkerHost(createStageSim)` の3行でゼロコピー `Transferable` `ArrayBuffer` ループに接続する。

## 破壊リアリズム＆パフォーマンスの必須不変条件

エンジンやステージを拡張・改善する際は、以下の実証済みルールを必ず守る：

1. **面内2D欠け判定 (`rim2D`) とHP連動**: 直方体セルの欠けシェーダーでは必ず法線軸を除いた面内2軸距離 `rim2D` を使い、外縁16%以内の単調ノッチに制限する（3軸 `min` は全サーフェスで `0.0` になり空中浮遊ピクセルや透明ゴースト支柱を生むため禁止）。また `damage >= 0.42` の欠け閾値は実HP損失＋隣接欠損セルにのみ連動させる。
2. **下から上の単調片持ち距離 (`S <= 1`)**: 6近傍BFSは屋根伝いに外壁がぶら下がる「逆J字オーバーハング」を残すため使わない。必ず下階からの単調支持距離パス（最大1セル片持ち `S <= 1`）で判定し、`S > 1` の浮いた上層壁塊は剥離クラスタ（`fallingClusters`）として重力落下・粉砕させる。
3. **重力沈降する3オクターブ粉塵 (`kind = 4`) と実着地瓦礫**: コンクリート粉塵は全高度の破砕・パンケーキ圧縮ブローアウトから発生させ、火災煙（上昇）とは逆に重力沈降させて `y = 0m` で地表サージへ偏向させる。3D瓦礫マウンド（`rubbleHeights`）は破片が実際に着地（`settled = true`）した時点でのみ積み上げる。
4. **ホットループでのゼロGC・O(1)削除**: 数千要素の破片・パーティクル配列で `Array.splice` を使わず、末尾スワップ `arr[i] = arr[arr.length - 1]; arr.pop()` を使う。

## 5段階レンダリングR&D＆品質ゲート（変更時の検証手順）

シェーダー・破壊物理・VFXを変更したら、完了報告前に必ず以下を通す：

1. **構造不変チェック**: `node ~/Source/photoreal-webgl-engine/tests/self_check.mjs` が通ること（`S > 1` の空中オーバーハング残存 `0`）。
2. **軽量・描画負荷ゲート**: ゲーム＋エンジン合計 gzip ペイロード `< 500 KB`（エンジンコア単体目安 `< 60 KB` gzip）、1フレーム Draw Calls `<= 15`、Worker 物理ステップ `p50 <= 4.0 ms`。
3. **実写トーン＆チラつき計測 (`tools/measure_frame.py`)**:
   - ヘッドレス Chrome WebGL2 でキャプチャした代表フレームを Golden Reference（コンセプトアートまたは実写リファレンス）と比較し、`luminance_curve_mae <= 0.10`・`shadow_color_l2 <= 0.18` を満たすこと。
   - 連続4フレームの静止領域フリッカーが `static_region_flicker_mae <= 0.008` 以下であること（ビルボードにスクリーンスペース `gl_FragCoord` ノイズを乗せない）。
4. **独立ブラインド視覚レビュー（大きな見た目変更時）**: 実装者自身の目視に加え、必要に応じて別モデル（Astra / Opus 等）へレンダリング画像とシェーダーを渡し、「3DCGっぽく見える箇所・物理的に不自然な残存」を批評させて潰す。
