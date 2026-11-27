import test from 'node:test';import assert from 'node:assert/strict';import fs from 'node:fs';
// The version shown on Home must be the one the Android build carries.
test('Home version label matches the Android versionName',()=>{
 const html=fs.readFileSync(new URL('../dist/index.html',import.meta.url),'utf8'),shown=html.match(/id="appVersion"[^>]*>v([\d.]+)</)?.[1];
 const gradle=new URL('../android/build.gradle',import.meta.url),manifest=new URL('../android/AndroidManifest.xml',import.meta.url);
 const android=fs.existsSync(gradle)?fs.readFileSync(gradle,'utf8').match(/versionName '([\d.]+)'/)?.[1]:fs.readFileSync(manifest,'utf8').match(/android:versionName="([\d.]+)"/)?.[1];
 assert.ok(shown,'version label missing');assert.equal(shown,android);
});
