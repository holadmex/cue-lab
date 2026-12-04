import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const app=readFileSync(new URL('../dist/app.mjs',import.meta.url),'utf8');
// User, 4 Dec 2026: a practice frame that ended without clearing the table showed a blank circle (no computer photo).
test('the result card hides its photo circle when there is no photo',()=>{
 assert.match(app,/function showResultCard\(\)\{const a=\$\('resultAvatar'\);a\.style\.display=a\.firstElementChild\?'':'none';\$\('matchResult'\)\.showModal\(\);\}/);
 assert.doesNotMatch(app,/\$\('matchResult'\)\.showModal\(\);(?!\})/);
 assert.equal(app.split('showResultCard();').length-1,5);
});
