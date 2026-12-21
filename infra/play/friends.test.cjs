'use strict';
// Friend requests can be taken back (user 2026-12-21): node infra/play/friends.test.cjs
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const now = Math.floor(Date.now() / 1000);
const store = new Map();
const sent = [];
let afterGet = null;
let liveSubs = [];   // accounts Cognito still lists (the daily sweep)   // runs after a read: another phone's action landing in between
// The friend-row updates the server makes: SET a = if_not_exists(a, :e), SET a.#s = :v, REMOVE a.#s
function update(input) {
  const it = store.get(input.Key.pk) || { pk: input.Key.pk };
  const names = input.ExpressionAttributeNames || {}, vals = input.ExpressionAttributeValues || {};
  const cond = /^attribute_exists\((\w+)\.(#\w+)\)$/.exec(input.ConditionExpression || '');
  if (input.ConditionExpression) assert.ok(cond, 'unknown condition ' + input.ConditionExpression);
  if (cond && !(it[cond[1]] && names[cond[2]] in it[cond[1]])) throw Object.assign(new Error('condition'), { name: 'ConditionalCheckFailedException' });
  const m = /^(?:SET (.*?))?\s*(?:REMOVE (.*))?$/.exec(input.UpdateExpression.trim());
  assert.ok(m, 'unknown update ' + input.UpdateExpression);
  const set = m[1] || '', rem = m[2] || '';
  for (const x of set.matchAll(/(\w+)(?:\.(#\w+))? = (?:if_not_exists\(\w+, (:\w+)\)|(:\w+))/g)) {
    const [, attr, key, dflt, val] = x;
    if (key) {
      if (!it[attr] || typeof it[attr] !== 'object') throw Object.assign(new Error('invalid path'), { name: 'ValidationException' });
      it[attr][names[key]] = structuredClone(vals[val]);
    } else if (dflt) { if (it[attr] === undefined) it[attr] = structuredClone(vals[dflt]); } else it[attr] = structuredClone(vals[val]);
  }
  for (const x of rem.matchAll(/(#?\w+)\.(#\w+)/g)) {
    const attr = x[1].startsWith('#') ? names[x[1]] : x[1], key = x[2];
    if (!it[attr]) throw Object.assign(new Error('invalid path'), { name: 'ValidationException' });
    delete it[attr][names[key]];
  }
  store.set(input.Key.pk, it);
  return {};
}
const client = { send: async (c) => {
  switch (c.kind) {
    case 'GetCommand': { const r = { Item: structuredClone(store.get(c.input.Key.pk)) }; if (afterGet) afterGet(c.input.Key.pk); return r; }
    case 'PutCommand': store.set(c.input.Item.pk, structuredClone(c.input.Item)); return {};
    case 'DeleteCommand': store.delete(c.input.Key.pk); return {};
    case 'UpdateCommand': return update(c.input);
    case 'ListUsersCommand': return { Users: liveSubs.map((v) => ({ Attributes: [{ Name: 'sub', Value: v }] })) };
    case 'ScanCommand': return { Items: [...store.values()].filter((it) => /^(u#|fr#|p|n#|d)/.test(it.pk)).map((it) => structuredClone(it)) };
    case 'PostToConnectionCommand': sent.push({ conn: c.input.ConnectionId, msg: JSON.parse(c.input.Data) }); return {};
    default: return {};
  }
} };
const sdk = new Proxy({}, { get(_t, key) {
  if (key === 'DynamoDBDocumentClient') return { from: () => client };
  if (key === 'ApiGatewayManagementApiClient' || key === 'CognitoIdentityProviderClient') return class { constructor() { this.send = client.send; } };
  return class { constructor(input) { this.kind = key; this.input = input; } };
} });
const context = { require: (n) => (n === 'crypto' ? require('node:crypto') : sdk), exports: {}, process: { env: { TABLE: 'test', AWS_REGION: 'eu-west-2', USER_POOL_ID: 'pool' } }, console: { ...console, log() {} }, Buffer, Date, setTimeout, clearTimeout };
vm.createContext(context);
vm.runInContext(fs.readFileSync(__dirname + '/index.js', 'utf8'), context);
const handler = context.exports.handler;
const players = { alice: { sub: 'sub-a', conn: 'conn-a' }, bob: { sub: 'sub-b', conn: 'conn-b' }, carol: { sub: 'sub-c', conn: 'conn-c' },
  dave: { sub: 'sub-d', conn: 'conn-d' }, erin: { sub: 'sub-e', conn: 'conn-e' }, frank: { sub: 'sub-f', conn: 'conn-f' } };
for (const [tag, p] of Object.entries(players)) {
  store.set('u#' + tag, { pk: 'u#' + tag, sub: p.sub, tag, name: tag });
  store.set('p#' + p.sub, { pk: 'p#' + p.sub, conn: p.conn, on: 'menu', ttl: now + 600 });
}
const say = (who, body) => handler({ requestContext: { connectionId: players[who].conn, routeKey: '$default', apiId: 'a', stage: 's', authorizer: { sub: players[who].sub, tag: who, name: who } }, body: JSON.stringify(body) });
const last = (who, t) => [...sent].reverse().find((x) => x.conn === players[who].conn && x.msg.t === t)?.msg;
const tags = (l) => (l || []).map((e) => e.tag).sort();
let fails = 0;
const fresh = () => vm.runInContext('friendRates.clear()', context);   // each part starts within the minute's limit
const check = (ok, what) => { console.log((ok ? 'PASS ' : 'FAIL ') + what); if (!ok) fails++; };

(async () => {
  await say('alice', { a: 'addFriend', tag: 'bob' });
  check(last('bob', 'friendReq')?.tag === 'alice', 'bob is told alice asked');
  await say('alice', { a: 'friends' });
  check(tags(last('alice', 'friends').sent).join() === 'bob', 'alice sees her request to bob');

  sent.length = 0;
  await say('alice', { a: 'cancelFriend', tag: 'bob' });
  check(tags(last('alice', 'friends')?.sent).length === 0, 'alice cancels: it is gone from her sent list');
  check(last('bob', 'friends') && tags(last('bob', 'friends').reqs).length === 0, 'bob is sent his list without the request (it disappears on his phone)');
  check(Object.keys(store.get('fr#sub-b').reqs).length === 0 && Object.keys(store.get('fr#sub-a').sent).length === 0, 'both rows are cleared');
  check(last('bob', 'friendCancel')?.tag === 'alice', 'bob\'s phone is told alice took it back (his request banner goes)');

  sent.length = 0;
  await say('bob', { a: 'answerFriend', tag: 'alice', yes: true });
  check(Object.keys(store.get('fr#sub-b').friends || {}).length === 0, 'bob accepting the cancelled request does not make them friends');

  // asked again after cancelling: works as new
  sent.length = 0;
  await say('alice', { a: 'addFriend', tag: 'bob' });
  check(store.get('fr#sub-b').reqs['sub-a']?.tag === 'alice', 'alice can ask again');
  check(!last('bob', 'friendReq'), 'asked again just after cancelling: no new banner on bob\'s phone');
  store.get('fr#sub-a').cx['sub-b'] -= 11 * 60;
  await say('bob', { a: 'answerFriend', tag: 'alice', yes: false });
  sent.length = 0;
  await say('alice', { a: 'addFriend', tag: 'bob' });
  check(last('bob', 'friendReq')?.tag === 'alice', 'ten minutes after a cancel, a new request shows a banner again');

  // Cancel lands between bob's read of his requests and his accept: no friendship
  fresh();
  await say('bob', { a: 'answerFriend', tag: 'alice', yes: false });
  await say('alice', { a: 'addFriend', tag: 'bob' });
  afterGet = (pk) => { if (pk === 'fr#sub-b') { afterGet = null; delete store.get('fr#sub-b').reqs['sub-a']; delete store.get('fr#sub-a').sent['sub-b']; } };
  sent.length = 0;
  await say('bob', { a: 'answerFriend', tag: 'alice', yes: true });
  check(!store.get('fr#sub-b').friends['sub-a'] && !store.get('fr#sub-a').friends['sub-b'], 'a Cancel landing just before bob\'s accept is written: no friendship');
  check(!!last('bob', 'friends'), 'bob is sent his list instead');
  await say('alice', { a: 'addFriend', tag: 'bob' });

  // tapping Cancel just after bob accepted does not unfriend them
  await say('bob', { a: 'answerFriend', tag: 'alice', yes: true });
  check(!!store.get('fr#sub-a').friends['sub-b'], 'bob accepted: friends');
  await say('alice', { a: 'cancelFriend', tag: 'bob' });
  check(!!store.get('fr#sub-a').friends['sub-b'] && !!store.get('fr#sub-b').friends['sub-a'], 'a late Cancel leaves the friendship alone');

  // cancelling a request that was never sent, or to nobody, changes nothing and still answers
  sent.length = 0;
  await say('alice', { a: 'cancelFriend', tag: 'carol' });
  check(!!last('alice', 'friends') && !last('carol', 'friends'), 'cancelling a request never sent: alice gets her list, carol is not bothered');
  await say('alice', { a: 'cancelFriend', tag: 'nobody' });
  check(!!last('alice', 'friends'), 'an unknown name: no error, just the list');
  await say('carol', { a: 'addFriend', tag: 'alice' });
  await say('alice', { a: 'cancelFriend', tag: 'carol' });
  check(store.get('fr#sub-a').reqs['sub-c']?.tag === 'carol', 'cancel only takes back requests you sent, not ones sent to you');

  // the other player's name was freed (dormant) after the request: Cancel still takes it back
  fresh();
  store.get('fr#sub-a').cx['sub-old'] = now - 3600;
  await say('alice', { a: 'addFriend', tag: 'erin' });
  store.delete('u#erin');
  await say('alice', { a: 'cancelFriend', tag: 'erin' });
  check(!store.get('fr#sub-e').reqs['sub-a'] && !store.get('fr#sub-a').sent['sub-e'], 'a request to a player whose name was freed can still be cancelled');
  check(!('sub-old' in store.get('fr#sub-a').cx) && 'sub-e' in store.get('fr#sub-a').cx, 'cancel times older than ten minutes are dropped, the new one kept');

  // add -> cancel -> add in a loop: at most ten a minute, and one banner
  fresh();
  sent.length = 0;
  for (let i = 0; i < 8; i++) { await say('dave', { a: 'addFriend', tag: 'frank' }); await say('dave', { a: 'cancelFriend', tag: 'frank' }); }
  check(sent.filter((x) => x.conn === 'conn-f' && x.msg.t === 'friendReq').length === 1, 'frank sees one request banner, not one per loop');
  check(sent.filter((x) => x.conn === 'conn-d' && x.msg.t === 'error' && x.msg.e === 'busy').length === 6, 'dave is told to slow down after ten in a minute');

  // the daily sweep: a deleted account's cancel time goes from other players' rows too (it holds its account ID)
  store.get('fr#sub-a').cx['sub-gone'] = now;
  liveSubs = Object.values(players).map((p) => p.sub);
  await handler({ sweep: 'deleted-accounts' });
  check(!('sub-gone' in store.get('fr#sub-a').cx) && 'sub-e' in store.get('fr#sub-a').cx, 'the daily sweep removes a deleted account\'s cancel time, keeps the others');

  console.log(fails ? `FRIENDS FAILED ${fails}` : 'FRIENDS PASS');
  process.exit(fails ? 1 : 0);
})();
