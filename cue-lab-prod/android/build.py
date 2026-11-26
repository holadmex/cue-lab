#!/usr/bin/env python3
"""Build the Play Store app with Gradle: runs the tests first, then produces
releases/Cue-Lab-<version>.aab (upload to Google Play) and
releases/Cue-Lab-<version>.apk (install on a phone), both signed with the
upload key kept outside the repository (.private/cue-lab-signing)."""
from pathlib import Path
import subprocess, os, re, shutil
HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent
WORKSPACE = PROJECT.parent
TOOLS = WORKSPACE / 'tools'
JAVA_HOME = TOOLS / 'android-build/java/usr/lib/jvm/java-21-openjdk-amd64'
GRADLE = TOOLS / 'gradle-9.9.2/bin/gradle'
TRUST = TOOLS / 'android-build/java/cacerts.p12'  # system CA certificates for Gradle downloads
OUT = PROJECT / 'releases'
OUT.mkdir(exist_ok=True)
ENV = dict(os.environ, JAVA_HOME=str(JAVA_HOME), PATH=str(JAVA_HOME / 'bin') + os.pathsep + os.environ.get('PATH', ''))
def run(*args, cwd=None): subprocess.run([str(a) for a in args], env=ENV, check=True, cwd=cwd)

for test in sorted((PROJECT / 'tests').glob('*.test.mjs')): run('node', test)
for module in sorted((PROJECT / 'dist').glob('*.mjs')): run('node', '--check', module)
(HERE / 'local.properties').write_text(f'sdk.dir={TOOLS / "android-sdk"}\n')
trust = [f'-Djavax.net.ssl.trustStore={TRUST}', '-Djavax.net.ssl.trustStorePassword=changeit', '-Djavax.net.ssl.trustStoreType=PKCS12']
run(GRADLE, '--no-daemon', '-q', *trust, '-Dorg.gradle.jvmargs=-Xmx3g ' + ' '.join(trust), 'clean', 'assembleRelease', 'bundleRelease', cwd=HERE)
# Never ship Google's public test ad IDs in a release: check what the release build really contains.
TEST_PUB = '3940256099942544'
bc = next((HERE / 'build/generated').rglob('release/**/BuildConfig.java'), None)
merged = next((HERE / 'build/intermediates').rglob('merged_manifest/release/**/AndroidManifest.xml'), None)
assert bc and merged, 'release BuildConfig/manifest not found'
for f in (bc, merged):
    if TEST_PUB in f.read_text(): raise SystemExit(f'REFUSING: test AdMob ID in release build ({f})')
print('AdMob IDs in release build: real (no test IDs)')
version = re.search(r"versionName '([^']+)'", (HERE / 'build.gradle').read_text()).group(1)
apk, aab = OUT / f'Cue-Lab-{version}.apk', OUT / f'Cue-Lab-{version}.aab'
shutil.copy(HERE / 'build/outputs/apk/release/cue-lab-release.apk', apk)
shutil.copy(HERE / 'build/outputs/bundle/release/cue-lab-release.aab', aab)
BT = TOOLS / 'android-sdk/build-tools/36.0.0'
run(BT / 'apksigner', 'verify', '--verbose', apk)
run(JAVA_HOME / 'bin/jarsigner', '-verify', aab)
print('APK:', apk); print('AAB:', aab)
