# Cue Lab

Pool and snooker trainer for Android (8-ball, 9-ball, snooker): practice, 1 on 1 against the computer, Play with Friend (on one phone or online), Auto Play and the Cue Shop.

| Folder | What it is |
|---|---|
| `cue-lab-prod/` | The Google Play app (`com.cuelab.practice`): game code in `dist/`, Android wrapper in `android/`, tests in `tests/`, tutorial pipeline in `qa/`, AWS infrastructure in `infra/`. |
| `cue-lab-local/` | Offline development build (`com.cuelab.practice.local`) with test-only switches. |

## Build
`npm test` runs the unit tests; `python3 cue-lab-prod/android/build.py` runs the tests and builds a signed APK. The Android toolchain and the signing key live outside this repository (`../tools`, `../.private`) and are never committed.

## Online play
`infra/play.yaml` (eu-west-2): WebSocket API → Lambda (`infra/play/index.js`) → DynamoDB, at `wss://play.cuelab.holadmex.online`. `infra/web.yaml` (us-east-1): invite site at `https://cuelab.holadmex.online` (private S3 behind CloudFront, Android App Links). Deploy with a least-privilege IAM profile, never root keys.

Third-party notices: `cue-lab-prod/THIRD_PARTY_NOTICES.md`.
