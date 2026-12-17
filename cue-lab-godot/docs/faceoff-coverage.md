# Face-off coverage (generated from core/faceoff.gd VIDEO_PAIRS)

Six characters give 15 unordered pairs and 30 ordered pairings (player on the left, opponent on the right), in two outfits (pool, snooker). Videos live in `assets/faceoff/videos/` (kept out of git; Android bundles them, iPhone downloads them once).

Rules in the app:

- **video**: the pair was recorded in this order; it plays as recorded.
- **video, badges swapped**: recorded the other way round. It plays as recorded (never mirrored, so handshakes and cue grips stay right-handed) and each name badge sits under its own actor, so the player's badge is on the right.
- **portraits**: no recording yet. The two characters' own portraits slide in (the opponent's portrait is drawn facing the player).
- **same character** (only possible online, when both friends picked the same one): portraits.
- **video missing or not downloaded** (iPhone first time, failed download): portraits of the exact two characters; the download is retried next time. Never another actor's video.

## Unordered pairs

| Pair | Recording | Pool file | Snooker file |
|---|---|---|---|
| Alex – Marcus | Marcus left, Alex right | `fo-marcus-male-pool.ogv` | `fo-marcus-male-snooker.ogv` |
| Alex – David | David left, Alex right | `fo-david-male-pool.ogv` | `fo-david-male-snooker.ogv` |
| Alex – Victor | Alex left, Victor right | `fo-male-mature-pool.ogv` | `fo-male-mature-snooker.ogv` |
| Alex – Amara | Alex left, Amara right | `fo-mixed-pool.ogv` | `fo-mixed-snooker.ogv` |
| Alex – Sofia | Sofia left, Alex right | `fo-sofia-male-pool.ogv` | `fo-sofia-male-snooker.ogv` |
| Marcus – David | **none** (portraits) | – | – |
| Marcus – Victor | **none** (portraits) | – | – |
| Marcus – Amara | Marcus left, Amara right | `fo-marcus-mixed-pool.ogv` | `fo-marcus-mixed-snooker.ogv` |
| Marcus – Sofia | **none** (portraits) | – | – |
| David – Victor | **none** (portraits) | – | – |
| David – Amara | David left, Amara right | `fo-david-mixed-pool.ogv` | `fo-david-mixed-snooker.ogv` |
| David – Sofia | **none** (portraits) | – | – |
| Victor – Amara | Victor left, Amara right | `fo-victor-mixed-pool.ogv` | `fo-victor-mixed-snooker.ogv` |
| Victor – Sofia | **none** (portraits) | – | – |
| Amara – Sofia | Sofia left, Amara right | `fo-sofia-female-pool.ogv` | `fo-sofia-female-snooker.ogv` |

9 of 15 pairs recorded; missing: Marcus–David, Marcus–Victor, Marcus–Sofia, David–Victor, David–Sofia, Victor–Sofia.

## Ordered pairings (player left, opponent right)

| Player | Opponent | Shown |
|---|---|---|
| Alex | Marcus | video `fo-marcus-male`, badges swapped |
| Alex | David | video `fo-david-male`, badges swapped |
| Alex | Victor | video `fo-male-mature` |
| Alex | Amara | video `fo-mixed` |
| Alex | Sofia | video `fo-sofia-male`, badges swapped |
| Marcus | Alex | video `fo-marcus-male` |
| Marcus | David | portraits |
| Marcus | Victor | portraits |
| Marcus | Amara | video `fo-marcus-mixed` |
| Marcus | Sofia | portraits |
| David | Alex | video `fo-david-male` |
| David | Marcus | portraits |
| David | Victor | portraits |
| David | Amara | video `fo-david-mixed` |
| David | Sofia | portraits |
| Victor | Alex | video `fo-male-mature`, badges swapped |
| Victor | Marcus | portraits |
| Victor | David | portraits |
| Victor | Amara | video `fo-victor-mixed` |
| Victor | Sofia | portraits |
| Amara | Alex | video `fo-mixed`, badges swapped |
| Amara | Marcus | video `fo-marcus-mixed`, badges swapped |
| Amara | David | video `fo-david-mixed`, badges swapped |
| Amara | Victor | video `fo-victor-mixed`, badges swapped |
| Amara | Sofia | video `fo-sofia-female`, badges swapped |
| Sofia | Alex | video `fo-sofia-male` |
| Sofia | Marcus | portraits |
| Sofia | David | portraits |
| Sofia | Victor | portraits |
| Sofia | Amara | video `fo-sofia-female` |

Still to record (Google Vids project, outside this repo): the missing pairs above in both outfits, both players holding their own cues in the left hand and shaking right hands. Once recorded, add each as one `VIDEO_PAIRS` entry per order (`false` for the recorded order, `true` for the other) and regenerate this file.
