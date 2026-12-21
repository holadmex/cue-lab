'use strict';
// Same-phone recovery and dormant usernames (round 46): node infra/play/recover.test.cjs
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const now = Math.floor(Date.now() / 1000);
const DAY = 24 * 3600;
const store = new Map();
const sent = [];
const closed = [];
const users = new Map();   // lower username -> {Username, UserCreateDate, UserLastModifiedDate}
const deletedUsers = [];
const iso = (secs) => new Date(secs * 1000).toISOString();
let subs = 0;
function addUser(name, createdAgoDays, modifiedAgoDays = createdAgoDays) {
  const sub = 'sub-' + name + '-' + (++subs);
  users.set(name.normalize('NFC').toLowerCase(), { Username: name, UserCreateDate: iso(now - createdAgoDays * DAY), UserLastModifiedDate: iso(now - modifiedAgoDays * DAY), UserAttributes: [{ Name: 'sub', Value: sub }] });
  return sub;
}
let onGet = null;   // a hook run on each AdminGetUser (to make an account appear in between)
const client = { send: async (c) => {
  switch (c.kind) {
    case 'GetCommand': return { Item: store.get(c.input.Key.pk) };
    case 'PutCommand': store.set(c.input.Item.pk, structuredClone(c.input.Item)); return {};
    case 'DeleteCommand': store.delete(c.input.Key.pk); return {};
    case 'UpdateCommand': {   // only the counter the server uses: ADD #n :one SET #t = :ttl
      assert.match(c.input.UpdateExpression, /^ADD #n :one SET #t = :ttl$/);
      const it = store.get(c.input.Key.pk) || { pk: c.input.Key.pk };
      it.n = (it.n || 0) + c.input.ExpressionAttributeValues[':one']; it.ttl = c.input.ExpressionAttributeValues[':ttl'];
      store.set(c.input.Key.pk, it);
      return { Attributes: { n: it.n, ttl: it.ttl } };
    }
    case 'PostToConnectionCommand': sent.push({ conn: c.input.ConnectionId, msg: JSON.parse(c.input.Data) }); return {};
    case 'DeleteConnectionCommand': closed.push(c.input.ConnectionId); return {};
    case 'AdminGetUserCommand': {
      if (onGet) onGet();
      const u = users.get(String(c.input.Username).normalize('NFC').toLowerCase());
      if (!u) { const e = new Error('User does not exist.'); e.name = 'UserNotFoundException'; throw e; }
      return structuredClone(u);
    }
    case 'AdminDeleteUserCommand': deletedUsers.push(c.input.Username); users.delete(String(c.input.Username).normalize('NFC').toLowerCase()); return {};
    default: return {};
  }
} };
const sdk = new Proxy({}, { get(_t, key) {
  if (key === 'DynamoDBDocumentClient') return { from: () => client };
  if (key === 'ApiGatewayManagementApiClient' || key === 'CognitoIdentityProviderClient') return class { constructor() { this.send = client.send; } };
  return class { constructor(input) { this.kind = key; this.input = input; } };
} });
const context = { require: (n) => (n === 'crypto' ? require('node:crypto') : sdk), exports: {}, process: { env: { TABLE: 'test', AWS_REGION: 'eu-west-2', USER_POOL_ID: 'pool', SEEN_SINCE: String(now - 400 * DAY) } }, console: { ...console, log() {} }, Buffer, Date, setTimeout, clearTimeout };
vm.createContext(context);
vm.runInContext(fs.readFileSync(__dirname + '/index.js', 'utf8') + '\nglobalThis.test={authorize,hello};', context);
const handler = context.exports.handler;
let ipNo = 0;
const rc = (conn, extra = {}) => ({ connectionId: conn, routeKey: '$default', apiId: 'a', stage: 's', identity: { sourceIp: '10.0.0.' + (++ipNo % 200) }, ...extra });
const lookup = 'a'.repeat(64), other = 'b'.repeat(64);
const sealed = 'QUJD'.repeat(12);
const last = (conn) => [...sent].reverse().find((x) => x.conn === conn)?.msg;
const ask = async (conn, auth, body) => handler({ requestContext: rc(conn, { authorizer: auth }), body: JSON.stringify(body) });

(async () => {
  const t = context.test;
  // the authorizer: a recovery token opens a link that carries only the lookup hash; anything else needs a real token
  const arn = 'arn:aws:execute-api:eu-west-2:1:x/prod/$connect';
  const ok = await t.authorize({ type: 'REQUEST', methodArn: arn, queryStringParameters: { token: 'r.' + lookup } });
  assert.equal(ok.context.recover, lookup, 'recovery token carries the lookup');
  assert.equal(ok.context.sub, undefined, 'a recovery link has no account');
  for (const bad of ['r.' + lookup.slice(1), 'r.' + 'A'.repeat(64), 'x.' + lookup, 'r.' + lookup + '0'])
    await assert.rejects(t.authorize({ type: 'REQUEST', methodArn: arn, queryStringParameters: { token: bad } }), /Unauthorized/, 'bad recovery token refused: ' + bad);

  // a signed-in phone leaves its locked account; a malformed one is refused
  const me = { sub: 's1', tag: 'dmex', name: 'dmex' };
  await ask('c1', me, { a: 'device', lookup, sealed });
  assert.deepEqual(JSON.parse(JSON.stringify(store.get('d#' + lookup))).sealed, sealed, 'device row stored');
  assert.equal(store.get('d#' + lookup).sub, 's1');
  assert.equal(last('c1').t, 'device');
  await ask('c1', me, { a: 'device', lookup: 'xyz', sealed });
  assert.equal(last('c1').t, 'device'); assert.equal(last('c1').ok, false, 'bad lookup refused quietly (no error toast)');
  await ask('c1', me, { a: 'device', lookup: other, sealed: 'not base64!' });
  assert.equal(store.get('d#' + other), undefined, 'bad sealed refused');

  // one phone row per account: the account on a new phone (or a new ID) replaces the old row
  const third = 'c'.repeat(64);
  await ask('c1', me, { a: 'device', lookup: third, sealed });
  assert.equal(store.get('d#' + lookup), undefined, 'the old phone row goes');
  assert.equal(store.get('dv#s1').lookup, third);
  await ask('c1', me, { a: 'device', lookup, sealed });
  assert.equal(store.get('d#' + third), undefined); assert.equal(store.get('dv#s1').lookup, lookup);
  // an old row that now belongs to another account is left alone (F6)
  store.set('dv#s1', { pk: 'dv#s1', lookup: third }); store.set('d#' + third, { pk: 'd#' + third, sub: 'other-sub', sealed });
  await ask('c1', me, { a: 'device', lookup, sealed });
  assert.equal(store.get('d#' + third)?.sub, 'other-sub', "another account's phone row is not deleted");
  store.delete('d#' + third);
  // "Delete online account" drops the phone row (F8)
  await ask('c1', me, { a: 'forget' });
  assert.equal(last('c1').t, 'forgot');
  assert.equal(store.get('d#' + lookup), undefined, 'forget removes the phone row'); assert.equal(store.get('dv#s1'), undefined);
  await ask('c1', me, { a: 'device', lookup, sealed });

  // after a reinstall the same phone gets it back; another phone gets nothing
  await ask('r1', { recover: lookup }, { a: 'recover' });
  assert.equal(last('r1').t, 'recovered'); assert.equal(last('r1').sealed, sealed, 'same phone recovers');
  await ask('r2', { recover: other }, { a: 'recover' });
  assert.equal(last('r2').t, 'recovered'); assert.equal(last('r2').sealed, undefined, 'another phone gets nothing');
  // a recovery link can do nothing else, and is closed after a few asks
  await ask('r3', { recover: other }, { a: 'hello', on: 'menu' });
  assert.equal(last('r3').e, 'bad_message', 'recovery link cannot say hello');
  await ask('r3', { recover: other }, { a: 'addFriend', tag: 'dmex' });
  assert.equal(store.get('fr#undefined'), undefined);
  await ask('r3', { recover: other }, { a: 'recover' });
  await ask('r3', { recover: other }, { a: 'recover' });
  await ask('r3', { recover: other }, { a: 'recover' });
  assert(closed.includes('r3'), 'recovery link closed after 4 asks');

  // hello keeps when a name was last online
  store.clear(); sent.length = 0;
  await t.hello({ apiId: 'a', stage: 's' }, 'c1', 's1', 'dmex', 'dmex', 'menu');
  assert(Math.abs(store.get('u#dmex').seen - now) <= 2, 'hello stores seen');

  // freeing a name: only when it has been unused for 90 days
  const free = async (conn, name) => { await ask(conn, { recover: other }, { a: 'free', name }); return last(conn)?.ok; };
  const s1 = addUser('dmex', 400, 400);          // old account, but online today
  store.set('u#dmex', { pk: 'u#dmex', sub: s1, tag: 'dmex', name: 'dmex', seen: now });
  assert.equal(await free('f1', 'Dmex'), false, 'a name used today stays taken');
  assert.deepEqual(deletedUsers, []);

  const s9 = addUser('sleepy', 200, 200);
  store.set('u#sleepy', { pk: 'u#sleepy', sub: s9, tag: 'sleepy', name: 'sleepy', seen: now - 91 * DAY });
  store.set('dv#' + s9, { pk: 'dv#' + s9, lookup: third }); store.set('d#' + third, { pk: 'd#' + third, sub: s9, sealed });
  assert.equal(await free('f2', 'SLEEPY'), true, 'unused 91 days: freed (any case)');
  assert.deepEqual(deletedUsers, ['sleepy'], 'the dormant account is deleted');
  assert.equal(store.get('u#sleepy'), undefined, 'its tag row goes');
  assert.equal(store.get('d#' + third), undefined, 'its phone row goes (that phone cannot keep trying the new owner)');
  assert.equal(store.get('dv#' + s9), undefined);

  const s8 = addUser('napper', 200, 200);
  store.set('u#napper', { pk: 'u#napper', sub: s8, tag: 'napper', name: 'napper', seen: now - 89 * DAY });
  assert.equal(await free('f3', 'napper'), false, 'unused 89 days: stays taken');

  const s7 = addUser('renamed', 300, 10);         // renamed 10 days ago
  store.set('u#renamed', { pk: 'u#renamed', sub: s7, tag: 'renamed', name: 'renamed', seen: now - 200 * DAY });
  assert.equal(await free('f4', 'renamed'), false, 'a rename in the last 90 days counts as use');

  addUser('neverseen', 120, 120);                 // made 120 days ago, never online
  assert.equal(await free('f6', 'neverseen'), true, 'an account never online for 120 days is freed');

  addUser('fresh', 5, 5);
  assert.equal(await free('f7', 'fresh'), false, 'a new account is not freed');

  assert.equal(await free('f8', 'nobody'), true, 'a name with no account is free');

  // a row that belongs to another account (another sub) is not taken as this account's use, nor deleted
  const s6 = addUser('Σοφία', 300, 300);
  store.set('u#σοφία', { pk: 'u#σοφία', sub: 'someone-else', tag: 'Σοφία', name: 'x', seen: now });
  assert.equal(await free('f10', 'Σοφία'), true, "only the account's own row counts");
  assert.equal(store.get('u#σοφία')?.sub, 'someone-else', "another account's row is left alone");

  // the account changed between the check and the delete (made again in between): nothing is deleted
  addUser('racer', 300, 300);
  let calls = 0;
  onGet = () => { if (++calls === 2) addUser('racer', 0, 0); };
  const before = deletedUsers.length;
  assert.equal(await free('f11', 'racer'), false, 'an account made in between is not deleted');
  assert.equal(deletedUsers.length, before);
  onGet = null;

  for (const bad of ['Player', 'you', 'a', 'x"y', 'name with space'])
    assert.equal(await free('f9' + bad, bad), false, 'refused: ' + bad);
  assert.deepEqual([...deletedUsers].sort(), ['neverseen', 'sleepy', 'Σοφία'].sort(), 'only the dormant accounts were deleted');

  // nothing is freed in the first 90 days after this shipped (SEEN_SINCE), however old the account
  {
    const ctx2 = { require: context.require, exports: {}, process: { env: { ...context.process.env, SEEN_SINCE: String(now - 10 * DAY) } }, console: context.console, Buffer, Date, setTimeout, clearTimeout };
    vm.createContext(ctx2);
    vm.runInContext(fs.readFileSync(__dirname + '/index.js', 'utf8'), ctx2);
    addUser('ancient', 900, 900);
    await ctx2.exports.handler({ requestContext: rc('f12', { authorizer: { recover: other } }), body: JSON.stringify({ a: 'free', name: 'ancient' }) });
    assert.equal(last('f12').ok, false, 'an old account is not freed until 90 days after this shipped');
  }

  // one address gets RECOVER_PER_HOUR asks an hour, across connections
  {
    const ip = { sourceIp: '192.0.2.7' };
    let refused = 0;
    for (let i = 0; i < 25; i++) {
      const c = 'ip' + i;
      await handler({ requestContext: { ...rc(c, { authorizer: { recover: other } }), identity: ip }, body: JSON.stringify({ a: 'recover' }) });
      if (closed.includes(c)) refused++;
    }
    assert.equal(refused, 0, 'a shared address is not refused at 25 asks an hour');
    for (let i = 25; i < 125; i++) {
      const c = 'ip' + i;
      await handler({ requestContext: { ...rc(c, { authorizer: { recover: other } }), identity: ip }, body: JSON.stringify({ a: 'recover' }) });
      if (closed.includes(c)) refused++;
    }
    assert.equal(refused, 5, 'the 121st ask in an hour from one address is refused (got ' + refused + ')');
    // 'free' has its own, tighter count
    const ip2 = { sourceIp: '192.0.2.8' };
    let freesRefused = 0;
    for (let i = 0; i < 12; i++) {
      const c = 'fr' + i;
      await handler({ requestContext: { ...rc(c, { authorizer: { recover: other } }), identity: ip2 }, body: JSON.stringify({ a: 'free', name: 'nobody' }) });
      if (closed.includes(c)) freesRefused++;
    }
    assert.equal(freesRefused, 2, "the 11th 'free' in an hour from one address is refused (got " + freesRefused + ')');
  }
  // a username Cognito keeps in another Unicode form still finds the row hello wrote (F10)
  {
    const zs = addUser('Zoe\u0301', 400, 400);
    store.set('u#zo\u00e9', { pk: 'u#zo\u00e9', sub: zs, tag: 'Zo\u00e9', name: 'Zoé', seen: now });
    assert.equal(await free('f13', 'Zo\u00e9'), false, 'an active name in another Unicode form stays taken');
  }

  // the daily sweep removes the device rows of deleted accounts
  const src = fs.readFileSync(__dirname + '/index.js', 'utf8');
  assert(src.includes("(kind === 'u' || kind === 'd') && gone(it.sub)"), 'sweep removes d# rows of deleted accounts');
  assert(src.includes("kind === 'dv' && gone(rest)") && src.includes("':d': 'd' }"), 'sweep removes dv# rows of deleted accounts');
  console.log('PASS recovery token, device rows, same-phone recovery, recovery link limits, dormant names (90 days)');
})().catch((e) => { console.error(e); process.exitCode = 1; });
