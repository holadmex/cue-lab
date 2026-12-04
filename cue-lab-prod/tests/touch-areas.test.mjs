import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const css=readFileSync(new URL('../dist/style.css',import.meta.url),'utf8');
// 4 Dec 2026 (ChatGPT's review, user approved after a picture): small buttons get an invisible layer that also takes the
// tap. Measured in Chrome at 832x384 and 640x360: every point of each new area hits its button, and no neighbour
// (sliders, spin ball, Leave, Practice mode, table) lost any of its own area. Changing these sizes needs that re-check.
test('small buttons have bigger invisible touch areas, sized to clear their neighbours',()=>{
 assert.match(css,/#closeSpin,#closeCoach,#center,#undo,#settingsButton\{position:relative\}/);
 assert.match(css,/#closeSpin::after,#closeCoach::after,#center::after,#undo::after,#settingsButton::after\{content:"";position:absolute\}/);
 for(const r of [/#closeSpin::after\{inset:-8px -10px\}/,/#closeCoach::after\{inset:-10px\}/,/#center::after\{inset:-9px -11px -9px -9px\}/,/#undo::after\{inset:-4px\}/,/#settingsButton::after\{inset:-5px -4px\}/])assert.match(css,r);
});
