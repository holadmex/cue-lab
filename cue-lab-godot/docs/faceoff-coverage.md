# Face-off coverage (generated from core/faceoff.gd RECORDED by docs/faceoff_coverage.py)

Seven characters give 21 unordered pairs and 42 ordered pairings (player on the left, opponent on the right), in two outfits (pool, snooker). Pool and snooker are separate recordings. Videos live in `assets/faceoff/videos/` (kept out of git; store builds for Play and iPhone download each clip once from the Cue Lab site, local and test Android builds bundle them).

Rules in the app:

- **video**: the pair was recorded in this order; it plays as recorded.
- **video, badges swapped**: recorded the other way round. It plays as recorded (never mirrored, so handshakes and cue grips stay right-handed) and each name badge sits under its own actor, so the player's badge is on the right.
- **portraits**: no recording yet. The two characters' own portraits slide in (the opponent's portrait is drawn facing the player).
- **same character** (only possible online, when both friends picked the same one): portraits.
- **video missing or not downloaded** (iPhone first time, failed download): portraits of the exact two characters; the download is retried next time. Never another actor's video.

`fo2-` clips are the December 2026 recordings (cue in the right hand walking in, moved to the left hand, right-hand handshake, no backpacks). `fo-` clips are the first recordings, kept where no `fo2-` clip exists yet.

## Unordered pairs

| Pair | Pool | Snooker |
|---|---|---|
| Alex – Marcus | `fo2-alex-marcus-pool.ogv` (Alex left) | `fo-marcus-male-snooker.ogv` (Marcus left) |
| Alex – David | `fo2-alex-david-pool.ogv` (Alex left) | `fo-david-male-snooker.ogv` (David left) |
| Alex – Victor | `fo2-alex-victor-pool.ogv` (Alex left) | `fo-male-mature-snooker.ogv` (Alex left) |
| Alex – Amara | `fo-mixed-pool.ogv` (Alex left) | `fo-mixed-snooker.ogv` (Alex left) |
| Alex – Sofia | `fo2-alex-sofia-pool.ogv` (Alex left) | `fo-sofia-male-snooker.ogv` (Sofia left) |
| Alex – Leo | `fo2-alex-leo-pool.ogv` (Alex left) | `fo2-leo-alex-snooker.ogv` (Leo left) |
| Marcus – David | `fo2-marcus-david-pool.ogv` (Marcus left) | **none** (portraits) |
| Marcus – Victor | **none** (portraits) | **none** (portraits) |
| Marcus – Amara | `fo-marcus-mixed-pool.ogv` (Marcus left) | `fo-marcus-mixed-snooker.ogv` (Marcus left) |
| Marcus – Sofia | **none** (portraits) | **none** (portraits) |
| Marcus – Leo | `fo2-marcus-leo-pool.ogv` (Marcus left) | **none** (portraits) |
| David – Victor | **none** (portraits) | **none** (portraits) |
| David – Amara | `fo-david-mixed-pool.ogv` (David left) | `fo-david-mixed-snooker.ogv` (David left) |
| David – Sofia | **none** (portraits) | **none** (portraits) |
| David – Leo | `fo2-david-leo-pool.ogv` (David left) | **none** (portraits) |
| Victor – Amara | `fo2-victor-amara-pool.ogv` (Victor left) | `fo2-victor-amara-snooker.ogv` (Victor left) |
| Victor – Sofia | **none** (portraits) | **none** (portraits) |
| Victor – Leo | `fo2-victor-leo-pool.ogv` (Victor left) | `fo2-leo-victor-snooker.ogv` (Leo left) |
| Amara – Sofia | `fo-sofia-female-pool.ogv` (Sofia left) | `fo-sofia-female-snooker.ogv` (Sofia left) |
| Amara – Leo | `fo2-amara-leo-pool.ogv` (Amara left) | **none** (portraits) |
| Sofia – Leo | `fo2-sofia-leo-pool.ogv` (Sofia left) | `fo2-sofia-leo-snooker.ogv` (Sofia left) |

Pool: 16 of 21 pairs recorded (12 of them fo2); none yet: Marcus–Victor, Marcus–Sofia, David–Victor, David–Sofia, Victor–Sofia.

Snooker: 12 of 21 pairs recorded (4 of them fo2); none yet: Marcus–David, Marcus–Victor, Marcus–Sofia, Marcus–Leo, David–Victor, David–Sofia, David–Leo, Victor–Sofia, Amara–Leo.

## Ordered pairings (player left, opponent right)

| Player | Opponent | Pool | Snooker |
|---|---|---|---|
| Alex | Marcus | video `fo2-alex-marcus` | video `fo-marcus-male`, badges swapped |
| Alex | David | video `fo2-alex-david` | video `fo-david-male`, badges swapped |
| Alex | Victor | video `fo2-alex-victor` | video `fo-male-mature` |
| Alex | Amara | video `fo-mixed` | video `fo-mixed` |
| Alex | Sofia | video `fo2-alex-sofia` | video `fo-sofia-male`, badges swapped |
| Alex | Leo | video `fo2-alex-leo` | video `fo2-leo-alex`, badges swapped |
| Marcus | Alex | video `fo2-alex-marcus`, badges swapped | video `fo-marcus-male` |
| Marcus | David | video `fo2-marcus-david` | portraits |
| Marcus | Victor | portraits | portraits |
| Marcus | Amara | video `fo-marcus-mixed` | video `fo-marcus-mixed` |
| Marcus | Sofia | portraits | portraits |
| Marcus | Leo | video `fo2-marcus-leo` | portraits |
| David | Alex | video `fo2-alex-david`, badges swapped | video `fo-david-male` |
| David | Marcus | video `fo2-marcus-david`, badges swapped | portraits |
| David | Victor | portraits | portraits |
| David | Amara | video `fo-david-mixed` | video `fo-david-mixed` |
| David | Sofia | portraits | portraits |
| David | Leo | video `fo2-david-leo` | portraits |
| Victor | Alex | video `fo2-alex-victor`, badges swapped | video `fo-male-mature`, badges swapped |
| Victor | Marcus | portraits | portraits |
| Victor | David | portraits | portraits |
| Victor | Amara | video `fo2-victor-amara` | video `fo2-victor-amara` |
| Victor | Sofia | portraits | portraits |
| Victor | Leo | video `fo2-victor-leo` | video `fo2-leo-victor`, badges swapped |
| Amara | Alex | video `fo-mixed`, badges swapped | video `fo-mixed`, badges swapped |
| Amara | Marcus | video `fo-marcus-mixed`, badges swapped | video `fo-marcus-mixed`, badges swapped |
| Amara | David | video `fo-david-mixed`, badges swapped | video `fo-david-mixed`, badges swapped |
| Amara | Victor | video `fo2-victor-amara`, badges swapped | video `fo2-victor-amara`, badges swapped |
| Amara | Sofia | video `fo-sofia-female`, badges swapped | video `fo-sofia-female`, badges swapped |
| Amara | Leo | video `fo2-amara-leo` | portraits |
| Sofia | Alex | video `fo2-alex-sofia`, badges swapped | video `fo-sofia-male` |
| Sofia | Marcus | portraits | portraits |
| Sofia | David | portraits | portraits |
| Sofia | Victor | portraits | portraits |
| Sofia | Amara | video `fo-sofia-female` | video `fo-sofia-female` |
| Sofia | Leo | video `fo2-sofia-leo` | video `fo2-sofia-leo` |
| Leo | Alex | video `fo2-alex-leo`, badges swapped | video `fo2-leo-alex` |
| Leo | Marcus | video `fo2-marcus-leo`, badges swapped | portraits |
| Leo | David | video `fo2-david-leo`, badges swapped | portraits |
| Leo | Victor | video `fo2-victor-leo`, badges swapped | video `fo2-leo-victor` |
| Leo | Amara | video `fo2-amara-leo`, badges swapped | portraits |
| Leo | Sofia | video `fo2-sofia-leo`, badges swapped | video `fo2-sofia-leo`, badges swapped |

Still to record (Google Vids, outside this repo): every pair without an `fo2-` clip, in each outfit, and Leo's two trophy ceremonies. Add each new clip as one `RECORDED` entry in its outfit, in the order it was recorded (`fo2-<left>-<right>`), then run `python3 docs/faceoff_coverage.py`.
