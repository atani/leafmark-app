# 流入チャネル別の投稿原稿

月間インプレッションが 1,000 しかないことが購入の律速になっている(`post-launch-kpi.md` 参照)。
App Store 検索だけでは母数が増えないため、対象読者が既にいる場所へ出す。

投稿は本人が行う。ここでは原稿と各コミュニティの作法だけを用意する。

**英語の本文案(Show HN と r/ObsidianMD)は AI が書いたものです。どちらのコミュニティも AI が書いた文章の投稿を禁じているため、そのまま貼らないでください。** 事実関係の確認用に残しています。

## 共通方針

- 宣伝文体を使わない。これらのコミュニティは広告を即座に見抜いて反発する
- **制約を先に書く**(PDF 非対応・TTS 非対応・iOS のみ・DRM 付きは開けない)。
  後から発覚するより、最初に言ったほうが信頼される
- 買い切りであることは事実として一度だけ書く。繰り返すと宣伝になる
- 質問には実装の詳細で答える。ここが技術系コミュニティで効く

## 1. Show HN(Hacker News)

投稿条件は「作った本人」「実際に使える状態」。タイトルは `Show HN: ` で始める。
平日の米国朝(JST 22:00〜24:00)が動きやすい。

投稿は 1.24 の配信後に行います。1.24 では、同梱サンプルから無料の書き出しまでを案内するカードがライブラリに入ります。

[HN のガイドライン](https://news.ycombinator.com/newsguidelines.html)は、AI が生成した文章の投稿を禁じています(2027-01-01 に確認)。本文もコメントへの返信も、本人が自分の言葉で書きます。

**タイトル案**

```
Show HN: Leafmark – An iOS EPUB reader that exports highlights as Markdown
```

**事実の確認用(AI が作成。投稿には使わない)**

```
I read a lot of EPUBs and take notes as I go, but the notes always ended up
stuck inside whichever reader I used. So I built Leafmark.

It is an iOS EPUB reader with one specific goal: whatever you highlight, you
can get back out as plain Markdown and drop into Obsidian, Notion, or any
folder of text files. There is no account, no Leafmark server and no ads. Your
books and highlights are stored on your device.

It is not telemetry-free. The App Store build sends anonymous purchase-funnel
events through Firebase Analytics (paywall shown, free export used, purchase
tapped and so on, plus Firebase's standard events like first launch and session
start), and purchase records go to RevenueCat. Book titles, text, highlights
and notes are never sent to either.

Some details that might interest people here:
- Rendering is Readium 3 in a WKWebView, with the reading position stored per
  book as a locator rather than a page number, so it survives font changes.
- Highlights, bookmarks and reading positions sync between your own devices
  through iCloud Drive (no CloudKit, just JSON files in the app's iCloud
  container), so there is no backend for me to operate. The EPUB files
  themselves are not synced.
- Export is one Markdown file per book: YAML front matter (title, author,
  source, export date), then each highlight as a blockquote with your note and
  its position in the book as a percentage. You can keep reading order or group
  the highlights by color.

Limitations, up front: EPUB only (no PDF), no text-to-speech, iOS/iPadOS only,
and DRM-protected books will not open.

Reading is free. The free tier keeps up to three highlights per book and
includes one Markdown export. A one-time purchase unlocks unlimited highlights
and exports and the full reading stats.

Happy to answer anything about the Readium integration or the sync design.
```

## 2. 🔴 r/ObsidianMD — この原稿では投稿しない

2027-01-01 に[規約](https://www.reddit.com/r/ObsidianMD/about/rules)を確認しました。この原稿は 1 つ目に当たります。コミュニティへの参加歴が無ければ、2 つ目にも当たります。

> Don't post AI-generated content, it will be removed.

> If your first and only post is to promote your project (vibe-coded or otherwise), you will be immediately banned.

[モデレーターの投稿](https://www.reddit.com/r/ObsidianMD/comments/1s8nt0m/if_your_first_post_is_to_promote_your_app_you/)では、Obsidian 向けに作ったものの共有は歓迎されています。一方で、Obsidian との関わりが薄いものを宣伝する場ではない、とも書かれています。

投稿できるのは、本人がこのコミュニティで質問や回答に参加していて、本文も自分の言葉で書く場合だけです。宣伝を目的に参加の実績を作ることはしません。

以下は、以前の方針と原稿です。Obsidian との接続点を具体的に示さないと弾かれる。
「Obsidian に何がどう入るか」を実例で見せるのが要点。**エクスポートした Markdown の実物を貼る**。

- 例は `Sources/HighlightStore.swift` の `exportMarkdown`(By Color)の書式に合わせています。書式を変えたら、この例も直します。
- 引用は同梱の Frankenstein の 10 章・20 章・23 章にあります。位置の %(45%・75%・88%)は、2027-01-01 に iPhone 17 のシミュレータ(文字サイズは初期設定)で実際に書き出した値です。画面の幅や文字サイズにより少し変わります。
- リンクは公開中のカスタムプロダクトページ「Markdown Obsidian US」です。キャンペーン名は `lf-reddit-obsidian` です。

**タイトル案**

```
I built an iOS EPUB reader that exports highlights as Markdown for Obsidian
```

**事実の確認用(AI が作成。投稿には使わない)**

```
I made this, so treat it as a self-promo post. I wanted my ebook highlights to
end up in my vault as plain files, so I built an EPUB reader for iPhone and iPad
called Leafmark.

You get one Markdown file per book. This is the format, using three highlights
from Frankenstein (it comes with the app) grouped by color:

    ---
    title: "Frankenstein"
    author: "Mary Shelley"
    source: Leafmark
    exported: 2027-01-01
    ---

    # Frankenstein
    by Mary Shelley

    ## Yellow

    > Life, although it may only be an accumulation of anguish, is dear to me, and I will defend it.

    — at 45%

    > Nothing is so painful to the human mind as a great and sudden change.

    Compare with the creature's speech in chapter 10.

    — at 88%

    ## Green

    > Beware; for I am fearless, and therefore powerful.

    — at 75%

The front matter shows up as properties in Obsidian. The line under the second
quote is where your own note goes. You can also export in plain reading order,
without the color headings.

It is not a plugin and it does not sync into your vault. You export a book and
save the file through the iOS share sheet.

Reading is free, the first export is free. The free version keeps up to three
highlights per book and includes one export in total. After that there is a
one-time Pro purchase for unlimited highlights and exports.

You don't need an account, Pro is not a subscription, and reading, highlighting
and exporting all happen on the device.

On privacy: if you use iCloud Drive, highlights, bookmarks, reading positions
and your list of titles sync through your own iCloud. The app also sends
anonymous analytics about app launches and the purchase flow (Firebase), and
purchase records (RevenueCat). Book titles, text, highlights and notes are never
part of that.

Limits: DRM-free EPUB only, no PDF, no text-to-speech, no Android.

App Store: https://apps.apple.com/app/apple-store/id6781045740?ppid=45947594-c770-4a00-b8ec-3908753c0ee2&pt=129044417&ct=lf-reddit-obsidian&mt=8

If you keep book notes in Obsidian, I'd like to know what you would change in
that file. Is the color grouping useful, and are there properties you would want
in the front matter?
```

## 3. 🔴 Obsidian 公式フォーラム(Share & showcase)— 投稿しない

**当初この項目を投稿先として挙げたのは調査不足だった。規約を確認せずに書いていた。**

2026-07-26 に実際の投稿画面を開いたところ、カテゴリのテンプレートが次の警告で始まっていた。

> MUST READ - FAILURE TO FOLLOW THE RULES WILL LEAD TO A BAN
> Please, remember that the main purpose of this forum is to help Obsidian users.
> This goal should not be abused to advertise third-party projects.
>
> General Rules:
> - We will only accept Obsidian plugins, themes, CSS snippets, tips, and custom vaults
>   (workflow showcases).

Leafmark は iOS の EPUB リーダーであり、プラグインでもテーマでも CSS スニペットでもない。
third-party project の宣伝そのものに当たり、**アカウント BAN のリスク**がある。
プラグイン / テーマは community directory への登録も必須で、当然満たさない。

投稿は中止した。得られる露出より、アカウントを失う損失のほうが大きい。

### それでも Obsidian 層に届けたい場合

規約が認めている枠は **custom vaults(workflow showcase)** のみ。
アプリ紹介ではなく「EPUB のハイライトを vault に取り込むワークフロー」を主題にし、
Leafmark は手段として一度触れるだけにする必要がある。
それでも宣伝と判断される余地は残るため、実施するかは要判断。

r/ObsidianMD は別コミュニティで規約も別。条件は 2 章にあります。

## 4. MobileRead フォーラム

既に v1.5 でレビューを 2 件獲得している唯一の実績チャネル。
ここは EPUB の仕様に詳しい層なので、リリースごとに淡々と更新を出すのが合う。

**投稿案(v1.9 更新報告)**

```
Leafmark 1.9 is out. Since the last post here:

- Highlights, notes and reading positions now sync between your own devices
  through iCloud Drive. There is no server involved.
- Your library list syncs too, so after a reinstall the app can tell you which
  EPUBs you had. It does not move the files — you re-import them and the
  annotations reattach.
- Bookmarks, image zoom, and per-book reading statistics.

Still EPUB only and still DRM-free only. Feedback on the export format is
welcome.
```

## 5. Zenn(日本語・技術記事)

日本語圏で唯一まとまった読者を持つ自前チャネル。宣伝記事ではなく**技術記事として成立させる**。
アプリは記事の題材として登場させ、末尾で一度だけ触れる。

**タイトル案**

- 「iOS の EPUB リーダーを Readium 3 で作って、ハイライトを Markdown で取り出せるようにした」
- 「サーバーを持たずに iCloud Drive だけで iPhone と iPad の読書データを同期する」

**2 本目は全文を書き起こし済み**: `docs/drafts/zenn-icloud-sync.md`(textlint 通過済み)。
`published: false` にしてあるので、Zenn へコピーして中身を確認してから公開できる。

**構成案(2 本目のほうが読まれやすい)**

1. 課題: 読書ハイライトが各リーダーに閉じ込められる
2. 制約: アカウントもサーバーも持ちたくない(運用コストとプライバシー)
3. 設計: iCloud Drive のユーザーコンテナに注釈を置き、CloudKit を使わない理由
4. 実装: 競合解決をどうしたか、書き込みのフラッシュタイミング、ライブ監視
5. 詰まった点: 再インストール時にファイル実体が無いので蔵書カタログだけ別に同期した話
6. 結果と、まだ解けていない問題
7. 末尾に 1 行だけアプリのリンク

`~/.claude/rules/x-post-quality.md` に従い、X で告知する場合は URL 除き 120 字以内・ですます調。

## App Store レビューへの返信(US の 1★)

US ストアは評価 1 件・平均 1★。本文は v1.8 に対するもので、タイトルは
"Excellent ebook reader"、内容は「見込みはある。使いやすい。ただし現状は
バグでアプリが使えないので直してほしい」という趣旨。

製品自体は評価されているため、**具体的な症状を聞き出せれば復帰の見込みがある**。
1 件しか評価が無い状態で 1★ が居座ると、今後の全インプレッションの転換率を潰す。

返信案(App Store Connect の「デベロッパ返信」に貼る)。

```
Thank you for the kind words about the reader, and I am sorry it is not
working properly for you.

I would very much like to fix what you ran into, but I cannot tell from the
review which part is failing. If you have a moment, the support page below
takes a message and there is no account or sign-up involved — a sentence
about what you were doing when it broke, and which iOS version and device
you are on, is enough for me to reproduce it.

Version 1.9 is now out with fixes around library restore and re-importing
books. If your issue was there, it may already be resolved.

https://atani.github.io/leafmark-app/support.html
```

返信で避けること。

- 評価の変更を依頼しない(Apple のガイドライン上も避けるべきで、読み手の心証も悪い)
- 原因を推測して断定しない(実際まだ特定できていない)
- 言い訳や仕様説明を長く書かない。聞く姿勢だけを示す

### 解決済み(2026-07-26): 症状は split-page 不具合だった

上記は返信を書いた時点の記録で、その後に原因が判明した。

MobileRead のスレッドで 2 名が同じ症状を報告していた。ページを送ると次ページの
先頭行が現在のページに重なる不具合で、`ReaderView.swift` が Readium の
`contentInset` を上下 20pt に縮めていたことが原因(v1.6 以降の全バージョンに存在)。

1 つ星の "bugs that make the app unusable" はこれを指していたと考えられる。
修正は v1.10 でリリース済み。

**この経緯から得られた教訓**: 症状が分からないときは、App Store のレビューより
フォーラムのほうが具体的な情報が得られる。1 つ星が付いた時点で MobileRead の
既存スレッドを確認していれば、2 週間早く直せていた。

## 投稿順序

1. MobileRead(既存の実績チャネル。低リスクで即出せる)
2. Zenn(日本語圏。記事の準備に時間がかかる)
3. Show HN(一度しか使えないため、1.24 の配信後に、上記のフィードバックを反映してから出します)

Show HN を最後にするのは、失敗しても再投稿が効かないため。
先に小さいコミュニティで質問に答える練習をしてから出す。

r/ObsidianMD と Obsidian 公式フォーラムは、規約により順序から外しています。
