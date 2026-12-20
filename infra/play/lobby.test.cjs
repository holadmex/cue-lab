'use strict';
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const now = Math.floor(Date.now() / 1000);
let scans = 0;
const rows = [
  {pk:'p#self',tag:'self-abc',name:'Me',on:'menu',ttl:now+360},
  {pk:'p#other',tag:'other-abc',name:'Alex',on:'menu',ttl:now+350,email:'private@example.test',conn:'secret'},
  {pk:'p#stale',tag:'stale-abc',name:'Gone',on:'menu',ttl:now+100},
  {pk:'p#busy',tag:'busy-abc',name:'Amara',on:'game',ttl:now+340},
];
const client = {send: async command => {assert.equal(command.kind,'ScanCommand');scans++;return {Items:rows};}};
const sdk = new Proxy({}, {get(_target,key){
  if(key === 'DynamoDBDocumentClient') return {from:()=>client};
  return class {constructor(input){this.kind=key;this.input=input;}};
}});
const context = {require:name => name==='crypto'?require('node:crypto'):sdk,exports:{},process:{env:{TABLE:'test'}},console,Buffer,Date,setTimeout,clearTimeout};
vm.createContext(context);
vm.runInContext(fs.readFileSync(__dirname+'/index.js','utf8')+'\nglobalThis.test={activePlayers,validMove};',context);
(async()=>{
  const players=JSON.parse(JSON.stringify(await context.test.activePlayers('self')));
  assert.deepEqual(players,[{tag:'other-abc',name:'Alex',on:'menu'},{tag:'busy-abc',name:'Amara',on:'game'}]);
  await context.test.activePlayers('self'); assert.equal(scans,1);
  assert(players.every(p=>Object.keys(p).sort().join(',')==='name,on,tag'));
  const src = fs.readFileSync(__dirname+'/index.js','utf8');
  assert(src.includes('attribute_not_exists(invited) OR invited = :s'), 'join must enforce room.invited');
  assert(src.includes("ConditionExpression: 'attribute_exists(pk)'"), 'resume must require existing room');
  console.log('PASS lobby excludes self/stale sessions, strips private fields, caches scans, and guards join/resume');
})().catch(e=>{console.error(e);process.exitCode=1;});
