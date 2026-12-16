# Timio Curated Analytics — Curation Playbook & Rules

> **Core Philosophy**: Raw, uncleaned time-tracking charts lie. Users type typos (`gather sorces`, `play gaes`), leave default categories untouched (`Ets2` and `Rest` tagged `study`), double-log overlapping blocks, and rush past lock screens.
>
> **Zwanane solves this with a 3-stage Zero-Rebuild Loop**:
> 1. **Capture (Automatic)** — Timio continuously logs every block, reschedule, resize, Moment of Madness bypass, and Zwanane tool pulse (`Focus Room`, `Notak`, `Ulwazi`, `Focusy AI`, `Okum`).
> 2. **Curate (Us + This Playbook)** — We pull the raw files, audit & normalize the data using the rules below, derive brutally honest insights, and write `analytics_blueprint.json`.
> 3. **Render & Sync (Instant, Zero Rebuild)** — Zwanane renders the new charts immediately on Reload (zero Flutter changes, zero version bump) and automatically P2P-syncs the edition to Android.

---

## Folder Map (`~/Zwanane/timio_analytics/`)

| File | Role |
| :--- | :--- |
| `raw_snapshot.json` | Auto-exported snapshot of all `timio_blocks` + correlated Zwanane activity + active courses + event totals |
| `raw_events.jsonl` | Append-only live telemetry: `created`, `moved`, `resized`, `extended`, `deleted`, `moment_of_madness`, and `zwanane_engagement` pulses |
| `analytics_blueprint.json` | **Active zero-rebuild dashboard blueprint** rendered natively by `TimioAnalyticsScreen` |
| `editions/*.json` | Archived past editions (`edition_01_...json`, `edition_02_...json`) selectable inside the Analytics edition picker |
| `ANALYTICS_PLAYBOOK.md` | This rules document — always read before running a curation pass |

---

## Step 1 — What to Collect Before Every Update

Always inspect **all 5 sources** before writing a new edition:
1. `~/Zwanane/timio_analytics/raw_snapshot.json` (click **Export Snapshot** in Timio Analytics or query `~/Zwanane/zwanane.db` directly for latest truth).
2. `~/Zwanane/timio_analytics/raw_events.jsonl` — check:
   - `moment_of_madness` triggers (count, total lost minutes, reason tags: `I'm lazy` vs `I'm delaying` vs `Quick peek`, peak hours).
   - `moved` / `resized` / `extended` drift (which blocks keep getting pushed forward?).
   - `zwanane_engagement` pulses (`focus_room`, `notak`, `ulwazi`, `focusy`, `okum` tagged with `active_block_id`).
3. `~/Zwanane/zwanane.db` tables:
   - `timio_blocks` (active & soft-deleted blocks)
   - `notes`, `documents`, `study_logs` (including `session_type = 'focus_room'`), `focusy_messages`, `tasks`, `courses` (`is_active = 1`)
4. `~/Zwanane/telemetry_survey.jsonl` — check recent mood/UX survey reflections if any landed in the window.
5. Previous edition in `~/Zwanane/timio_analytics/editions/` — compute **edition-over-edition deltas** (`+12% Zwanane follow-through`, `↓ 140m lost to bypasses`, etc.)!

---

## Step 2 — Mandatory Cleansing & Classification Rules

### 2.1 Living Alias & Typo Normalization Dictionary
Never group by raw string or blindly trust `timio_blocks.category`! Always classify by **semantic title intent** first, growing this dictionary as new habits appear:

| Canonical Cluster | Raw Patterns / Typos / Examples | Default Color |
| :--- | :--- | :--- |
| **Deep Course Study & Revision** | `revise`, `read`, `past paper`, `scs 2203`, `scs 2209`, `scs 2210`, `imcn`, `math structures`, `discrete`, `study <course>` | `purple` |
| **Lectures** | `lecture`, `Lecture`, `lecture computing`, `mobile app lecture`, `Lecture mobile application` | `indigo` |
| **Resource Gathering & Prep** | `gather resources`, `gather sorces`, `Gather mobile dev sourves`, `get resources`, `looking for course material`, `look fore souse material`, `material`, `net hunting` | `amber` |
| **Exornet / Project Sprints** | `exornet`, `finish exornet`, `code exornet`, `FINISH EXORNET 1` | `cyan` |
| **Building & Dev Projects** | `build focus room`, `Finish focus room`, `build workspace`, `antigravity updates`, `iimcn build`, `Techno 3d building` | `mint` |
| **Rest, Lunch & Recovery** | `rest`, `Rest`, `lunch`, `nap`, `sleep`, `Errands & Reset` | `pink` |
| **Errands, Qprint & Admin** | `Print`, `Printing job`, `Collect jacket`, `Buy timolol eye drops`, `Clean up` | `slate` |
| **Travel, Family & Church** | `All night*`, `Service prep`, `masase`, `gwanda`, `church` | `#8B5CF6` |
| **Gaming & Entertainment** | `Ets2`, `Euro truck`, `play games`, `play gaes`, `gaming`, `youtube`, `movie` | `rose` |
| **Moment of Madness / Bypass** | `category == 'madness'`, `Moment of Madness · *`, OR legacy junk unlocks (`qwerty`, `reet`, `Re`, single-word gibberish) | `rose` |

### 2.2 Overlap & Double-Log Deduplication Rule
- Compute **Raw Scheduled Hours** = sum of `(end - start)` across all active blocks.
- Compute **Merged Wall-Clock Hours** = interval union of all active blocks (and per-cluster merged intervals) so overlapping double-entries (e.g. `09:15:01 Rest` + `09:15:10 rest`) never inflate reality.
- Always surface **Overlap Inflation (`raw - merged`)** when it exceeds `2h`.

### 2.3 Default-Category Drift Audit
- Calculate what percentage of `category == 'study'` hours were actually **non-study** (Rest, Gaming, Travel, Errands, Bypasses). Highlight this in a `comparison_split` ("Raw Tags vs Curated Truth") whenever distortion exceeds `15%`.

### 2.4 Focus × Zwanane Engagement Correlation
- For every academic/reading/coding/lecture block `[start, end]`, count matching Zwanane footprints inside that window (`notes`, `documents`, `study_logs` doc reads & `focus_room` opens, `focusy_messages`, `tasks`, plus live `zwanane_engagement` events).
- Classify each focus/study block as:
  - **Zwanane-Backed Focus** (`>= 1` real Zwanane tool signal during block)
  - **Ghost / Offline Focus** (`0` Zwanane tool signals during block)
- Inspect *which* tools carried the session (`Focus Room`, `Notak`, `Ulwazi`, `Focusy AI`, `Okum`) and diagnose friction (e.g., *"Why were 3 lectures logged without Notak open?"* or *"Why did Focusy AI only get 2 prompts?"*).

### 2.5 Moment of Madness & Lost-Time Reclamation Audit
- Sum all `category == 'madness'` 5-minute bypasses PLUS any legacy junk blocks (`qwerty`/`reet`/`Re`).
- Break down by honest excuse tag (`I'm lazy` vs `I'm delaying` vs `Quick peek`) and hour-of-day danger zones (e.g., `14:00`).
- Frame insights around **reclaiming lost time** — celebrate honest 5-min passes replacing 2-hour fake blocks, and track total lost minutes trending downward across editions.

---

## Step 3 — Required High-Impact Visual Mix

Every curated edition should feel **alive, visually dense, and brutally actionable**, using at least **7–10** of Zwanane's native visual primitives organized into clear tabs (`Overview`, `Zwanane × Focus`, `Time Leaks & Madness`, `Ledger & Plan`):

1. **Hero Verdict Banner** (`headline`): Honest headline, verdict badge, data window stats, and **Focus Integrity Score (0–100)**.
2. **`kpi_strip`**: 4 top metrics with real sparklines & delta badges.
3. **`comparison_split`**: "Raw Timio Tags vs Curated Truth" reality check.
4. **`donut_pie`**: True Semantic Activity Mix (deduplicated hours, interactive slice notes).
5. **`bar_chart` (stacked vertical)**: Daily Activity Volume across the window.
6. **`line_area_chart`**: Multi-series trend (Focused Output vs Prep/Rest vs Distraction/Bypass + dashed daily focus target).
7. **`radial_gauges`**: 4 circular integrity scores (*Tagging Honesty*, *Zwanane Follow-Through*, *Schedule Cleanliness*, *Active-Course Focus*).
8. **`bar_chart` (grouped/horizontal)**: **Focus × Zwanane Engagement** (Zwanane-backed vs Ghost blocks + tool usage ranking).
9. **`hour_heatmap`**: 24-hour Circadian Rhythm showing peak focus windows & bypass danger hours.
10. **`callout_grid`**: 4–6 punchy `win` / `warning` / `leak` / `pattern` / `coaching` cards with concrete next actions.
11. **`ranked_table`**: Normalized Activity Ledger explicitly listing merged messy raw titles (`gather sorces · sourves...`) and per-cluster Zwanane adoption badge.
12. **`timeline_story`**: Period Chapters + 3–4 measurable **Next-Cycle Focus Targets**.

---

## Step 4 — Zero-Rebuild Blueprint JSON Schema Quick Reference

Top-level keys of `analytics_blueprint.json`:
```json
{
  "schema_version": 1,
  "edition_id": "edition_02_2026_12_18",
  "edition_label": "Edition #02",
  "generated_at": "2026-12-18T18:00:00+02:00",
  "curated_by": "Zwanane + Antigravity · Timio Playbook v1",
  "period_label": "Dec 12 – Dec 18, 2026",
  "data_window": {
    "from": "2026-12-12", "to": "2026-12-18",
    "blocks_analyzed": 48, "unique_days": 7,
    "raw_hours": 64.5, "deduplicated_hours": 61.0,
    "madness_count": 4, "madness_minutes": 20,
    "zwanane_events_matched": 145
  },
  "headline": {
    "title": "...", "subtitle": "...", "verdict_badge": "...",
    "accent": "amber|cyan|mint|indigo|purple|rose|pink|#RRGGBB",
    "score_value": 74, "score_label": "Focus Integrity", "score_note": "..."
  },
  "tabs": [
    {"id": "overview", "label": "Overview", "icon": "chart"},
    {"id": "zwanane", "label": "Zwanane × Focus", "icon": "focus"},
    {"id": "leaks", "label": "Leaks & Madness", "icon": "fire"},
    {"id": "ledger", "label": "Ledger & Plan", "icon": "target"}
  ],
  "sections": [
    {
      "id": "unique_id",
      "type": "kpi_strip|donut_pie|bar_chart|line_area_chart|radial_gauges|hour_heatmap|comparison_split|callout_grid|ranked_table|timeline_story",
      "tab": "overview",
      "span": "full|half",
      "title": "...", "subtitle": "...", "badge": "...", "accent": "cyan",
      "footnote": "...",
      "data": {}
    }
  ],
  "footer_note": "..."
}
```

### Palette Tokens
`amber`, `cyan`, `mint`, `indigo`, `purple`, `rose`, `pink`, `slate`, or any custom `#RRGGBB` hex string.

### Icon Tokens
`bolt`, `clock`, `fire`, `study`, `code`, `school`, `rest`, `warn`, `check`, `focus`, `doc`, `note`, `brain`, `target`, `shield`, `leak`, `game`, `chart`.

---

## Step 5 — Deploy & Verify (Zero Rebuild)

1. Validate JSON syntax (`python3 -m json.tool ~/Zwanane/timio_analytics/analytics_blueprint.json > /dev/null`) and verify all numbers match SQLite/snapshot totals.
2. Write atomically to **both**:
   - `~/Zwanane/timio_analytics/analytics_blueprint.json` (active dashboard)
   - `~/Zwanane/timio_analytics/editions/<edition_id>.json` (permanent archive for Edition Switcher)
3. Open **Timio → Analytics** in Zwanane and tap **Reload** (`↻`) — the new curated edition appears immediately and automatically P2P-syncs to Android on the next LAN heartbeat!

