import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const html=readFileSync(new URL('../dist/index.html',import.meta.url),'utf8');
// User, 4 Dec 2026: tapping a game on Play with Friend (no code) started a same-device game against "Friend" where you
// control both sides; it looked like a broken online match. Play with Friend is online only: code to create or join.
test('Play with Friend has no same-device game tiles, only the online box',()=>{
 assert.doesNotMatch(html,/data-mm-friend=/);
 assert.match(html,/<b>Play with Friend<\/b><small>See friends online<\/small>/);
 assert.match(html,/id="friendList"/);assert.match(html,/id="challengeDialog"/); // 10 Dec 2026: friends list + challenge (still online only)
 assert.match(html,/<div class="friends-grid"><section class="friends-col online-box friends-box">/);
 // 10 Dec 2026: no codes any more — friends online with Challenge / Accept.
 assert.doesNotMatch(html,/id="onlineCreate"|id="onlineJoin"/);assert.match(html,/id="friendList"/);assert.match(html,/id="challengeDialog"/);assert.match(html,/id="copyTagOnly"/);
});
