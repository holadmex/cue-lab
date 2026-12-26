# Usage statistics and install attribution (Android)

Firebase Analytics and the Play Install Referrer, added in v1.1 round 65. The Android plugin carries both
libraries, but **nothing is sent unless the export finds a Firebase configuration for the package being exported**.
An unconfigured build (the default, and every local build in this repository) sends no events and shows no
Settings switch. iPhone, the editor, the web build and the tests never send anything.

## Where things live

| Part | File |
|---|---|
| Event dictionary, dedupe, the Settings switch | `core/metrics.gd` (autoload `Metrics`) |
| Game hooks | `scenes/game/game.gd` (frames, leaving, BANK, tournaments), `scenes/game/coach_ai.gd` (COACH advice), `scenes/game/lessons.gd`, `core/shop.gd` (rewards, purchases), `scenes/ui/settings.gd` |
| Android side | `android-plugin/.../CueLabMetrics.java` (Firebase, consent, referrer), `MetricsGate.java` (the same name/parameter rules again, plus the consent decision), `AttributionTag.java` (referrer → allowlisted labels) |
| Export | `addons/cuelab_store/metrics_config.gd` (manifest lines), `addons/cuelab_store/export_plugin.gd` (Gradle dependencies) |
| Tests | `tests/metrics_events.gd`, `tests/metrics_config.gd`, `android-plugin/src/test/.../AttributionTagCheck.java`, `MetricsGateCheck.java` (all in CI) |

Library versions: `com.google.firebase:firebase-analytics:24.0.0`, `com.android.installreferrer:installreferrer:2.2`
(listed in both `android-plugin/build.gradle` as compileOnly and the export plugin's dependency list).

## Configuration (never committed)

The export reads `firebase.local.cfg` in the **repository root** (one level above `cue-lab-godot/`, git-ignored).
One section per Android package, values from Firebase console → Project settings → Your apps → the Android app:

```ini
[com.holadmex.cuelab]
app_id="1:000000000000:android:0000000000000000"
api_key="AIza..."
project_id="cue-lab-xxxxx"
sender_id="000000000000"

[com.cuelab.godottest]
; a separate QA app in the same project, so test traffic is never in the production app's reports
app_id="..."
api_key="..."
project_id="cue-lab-xxxxx"
sender_id="..."
```

Rules applied at export (`metrics_config.gd`):

- Only the exported package's own section is used. A value with anything other than letters, digits and `: - _ .`
  or longer than 120 characters makes the section count as missing.
- A **debug** export of the Play package `com.holadmex.cuelab` never gets Firebase (it would count as production).
- Configured builds carry `cuelab.firebase.build_kind` = `prod` (Play package) or `qa` (any other), sent as the
  `build_kind` user property so QA can be filtered even if a QA app id is reused by mistake.
- Every Android export, configured or not, writes `firebase_analytics_collection_enabled=false`,
  `google_analytics_adid_collection_enabled=false` and all four `google_analytics_default_allow_*=false`
  meta-data entries, so nothing is collected before the consent decision.

`google-services.json` and the Google Services Gradle plugin are **not** used. Instead, at the start of every
Android export the plugin writes the same string resources they would generate (`google_app_id`, `google_api_key`,
`project_id`, `gcm_defaultSenderId`) into `android/build/res/values/cuelab_firebase.xml` (the Gradle build folder,
git-ignored), or deletes that file when the export gets no Firebase app. Firebase Analytics reads its app id **only**
from the `google_app_id` resource; the app counts as configured only when both the resource and the manifest
values are present.

## When collection runs

`CueLabMetrics.applyConsent` turns collection on only when all of these hold (`MetricsGate.allowed`):

1. the build is configured;
2. the device is not a test harness (`ActivityManager.isUserAMonkey`, `isRunningInUserTestHarness` on Android 10+,
   or Firebase Test Lab's `firebase.test.lab` setting). AWS Device Farm sets no flag an app can read, so Device Farm
   and every other QA run must use the Android test preset (`com.cuelab.godottest`, its own QA Firebase app,
   `build_kind=qa`), never a Play build;
3. the player has not turned off Settings → Share usage statistics;
4. where Google's consent message applies (UK/EEA/Switzerland), the stored TCF string grants purpose 1 and
   purpose 8 or 9. Elsewhere consent is not required.

Consent Mode v2 is set every time: `analytics_storage` follows the decision; `ad_storage` and `ad_user_data` are
granted only when collection is on and, in consent regions, TCF purposes 1 and 7 (ad measurement) are both given;
`ad_personalization` is always denied and `allow_personalized_ads=false` is set as a user property. The
advertising ID is not collected (owner decision pending; see below). The decision is re-applied after the consent
form, after Settings → Privacy choices, and when the switch changes. Withdrawal calls `resetAnalyticsData()`.

Startup, shots, rewards and purchases never wait for any of this: every call is fire-and-forget on the plugin side.

## Event dictionary

Cue Lab's own events start with `cl_`, carry no money values, and use only the labels listed in `metrics.gd`
(`board` ∈ eight, uk, nine, snooker; `mode` ∈ practice, cpu, online, tournament, watch, lesson, clear;
`level` ∈ easy, medium, hard, pro, none; `result` ∈ win, loss, cleared, over, aborted; `ended` ∈ played, forfeit).

| Event | Parameters | Sent when | Counted once per |
|---|---|---|---|
| `cl_match_start` | board, mode, level | `game.gd` `new_game` racks a frame | frame (online: room + frame number, so a reconnection is the same frame) |
| `cl_match_end` | board, mode, level, result, coach (count of COACH plans shown), ended (`forfeit`: an online frame left on purpose after a shot, and on the other phone the same frame won because the friend left, or a frame that went to the friend while this phone was away; else `played`) | the result card, an online frame ended by a lost connection (aborted), or leaving before the result (aborted; an online forfeit after a shot: loss with ended=forfeit) | frame |
| `cl_first_match_complete` | board, mode | the first `cl_match_end` played to its result: not aborted, not a forfeit, not Watch or Clear Table (a Practice rack counts) | install |
| `cl_coach_advice` | board, mode | COACH shows its first plan in a frame (the walkthrough's demo does not count) | frame |
| `cl_lesson_complete` | board (eight or snooker), lesson (its key: contact, draw, …) | `lessons.gd` marks a lesson done | board and lesson per install |
| `cl_bank_use` | board, mode | BANK switched on | frame |
| `cl_tournament_entry` | board, level | the tournament's first round is racked (creating one that is never played sends nothing) | tournament |
| `cl_tournament_end` | board, level, outcome (champion, eliminated), round | the tournament is won or lost, or left mid-round (eliminated) | tournament |
| `cl_reward_earned` | placement | a rewarded ad reports its reward | ad request (this run) |
| `cl_reward_credited` | placement | the reward is actually given (not when the grant returns false: the game was left while the ad played, or the claim did not fit) | ad request (this run) |
| `cl_purchase_confirmed` | product | Google Play reports a new purchase (`state == "ok"`) | product per install; never for restore, already-owned or repeated callbacks. A pending payment completed while the app is closed arrives as owned and is not counted here (its revenue is still in `in_app_purchase`) |

Reporting change, 26 Dec 2026 (round 67): a voluntary online forfeit used to send `cl_first_match_complete`, so one
stroke and a quit counted as a finished first match. It now sends `cl_match_end` with `result=loss, ended=forfeit`
only; the player's first frame played to its result sends `cl_first_match_complete`. Onboarding completion from
builds before round 67 includes such forfeits (filter `cl_match_end` with `ended` missing and `mode=online, result=loss`
to estimate them). Win/loss reporting is unchanged: a forfeit is still a loss.
Round 68 (26 Dec 2026, second review): the other side of a forfeit is marked too. The player who stays when the
friend leaves mid-frame gets `result=win, ended=forfeit`, and the player whose frame went to the friend while they
were away gets `result=loss, ended=forfeit`. Neither is a first finished match.

Once-keys are saved in `user://metrics.json` straight away, so a restart or reconnection does not count a frame
twice. Frame and tournament keys are unique, so only the newest 400 are kept. Install-level keys (first match, each
lesson, each product, each tournament) are kept for good, and only once the plugin reports the event was really logged: if collection
is off at that moment (no consent answer yet, an offline first launch, the switch off) the event is sent the next
time it happens with collection on. Ad-request keys are per run because requests are numbered afresh each launch.

Lesson tables (and the practice table behind the lesson picker opened from the menu) send no match start or end;
COACH and BANK there count with mode `lesson`.

Reused automatic events (never logged by hand):

- `first_open`: the retention cohorts (day-7 return = active again 7 days after first_open).
- `session_start`, `user_engagement`.
- `in_app_purchase`: Google Play purchases with price and currency (needs Play linked to Firebase).
  This is the settled purchase amount (before Google's fee); `cl_purchase_confirmed` has no value, so revenue is
  never counted twice.
- `ad_impression`: logged by the Google Mobile Ads SDK once AdMob is linked to Firebase, with AdMob's
  **estimated** value. Paid ad impressions come only from here.

Never sent: player names, chat, COACH questions, emails, room codes, purchase tokens, raw referrer strings, or any
identifier we make. `MetricsGate.validEvent` refuses names, keys or values outside the patterns
`cl_[a-z0-9_]{1,36}`, `[a-z][a-z0-9_]{0,23}`, `[a-z0-9_]{1,36}`, whole numbers 0 to 1,000,000.

## Install attribution

`CueLabMetrics.readReferrerOnce` reads the Play Install Referrer in the background on first launches:

- state is kept in `noBackupFilesDir/cuelab_referrer.json`, so it is not restored onto another device by Auto Backup;
  a reinstall reads the referrer again (Play keeps it for 90 days), but never overwrites a stored result on relaunch;
- an app not installed by Google Play (adb, a file manager, another store) records `none` / `not_play` straight away;
- at most 5 attempts in all (up to 3 per launch: at start, then after 5 s and 30 s), for transient errors only
  (`SERVICE_UNAVAILABLE`, `SERVICE_DISCONNECTED`, a disconnect). `FEATURE_NOT_SUPPORTED`, `DEVELOPER_ERROR` and
  `PERMISSION_ERROR` (no Play Store, sideloads, very old Play) record `none` / `unavailable`;
- the raw string is parsed by `AttributionTag` and only labels are kept:
  - source: youtube, tiktok, reddit, google_ads (a `gclid`/`gbraid`/`wbraid`, or google with a paid medium),
    play_store (`google-play` or `(not set)`), other, none;
  - medium: organic_social, paid, organic, referral, other, none;
  - campaign: one of `cue_lab_profile`, `cue_lab_position_play`, `cue_lab_draw`, `cue_lab_follow`,
    `cue_lab_snooker`, `cue_lab_bank`, `cue_lab_top_left`, `cue_lab_android_install_test_01`, `cue_lab_qa`; any other is `other`
    (`google_ads_campaign` for an unknown paid campaign). **Add a new tag to `AttributionTag.CAMPAIGNS` before using it.**
- the labels become user properties `acq_source`, `acq_medium`, `acq_campaign` (set only while collection is on).

Firebase also records its own `first_user_source / medium / campaign` from the same referrer and, once linked,
from Google Ads. Use Firebase's First user campaign for Google Ads rows (App campaigns often send only a click id)
and `acq_*` for organic social tags.

### Analytics versus Play Console

| Question | Play Console | Firebase / GA4 |
|---|---|---|
| Listing visitors and install clicks by UTM source/campaign | Store listing acquisition | no |
| Installs by country | Statistics | no (first opens instead) |
| First opens by source/campaign/country | no | `first_open` with `acq_*` or First user source |
| Completed first match, COACH use, lessons, BANK, tournaments | no | `cl_*` events |
| Day-7 return | no | cohort exploration on `first_open` |
| Purchase revenue | Financial reports (settled) | `in_app_purchase` (before fee) |
| Ad revenue | AdMob (estimated) | `ad_impression` value (estimated) |

An install counted by Play is not a first open: players who install and never open are only in Play Console.

### Keeping Play test-track checks out of production

A referral check through a Play test track installs the real package (`com.holadmex.cuelab`, `build_kind=prod`).
Install it through a link tagged `utm_campaign=cue_lab_qa`:

    https://play.google.com/store/apps/details?id=com.holadmex.cuelab&referrer=utm_source%3Dyoutube%26utm_medium%3Dorganic_social%26utm_campaign%3Dcue_lab_qa

That install's events all carry `build_kind=qa`. Reports keep `build_kind = prod` only.

## Verifying a build (DebugView)

1. Add the QA app section for `com.cuelab.godottest` to `firebase.local.cfg`, then build the Android test preset
   (`bash cue-lab-godot/build-apk.sh cue-lab-godot/builds/android-local/cue-lab-test.apk 'Android test'`).
2. Install with `adb install -r`, then `adb shell setprop debug.firebase.analytics.app com.cuelab.godottest`.
3. Open the app; logcat (tag `godot`) shows `CUELAB_METRICS referrer <source>/<medium>/<campaign> how=...`.
4. Firebase console → Analytics → DebugView: play one frame on each board, open COACH, use BANK, finish a lesson,
   enter a tournament, watch a test rewarded ad. Check each `cl_*` event appears once with the labels above.
5. Turn off Settings → Share usage statistics: events stop. Turn it on again: they resume.
6. `adb shell setprop debug.firebase.analytics.app .none.` when done.

A sideloaded or adb-installed APK reports the referrer as `not_play`/`none`. Real referral delivery needs an install from
an existing Play test track through a tagged link.

## Disabling collection

- For one player: Settings → Share usage statistics → off (stops collection and clears this install's analytics data),
  or Settings → Privacy choices where Google's consent message applies.
- For a build: remove that package's section from `firebase.local.cfg` (or the whole file) and export again.
  The build then sends nothing and shows no switch.
- Rollback of the code: revert the round-65 commit. Saved games are unaffected; `user://metrics.json` is only once-keys.

## Reports

`analytics/acquisition_report.py` (local, git-ignored) builds the acquisition / retention / revenue dashboard from
exports dropped in `analytics/exports/`; see its header for file names and columns. For the GA4 cohort export, use an
exploration (or BigQuery) with one row per first-open date, source, medium, campaign and country:
`first_open_date, acq_source, acq_medium, acq_campaign, country, first_opens, first_match_completed, d7_returned,
purchase_revenue, ad_revenue_estimated, currency, build_kind` (add `package` if the export has it). The report reads
production rows only (campaign preflight, 26 Dec 2026): a row whose `build_kind` is not `prod`, whose package is the
test build `com.cuelab.godottest`, whose labels disagree or are blank is left out and counted in the notes, and the
build is never guessed from the country. An export filtered to production in the exploration and saved without those
columns is read only when a line above its header says exactly that: `build_kind = prod` (or `==`, `:`), after an
optional `#` and `filter:`, for example `# filter: build_kind = prod`. Any other unlabelled export is set aside. A
stream or package name the report does not know (a display name) leaves the decision to `build_kind`. A blank revenue or first-match cell is unknown, not 0: that cohort's value and its
ROAS show "unavailable". A campaign name used under two different accounts or campaign IDs is not joined to cohorts
(one export with the Account column and one without is the same campaign). Ad spend and Play downloads come from
their own exports and are never held back by rejected cohort rows. Each Google Ads export gives one value per day,
campaign and country; two exports that disagree on a day, or a blank cost or conversions cell, make that
campaign's spend or downloads "unavailable", never a sum. A report with spend only leaves downloads unavailable.
Cohorts of one source, campaign and country that differ only by medium are added together.
