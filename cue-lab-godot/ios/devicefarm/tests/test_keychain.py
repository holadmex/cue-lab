import os
import random
import shutil
import time
from datetime import datetime
from appium import webdriver
from appium.options.ios import XCUITestOptions
from selenium.webdriver.common.by import By

LOG_DIR = os.environ.get("DEVICEFARM_LOG_DIR", "/tmp")
SCREENSHOT_DIR = os.path.join(LOG_DIR, "screenshots")
ALT_SCREENSHOT_DIR = os.environ.get("DEVICEFARM_SCREENSHOT_PATH", "")
os.makedirs(SCREENSHOT_DIR, exist_ok=True)
if ALT_SCREENSHOT_DIR:
    os.makedirs(ALT_SCREENSHOT_DIR, exist_ok=True)
APPIUM_URL = "http://127.0.0.1:4723"

# Exact Godot visible rect measured at iPhone 18 Pro Max landscape (2868x1320 / 956x440 logical pt)
GODOT_W = 1920.0
GODOT_H = 883.0


def ts():
    return datetime.now().strftime("%H:%M:%S")


class CueLabDriver:
    def __init__(self, driver):
        self.d = driver
        self.step = 0
        self.vw = 956
        self.vh = 440
        self.refresh_size()

    def refresh_size(self):
        sz = self.d.get_window_size()
        self.vw, self.vh = sz["width"], sz["height"]
        print(f"[{ts()}] WINDOW_SIZE {self.vw}x{self.vh}")

    def gx(self, x):
        return int(round(x * self.vw / GODOT_W))

    def gy(self, y):
        return int(round(y * self.vh / GODOT_H))

    def shot(self, name):
        self.step += 1
        fn = f"{self.step:02d}_{name}.png"
        path = os.path.join(SCREENSHOT_DIR, fn)
        try:
            self.d.get_screenshot_as_file(path)
            if ALT_SCREENSHOT_DIR and ALT_SCREENSHOT_DIR != SCREENSHOT_DIR:
                try:
                    shutil.copy2(path, os.path.join(ALT_SCREENSHOT_DIR, fn))
                except Exception:
                    pass
            print(f"[{ts()}] SHOT {fn}")
        except Exception as e:
            print(f"[{ts()}] SHOT_ERR {fn}: {e}")

    def tap_g(self, x, y, pause=0.7, label=""):
        px = max(1, min(self.vw - 1, self.gx(x)))
        py = max(1, min(self.vh - 1, self.gy(y)))
        print(f"[{ts()}] TAP {label} g=({x},{y}) pt=({px},{py})")
        try:
            self.d.execute_script("mobile: tap", {"x": px, "y": py})
        except Exception:
            self.d.tap([(px, py)], 90)
        if pause > 0:
            time.sleep(pause)

    def swipe_g(self, x1, y1, x2, y2, dur=0.45, pause=2.2, label=""):
        px1, py1 = self.gx(x1), self.gy(y1)
        px2, py2 = self.gx(x2), self.gy(y2)
        print(f"[{ts()}] SWIPE {label} ({px1},{py1})->({px2},{py2})")
        try:
            self.d.execute_script(
                "mobile: dragFromToForDuration",
                {"duration": dur, "fromX": px1, "fromY": py1, "toX": px2, "toY": py2},
            )
        except Exception as e:
            print(f"[{ts()}] SWIPE_FALLBACK {e}")
        if pause > 0:
            time.sleep(pause)

    def dismiss_native_prompts(self):
        # Single brisk check so we don't stall on ATT / system dialogs
        for action in ("dismiss",):
            try:
                self.d.execute_script("mobile: alert", {"action": action})
                print(f"[{ts()}] ALERT_DISMISSED")
                time.sleep(0.4)
                return True
            except Exception:
                pass
        try:
            els = self.d.find_elements(
                By.XPATH,
                "//XCUIElementTypeButton[contains(@name,'Not to Track') or contains(@label,'Not to Track') or @name='Allow']",
            )
            for el in els:
                if el.is_displayed():
                    el.click()
                    print(f"[{ts()}] ALERT_BTN_TAPPED")
                    time.sleep(0.4)
                    return True
        except Exception:
            pass
        return False

    def dismiss_test_ad_close_only(self):
        for label in ["Close", "Close button", "close", "Dismiss", "Done", "Skip", "X"]:
            try:
                els = self.d.find_elements(By.ACCESSIBILITY_ID, label)
                for el in els:
                    if el.is_displayed():
                        el.click()
                        print(f"[{ts()}] AD_CLOSE_ONLY {label}")
                        time.sleep(0.6)
                        return True
            except Exception:
                pass
        return False

    def type_text_fast(self, text):
        # Short 6-char username: try native TextField/TextView first, then mobile: keys
        for cls in ("XCUIElementTypeTextField", "XCUIElementTypeTextView"):
            try:
                fields = self.d.find_elements(By.CLASS_NAME, cls)
                if fields:
                    fields[0].send_keys(text)
                    print(f"[{ts()}] TYPED_{cls} {text}")
                    return True
            except Exception as e:
                print(f"[{ts()}] TYPE_{cls}_ERR {e}")
        try:
            self.d.execute_script("mobile: keys", {"keys": list(text)})
            print(f"[{ts()}] TYPED_KEYS {text}")
            return True
        except Exception as e:
            print(f"[{ts()}] TYPE_KEYS_ERR {e}")
        return False


BUNDLE = "com.holadmex.cuelab"


def app_path(d):
    p = os.environ.get("DEVICEFARM_APP_PATH", "")
    if not p:
        p = (d.capabilities or {}).get("app", "") or (d.capabilities or {}).get("appium:app", "")
    print(f"[{ts()}] APP_PATH {p}")
    return p


def settle(cl, secs):
    end = time.time() + secs
    while time.time() < end:
        cl.dismiss_native_prompts()
        time.sleep(1.0)


def reinstall(d, cl, label):
    """Delete the app from the phone (its files go, the Keychain stays), install it again, open it."""
    path = app_path(d)
    try:
        d.terminate_app(BUNDLE)
    except Exception as e:
        print(f"[{ts()}] TERMINATE_WARN {e}")
    ok = d.remove_app(BUNDLE)
    print(f"[{ts()}] REMOVED_APP {label} {ok} installed_now={d.is_app_installed(BUNDLE)}")
    time.sleep(3)
    d.install_app(path)
    print(f"[{ts()}] INSTALLED_APP {label} installed_now={d.is_app_installed(BUNDLE)}")
    d.activate_app(BUNDLE)
    time.sleep(2)
    try:
        d.orientation = "LANDSCAPE"
    except Exception:
        pass
    settle(cl, 4)
    cl.refresh_size()


def open_profile_and_shoot(cl, name):
    cl.tap_g(1761, 73, 1.5, "open_profile")
    cl.shot(name)
    cl.tap_g(1390, 160, 0.8, "close_profile_x")


def test_keychain_reinstall():
    """Round 47: the online account comes back after the app is deleted and installed again (iPhone Keychain)."""
    opts = XCUITestOptions()
    opts.set_capability("appium:newCommandTimeout", 300)
    opts.set_capability("appium:autoAcceptAlerts", False)
    opts.set_capability("appium:autoDismissAlerts", True)

    d = webdriver.Remote(APPIUM_URL, options=opts)
    try:
        try:
            d.orientation = "LANDSCAPE"
        except Exception as e:
            print(f"[{ts()}] ORIENT_WARN {e}")
        cl = CueLabDriver(d)
        settle(cl, 3)
        cl.refresh_size()
        cl.shot("1_first_install_menu")

        # 1. A new player makes a profile online.
        name = f"kctest{random.randint(100, 999)}"
        print(f"[{ts()}] KC_NAME {name}")
        cl.tap_g(1761, 73, 0.9, "open_profile")
        cl.tap_g(1040, 358, 0.8, "edit_profile_btn")
        cl.tap_g(1041, 227, 0.6, "focus_username")
        cl.type_text_fast(name)
        cl.tap_g(1536, 803, 0.5, "tap_ios_return_key")
        try:
            for btn in d.find_elements(By.CLASS_NAME, "XCUIElementTypeButton"):
                lab = (btn.get_attribute("name") or btn.get_attribute("label") or "").strip()
                if lab in ("Return", "return", "Done", "done", "Go") and btn.is_displayed():
                    btn.click()
                    time.sleep(0.4)
                    break
        except Exception as e:
            print(f"[{ts()}] KB_CHECK_WARN {e}")
        cl.shot("2_profile_typed")
        cl.tap_g(1103, 742, 8.0, "save_profile")
        cl.shot("3_after_save")
        cl.tap_g(1390, 160, 0.8, "close_profile_x")
        settle(cl, 12)   # online: account made, signed in, friends link up
        open_profile_and_shoot(cl, "4_profile_before_reinstall")

        # 2. Delete the app and install it again: the name must come back by itself on the menu.
        reinstall(d, cl, "first")
        for i in range(4):
            cl.shot(f"5_after_reinstall_menu_{i}")   # the "Welcome back" note shows here
            time.sleep(3)
        settle(cl, 6)
        open_profile_and_shoot(cl, "6_profile_after_reinstall")

        # 3. Clean up: "Delete online account" (the test account), then reinstall: nothing may come back.
        cl.tap_g(1761, 73, 1.2, "open_profile_delete")
        cl.tap_g(807, 683, 1.0, "delete_acct_tap1")
        cl.shot("7_delete_confirm")
        cl.tap_g(807, 665, 4.0, "delete_acct_tap2_confirm")
        cl.shot("8_account_deleted")
        cl.tap_g(1390, 160, 0.8, "close_profile_x")
        reinstall(d, cl, "after_delete")
        settle(cl, 15)
        cl.shot("9_after_delete_reinstall_menu")
        open_profile_and_shoot(cl, "10_profile_after_delete_reinstall")
        print(f"[{ts()}] KC_TEST_COMPLETE name={name}")
    finally:
        d.quit()
