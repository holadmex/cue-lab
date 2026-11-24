import test from 'node:test';import assert from 'node:assert/strict';
import {hiddenUsername,devicePassword,USER_POOL_ID,CLIENT_ID} from '../dist/auth.mjs';
test('hidden username is the player name plus a 3-character random suffix',()=>{
 for(const n of ['Ade_99','Tunde','Big Mike']){const u=hiddenUsername(n);assert.match(u,/^[\p{L}\p{N}][\p{L}\p{N}._-]{1,15}-[a-z2-9]{3}$/u,u);assert.ok(u.startsWith(n.replace(/\s+/g,'_')+'-'));}
 const set=new Set(Array.from({length:200},()=>hiddenUsername('Ade')));assert.ok(set.size>150,'suffixes vary');});
test('device password is long and meets the pool policy',()=>{for(let i=0;i<50;i++){const p=devicePassword();assert.ok(p.length>=40);assert.match(p,/[a-z]/);assert.match(p,/[A-Z]/);assert.match(p,/\d/);assert.match(p,/[!@#%^*\-_=+]/);}});
test('only public identifiers are in the client',()=>{assert.match(USER_POOL_ID,/^eu-west-2_[A-Za-z0-9]+$/);assert.match(CLIENT_ID,/^[a-z0-9]{20,}$/);});
