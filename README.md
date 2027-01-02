[![English](https://img.shields.io/badge/Language-English-0078D4?logo=github)](README.md) [![Chinese](https://img.shields.io/badge/Language-Chinese-8A6D3B?logo=github)](README.zh-CN.md)

![FluxLog hero poster - Log the Action. Compound the Growth. Time Grid, Learning Vault, 8D Mindset, Unified Review](docs/assets/fluxlog-hero.png)

# FluxLog

> Turn "goal — plan — execute — review" into **daily data you can record today and trace back later.**

[![Windows](https://img.shields.io/badge/Windows-10%20%2F%2011-0078D4?logo=windows&logoColor=white)](#)
[![Flutter](https://img.shields.io/badge/Flutter-3.47.9-02569B?logo=flutter&logoColor=white)](#)
[![Dart](https://img.shields.io/badge/Dart-3.13.7-0175C2?logo=dart&logoColor=white)](#)
[![CI](https://github.com/kizemo/fluxlog/actions/workflows/ci.yml/badge.svg)](https://github.com/kizemo/fluxlog/actions/workflows/ci.yml)

---

## Why Most Logbooks Fail by Day Three

A notebook is rarely abandoned because the person is lazy. It is abandoned because the tool asks for the same thing twice, and the second copy costs more than it returns. Open a logbook that stopped in week two and the same three shapes are usually there:

- **A plan written once and never updated.** The goal is copied out in good handwriting on day one; a week later nobody can say whether it happened. The log has turned into a wish list.
- **An outcome recorded without its process.** The month falls short of the target and nobody can name the broken link: the target was too large, the method was wrong, or the hours were never protected. Without the process, the same month repeats.
- **Notes written and never read.** The page is filled and closed. Nothing written yesterday changes what happens today, so writing gets mistaken for using.

One question decides whether a logbook survives:

> **Does the same action have to be recorded twice?**

If the answer is yes, the tool is at fault, not the person. Copying a to-do into the journal, then copying the journal into the review, is the work that ends most logs on day three.

FluxLog's answer is **one ledger, five lines, one landing point**. The five lines are the ones named in *The Five Management Disciplines*: state of mind, goals, time, learning and action.

- **State of mind**: five 0-10 scores per week, three recorded daily and two weekly, so the week's condition becomes a number instead of a mood.
- **Goals**: weekly, monthly and yearly targets, with the actual result entered beside the target, so the gap appears without anyone grading it.
- **Time**: the day laid out from 06:00 to 24:00 in 15-minute cells, so a plan occupies a real span and an empty cell stays visible.
- **Learning**: a resource split into sections plus a study plan that turns a rate into daily tasks, so input is scheduled rather than hoped for.
- **Action**: the to-do pool, habits and recurring tasks. Each is a separate container for a different shape of work, and all three land on the same timeline.

Because the five lines write into one local SQLite ledger, an action is recorded once and read everywhere it matters. Drag a to-do into a cell and the pool marks it scheduled. Check a habit and the timeline gains one backfilled record. Finish a section and the journal receives the study entry. No page asks for a second copy of the same fact.

The value of a logbook is not in the writing, it is in the looking-back. That is where the review line works: three questions at the end of the day (what I learned, what went well, what to improve), asked in that order so facts come before judgement, with the answers stored next to the day's plan and its actual record. Re-reading a month later returns the one thing a checklist never keeps: why the day went the way it did, and which rule to change instead of which resolution to renew.

## What FluxLog Is For

| Purpose | Value | Advantage |
|---|---|---|
| Journal: lays the day out in 15-minute cells from 06:00 to 24:00 and holds the plan, the record and the review on one page. | You see where the day actually went instead of where you assume it went. | Plans, habit check-ins and study sessions all write to the same timeline, so none of them needs a hand-written copy in the journal. |
| To-do pool: holds one-off items with deadlines and sorts them by the importance and urgency axes. | Which item to start next is computed from two yes/no answers, not guessed. | Dragging an item into a cell changes the same row the pool displays: the pool marks it scheduled and the timeline owns the time. |
| Habits: tracks actions that repeat by frequency, with a counted check-in state and a weekly chart. | "2 of 3 this week" is counted from the database, so it is neither estimated nor self-reported. | One check-in adds one backfilled span to the day, and a repeated check-in updates that span instead of stacking a new one. |
| Recurring tasks: materialises scheduled work (a weekly meeting, a duty day) onto the current day. | A fixed weekly commitment does not have to be rebuilt by hand. | Instances appear on the same timeline with their own colour, and materialisation is idempotent, so a second run adds no duplicate row. |
| Blueprint and Goals: a four-tier time matrix (ultimate, long-range, mid-range, short-range) that breaks a direction down to this year's targets. | The chain from "who I want to become" to "what I do at 21:30" stays on one screen, so a broken link can be located. | A yearly goal broken out of the blueprint appears on the Goals page without being created again, and one step can become a to-do directly. |
| Projects: long-running work with a start-end range, milestones, append-only increments and a domain label. | Long work keeps a schedule and a progress trail instead of a status guess. | A project or an increment is scheduled into a day through the same write path as any plan item, and a review conclusion can be pushed into the project as an increment. |
| Learning: a resource library (category, material, section) plus a study plan that spreads a rate across days. | Input gets a rhythm and leaves a trace, so month-end reading can be counted rather than recalled. | Finishing a section backfills a timeline record with the real reading time, so there is no separate "what I studied today" note. |
| Review: three questions at the end of the day, saved as they are typed. | The day's record gains an explanation, so the next change starts from a cause instead of a feeling. | The answers sit on the same day as the plan and the actual record, and a conclusion can be pushed into a project. |
| State of mind: five 0-10 scores with trend lines, three daily and two weekly. | A vague "today was fine" becomes a number that can be compared across weeks. | Unscored items stay blank instead of being filled with zero, and the curves read from the same ledger as the day's plan. |
| Festivals and contact dates: solar and lunar festivals under the date, plus the birthdays and anniversaries imported from the phone address book. | A date carries its own meaning, so the calendar answers "what is today" without a separate lookup. | Festival visibility is one tick in the settings, and an imported birthday can remind you on the PC, on the phone, or on both - without a second copy of the date anywhere. |

All of it runs on one local SQLite file with no account system, so the ledger works on a machine with the network unplugged.

---

**FluxLog** is a personal Windows desktop productivity tool, and it deliberately does **not do only one thing**. **Daily planning, learning management and state-of-mind tracking** share one data layer: the hours you scheduled today, the study material you are working through and the state-of-mind scores you recorded all land in the same review ledger. Most comparable projects are single-purpose — a to-do list, a habit tracker, a diary, or a goal dashboard. FluxLog joins "what I planned → what I studied → how I felt → what came out of the review → what changes tomorrow" into **one loop**, and personal improvement needs that loop, not three unrelated lists.

**Its design comes from two classics of management thinking, not from decorative citations:**

- *The Five Management Disciplines* — the information-architecture backbone: goals, plans, time, execution and review are stored as individual facts;
- **Peter Drucker** — *The Effective Executive* (**first things first / focusing on contribution / knowing where time goes / effective decisions**), *The Practice of Management* (**MBO: objectives are written by the person accountable, the system carries them and never fills them in**), and *The Knowledge Worker* (**find out where your time actually goes**);
- **Stephen Covey, *The 7 Habits of Highly Effective People*** — begin with the end in mind, put first things first, be proactive.

Theory is held to account only for what **actually ships**: every module below states its real shape in this repository, and planned capabilities are never written as finished (see also the [survey of comparable projects](docs/GitHub%E5%90%8C%E7%B1%BB%E9%A1%B9%E7%9B%AE%E8%B0%83%E7%A0%94%E6%8A%A5%E5%91%8A.md)).

**Module map** — seven destinations in the main navigation, each with one job, all on the same data:

| Nav | Module | What it carries |
|---|---|---|
| Journal | today's cell grid, plans, quick entry, review, state-of-mind self-assessment, habit check-ins, recurring tasks | daily planning · state of mind |
| Inbox | a standalone pool; entries are pulled from the pool into the grid | daily planning |
| Blueprint | the life-blueprint matrix, yearly direction on one screen | long-range direction |
| Goals | weekly / monthly / yearly goals and the monthly review | long-range direction |
| Projects | long-running projects, milestones, Gantt chart, domain spread | long-haul execution |
| Learning | a resource library (categories / materials / sections), study plans, favourites, downloads | learning management |
| Calendar | month and week look-back | look-back |

- The local SQLite database is the **single source of truth**; being offline is the normal case, not a degraded mode;
- **No account system** — no sign-up, no upload, and every feature works with the network unplugged;
- Sync runs as a **record-level `oplog` delta**: the write layer, the delta engine and the LAN / WebDAV transports are all in place, and the sync page lives inside Settings.

> This document describes only what **actually exists** in the repository. Anything unimplemented is marked "not started", and anything without a citable screenshot is marked "to be added" — planning notes are never presented as finished work.

---

## Table of contents

- [Why Most Logbooks Fail by Day Three](#why-most-logbooks-fail-by-day-three)
- [What FluxLog Is For](#what-fluxlog-is-for)
- [Core features](#core-features)
- [Screenshots](#screenshots)
- [Architecture](#architecture)
- [Repository layout](#repository-layout)
- [Development and build](#development-and-build)
- [Packaging and distribution](#packaging-and-distribution)
- [Testing and gates](#testing-and-gates)
- [Data ownership and privacy](#data-ownership-and-privacy)
- [Roadmap](#roadmap)
- [Contributing](#contributing)
- [License](#license)
- [Acknowledgements](#acknowledgements)

---

## Core features

### Today page: the cell grid (planning turned into a table)

The body of the Today page is a **cell grid** (`day-grid`): the day is laid out in time cells, each entry occupies a concrete span of time, and dragging schedules it. Above the grid sits a header row whose **leftmost cell holds the date**, with the time scale as the leftmost column, so the left edges of the header, the scale, and the entries all line up — it reads as a **table**, not as a ring of scattered cards.

Unscheduled entries fall into the **unscheduled strip** below the grid: nothing is lost, and they can be dragged into a cell at any time.

### The quick-entry bar: one field, one merged button

Adding an entry takes a single row: a text field plus a **`+ Write one`** button (`today-add-manual`). **Date and time are merged into one button** (`add-plan-datetime-button`, which internally holds two sub-chips for date and time, and the time chip can be cleared on its own), sitting on the same row as the **important / urgent** chips — one line, three decisions: which day and hour, how important, how urgent.

### Priority: one glyph per axis, filled versus hollow

- Importance axis → star: **important** = `Icons.star` (filled), **not important** = `Icons.star_border` (hollow);
- Urgency axis → bell: **urgent** = `Icons.notifications` (filled), **not urgent** = `Icons.notifications_none` (hollow).

The two states of one axis share **the same glyph outline**, differing only in fill, so a glance tells you which axis you are reading and which value was taken. Unrated entries render no marker and reserve no space, so they never pollute the layout.

### Every delete asks twice

Deleting a planned entry or a recurring-task rule always pops the shared confirmation dialog (`confirm-dialog-cancel` / `confirm-dialog-confirm`): **cancel ⇒ not a single row changes**; only after confirming does a soft delete land. Soft delete writes a tombstone, it does not physically remove rows.

### Recurring tasks: rules only, no duplicate "Today" list

The right-rail "Recurring tasks" module shows **rules only** (including deactivated ones) plus a rule count (`recurring-rules-count`). When a day comes, that day's instance is materialised into the plan, and materialisation is idempotent.

This panel used to list deleted entries a second time — the root cause was that the occurrence query did not filter `deletedAt`, and deleting a `plan_item` did not cascade to its occurrences. Now it **filters soft deletes and soft-deletes occurrences along with the plan item**, the duplicate listing is gone, and the "Today" list was removed entirely (planned items appear only in the planning area).

### Projects page: projects / schedule / milestones / increments

The "Projects" entry in the left rail (`Ctrl+5`) opens the projects page. Projects carry a start–end range, and the detail view renders it as a **Gantt chart** with range bars and single-day milestone blocks (no new dependency, drawn with `CustomPaint`).

The project detail and each increment row carry a "schedule into today" button, and both go through the same write path to become a `plan_item` on the chosen day (`source_type='project'|'increment'` plus `source_id`). The review section can "record into the project", which **only appends** an increment (a mistake can be corrected by appending a correction, there is no edit entry point). When a project has seen no increment for three days, the Today page shows one **gentle** stall hint in the right rail (not red, no dialog, dismissible).

A project also carries a **domain** (career / wealth / family / learning / social / health): you pick one when you create the project, and the projects page gains a **"By domain"** panel — one row per domain with the project count and a bar whose length follows that domain's share. The domain is stored as a stable key and the label is translated, so an English interface never shows Chinese labels. Every project card also carries an inline row of **domain chips**, so an existing project can be **re-domained at any time**: click another chip to switch it, and click the chip that is already selected to **clear it** back to "Not set". Projects created before this feature have no domain and fall into an **"Uncategorized"** bucket, which always sorts last.

### Review: left-aligned content, three questions only

The review section no longer wraps its content in a left column; it is left-aligned and shares the text baseline. The stage labels ("closed", "evening · review and state of mind") are gone, as are the "today's slip-ups" row and the three separate inputs (controllable / uncontrollable / next controllable action). What remains is three questions — **what I learned / what went well / what to improve** — stored together with the outcome note and carried into the calendar look-back.

### State of mind: the "3 + 2" model

State of mind is no longer a vague "how was today". It is split into two granularities:

- **Daily 3 items**: keeping commitments, working with high efficiency and quality, positive thinking;
- **Weekly 2 items**: self-efficacy, contribution to others.

The five items **map onto the 8 existing legacy columns** (no data loss, no new table), and "tomorrow's improvement" is written into the `next_action` column. The data layer owns the mapping; the UI only chooses.

### Quote banner: one random line, bilingual

Below the date bar on the home page, a random famous quote or proverb appears (three themes — mastery, character, success — 450 bilingual entries in total), centred, with a refresh button on the right to swap it. Chinese locales show the Chinese and English lines, English locales show English only, and over-long lines scroll from right to left.

### Calendar: today stands out, non-working days recede

The month view now uses the `isWeekend` flag that had been computed but unused: **today** is marked with at least two signals (border plus background/label, plus a distinct ValueKey), and **non-working days** are weakened in a recognisable way. When today happens to be a weekend, the two signals stack without conflict.

### Calendar: taller cells, festivals under the date

The month cells are **taller than before at every density level**, so a date can carry a second line. Under the date number the cell now shows the festivals that fall on that day:

- **12 solar festivals**, shown in every language - New Year's Day, Valentine's Day, Women's Day, Tree Planting Day, April Fools' Day, Labour Day, Youth Day, Children's Day, Teachers' Day, National Day, Christmas Eve and Christmas Day;
- **13 lunar-calendar festivals**, shown in the **Chinese interface** - Spring Festival, Lantern Festival, Dragon Head Raising Day, Qingming, Dragon Boat Festival, Qixi, Ghost Festival, Mid-Autumn Festival, Double Ninth Festival, Laba Festival, Little New Year, Chinese New Year's Eve and the Winter Solstice.

The lunar dates are computed **inside the app** from a built-in table, so the calendar needs no network call and pulls in no extra dependency. The English interface implements every lunar getter as well, so switching the UI language never leaves a festival name untranslated or blank.

The same second line is where **contact birthdays and anniversaries** appear (see below). A cell keeps a single line and ends it with an ellipsis when more than one entry would fit, so the grid height never changes with the content.

### Festival settings: on by default, one tick to hide

Settings carries a **Festival settings** page that lists every festival - the 12 solar ones plus, in the Chinese interface, the 13 lunar ones. **All of them are ticked by default**; unticking one removes it from every calendar cell, and ticking it again brings it back. The choice lives in the local database (`festival_pref`) and travels with the oplog delta like every other row, so a synced second client shows the same calendar.

### Contact birthdays and anniversaries (Android import)

The Android app can read the **birthdays and anniversaries already stored in the device address book** and import them into the ledger. The import asks for the *read contacts* permission once; the names and dates it reads are written to the local database and never uploaded.

An imported entry shows up on the calendar under the date, right next to the festivals. Every entry carries **two independent switches**:

- **PC reminder** - a pop-up on the Windows client;
- **mobile reminder** - a scheduled notification on the phone.

With a reminder switched on, **the time of day it fires at** can be set as well. Importing the same contact again does not create a duplicate row, and it does not overwrite the reminder settings the user has already made.

### Theme: warm brown-grey, all the blue removed

The original primary palette was steel blue (`#2E4057` / `#3D5170` / `#E7EAEF` …), which clashed with the warm off-white of "ledger paper". It is now uniformly warm brown-grey:

| Token | Old value | Current value |
|---|---|---|
| `ink` | `#2E4057` | `#322B23` |
| `ink2` | `#3D5170` | `#4A4036` |
| `inkWash` | `#E7EAEF` | `#EFE9DE` |
| `slotPlan` | `#E8ECF1` | `#EBE5D8` |
| `slotHabit` | `#DCE4EC` | `#E2DACB` |

The accent colour is still in the ochre family and was not changed. The palette source of truth and its derivation notes live in `design-demos/TOKENS.md` (a local development directory, not shipped with the public repository).

### Habits

The habit check-in strip, the habit quick-look panel in the right rail, and the quick habit creation dialog. A habit and a "plan" are two different entities: a plan occupies concrete time, a habit has continuity and breaks — mixing them ruins both. Deleting a habit's backfill row writes a `plan_item` tombstone and **never touches the check-in records**.

### Desktop shell

- **Ledger-paper visual language**: warm off-white ground, thin separators, restrained grouping cards — closer to a paper notebook than to a dashboard;
- **System tray**: closing the window hides it to the tray (it does not quit); left click toggles the window, right click brings it back to the desktop;
- **`--selftest` switch**: proves the core chains (migration / read-write / soft-delete isolation / settings round-trip) with no UI interaction;
- Text scale and density level are adjustable.

### Planning and design documents

The repository holds three design/planning documents produced in Task 40. All are **documents only**, nothing implemented:

- [module optimisation suggestions](docs/task40/%E6%A8%A1%E5%9D%97%E4%BC%98%E5%8C%96%E5%BB%BA%E8%AE%AE.md) — per module: problem → suggestion → evidence → priority → estimated change surface;
- [projects-page design](docs/task40/%E9%A1%B9%E7%9B%AE%E9%A1%B5%E8%A7%84%E5%88%92.md) — projects-page information architecture, two-plus integration models with the planning home page, schema assessment, and the P0/P1/P2 roadmap (**P0 and P1 shipped with Task 56 / 57; P2's "project statistics aggregated by domain" shipped with Task 59, and Task 60 added the inline domain editor**);
- [about-page design](docs/task40/%E5%85%B3%E4%BA%8E%E9%A1%B5%E8%AE%BE%E8%AE%A1.md) — about-page specification plus the gap list against the current implementation (no code changed here).

---

## Screenshots
The screenshots below are **real renders of an early version of the app** with the interface **switched to English** and the ledger **seeded with sample data** (journal entries, to-dos, goals, projects, milestones, recurring tasks). The frames come from the Flutter test harness (`flutter test` + `RepaintBoundary.toImage()`) driving the same widget tree the shipping app builds - the real UI, not a mock-up. The sample data is seeded into a **throw-away data directory** (`--data-dir`), so capturing them never touches a real ledger.

### Today page - timeline

![Today page of the English build, timeline view with sample journal entries](docs/task40/screenshots/today-timeline-en.png)

### Projects page

![Projects page of the English build, with sample projects, milestones and domains](docs/task40/screenshots/projects-en.png)

### Goals page

![Goals page of the English build, with sample goals and their review state](docs/task40/screenshots/goals-en.png)

### Calendar page

![Calendar page of the English build, with today outlined and non-working days shaded](docs/task40/screenshots/calendar-en.png)

### To-do pool

![To-do pool of the English build, with sample to-dos](docs/task40/screenshots/todo-pool-en.png)

### Earlier Task 40 captures (Chinese interface)

#### Today page overview

![Today page overview - Chinese interface](docs/task40/screenshots/today-overview.png)

#### Today page detail - quick entry, review, state of mind

![Today page detail - quick entry, review, state of mind - Chinese interface](docs/task40/screenshots/today-detail.png)

#### Quick-entry close-up

![Quick-entry close-up - Chinese interface](docs/task40/screenshots/today-handwrite-closeup.png)

#### Calendar page

![Calendar page - Chinese interface](docs/task40/screenshots/calendar-page.png)

#### Calendar close-up

![Calendar close-up - Chinese interface](docs/task40/screenshots/calendar-detail.png)

> `design-demos/` holds **design prototypes** (v1 / v2) that differ noticeably from today's grid implementation, so they are **not** used as screenshots of the current product.

---

## Architecture

Four layers, dependencies pointing strictly downward:

```
┌────────────────────────────────────────────────────────────┐
│  apps/desktop          Flutter (Windows) shell + all UI     │
│                        Today / grid / right rail / calendar │
└──────────────────────────┬─────────────────────────────────┘
                           │ depends only on the three pure Dart packages below
┌──────────────────────────▼─────────────────────────────────┐
│  core_data    repositories and business logic: plans /       │
│               habits / recurring / state of mind             │
│               no UI dependency                              │
├────────────────────────────────────────────────────────────┤
│  core_db      drift table definitions / migrations / oplog   │
│               write layer, with "teeth" constraint tests     │
│               and schema-consistency tests                  │
├────────────────────────────────────────────────────────────┤
│  core_domain  pure Dart domain model: entities / enums /    │
│               invariants, zero IO dependency                │
└────────────────────────────────────────────────────────────┘
```

| Decision | Choice | Reason |
|---|---|---|
| Client | Flutter 3.47.9 / Dart 3.13.7 | One codebase ships both clients - the Windows desktop app and the Android app |
| Database | drift + SQLite | Type-safe, versionable migrations; the generated `*.g.dart` is a type-level mirror of the schema |
| State management | Riverpod | Dependency injection and test friendliness, fitting the "local database + sync engine" dual data source |
| Source of truth | **local SQLite, sole authority** | The server only relays and backs up; offline must be fully usable |
| Sync | **record-level oplog delta** | Every write leaves a trace (upsert / delete + lamport + device id); it has to be built in from day one - the delta engine and the LAN / WebDAV transports are in place |
| Accounts | **none** | Personal tool; sync goes over LAN direct connection or your own WebDAV |
| Schema | **migrated, never edited in place** ([`docs/schema_v1.sql`](docs/schema_v1.sql) is the v1 snapshot) | The database is at **v14**; every change lands as an explicit migration with its own test, never as a casual edit |

**Why the domain layer is a separate package**: the only reliable way to keep two clients consistent is to have "exactly one copy of the domain logic". Writing the entities and enums twice diverges at some boundary value sooner or later, and in a sync scenario that kind of bug shows up as **silent data corruption**, not a crash.

---

## Repository layout

```
fluxlog/
├── apps/
│   └── desktop/                     # the shipping Windows desktop app (Flutter)
│       ├── lib/src/pages/           # today / todo pool / habits / calendar / about / settings
│       ├── lib/src/widgets/         # cell grid / priority marks / right-rail panels / confirm dialog
│       │   └── timeline/            # day_grid / day_timeline / slot_state / timeline_store
│       ├── lib/src/theme/           # design tokens / fonts / density levels
│       ├── lib/src/selftest.dart    # the --selftest chain
│       └── test/                    # widget / regression / end-to-end cases
├── packages/
│   ├── core_domain/                 # pure Dart domain model (zero IO)
│   ├── core_db/                     # drift schema + migrations + oplog write layer
│   ├── core_data/                   # repositories and business logic
│   └── core_sync/                   # oplog delta engine + LAN / WebDAV transports
├── tools/
│   ├── bootstrap.ps1                # idempotent environment setup (find SDK / set mirrors / pub get)
│   ├── gates/                       # quality gates G1–G3
│   │   ├── g1_analyze.ps1           # static analysis (verbatim "No issues found!")
│   │   ├── g2_unittest.ps1          # unit tests
│   │   ├── g3_migration.ps1         # migration + schema self-check (with deliberate-breakage "teeth" test)
│   │   ├── g3_schema_check.mjs      # schema checker (really runs on node:sqlite)
│   │   └── bad-fixtures/            # deliberately broken data samples and self-checks
│   ├── build/make_installer.ps1     # NSIS installer build
│   ├── icons/make_brand_icon.py     # programmatic icon generation (PNG + multi-size ICO)
│   └── verify/                      # on-machine evidence scripts (tray / smoke / install check / frame capture)
├── docs/                            # plans / schema / acceptance record / Task 40 design documents
├── design-demos/                    # design prototypes and palette source (TOKENS.md; local, not committed)
├── reports/                         # gate and on-machine evidence scripts and artifacts (local, not committed)
├── .github/workflows/ci.yml         # CI: G1 / G2 / G3
├── pubspec.yaml                     # Dart pub workspace root
└── analysis_options.yaml            # static analysis rules (unused_* promoted to error)
```

---

## Development and build

**Dependencies**: Flutter 3.47.9 (ships Dart 3.13.7), Node ≥ 22.5 (G3 really runs SQLite through `node:sqlite`).

**The China mirror must be set inside the current process** (child processes do not inherit values that were already exported, so it must be set again in every new terminal):

```powershell
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'
$env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
```

One-step setup (idempotent, safe to re-run):

```powershell
pwsh -File tools/bootstrap.ps1
```

The script locates Flutter / Dart (if missing it prints installation guidance in Chinese and exits with code 2) → sets the mirrors for the current process only → runs `flutter doctor` (hint only, never blocks) → runs `flutter pub get`.

**Static analysis and tests** (`apps/desktop` is a Flutter shell and is not part of the Dart workspace, so it must be run on its own here):

```powershell
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
& 'F:\soft\flutter\flutter\bin\flutter.bat' analyze      # expect the verbatim string: No issues found!
& 'F:\soft\flutter\flutter\bin\flutter.bat' test --reporter compact
```

**Move the previous run's test cache out of the way before a full run** (`Move-Item`, do not delete). Leaving it in place makes the test process hit `OS Error 183` and hang:

```powershell
Move-Item .\apps\desktop\build\test_cache\build .\apps\desktop\build\test_cache\build.bak
```

> When several workers run in parallel, do not run the full suite; run only the test files you touched (`flutter test test/xxx_test.dart --reporter compact`). The full run is driven by a single entry point.

Run the gates (exit code 0 = pass, non-zero = blocked):

```powershell
pwsh -File tools/gates/g1_analyze.ps1     # static analysis: verbatim "No issues found!"
pwsh -File tools/gates/g2_unittest.ps1    # unit tests: prints passed / failed counts
pwsh -File tools/gates/g3_migration.ps1   # migration + schema self-check + teeth test

# run the schema check / bad-data self-check alone (Node, no Dart needed)
node tools/gates/g3_schema_check.mjs
node tools/gates/bad-fixtures/self_test.mjs
```

The gate scripts run on Windows PowerShell 5.1 and PowerShell 7, and also run directly under `pwsh` on Linux (which is what CI does).

---

## Packaging and distribution

The installer is produced with NSIS: double-click to install, no administrator rights required, installs into `fluxlog` (`D:\Program Files\fluxlog` when a D: drive exists, otherwise `%PROGRAMFILES64%\fluxlog`), and creates Start menu and desktop shortcuts named `fluxlog`.

```powershell
pwsh -File tools/build/make_installer.ps1
```

**The one package that may be distributed right now**:

```
release\fluxlog-Setup-1.2.30.exe     24,241,147 B
version = 1.2.30 (build 28)
sha16 (first 16 hex digits) = 2A4FCF983EFC3F6A
sha256 = 2A4FCF983EFC3F6A4C261AA5A207A931A02E7FF65E819D7B1660EDFE73682736
built  = 2027-01-02 13:18:49
```

**The one Android package that may be distributed right now** (official site and GitHub Release asset):

```
release\fluxlog-android-1.2.30-arm64.apk     44,230,438 B
version = 1.2.30 (build 28)
abi = arm64-v8a
sha16 (first 16 hex digits) = BB59F49071D50C56
sha256 = BB59F49071D50C56675CDD001B64256BFC3E6D3B306A1AE9D88BF124F9DF7081
built  = 2027-01-02 13:27:23
```

> The APK targets arm64-v8a. The `armeabi-v7a` and `x86_64` folders inside it are stub libraries carried over from earlier builds - the real native payload is arm64-v8a only.

> `release\` holds **exactly one executable and one Android package — the two above**. Every superseded package (1.2.18, 1.2.21, 1.2.22, 1.2.23, 1.2.25, 1.2.26, 1.2.27, 1.2.28, 1.2.29) was renamed in place with the suffix `.published-kept`; nothing was deleted. **Superseded packages must no longer be distributed.**
>
> The official site already serves this release: both `version.json` copies (root and `study/software/`) report version 1.2.30 with the byte size and sha256 of the Windows package above, and `download.php` redirects to it. The same manifest's `platforms['android-arm64']` entry reports the Android package above as version 1.2.30, so the in-app updater sees the new build. Every gate run now re-checks this automatically - the site manifest is compared against the single package in `release\` and the gate fails if the two drift apart.

**Screenshots of this release** (captured from the installed 1.2.23 build on a 175% DPI display): [the calendar with the festivals under the dates](docs/b94/screenshots/b94-calendar-zh.png), [the festival settings page with all 25 festivals ticked by default](docs/b94/screenshots/b94-festival-settings-zh.png), [the anniversary settings tab](docs/b94/screenshots/b94-anniversary-settings-zh.png) and [the settings overview](docs/b94/screenshots/b94-settings-zh.png).

The install check is not "it opens after installing" but **binary identity**: the sha16 of `data\app.so` in the install directory must equal the build artifact's, and every user data file must hash identically (zero loss). The scripts live in `tools/verify/`, and the running record is [the acceptance record](docs/B1_%E9%AA%8C%E6%94%B6%E8%AE%B0%E5%BD%95.md).

The package cleared for distribution is published on the official site: the download page is <https://www.aiec.fun/fluxlog/study/software/>, the always-latest direct link is <https://www.aiec.fun/fluxlog/download.php>, and <https://www.aiec.fun/fluxlog/version.json> carries the machine-readable record of it (version, byte size, sha256 and release notes). The same cleared package is additionally mirrored as a GitHub Release asset under `v<version>` tags (first one: v1.2.15; latest: v1.2.30); the official site remains the primary download channel. The Android package ships as a second asset of the same GitHub release and is served by the official site as well (`fluxlog-android_1.2.30_arm64.apk`). The APK is built from the same Flutter codebase as the Windows installer (the separate `apps/android` project is still P6, not started). Each round's state is recorded in this README's package block, the gate results below and the roadmap.

---

## Testing and gates

| Gate | Content | Pass criterion |
|---|---|---|
| G1 | Static analysis | **verbatim** `No issues found!` (zero error / warning / info) |
| G2 | Unit tests | All green, and the case count may only **grow** |
| G3 | Empty database → v1 migration + schema consistency + constraints have teeth | Migration succeeds **and** it must fail once the constraints are neutralised |
| G4 | Site manifest vs the single package in `release\` | The site's `version.json` (both copies) must match that package's version, byte size and sha256; a mismatch fails the gate. An unreachable site is a skip, not a failure |

**Test count baselines** (new cases may only be added; never delete cases or loosen assertions to make the pipeline green):

| Target | Baseline |
|---|---|
| `apps/desktop` (`flutter test`) | `+2201` |
| `packages/core_data` (`dart test`) | `+523` |
| `packages/core_db` | `+238` |
| `packages/core_domain` | `+110` |
| `packages/core_sync` | `+177` |

Three hard rules:

1. **A gate must first prove that it has teeth.** G3 rewrites every `CHECK` constraint in `schema_v1.sql` into `CHECK (1=1)` and then re-runs the smoke test — and **that run must fail**. If it passes anyway, the gate declares itself invalid and exits with failure. See [`tools/gates/bad-fixtures/README.md`](tools/gates/bad-fixtures/README.md).
2. **Criteria do not accept keyword counting.** `No issues found!` is compared verbatim, not "grepped for the absence of error".
3. **Without evidence, write "not done".** The acceptance record explicitly separates "verified / inferred / unverified"; anything that was never run is never written up as run.

CI ([`.github/workflows/ci.yml`](.github/workflows/ci.yml)) runs G1, G2 and G3 as a matrix on pushes and pull requests to `main`; the change is only green when all three gates pass.

---

## Data ownership and privacy

- **Zero network by default**: no sign-up, no upload, no telemetry. Every feature works on a machine with the network cut.
- **The ledger lives on your own disk**: one SQLite file that any tool can open, back up, or migrate.
- **Contact data stays on the device**: the Android import reads the address book locally, asks for the read-contacts permission once, and writes the names and dates into the local database - nothing is uploaded.
- **You choose the sync target**: a LAN direct connection or your own WebDAV. There is no "you must trust our server".
- **Upgrades never overwrite the ledger**: the installer renames the install directory in place and keeps `userdata` where it is; old `userdata` and old database names stay readable, and the migration prints `ACTLOG_MIGRATE=RENAME_OK` as evidence that the migration succeeded.

On the product rename (`practilog` → `actlog`): this was an **in-place rename, not a rebuild** — the install directory is renamed, nothing is deleted or created, and the ledger is preserved as is. The rename path is documented in [the acceptance record](docs/B1_%E9%AA%8C%E6%94%B6%E8%AE%B0%E5%BD%95.md).

---

## Roadmap

| Item | Status | Notes |
|---|---|---|
| The 13 product changes of Task 40 | Delivered | Table-like planning / merged quick entry / one glyph per priority axis / review rework / theme without blue / 3+2 state of mind / de-duplicated recurring tasks / delete confirmation / today and non-working days on the calendar / three design documents |
| Projects page P0 (projects / Gantt / scheduling link) | Delivered (Task 56) | Multiple projects and tasks per project, Gantt chart, scheduling drops entries into the todo pool, redundant bottom key bar removed; zero schema change |
| Projects page P1 (L1 scheduling / L3 progress / milestone marks) | Delivered (Task 57) | Project and increment entries share one write path, review only appends increments, a gentle hint after three idle days, a small overdue mark on milestones |
| Projects page P2 "project statistics aggregated by domain" | Delivered (Task 59 / Task 60) | Domain statistics panel on the projects page (Task 59) plus an inline domain editor on every project card — existing projects can be re-domained or cleared (Task 60); zero schema change |
| **Task 41 dark theme** | Next round | Architecture-level token work: a second token set plus roughly **724** `AppTokens.*` reference changes across 41 files; `timeline_contrast_test.dart` pins the four state colours with an epsilon of 0.005, so mixing it into another round would leave half-dark, half-light UI — it is therefore scheduled on its own |
| Visual details beyond the dark theme | Not started | See P1 / P2 in [module optimisation suggestions](docs/task40/%E6%A8%A1%E5%9D%97%E4%BC%98%E5%8C%96%E5%BB%BA%E8%AE%AE.md) |
| **B93 - main-page plans, recurring rules, drop-down time pickers** | **Delivered** | A to-do sent to the main page now lands on the day the journal is showing; the to-do pool lists the recurring rules and edits them in place; every time editor became a drop-down instead of a typed field; the main-page task dialog gained PC / mobile reminder switches; the "visible in the calendar but not on the journal page" defect was fixed |
| **B94 - festivals on the calendar, address-book import** | **Delivered (1.2.23)** | Taller calendar cells with the festivals under the date (12 solar plus 13 lunar in the Chinese interface), a festival settings page with everything ticked by default, and an Android import of address-book birthdays and anniversaries with separate PC / mobile reminder switches and a reminder time |
| `apps/android` | **Delivered (B88 / B89 / B93 / B94)** | The Android client is built from the same Flutter codebase as the Windows installer and ships the Today / To-do pool / More surfaces, the in-app updater and - as of 1.2.23 - the address-book birthday import |
| `core_sync` | **Delivered (B76 / B81)** | The oplog delta engine, peer pairing, the LAN and WebDAV transports and the sync page inside Settings are all in place |
| `core_backup` | Not started | P4 (snapshot, export, import); the package does not exist yet |
| G4 | **Delivered (B53)** | Site manifest vs the single package in `release\` - the two must not drift apart |
| G5–G8 | Not started | Export equivalence / sync idempotence / two-client consistency / offline usability / snapshot recoverability |
| Coverage threshold | Not enforced | Planned at ≥ 70%; requires the `coverage` package |

**Known issues that do not affect usage**:

1. `apps/desktop` is deliberately kept out of the Dart workspace (the Flutter shell points at the three pure Dart packages through path dependencies), so its analyze / test must be run with `flutter` inside `apps/desktop`.
2. `window_manager` / `tray_manager` still use the legacy bridge API (officially marked deprecated); the native API migration is left for later.
3. The tray icon only exists while the process is alive; if you cannot see it under the taskbar `^`, the first suspect is that **the process is not running** — check with `tools/verify/tray_alive_check.ps1`.
4. High DPI: real-machine frame capture at 125% / 100% display scaling is not finished yet; only 150% is covered.
5. The Android client runs from the same codebase but is not feature-identical: the calendar month view stays desktop-only, so "two-client consistency" is guaranteed at the domain-model and database-contract level rather than by comparing the two pixels side by side.

---

## Contributing

1. Read [`AGENTS.md`](AGENTS.md) (the engineering rules) and [the development plan](docs/%E5%BC%80%E5%8F%91%E8%AE%A1%E5%88%92.md) (milestones and criteria) before changing anything; when they conflict, the assignment contract of the current round wins.
2. **The schema only moves through migrations**: [`docs/schema_v1.sql`](docs/schema_v1.sql) is the v1 snapshot and the live database is at **v14**. A new table, a changed column or a changed constraint has to land as a migration script plus its own migration test first - never as a casual edit.
3. **No new dependencies** unless you can show that the existing ones cannot do the job.
4. Run at least this before committing:

   ```powershell
   $env:PUB_HOSTED_URL='https://pub.flutter-io.cn'; $env:FLUTTER_STORAGE_BASE_URL='https://storage.flutter-io.cn'
   & 'F:\soft\flutter\flutter\bin\flutter.bat' analyze
   ```

   Expect the verbatim string `No issues found!`.
5. **Assertions may only be strengthened**: when fixing a bug, do not delete cases, do not loosen thresholds, and do not use tricks like `warnIfMissed: false` to make an assertion merely *look* like it passes.
6. Evidence first: a report of "fixed" must come with the measured output (verbatim count lines / exit codes); without evidence, write "unverified".

---

## License

**This repository declares no open-source license.**

- There is no `LICENSE` / `COPYING` file in the repository root;
- None of the 5 `pubspec.yaml` files declares a `license` field.

Under default copyright rules, **all rights are reserved**: copying, redistributing, modifying, or commercial use requires the project owner's written permission. If the project is opened up later, a `LICENSE` file has to be added first and the declaration here updated — until then, please do not treat this repository as a freely usable open-source project.

---

## Acknowledgements

- [Flutter](https://flutter.dev/) / [drift](https://drift.simonbinder.eu/) / [Riverpod](https://riverpod.dev/) — the base of the client, the database, and state management.
- [NSIS](https://nsis.sourceforge.io/) — the Windows installer.
- *The Five Management Disciplines*: this project uses its methodology as the **information-architecture backbone** and implements it in engineering terms; it is not a reproduction of the book. Two things need to be spelled out:
  - **ABC priority** (A class = Q1 + Q2 = important and urgent) follows the book's system;
  - the **four quadrants (Q1–Q4) come from the Eisenhower matrix** and are, in this project, a supporting classification view — **they must not be claimed to come from the book**; the "three stand-up sections", "review", and "3+2 state of mind" are likewise engineering implementations.
  - The repository **does not contain** the text of the book.
- Everyone who treats "the tests pass" as evidence rather than as a slogan.
