import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const css=readFileSync(new URL('../dist/style.css',import.meta.url),'utf8');
// 4 Dec 2026 (ChatGPT's review, measured in Chrome at 568-891 px wide): on 16:9 phones (640x360) the CUE LAB words sat
// under the message box, and in a 1-on-1 match the centred player cards covered the message and touched Leave.
test('narrow phones: practice header shows just the logo icon',()=>{
 assert.match(css,/@media \(max-width:739px\)\{header \.logo>span\{display:none\}header \.logo\{flex:none\}\}/);
});
test('narrow phones: match cards sit before the buttons and the message keeps its own space',()=>{
 const m=css.match(/@media \(max-width:819px\)\{([^@]*)\}\n/);assert.ok(m,'narrow match rule present');
 for(const r of [/body\.in-match header \.logo\{display:none\}/,/body\.in-match #matchHUD\{position:static!important;transform:none!important/,/body\.in-match \.header-status\{max-width:none!important;flex:1 1 auto!important/,/body\.in-match #matchHUD \.player\{width:132px/])assert.match(m[1],r);
 assert.match(css,/@media \(max-width:699px\)\{body\.in-match #matchHUD \.player\{width:118px\}\}/);
});
