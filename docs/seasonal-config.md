# 季節系コンテンツの運営設定

ホームと検索ジャンルに出る季節系プレイリスト欄は、リポジトリ直下の
`seasonal.json` で運営側から操れます。アプリの更新は不要です。
アプリは起動時とホームの引っ張り更新時に
`https://raw.githubusercontent.com/nununununununununununununu/LyricFlow/main/seasonal.json`
を読みます（反映はGitHub側のキャッシュで数分遅れることがあります）。
取得に失敗したときは最後に読めた設定、それもなければ従来の日付判定
（クリスマス／冬／春／夏／秋）に戻ります。

## 書き方

何も指定しない（今までどおり日付判定）:

```json
{"version": 1, "enabled": true, "override": null, "entries": []}
```

期間限定の季節を足す（`start`/`end` は "MM-dd"、両端含む。
年末年始をまたぐ範囲も可）。日付判定より優先され、複数重なったら
先に書いたものが勝ちます:

```json
{
  "version": 1,
  "enabled": true,
  "override": null,
  "entries": [
    {
      "label": "ハロウィン",
      "queries": ["ハロウィン", "Halloween"],
      "tokens": ["ハロウィン", "Halloween"],
      "colorHex": "#7A3B00",
      "start": "10-20",
      "end": "10-31"
    }
  ]
}
```

今すぐ差し替える（日付に関係なく最優先）:

```json
{
  "version": 1,
  "enabled": true,
  "override": {
    "label": "バレンタイン",
    "queries": ["バレンタイン", "ラブソング"],
    "tokens": ["バレンタイン", "Valentine"],
    "colorHex": "#C2185B"
  },
  "entries": []
}
```

欄ごと消す:

```json
{"version": 1, "enabled": false, "override": null, "entries": []}
```

## 各項目

- `label`: 欄の見出しと検索カードの名前（30文字まで）
- `queries`: 公式プレイリストを探す検索語（最大6個）
- `tokens`: プレイリストのタイトルに含まれていなければならない語
  （最大8個）。検索結果の絞り込みに使います
- `colorHex`: 検索ジャンルカードの色 "#RRGGBB"（省略可）
- `start` / `end`: `entries` のみ。"MM-dd" 形式

`label`・`queries`・`tokens` が欠けた項目は無視され、日付判定に
戻ります。壊れたJSONを置いても、アプリ側は最後に読めた設定か
日付判定で動き続けます。
