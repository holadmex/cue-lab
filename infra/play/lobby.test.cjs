'use strict';
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const now = Math.floor(Date.now() / 1000);
let scans = 0;
const store = new Map();
const sentMsgs = [];
const rows = [
  {pk:'p#self',tag:'self-abc',name:'Me',on:'menu',ttl:now+360},
  {pk:'p#other',tag:'other-abc',name:'Alex',on:'menu',ttl:now+350,email:'private@example.test',conn:'secret'},
  {pk:'p#stale',tag:'stale-abc',name:'Gone',on:'menu',ttl:now+100},
  {pk:'p#busy',tag:'busy-abc',name:'Amara',on:'game',ttl:now+340},
];
function applyUpdate(item, expr, names = {}, vals = {}) {
  const resolve = (tok) => names[tok] ?? tok;
  const setPart = expr.match(/SET\s+(.+?)(?:\s+REMOVE\s+|$)/);
  if (setPart) {
    for (const stmt of setPart[1].split(/,(?![^(]*\))/).map((s) => s.trim())) {
      const m = stmt.match(/^(.+?)\s*=\s*(.+)$/);
      const path = m[1].split('.').map(resolve);
      const rhs = m[2].trim();
      const ine = rhs.match(/^if_not_exists\(([^,]+),\s*(.+)\)$/);
      let cur = item;
      for (let i = 0; i < path.length - 1; i++) {
        cur[path[i]] = cur[path[i]] || {};
        cur = cur[path[i]];
      }
      const leaf = path[path.length - 1];
      if (ine) {
        if (cur[leaf] === undefined) cur[leaf] = structuredClone(vals[ine[2].trim()]);
      } else {
        cur[leaf] = structuredClone(vals[rhs]);
      }
    }
  }
  const remPart = expr.match(/REMOVE\s+(.+)$/);
  if (remPart) {
    for (const stmt of remPart[1].split(',').map((s) => s.trim())) {
      const path = stmt.split('.').map(resolve);
      let cur = item;
      for (let i = 0; i < path.length - 1; i++) {
        if (cur[path[i]] === undefined || cur[path[i]] === null) {
          throw new Error(`ValidationException: The document path provided in the update expression is invalid for update (${path.join('.')})`);
        }
        cur = cur[path[i]];
      }
      delete cur[path[path.length - 1]];
    }
  }
}
const client = {send: async command => {
  if (command.kind === 'ScanCommand') { scans++; return {Items: rows}; }
  if (command.kind === 'GetCommand') return {Item: store.get(command.input.Key.pk)};
  if (command.kind === 'PutCommand') { store.set(command.input.Item.pk, structuredClone(command.input.Item)); return {}; }
  if (command.kind === 'DeleteCommand') { store.delete(command.input.Key.pk); return {}; }
  if (command.kind === 'UpdateCommand') {
    const pk = command.input.Key.pk;
    const item = store.get(pk) || {pk};
    applyUpdate(item, command.input.UpdateExpression, command.input.ExpressionAttributeNames, command.input.ExpressionAttributeValues);
    store.set(pk, item);
    return {Attributes: item};
  }
  if (command.kind === 'PostToConnectionCommand') {
    sentMsgs.push({conn: command.input.ConnectionId, msg: JSON.parse(command.input.Data)});
    return {};
  }
  return {};
}};
const sdk = new Proxy({}, {get(_target,key){
  if(key === 'DynamoDBDocumentClient') return {from:()=>client};
  if(key === 'ApiGatewayManagementApiClient') return class {constructor(){this.send=client.send;}};
  return class {constructor(input){this.kind=key;this.input=input;}};
}});
const context = {require:name => name==='crypto'?require('node:crypto'):sdk,exports:{},process:{env:{TABLE:'test',AWS_REGION:'eu-west-2'}},console,Buffer,Date,setTimeout,clearTimeout};
vm.createContext(context);
vm.runInContext(fs.readFileSync(__dirname+'/index.js','utf8')+'\nglobalThis.test={activePlayers,validMove,cleanTag,addFriend,findPlayers,friendList,answerFriend,removeFriend};',context);
(async()=>{
  const t = context.test;
  const players=JSON.parse(JSON.stringify(await t.activePlayers('self')));
  assert.deepEqual(players,[{tag:'other-abc',name:'Alex',on:'menu'},{tag:'busy-abc',name:'Amara',on:'game'}]);
  await t.activePlayers('self'); assert.equal(scans,1);
  assert(players.every(p=>Object.keys(p).sort().join(',')==='name,on,tag'));

  // Clean unique tags + legacy tags (including uppercase) accepted, invalid rejected
  assert.equal(t.cleanTag('Dmex'), 'Dmex');
  assert.equal(t.cleanTag('Ola-X2Z'), 'Ola-X2Z');
  assert.equal(t.cleanTag('LONGPLAYERNAME-K7Q'), 'LONGPLAYERNAME-K7Q');
  assert.equal(t.cleanTag('a'), '');
  assert.equal(t.cleanTag('bad tag'), '');

  // Persisted outgoing sent requests across addFriend -> findPlayers -> friendList -> answerFriend
  store.set('u#dmex', {pk:'u#dmex', sub:'s1', tag:'Dmex', name:'Dmex'});
  store.set('u#alex-k7q', {pk:'u#alex-k7q', sub:'s2', tag:'Alex-k7q', name:'Alex'});
  store.set('n#alex', {pk:'n#alex', users:{s2:{tag:'Alex-k7q', name:'Alex', at:now}}});
  store.set('p#s1', {pk:'p#s1', conn:'c1', on:'menu', tag:'Dmex', name:'Dmex', ttl:now+360});
  store.set('p#s2', {pk:'p#s2', conn:'c2', on:'menu', tag:'Alex-k7q', name:'Alex', ttl:now+360});

  const ctx1 = {apiId:'a', stage:'s', authorizer:{sub:'s1', tag:'Dmex', name:'Dmex'}};
  await t.addFriend(ctx1, 'c1', 's1', 'Alex-k7q');
  assert(sentMsgs.some(x => x.conn==='c1' && x.msg.t==='friendSent' && x.msg.tag==='Alex-k7q'), 'friendSent must include tag');
  assert(sentMsgs.some(x => x.conn==='c2' && x.msg.t==='friendReq' && x.msg.tag==='Dmex'), 'online recipient gets friendReq');

  const fl1 = await t.friendList('s1');
  assert.deepEqual(JSON.parse(JSON.stringify(fl1.sent)), [{tag:'Alex-k7q', name:'Alex'}], 'friendList must return sent requests');

  sentMsgs.length = 0;
  await t.findPlayers(ctx1, 'c1', 's1', 'Alex');
  const found = sentMsgs.find(x => x.msg.t==='found');
  assert(found && found.msg.list.length === 1 && found.msg.list[0].sent === true, 'findPlayers must mark sent:true without duplicates');

  // Idempotent resend
  sentMsgs.length = 0;
  await t.addFriend(ctx1, 'c1', 's1', 'Alex-k7q');
  assert(sentMsgs.some(x => x.conn==='c1' && x.msg.t==='friendSent' && x.msg.tag==='Alex-k7q'), 'duplicate addFriend stays friendSent');

  // Decline clears sent on sender and sends updated friendList
  const ctx2 = {apiId:'a', stage:'s', authorizer:{sub:'s2', tag:'Alex-k7q', name:'Alex'}};
  sentMsgs.length = 0;
  await t.answerFriend(ctx2, 'c2', 's2', 'Dmex', false);
  const flAfterDecline = await t.friendList('s1');
  assert.deepEqual(JSON.parse(JSON.stringify(flAfterDecline.sent)), [], 'decline must clear sender sent');
  assert(sentMsgs.some(x => x.conn==='c1' && x.msg.t==='friends'), 'sender receives refreshed friends after decline');

  // Accept clears sent & reqs and adds both to friends
  await t.addFriend(ctx1, 'c1', 's1', 'Alex-k7q');
  await t.answerFriend(ctx2, 'c2', 's2', 'Dmex', true);
  const flAccepted = await t.friendList('s1');
  assert.deepEqual(JSON.parse(JSON.stringify(flAccepted.sent)), [], 'accept must clear sent');
  assert.equal(flAccepted.list.length, 1, 'accept must add friend');

  // Legacy account removeFriend (no sent map on fr# item) must still delete from friends!
  store.set('fr#s1', {pk:'fr#s1', friends:{s2:{tag:'Alex-k7q', name:'Alex'}}, reqs:{}});
  store.set('fr#s2', {pk:'fr#s2', friends:{s1:{tag:'Dmex', name:'Dmex'}}, reqs:{}});
  await t.removeFriend(ctx1, 'c1', 's1', 'Alex-k7q');
  assert.equal((await t.friendList('s1')).list.length, 0, 'removeFriend must work on legacy accounts without sent map');
  assert.equal((await t.friendList('s2')).list.length, 0, 'removeFriend must remove both sides on legacy accounts');

  // Mutual simultaneous addFriend (both in reqs and sent) still auto-befriends
  store.set('fr#s1', {pk:'fr#s1', friends:{}, reqs:{s2:{tag:'Alex-k7q', name:'Alex'}}, sent:{s2:{tag:'Alex-k7q', name:'Alex'}}});
  store.set('fr#s2', {pk:'fr#s2', friends:{}, reqs:{s1:{tag:'Dmex', name:'Dmex'}}, sent:{s1:{tag:'Dmex', name:'Dmex'}}});
  await t.addFriend(ctx1, 'c1', 's1', 'Alex-k7q');
  assert.equal((await t.friendList('s1')).list.length, 1, 'mutual reqs+sent must auto-befriend');

  const src = fs.readFileSync(__dirname+'/index.js','utf8');
  assert(src.includes('attribute_not_exists(invited) OR invited = :s'), 'join must enforce room.invited');
  assert(src.includes("ConditionExpression: 'attribute_exists(pk)'"), 'resume must require existing room');
  console.log('PASS lobby, unique tags, sent request lifecycle, and join/resume guards');
})().catch(e=>{console.error(e);process.exitCode=1;});
