# Cue Lab

Godot pool and snooker game for Android and iOS: 8-ball, UK red/yellow, 9-ball and snooker, with Practice, COACH, computer matches, tournaments and online friends.

- `cue-lab-godot/`: game, native physics, Android/iOS export configuration and tests.
- `infra/`: authenticated multiplayer service and website infrastructure.
- `tools/`: local toolchain, excluded from version control.

## Checks

Run a test scene with Godot: `godot --headless --path cue-lab-godot res://tests/audit_unit_checks.tscn`.
The native CueSim extension must be built first; see `.github/workflows/godot-tests.yml` for the pinned dependency and commands. Screenshot tests require a graphical display.

## Android

`bash cue-lab-godot/build-apk.sh` builds the local APK in `cue-lab-godot/builds/android-local/`. The optional second argument selects another export preset. Toolchain and signing credentials stay outside version control. Local test grants are not production purchase or ad verification.

## Online play

`infra/play.yaml` defines the authenticated WebSocket service; `infra/play/index.js` implements it. Use a least-privilege deployment profile, never root credentials. Client changes do not automatically deploy this service.
