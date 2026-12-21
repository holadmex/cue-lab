# iPhone reinstall check (round 47, Keychain account recovery)

An AWS Device Farm Appium test, run on a real iPhone with a Device Farm build of the app
(`[ios-devicefarm]` on ios-preview: test ads, no App Store Connect upload). `.gdignore` keeps
this folder out of Godot and out of every build.

What it does, in one session on one phone:
1. Creates a profile online with a random name `kctestNNN`.
2. Deletes the app and installs it again, opens it, types nothing: the name must come back
   ("Welcome back, ..." on the menu, same name in Profile).
3. Taps "Delete online account", deletes and reinstalls again: nothing may come back ("You").

The test only takes screenshots; read them, and check Cognito: one `kctestNNN` made, none left.
Screen positions are the ones measured for the iPhone pool used by the earlier store demo runs.

Run it: zip `requirements.txt`, `testspec.yml` and `tests/` into a package, upload it as
APPIUM_PYTHON_TEST_PACKAGE with the `.ipa` as IOS_APP, schedule a run with the curated Appium Python
test spec, then delete the run and both uploads straight after.

First run (2026-12-21, Device Farm build of 5746fba): passed, 3.8 device minutes.
