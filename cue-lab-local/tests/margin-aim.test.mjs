import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
const css=readFileSync(new URL('../dist/style.css',import.meta.url),'utf8'),app=readFileSync(new URL('../dist/app.mjs',import.meta.url),'utf8');
// User, 3 Dec 2026: on the medium board the stick stopped turning from the space round the table. Android took the
// swipe over as a pan (touch-action auto) after a few pixels. The margin must block browser gestures like the table.
test('the space round the table turns the stick (no browser pan there)',()=>{
 assert.match(css,/\.arena,\.table-area\{touch-action:none\}/);
 assert.match(app,/arena\.addEventListener\('pointerdown',e=>\{if\(e\.target!==arena&&e\.target!==area\)return;canvas\.onpointerdown\(e\);\}\)/);
});
