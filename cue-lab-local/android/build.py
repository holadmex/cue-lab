#!/usr/bin/env python3
"""Build an offline APK using the workspace's downloaded Android and Java tools."""
from pathlib import Path
import subprocess,os,shutil,zipfile,secrets
HERE=Path(__file__).resolve().parent
PROJECT=HERE.parent
WORKSPACE=PROJECT.parent
SDK=WORKSPACE/'tools/android-build'
JAVA=SDK/'java/usr/lib/jvm/java-21-openjdk-amd64/bin'
BUILD_TOOLS=SDK/'build-tools/android-15'
ANDROID=SDK/'platform/android-35/android.jar'
BUILD=HERE/'build'
OUT=PROJECT/'releases'
KEYS=WORKSPACE/'.private/cue-lab-signing'
BUILD.mkdir(parents=True,exist_ok=True);OUT.mkdir(exist_ok=True);KEYS.mkdir(parents=True,exist_ok=True);KEYS.chmod(0o700)
ENV=dict(os.environ,PATH=str(JAVA)+os.pathsep+os.environ.get('PATH',''))
def run(*args):subprocess.run([str(a) for a in args],env=ENV,check=True)
for test in sorted((PROJECT/'tests').glob('*.test.mjs')): run('node',test)
for module in sorted((PROJECT/'dist').glob('*.mjs')): run('node','--check',module)
run(BUILD_TOOLS/'aapt2','compile','--dir',HERE/'res','-o',BUILD/'resources.zip')
run(BUILD_TOOLS/'aapt2','link','-o',BUILD/'unsigned.apk','--manifest',HERE/'AndroidManifest.xml','-I',ANDROID,'-A',PROJECT/'dist',BUILD/'resources.zip')
CLASSES=BUILD/'classes';CLASSES.mkdir(exist_ok=True)
run(JAVA/'javac','-source','8','-target','8','-bootclasspath',ANDROID,'-d',CLASSES,*HERE.glob('src/**/*.java'))
run(BUILD_TOOLS/'d8','--min-api','26','--lib',ANDROID,'--output',BUILD,*CLASSES.glob('**/*.class'))
with zipfile.ZipFile(BUILD/'unsigned.apk','a',zipfile.ZIP_DEFLATED) as archive:archive.write(BUILD/'classes.dex','classes.dex')
run(BUILD_TOOLS/'zipalign','-f','4',BUILD/'unsigned.apk',BUILD/'aligned.apk')
KEY=KEYS/'cue-lab.jks';PASS=KEYS/'password.txt'
if not KEY.exists():
 if not PASS.exists():PASS.write_text(secrets.token_urlsafe(32));PASS.chmod(0o600)
 run(JAVA/'keytool','-genkeypair','-keystore',KEY,'-storetype','JKS','-alias','cuelab','-keyalg','RSA','-keysize','3072','-validity','10000','-dname','CN=Cue Lab Development','-storepass:file',PASS,'-keypass:file',PASS)
 KEY.chmod(0o600)
APK=OUT/'Cue-Lab-Local-1.0.13.apk'
run(BUILD_TOOLS/'apksigner','sign','--ks',KEY,'--ks-key-alias','cuelab','--ks-pass','file:'+str(PASS),'--out',APK,BUILD/'aligned.apk')
run(BUILD_TOOLS/'apksigner','verify','--verbose',APK)
run(BUILD_TOOLS/'zipalign','-c','4',APK)
print('APK:',APK)
