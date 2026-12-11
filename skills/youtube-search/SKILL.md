---
name: youtube-search
description: Find and verify YouTube videos for a subject in specified target languages. Use every search source that returns results (native YouTube scraper plus multiple Invidious instances) because no single endpoint finds everything, then verify each candidate via oEmbed. Use whenever you need to discover or vet YouTube videos for a product, topic, or exact-named subject.
---

# Finding YouTube videos for a subject

This skill is domain-neutral. The user or target repository supplies:

- the **exact subject** (product/expression name, person, paper, tool, …),
- the **exact-match criteria** (what counts as the same subject, and what to reject),
- the **target languages** and any duration/channel preferences,
- the **output shape** required by the target repository.

If any of these is missing, ask for it before you search. Do not invent a catalog, schema, or substitute subject.

**Bundled scripts.** This skill ships its helpers in `scripts/` next to this file. Resolve the installed skill directory first, then run the scripts by absolute path. Do not assume `scripts/` exists in the target repository:

```bash
YT_SCRIPTS=/absolute/path/to/youtube-search/scripts
node "$YT_SCRIPTS/yt-search.mjs" "query"
node "$YT_SCRIPTS/yt-invidious.mjs" "query"
node "$YT_SCRIPTS/yt-verify.mjs" VIDEO_ID_1 VIDEO_ID_2
```

Requirements: Node.js 18 or newer (global `fetch` and `AbortSignal.timeout`). No API key.

## Hard rule: exact match only

A video may be used only if it matches the **exact subject** the user named. Never substitute another version, edition, age, brand, region, or same-style/same-topic item. If no video matches in a target language, emit nothing for that language. Never pad a language with a near match, and never place a video in a language slot unless its spoken language matches that slot.

## Workflow

### 1. Search — use ALL sources that return results

Run the same query through every search endpoint, then merge and dedup by video ID.

**A. Native YouTube** (`yt-search.mjs`):

```bash
node "$YT_SCRIPTS/yt-search.mjs" "Royal Salute Treasured Blend review"
```

Output is TSV: `id<TAB>length<TAB>channel<TAB>title`. Channel and length are shortlist signals. **Titles are auto-translated into English by YouTube — do not trust them for language determination.** The script sets `accept-language: en`; the query language and the channel indicate the true spoken language. A non-zero exit means this source failed — treat it as unavailable, not as "no results".

**B. Invidious instances** (`yt-invidious.mjs`):

```bash
node "$YT_SCRIPTS/yt-invidious.mjs" "Royal Salute Treasured Blend review"
node "$YT_SCRIPTS/yt-invidious.mjs" "ロイヤルサルート トレジャード ブレンド"
node "$YT_SCRIPTS/yt-invidious.mjs" "タリスカー 25年 テイスティング"
```

Output is `id ||| title [via <instance>]` per result, with status per instance on stderr. Titles here are preserved in the original language — this is how you spot genuine foreign-language videos that native search hides. The script tries several public instances and skips any that returned 401/403/"Endpoint disabled". If an instance is empty or fails, that is fine — the others may still hit. Instance availability changes over time; add or replace instances in the script only when a run shows they are needed.

**C. If both are thin**, try directly:

- More Invidious instances not already in `yt-invidious.mjs` (public instance lists exist), same `/search?q=` format.
- Plain `websearch` for the phrase in-language (e.g. `"Talisker 25" review youtube`) to discover a channel, then search that channel.

### 2. Query crafting (per language)

- Use the **exact subject name**, not a loose descriptor. Lesson: querying "Royal Salute 25" found nothing; "Royal Salute **Treasured Blend**" found the exact videos. Match the official name the user gave.
- Use the **native script for non-Latin scripts** (for example Japanese). For Latin languages, use the exact name plus a language-appropriate cue for the content type you need. Example cues for reviews/tastings:
  - `es`: cata, review, opinión, degustación
  - `en`: review, tasting
  - `pt`: review, degustação, opinião
  - `ja`: テイスティング, レビュー, 飲んでみた
  - `fr`: test, avis, dégustation, revue
- Run the query in the **target language**; the channel and the preserved title tell you whether the narration is actually in that language.

### 3. Shortlist

From the merged results, pick candidates per language (6–10 is a good shortlist size when the user does not specify otherwise). Favor:

- titles that name the **exact subject**,
- channels whose name and narration match the target language,
- the duration and content type the user asked for (for reviews, typically 3–20 minutes and review channels — not unboxing shorts or brand ads).

### 4. Verify every candidate (mandatory — no API key)

oEmbed returns the authoritative title and channel, which is the ground truth for spoken language and exact match:

```bash
node "$YT_SCRIPTS/yt-verify.mjs" VIDEO_ID_1 VIDEO_ID_2    # or: cat ids.txt | node "$YT_SCRIPTS/yt-verify.mjs"
curl -s "https://www.youtube.com/oembed?url=https://www.youtube.com/watch?v=<ID>&format=json"
```

- `200` → live and playable; `author_name` (channel) and `title` are authoritative.
- `404`/`DEAD` or `401`/`BLOCK` → dead or embed-blocked → discard. `ERR` → retry once, then discard.
- Apply the hard rule: reject if the oEmbed title shows a different subject/version/edition, or if the spoken language does not match the target slot. Do not list an English video in a non-English slot.

### 5. Output

Emit results in the shape the target repository or user requires. If no shape is specified, emit one line per chosen video:

```
<language>	<url>	<short label: title / channel>
```

Rules:

- one entry per subject per language, unless the user asks for more;
- label short and, where possible, in the video's language;
- no entry for a language with no verified exact match — say so explicitly in your report instead of filling the slot.

**Example (whisky catalog).** For a whisky product you emit entries such as `{ "language": "en", "platform": "youtube", "url": "https://www.youtube.com/watch?v=ID", "label": "<short title/channel>" }` for the exact expression, per language. This is an example shape only — follow the target repo's own schema when it has one.

---

## Common pitfalls

- **Trusting auto-translated titles.** YouTube rewrites titles to the `accept-language` hint. Always confirm via oEmbed, and use the channel plus preserved-title sources to judge the real language.
- **Searching a loose name.** Always search the exact subject; use the native script for non-Latin languages.
- **An Invidious instance returning 401/403/"Endpoint disabled".** Expected for some instances — the script skips them automatically; native YouTube still works.
- **Treating a failed source as "no results".** A non-zero exit or missing `ytInitialData` from `yt-search.mjs` means that source failed. Report it and rely on the remaining sources.
- **Pad-filling a language.** If no exact-match video exists in a language after an honest multi-source search, ship nothing for it. Never substitute a different subject.
- **A video in the wrong language slot.** Forbidden — a non-localized video belongs only in its actual spoken-language slot.
