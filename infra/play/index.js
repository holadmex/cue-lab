// Cue Lab online play: WebSocket relay between exactly two players.
//
// Security model
// - Rooms are joined only with a random 8-character code (crypto RNG, 32-symbol
//   alphabet, ~1.1e12 combinations) that expires after 2 hours.
// - A room accepts one guest; after that it is closed to everyone else.
// - Seats belong to Cognito accounts (token "sub"). If a phone's connection
//   drops (app in the background, network change) the room stays; only the
//   same account can take its seat back ("resume"). Moves sent while the other
//   player is away are held (max 20) and delivered when they return.
// - Every message is size-limited and schema-checked; anything else is rejected.
// - A connection that guesses wrong codes repeatedly is disconnected.
// - Moves are relayed only to the other player in the same room.
// - No names, codes or message bodies are logged.
// - Only signed-in players connect: the Cognito ID token is verified here
//   (RS256 signature, issuer, audience, expiry) before the connection opens,
//   and the player's name comes from the verified token, never from the client.
// - The function's IAM role can only touch its own table and connections, plus read the
//   account list (no secrets) for the daily clean-up of deleted accounts.
'use strict';
const crypto = require('crypto');
const { DynamoDBClient } = require('@aws-sdk/client-dynamodb');
const { DynamoDBDocumentClient, GetCommand, PutCommand, UpdateCommand, DeleteCommand, ScanCommand } = require('@aws-sdk/lib-dynamodb');
const { CognitoIdentityProviderClient, ListUsersCommand, AdminGetUserCommand, AdminDeleteUserCommand } = require('@aws-sdk/client-cognito-identity-provider');
const { ApiGatewayManagementApiClient, PostToConnectionCommand, DeleteConnectionCommand } = require('@aws-sdk/client-apigatewaymanagementapi');

const db = DynamoDBDocumentClient.from(new DynamoDBClient({}));
const TABLE = process.env.TABLE;
const ROOM_SECONDS = 2 * 60 * 60;
const JOIN_SECONDS = 10 * 60;     // a code can be used to join for 10 minutes
const MAX_MESSAGE = 4096;          // bytes per incoming frame
const MAX_MOVE = 3000;             // bytes of game data relayed per move
const MAX_BAD_JOINS = 8;           // wrong codes before the connection is closed
const ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; // no 0/O/1/I
const CODE = /^[A-HJ-NP-Z2-9]{8}$/;
const GAMES = new Set(['eight', 'uk', 'nine', 'snooker']);
const ALLOWED_ORIGINS = new Set(['https://appassets.androidplatform.net', 'https://cuelab.holadmex.online', 'capacitor://localhost']);
const JWKS_COOLDOWN = 60 * 1000;   // min gap between JWKS refetches on unknown kid
const MOVE_RATE_MAX = 35;          // max move frames per second per connection (in-memory burst guard)
const moveRates = new Map();       // connectionId -> { sec, count }

const now = () => Math.floor(Date.now() / 1000);
const newCode = () => { let s = ''; for (const b of crypto.randomBytes(8)) s += ALPHABET[b & 31]; return s; };
const cleanName = (n) => String(n ?? '').replace(/[^\p{L}\p{N} ._-]/gu, '').trim().slice(0, 16) || 'Player';
// Friend tag / unique username: clean unique names ("Dmex") and legacy accounts ("Name-k7q").
const TAG = /^[\p{L}\p{N}][\p{L}\p{N}_.-]{1,15}(?:-[a-zA-Z2-9]{3})?$/u;
const cleanTag = (t) => { const v = String(t ?? '').trim().normalize('NFC'); return TAG.test(v) ? v : ''; };
const tagKey = (t) => 'u#' + t.toLowerCase();
// Same-phone recovery and dormant names (round 46).
const RECOVER_TOKEN = /^r\.[0-9a-f]{64}$/;
const LOOKUP = /^[0-9a-f]{64}$/;
const SEALED = /^[A-Za-z0-9+/]{32,600}={0,2}$/;      // the phone's account, locked with a key only that phone has
const DORMANT_DAYS = 90;                           // a username unused this long is freed when someone asks for it
// No account is freed for DORMANT_DAYS after this shipped, whatever its age (first review O10).
const SEEN_SINCE = +(process.env.SEEN_SINCE || Date.UTC(2026, 11, 21) / 1000);
const USERNAME = /^[\p{L}\p{N}][\p{L}\p{N}._-]{1,15}$/u;   // a username as the app makes it (old "name-abc" ones match too)
const RECOVER_PER_HOUR = 120;                      // recovery-link messages one address may send in an hour (shared carrier
                                                   // addresses carry many players: second review F3)
const FREE_PER_HOUR = 10;                          // of them 'free' (two Cognito admin calls each, and it deletes)
const recoverAsks = new Map();                     // connectionId -> asks (a recovery link gets a few, then is closed)

// ---- Cognito ID token verification (no external libraries) ----
const ISSUER = `https://cognito-idp.${process.env.AWS_REGION}.amazonaws.com/${process.env.USER_POOL_ID}`;
let jwks = null, jwksAt = 0;
async function keyFor(kid) {
  const stale = !jwks || Date.now() - jwksAt > 3600e3;
  const missing = jwks && !jwks[kid] && Date.now() - jwksAt > JWKS_COOLDOWN;
  if (stale || missing) {
    const res = await fetch(`${ISSUER}/.well-known/jwks.json`, { signal: AbortSignal.timeout(3000) });
    if (!res.ok) throw new Error('JWKS fetch failed');
    const { keys } = await res.json();
    if (!Array.isArray(keys)) throw new Error('Invalid JWKS');
    jwks = Object.fromEntries(keys.map((k) => [k.kid, crypto.createPublicKey({ key: k, format: 'jwk' })]));
    jwksAt = Date.now();
  }
  return jwks?.[kid];
}
const b64json = (part) => JSON.parse(Buffer.from(part, 'base64url').toString('utf8'));
async function verifyIdToken(token) {
  if (typeof token !== 'string' || token.length > 4096) return null;
  const parts = token.split('.');
  if (parts.length !== 3) return null;
  let header, claims;
  try { header = b64json(parts[0]); claims = b64json(parts[1]); } catch { return null; }
  if (header.alg !== 'RS256' || typeof header.kid !== 'string' || header.kid.length > 128) return null;
  const key = await keyFor(header.kid);
  if (!key) return null;
  const ok = crypto.verify('RSA-SHA256', Buffer.from(parts[0] + '.' + parts[1]), key, Buffer.from(parts[2], 'base64url'));
  if (!ok) return null;
  if (claims.iss !== ISSUER || claims.aud !== process.env.APP_CLIENT_ID || claims.token_use !== 'id') return null;
  if (typeof claims.sub !== 'string' || !claims.sub || claims.sub.length > 128) return null;
  if (typeof claims.exp !== 'number' || claims.exp <= now()) return null;
  return claims;
}
// WebSocket REQUEST authorizer: allow the connection only with a valid token.
async function authorize(event) {
  // A phone with no account yet (a reinstall, or a name that is taken) may open a recovery link: its token is
  // "r." + a 64-hex hash only Cue Lab on that phone can make. It can ask only for that phone's account
  // ('recover') or to free a username unused for DORMANT_DAYS ('free'); everything else is refused.
  const rt = String(event.queryStringParameters?.token ?? '');
  if (RECOVER_TOKEN.test(rt)) return { principalId: 'recover', policyDocument: { Version: '2012-10-17', Statement: [{ Action: 'execute-api:Invoke', Effect: 'Allow', Resource: event.methodArn }] }, context: { recover: rt.slice(2) } };
  const claims = await verifyIdToken(event.queryStringParameters?.token).catch(() => null);
  if (!claims) throw new Error('Unauthorized');
  return { principalId: claims.sub, policyDocument: { Version: '2012-10-17', Statement: [{ Action: 'execute-api:Invoke', Effect: 'Allow', Resource: event.methodArn }] }, context: { name: cleanName(claims.name), sub: claims.sub, tag: cleanTag(claims['cognito:username']) } };
}

let api;
function management(ctx) {
  if (!api) api = new ApiGatewayManagementApiClient({ endpoint: `https://${ctx.apiId}.execute-api.${process.env.AWS_REGION}.amazonaws.com/${ctx.stage}` });
  return api;
}
async function send(ctx, id, msg) {
  try { await management(ctx).send(new PostToConnectionCommand({ ConnectionId: id, Data: JSON.stringify(msg) })); return true; }
  catch { return false; } // peer already gone
}
const get = async (pk) => (await db.send(new GetCommand({ TableName: TABLE, Key: { pk } }))).Item;
const del = (pk) => db.send(new DeleteCommand({ TableName: TABLE, Key: { pk } }));

const MAX_HELD = 20;

// Connection dropped without "leave": free the seat but keep the room.
async function drop(ctx, me) {
  const link = await get('c#' + me);
  if (!link) return;
  await del('c#' + me);
  const seat = link.role === 'host' ? 'host' : 'guest';
  const room = await db.send(new UpdateCommand({
    TableName: TABLE, Key: { pk: 'r#' + link.room },
    UpdateExpression: `REMOVE ${seat}`, ConditionExpression: `attribute_exists(pk) AND ${seat} = :me`,
    ExpressionAttributeValues: { ':me': me }, ReturnValues: 'ALL_NEW',
  })).then((r) => r.Attributes, () => null);
  const peer = room && (seat === 'host' ? room.guest : room.host);
  if (peer) await send(ctx, peer, { t: 'away' });
}

async function leave(ctx, me) {
  const link = await get('c#' + me);
  if (!link) return;
  await del('c#' + me);
  const room = await get('r#' + link.room);
  if (!room) return;
  const peer = link.role === 'host' ? room.guest : room.host;
  await del('r#' + link.room);
  if (peer) { await del('c#' + peer); await send(ctx, peer, { t: 'left' }); }
}

// Move payloads: the shot (aim, power, spin, cue-ball placement) and the
// result the shooter's phone computed. Only known keys with bounded numbers pass.
function validMove(d) {
  if (!d || typeof d !== 'object' || Array.isArray(d)) return false;
  if (JSON.stringify(d).length > MAX_MOVE) return false;
  const allowed = new Set(['n', 'angle', 'power', 'top', 'side', 'cue', 'end', 'kind', 'call', 'm']);
  for (const k of Object.keys(d)) if (!allowed.has(k)) return false;
  const num = (v, lo, hi) => typeof v === 'number' && Number.isFinite(v) && v >= lo && v <= hi;
  if (!num(d.n, 0, 1e6) || !Number.isInteger(d.n)) return false;
  if (!['shot', 'aim', 'state', 'net', 'choice', 'resign'].includes(d.kind)) return false;
  if (d.angle !== undefined && !num(d.angle, -720, 720)) return false;
  if (d.power !== undefined && !num(d.power, 0, 100)) return false;
  if (d.top !== undefined && !num(d.top, -2, 2)) return false;
  if (d.side !== undefined && !num(d.side, -2, 2)) return false;
  const point = (p) => p && typeof p === 'object' && !Array.isArray(p) && num(p.x, -50, 450) && num(p.y, -50, 250);
  if (d.cue !== undefined && !point(d.cue)) return false;
  if (d.end !== undefined) {
    if (!Array.isArray(d.end) || d.end.length > 23) return false;
    const seen = new Set();
    for (const b of d.end) {
      if (!point(b) || !Number.isInteger(b.id) || b.id < 0 || b.id > 22 || typeof b.active !== 'boolean' || seen.has(b.id)) return false;
      for (const k of Object.keys(b)) if (k !== 'id' && k !== 'x' && k !== 'y' && k !== 'active') return false;
      seen.add(b.id);
    }
  }
  // Rules state (the client checks every key/value again before using it).
  if (d.m !== undefined) {
    if (d.kind !== 'state' || !d.m || typeof d.m !== 'object' || Array.isArray(d.m) || Object.keys(d.m).length > 40) return false;
    const ok = (v) => v === null || typeof v === 'boolean' || (typeof v === 'number' && Number.isFinite(v) && Math.abs(v) < 1e6) || (typeof v === 'string' && v.length <= 24 && /^[a-z0-9_-]*$/i.test(v));
    for (const [mk, v] of Object.entries(d.m)) {
      if (!/^[a-zA-Z]{1,24}$/.test(mk)) return false;
      if (ok(v)) continue;
      if (Array.isArray(v) ? v.length <= 23 && v.every(ok) : v && typeof v === 'object' && Object.keys(v).length <= 4 && Object.entries(v).every(([kk, vv]) => /^[a-z]{1,12}$/i.test(kk) && ok(vv))) continue;
      return false;
    }
  }
  if (d.call !== undefined && !(typeof d.call === 'string' && d.call.length <= 24 && /^[a-z0-9:_-]*$/i.test(d.call))) return false;
  return true;
}

// ---------------------------------------------------------------------------
// Friends + presence. Items (same table):
//   u#<tag lower>  -> { sub, tag, name }               who owns a friend tag
//   p#<sub>        -> { conn, on, ttl }                online now ('menu' = free, 'game' = busy)
//   pc#<conn>      -> { sub, ttl }                     connection -> account (to clear presence)
//   fr#<sub>       -> { friends: {sub: {tag,name}}, reqs: {sub: {tag,name}}, sent: {sub: {tag,name}} }
//   n#<name lower> -> { users: {sub: {tag,name,at}} }  players by username, for "find a friend" (names are not unique)
// Presence and friend lists are only ever sent to accepted friends.
const MAX_FRIENDS = 100, MAX_REQS = 30, MAX_SENT = 30, PRESENCE_SECONDS = 6 * 60, INVITE_SECONDS = 45;
const ON = new Set(['menu', 'game']);
const friendsOf = async (sub) => {
  const f = (await get('fr#' + sub)) || {};
  return { friends: f.friends || {}, reqs: f.reqs || {}, sent: f.sent || {}, cx: f.cx || {} };
};
const isOnline = (p) => !!p && p.ttl > now() && !!p.conn;
async function hello(ctx, me, sub, tag, name, on) {
  if (!tag) { await send(ctx, me, { t: 'error', e: 'no_tag' }); return; }
  const st = ON.has(on) ? on : 'menu';
  const was = await get(tagKey(tag));
  await db.send(new PutCommand({ TableName: TABLE, Item: { pk: tagKey(tag), sub, tag, name, seen: now() } }));
  await indexName(sub, tag, name, was?.name).catch(() => {});
  await db.send(new PutCommand({ TableName: TABLE, Item: { pk: 'p#' + sub, conn: me, on: st, tag, name, ttl: now() + PRESENCE_SECONDS } }));
  await db.send(new PutCommand({ TableName: TABLE, Item: { pk: 'pc#' + me, sub, ttl: now() + 24 * 3600 } }));
  // Keep our name fresh on our friends' lists (it can be changed in the profile).
  const mine = await friendsOf(sub);
  await send(ctx, me, { t: 'me', tag, name });
  await send(ctx, me, await friendList(sub, mine));
  await tellFriends(ctx, sub, mine, { t: 'presence', tag, name, on: st });
}
async function touch(me, sub) {
  await db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: 'p#' + sub }, UpdateExpression: 'SET #t = :t', ConditionExpression: 'conn = :me', ExpressionAttributeNames: { '#t': 'ttl' }, ExpressionAttributeValues: { ':t': now() + PRESENCE_SECONDS, ':me': me } })).catch(() => {});
}
async function setStatus(ctx, me, sub, on) {
  if (!ON.has(on)) return;
  const ok = await db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: 'p#' + sub }, UpdateExpression: 'SET #o = :o, #t = :t', ConditionExpression: 'conn = :me', ExpressionAttributeNames: { '#o': 'on', '#t': 'ttl' }, ExpressionAttributeValues: { ':o': on, ':t': now() + PRESENCE_SECONDS, ':me': me } })).then(() => true, () => false);
  if (!ok) return;
  const tag = String(ctx.authorizer?.tag || '');
  await tellFriends(ctx, sub, null, { t: 'presence', tag, name: cleanName(ctx.authorizer?.name), on });
}
async function offline(ctx, me) {
  const pc = await get('pc#' + me);
  if (!pc) return;
  await del('pc#' + me);
  const old = await db.send(new DeleteCommand({ TableName: TABLE, Key: { pk: 'p#' + pc.sub }, ConditionExpression: 'conn = :me', ExpressionAttributeValues: { ':me': me }, ReturnValues: 'ALL_OLD' })).then((r) => r.Attributes, () => null);
  if (!old) return; // a newer connection of the same account is still online
  if (old.tag) await tellFriends(ctx, pc.sub, null, { t: 'presence', tag: old.tag, name: old.name, on: null });
}
async function tellFriends(ctx, sub, mine, msg) {
  const f = mine || await friendsOf(sub);
  await Promise.all(Object.keys(f.friends || {}).map(async (fs) => { const p = await get('p#' + fs); if (isOnline(p)) await send(ctx, p.conn, msg); }));
}
// Public lobby: authenticated, recently active app sessions only. Never expose
// Cognito IDs, emails, tokens or the account directory. Cache and bound scan work.
let lobbyCache = { until: 0, rows: [] };
async function activePlayers(sub) {
  if (lobbyCache.until <= now()) {
    const rows = []; let start;
    for (let page = 0; page < 2; page++) {
      const r = await db.send(new ScanCommand({ TableName: TABLE, Limit: 500,
        ExclusiveStartKey: start,
        FilterExpression: 'begins_with(pk, :p) AND #t > :recent',
        ProjectionExpression: 'pk, tag, #n, #o, #t',
        ExpressionAttributeNames: { '#t': 'ttl', '#n': 'name', '#o': 'on' },
        ExpressionAttributeValues: { ':p': 'p#', ':recent': now() + PRESENCE_SECONDS - 45 } }));
      rows.push(...(r.Items || []).filter(p => p.tag && ON.has(p.on)));
      start = r.LastEvaluatedKey;
      if (!start || rows.length >= 40) break;
    }
    lobbyCache = { until: now() + 10, rows };
  }
  return lobbyCache.rows.filter(p => p.pk !== 'p#' + sub && p.ttl > now() + PRESENCE_SECONDS - 45)
    .slice(0, 40).map(p => ({ tag: p.tag, name: p.name, on: p.on }));
}
async function friendList(sub, mine) {
  const f = mine || await friendsOf(sub);
  const list = await Promise.all(Object.entries(f.friends || {}).map(async ([fs, e]) => { const p = await get('p#' + fs); return { tag: e.tag, name: e.name, on: isOnline(p) ? p.on : null }; }));
  const reqs = Object.values(f.reqs || {}).map((e) => ({ tag: e.tag, name: e.name }));
  const sent = Object.values(f.sent || {}).map((e) => ({ tag: e.tag, name: e.name }));
  return { t: 'friends', list, reqs, sent, online: await activePlayers(sub).catch(() => []) };
}
// Username index for "find a friend": kept fresh on every hello, the old name dropped after a rename.
const MAX_SAME_NAME = 50, FIND_PER_MIN = 12;
// Capitals, '_' and spaces don't matter: 'samson_damilola' finds 'Samson damilola' (user 2026-12-12).
const nameKey = (n) => 'n#' + String(n).normalize('NFC').toLowerCase().replace(/[_\s]+/g, ' ').trim();
async function indexName(sub, tag, name, oldName) {
  if (oldName && nameKey(oldName) !== nameKey(name)) {
    await db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: nameKey(oldName) }, UpdateExpression: 'REMOVE #u.#s', ConditionExpression: 'attribute_exists(#u)', ExpressionAttributeNames: { '#u': 'users', '#s': sub } })).catch(() => {});
  }
  if (!name || name === 'Player') return;
  const row = await get(nameKey(name));
  const users = row?.users || {};
  if (users[sub] && users[sub].tag === tag && users[sub].name === name && now() - (+users[sub].at || 0) < 24 * 3600) return; // fresh already
  if (!row) await db.send(new PutCommand({ TableName: TABLE, Item: { pk: nameKey(name), users: {} }, ConditionExpression: 'attribute_not_exists(pk)' })).catch(() => {});
  // a very common name keeps the most recently seen players only
  const extra = Object.keys(users).length - (MAX_SAME_NAME - 1);
  const drop = !users[sub] && extra > 0 ? Object.entries(users).sort((a, b) => (+a[1].at || 0) - (+b[1].at || 0)).slice(0, extra).map(([k]) => k) : [];
  const names = { '#u': 'users', '#s': sub };
  drop.forEach((k, i) => { names['#d' + i] = k; });
  await db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: nameKey(name) },
    UpdateExpression: 'SET #u.#s = :v' + (drop.length ? ' REMOVE ' + drop.map((_, i) => '#u.#d' + i).join(', ') : ''),
    ExpressionAttributeNames: names, ExpressionAttributeValues: { ':v': { tag, name, at: now() } } }));
}
const findRates = new Map();         // connectionId -> { min, count }
async function findPlayers(ctx, me, sub, q) {
  const min = Math.floor(now() / 60), r = findRates.get(me);
  if (r && r.min === min) { if (++r.count > FIND_PER_MIN) { await send(ctx, me, { t: 'error', e: 'busy' }); return; } }
  else { if (findRates.size > 500) findRates.clear(); findRates.set(me, { min, count: 1 }); }
  const raw = String(q ?? '').trim().slice(0, 24);
  const mine = await friendsOf(sub);
  const mark = (os, e) => ({ tag: e.tag, name: e.name, friend: !!mine.friends?.[os], asked: !!mine.reqs?.[os], sent: !!mine.sent?.[os] });
  const list = [];
  const seen = new Set();
  const push = (os, e) => { if (!os || os === sub || seen.has(os)) return; seen.add(os); list.push(mark(os, e)); };
  const t = cleanTag(raw);
  if (t) { const o = await get(tagKey(t)); if (o) push(o.sub, o); }
  const n = cleanName(raw);
  if (n !== 'Player' && n.length >= 2) {
    const row = await get(nameKey(n));
    for (const [os, e] of Object.entries(row?.users || {}).sort((a, b) => (+b[1].at || 0) - (+a[1].at || 0))) {
      if (list.length >= 20) break;
      push(os, e);
    }
  }
  // Only names and tags: online status stays for accepted friends.
  await send(ctx, me, { t: 'found', q: raw, list });
}
async function byTag(tag) { const t = cleanTag(tag); return t ? get(tagKey(t)) : null; }
// Adding and cancelling friends: at most FRIEND_PER_MIN a minute on one connection, so add -> cancel -> add in a
// loop cannot flood a player with request banners or the table with writes (first review, round 48).
const FRIEND_PER_MIN = 10, CANCEL_QUIET = 10 * 60;
const friendRates = new Map();       // connectionId -> { min, count }
async function friendRateOk(ctx, me) {
  const min = Math.floor(now() / 60), r = friendRates.get(me);
  if (r && r.min === min) { if (++r.count > FRIEND_PER_MIN) { await send(ctx, me, { t: 'error', e: 'busy' }); return false; } }
  else { if (friendRates.size > 500) friendRates.clear(); friendRates.set(me, { min, count: 1 }); }
  return true;
}
async function addFriend(ctx, me, sub, tag) {
  if (!await friendRateOk(ctx, me)) return;
  const myTag = String(ctx.authorizer?.tag || ''), myName = cleanName(ctx.authorizer?.name);
  const other = await byTag(tag);
  if (!other) { await send(ctx, me, { t: 'error', e: 'no_player' }); return; }
  if (other.sub === sub) { await send(ctx, me, { t: 'error', e: 'self' }); return; }
  const mine = await friendsOf(sub), theirs = await friendsOf(other.sub);
  if (mine.friends?.[other.sub]) { await send(ctx, me, { t: 'error', e: 'already' }); return; }
  // They already asked us: adding them back makes you friends straight away (check before mine.sent!).
  if (mine.reqs?.[other.sub]) { await befriend(ctx, sub, myTag, myName, other.sub, other.tag, other.name); return; }
  if (mine.sent?.[other.sub]) { await send(ctx, me, { t: 'friendSent', tag: other.tag, name: other.name }); return; }
  if (Object.keys(mine.friends || {}).length >= MAX_FRIENDS) { await send(ctx, me, { t: 'error', e: 'full' }); return; }
  if (Object.keys(mine.sent || {}).length >= MAX_SENT) { await send(ctx, me, { t: 'error', e: 'busy' }); return; }
  if (Object.keys(theirs.reqs || {}).length >= MAX_REQS) { await send(ctx, me, { t: 'error', e: 'busy' }); return; }
  await db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: 'fr#' + other.sub }, UpdateExpression: 'SET reqs = if_not_exists(reqs, :e), friends = if_not_exists(friends, :e), sent = if_not_exists(sent, :e)', ExpressionAttributeValues: { ':e': {} } }));
  await db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: 'fr#' + other.sub }, UpdateExpression: 'SET reqs.#s = :v', ExpressionAttributeNames: { '#s': sub }, ExpressionAttributeValues: { ':v': { tag: myTag, name: myName } } }));
  await db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: 'fr#' + sub }, UpdateExpression: 'SET reqs = if_not_exists(reqs, :e), friends = if_not_exists(friends, :e), sent = if_not_exists(sent, :e)', ExpressionAttributeValues: { ':e': {} } }));
  await db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: 'fr#' + sub }, UpdateExpression: 'SET sent.#o = :v', ExpressionAttributeNames: { '#o': other.sub }, ExpressionAttributeValues: { ':v': { tag: other.tag, name: other.name } } }));
  await send(ctx, me, { t: 'friendSent', tag: other.tag, name: other.name });
  // Asked again soon after cancelling: the request is there in their Friends list, but no new banner pops up.
  if (now() - (+mine.cx?.[other.sub] || 0) < CANCEL_QUIET) return;
  const p = await get('p#' + other.sub);
  if (isOnline(p)) await send(ctx, p.conn, { t: 'friendReq', tag: myTag, name: myName });
}
async function befriend(ctx, aSub, aTag, aName, bSub, bTag, bName) {
  for (const [x, y] of [[aSub, { s: bSub, tag: bTag, name: bName }], [bSub, { s: aSub, tag: aTag, name: aName }]]) {
    await db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: 'fr#' + x }, UpdateExpression: 'SET reqs = if_not_exists(reqs, :e), friends = if_not_exists(friends, :e), sent = if_not_exists(sent, :e)', ExpressionAttributeValues: { ':e': {} } }));
    await db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: 'fr#' + x }, UpdateExpression: 'SET friends.#s = :v REMOVE reqs.#s, sent.#s', ExpressionAttributeNames: { '#s': y.s }, ExpressionAttributeValues: { ':v': { tag: y.tag, name: y.name } } }));
  }
  for (const s of [aSub, bSub]) { const p = await get('p#' + s); if (isOnline(p)) await send(ctx, p.conn, await friendList(s)); }
}
async function answerFriend(ctx, me, sub, tag, yes) {
  const other = await byTag(tag);
  const mine = await friendsOf(sub);
  if (!other || !mine.reqs?.[other.sub]) { await send(ctx, me, await friendList(sub, mine)); return; }
  if (yes) {
    // Take the request only if it is still there: a Cancel landing between the read above and now must win, or
    // the player who cancelled ends up friends anyway (second review, round 48).
    try {
      await db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: 'fr#' + sub }, UpdateExpression: 'REMOVE reqs.#s', ConditionExpression: 'attribute_exists(reqs.#s)', ExpressionAttributeNames: { '#s': other.sub } }));
    } catch (e) {
      if (e?.name === 'ConditionalCheckFailedException') { await send(ctx, me, await friendList(sub)); return; }
      throw e;
    }
    await befriend(ctx, sub, String(ctx.authorizer?.tag || ''), cleanName(ctx.authorizer?.name), other.sub, other.tag, other.name);
    return;
  }
  await db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: 'fr#' + sub }, UpdateExpression: 'REMOVE reqs.#s', ExpressionAttributeNames: { '#s': other.sub } }));
  await db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: 'fr#' + other.sub }, UpdateExpression: 'REMOVE sent.#s', ExpressionAttributeNames: { '#s': sub } })).catch(() => {});
  await send(ctx, me, await friendList(sub));
  const p = await get('p#' + other.sub);
  if (isOnline(p)) await send(ctx, p.conn, await friendList(other.sub));
}
async function removeFriend(ctx, me, sub, tag) {
  const other = await byTag(tag);
  if (other) for (const [x, y] of [[sub, other.sub], [other.sub, sub]]) {
    await db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: 'fr#' + x }, UpdateExpression: 'REMOVE friends.#s', ExpressionAttributeNames: { '#s': y } })).catch(() => {});
    await db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: 'fr#' + x }, UpdateExpression: 'REMOVE sent.#s', ExpressionAttributeNames: { '#s': y } })).catch(() => {});
  }
  await send(ctx, me, await friendList(sub));
  if (other) { const p = await get('p#' + other.sub); if (isOnline(p)) await send(ctx, p.conn, await friendList(other.sub)); }
}
// Take back a friend request this player sent (user 2026-12-21): it goes from both rows, so the other player can
// no longer accept it. Never touches friends: tapping Cancel just after they accepted does not unfriend them.
// The player is found in this player's own sent requests (still there if their name was freed since), and their
// phone is told straight away, so a request banner still showing goes.
async function cancelFriend(ctx, me, sub, tag) {
  if (!await friendRateOk(ctx, me)) return;
  const mine = await friendsOf(sub);
  const t = cleanTag(tag);
  let os = t ? Object.keys(mine.sent).find((k) => String(mine.sent[k]?.tag || '').toLowerCase() === t.toLowerCase()) : null;
  if (!os) { const other = await byTag(tag); if (other && mine.sent[other.sub]) os = other.sub; }
  if (os) {
    // The request goes from both rows first; the time of the Cancel (no new banner if asked again soon) is kept
    // after, best effort, and stamps older than that are dropped (second review, round 48).
    await db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: 'fr#' + sub }, UpdateExpression: 'REMOVE sent.#s', ExpressionAttributeNames: { '#s': os } }));
    await db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: 'fr#' + os }, UpdateExpression: 'REMOVE reqs.#s', ExpressionAttributeNames: { '#s': sub } })).catch(() => {});
    const old = Object.keys(mine.cx).filter((k) => k !== os && now() - (+mine.cx[k] || 0) >= CANCEL_QUIET).slice(0, 20);
    const names = { '#s': os };
    old.forEach((k, i) => { names['#o' + i] = k; });
    await db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: 'fr#' + sub }, UpdateExpression: 'SET cx = if_not_exists(cx, :e)', ExpressionAttributeValues: { ':e': {} } }))
      .then(() => db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: 'fr#' + sub }, UpdateExpression: 'SET cx.#s = :t' + (old.length ? ' REMOVE ' + old.map((_, i) => 'cx.#o' + i).join(', ') : ''), ExpressionAttributeNames: names, ExpressionAttributeValues: { ':t': now() } })))
      .catch(() => {});
    const p = await get('p#' + os);
    if (isOnline(p)) {
      await send(ctx, p.conn, { t: 'friendCancel', tag: String(ctx.authorizer?.tag || '') });
      await send(ctx, p.conn, await friendList(os));
    }
  }
  await send(ctx, me, await friendList(sub));
}
// Challenge a friend: a room is made exactly like "Generate code", and the code goes
// straight to the friend's phone instead of being shared by hand.
async function invite(ctx, me, sub, m) {
  if (!GAMES.has(m.game)) { await send(ctx, me, { t: 'error', e: 'bad_game' }); return; }
  const other = await byTag(m.tag);
  const mine = await friendsOf(sub);
  if (!other || !mine.friends?.[other.sub]) { await send(ctx, me, { t: 'error', e: 'not_friend' }); return; }
  const p = await get('p#' + other.sub);
  if (!isOnline(p)) { await send(ctx, me, { t: 'error', e: 'friend_off' }); return; }
  if (p.on !== 'menu') { await send(ctx, me, { t: 'error', e: 'friend_busy' }); return; }
  await leave(ctx, me);
  const name = cleanName(ctx.authorizer?.name), tag = String(ctx.authorizer?.tag || '');
  for (let i = 0; i < 5; i++) {
    const code = newCode();
    try {
      await db.send(new PutCommand({ TableName: TABLE, Item: { pk: 'r#' + code, host: me, hostSub: sub, joinBy: now() + INVITE_SECONDS, hostName: name, game: m.game, invited: other.sub, ttl: now() + ROOM_SECONDS }, ConditionExpression: 'attribute_not_exists(pk)' }));
      await db.send(new PutCommand({ TableName: TABLE, Item: { pk: 'c#' + me, room: code, role: 'host', ttl: now() + ROOM_SECONDS } }));
      await send(ctx, me, { t: 'created', code, game: m.game, expires: INVITE_SECONDS, invite: true });
      await send(ctx, p.conn, { t: 'invited', code, game: m.game, tag, name, coach: m.coach === true, expires: INVITE_SECONDS });
      return;
    } catch (e) { if (e.name !== 'ConditionalCheckFailedException') throw e; }
  }
  await send(ctx, me, { t: 'error', e: 'busy' });
}
async function decline(ctx, me, sub, code) {
  code = String(code ?? '').toUpperCase();
  if (!CODE.test(code)) return;
  const room = await get('r#' + code);
  if (!room || room.invited !== sub || room.guestSub) return;
  await del('r#' + code);
  if (room.host) { await del('c#' + room.host).catch(() => {}); await send(ctx, room.host, { t: 'declined', name: cleanName((await friendsOf(room.hostSub)).friends?.[sub]?.name) }); }
}

// ---- Same-phone recovery and dormant usernames ----
// A signed-in phone leaves its account here, locked (AES) with a key made from an ID only Cue Lab on that phone
// can read, under a hash of that ID: the server cannot open it. After a reinstall the phone asks for it back
// with the same hash, so the same name, friends and records return without a password or code.
async function rememberDevice(ctx, me, sub, m) {
  const lookup = String(m.lookup ?? ''), sealed = String(m.sealed ?? '');
  if (!LOOKUP.test(lookup) || !SEALED.test(sealed)) { await send(ctx, me, { t: 'device', ok: false }); return; }   // quietly: no error toast
  // one phone row per account (dv#<sub> -> lookup): a new phone or a new ID replaces the old row
  const was = await get('dv#' + sub);
  if (was?.lookup && was.lookup !== lookup && (await get('d#' + was.lookup))?.sub === sub) await del('d#' + was.lookup).catch(() => {});   // only its own (F6)
  await db.send(new PutCommand({ TableName: TABLE, Item: { pk: 'd#' + lookup, sub, sealed, at: now() } }));
  await db.send(new PutCommand({ TableName: TABLE, Item: { pk: 'dv#' + sub, lookup, at: now() } }));
  await send(ctx, me, { t: 'device', ok: true });
}
// "Delete online account": the phone's row goes with it (second review F8).
async function forgetDevice(ctx, me, sub) {
  const dv = await get('dv#' + sub);
  if (dv?.lookup && (await get('d#' + dv.lookup))?.sub === sub) await del('d#' + dv.lookup).catch(() => {});
  await del('dv#' + sub).catch(() => {});
  await send(ctx, me, { t: 'forgot' });
}
async function recoverDevice(ctx, me, lookup) {
  const row = LOOKUP.test(lookup) ? await get('d#' + lookup) : null;
  await send(ctx, me, row?.sealed ? { t: 'recovered', sealed: row.sealed } : { t: 'recovered' });
}
// A username nobody has used for DORMANT_DAYS is freed only when someone asks for that exact name:
// the old account is deleted (its friends lists and records go in the daily sweep) and the name can be taken.
async function cognitoUser(username) {
  const idp = new CognitoIdentityProviderClient({});
  try {   // AdminGetUser matches usernames without case, like sign-up does ("Dmex" is "dmex")
    return { idp, user: await idp.send(new AdminGetUserCommand({ UserPoolId: process.env.USER_POOL_ID, Username: username })) };
  } catch (e) {
    if (e.name === 'UserNotFoundException') return { idp, user: null };
    throw e;
  }
}
const subOf = (user) => (user?.UserAttributes || []).find((a) => a.Name === 'sub')?.Value || '';
async function freeName(ctx, me, name) {
  const username = String(name ?? '').trim().normalize('NFC');
  if (!USERNAME.test(username) || /^(you|player( ?\d+)?|friend|opponent)$/i.test(username.replace(/_/g, ' '))) { await send(ctx, me, { t: 'freed', ok: false }); return; }
  const { idp, user } = await cognitoUser(username);
  if (!user) { await send(ctx, me, { t: 'freed', ok: true }); return; }
  const sub = subOf(user);
  // the row of the account Cognito found (its own username, its own sub), not of the name as typed (review O9)
  const row = await get(tagKey(String(user.Username).normalize('NFC')));   // as hello writes it (F10)
  const seen = row && row.sub === sub ? +row.seen || 0 : 0;
  const secs = (d) => Math.floor(new Date(d).getTime() / 1000) || 0;
  const last = Math.max(SEEN_SINCE, seen, secs(user.UserCreateDate), secs(user.UserLastModifiedDate));
  if (now() - last < DORMANT_DAYS * 24 * 3600) { await send(ctx, me, { t: 'freed', ok: false }); return; }
  // still the same account a moment later (not one made or renamed in between, review O12)
  const again = (await cognitoUser(username)).user;
  if (!again || subOf(again) !== sub) { await send(ctx, me, { t: 'freed', ok: !again }); return; }
  await idp.send(new AdminDeleteUserCommand({ UserPoolId: process.env.USER_POOL_ID, Username: user.Username }));
  if (row && row.sub === sub) await del(tagKey(String(user.Username).normalize('NFC'))).catch(() => {});
  const dv = await get('dv#' + sub);   // its phone row goes too: that phone cannot keep trying the new owner's account
  if (dv?.lookup) await del('d#' + dv.lookup).catch(() => {});
  await del('dv#' + sub).catch(() => {});
  console.log('freed a dormant username');   // never the name itself
  await send(ctx, me, { t: 'freed', ok: true });
}
async function recoveryLink(ctx, me, raw) {
  // per address and hour, kept in the table (each Lambda instance has its own memory): review O4
  // counted atomically (ADD), so parallel links cannot get past it
  const ip = String(ctx.identity?.sourceIp || 'none').slice(0, 64);
  const hour = Math.floor(now() / 3600);
  const count = async (kind, max) => {
    const r = await db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: 'rl#' + kind + '#' + ip + '#' + hour }, UpdateExpression: 'ADD #n :one SET #t = :ttl',
      ExpressionAttributeNames: { '#n': 'n', '#t': 'ttl' }, ExpressionAttributeValues: { ':one': 1, ':ttl': now() + 7200 }, ReturnValues: 'UPDATED_NEW' }));
    return +(r?.Attributes?.n || 0) <= max;
  };
  const close = () => management(ctx).send(new DeleteConnectionCommand({ ConnectionId: me })).catch(() => {});
  if (!(await count('all', RECOVER_PER_HOUR))) { await close(); return; }
  const n = (recoverAsks.get(me) || 0) + 1;
  recoverAsks.set(me, n);
  if (recoverAsks.size > 5000) recoverAsks.clear();
  let m = null;
  try { m = Buffer.byteLength(raw) <= 1024 ? JSON.parse(raw) : null; } catch { m = null; }
  if (n > 4 || !m || typeof m !== 'object') { await management(ctx).send(new DeleteConnectionCommand({ ConnectionId: me })).catch(() => {}); return; }
  if (m.a === 'recover') await recoverDevice(ctx, me, String(ctx.authorizer.recover));
  else if (m.a === 'free') { if (await count('free', FREE_PER_HOUR)) await freeName(ctx, me, m.name); else await close(); }
  else await send(ctx, me, { t: 'error', e: 'bad_message' });
}

// ---- Deleted accounts (Google Play: data goes with the account) ----
// Players delete their account in the app straight with Cognito, so the server never hears of it.
// Once a day (EventBridge rule cuelab-play-sweep) every record of an account that no longer exists is
// removed: its tag, friends list, presence, search entry, and its place on other players' friend lists.
async function sweepDeleted() {
  const idp = new CognitoIdentityProviderClient({});
  const live = new Set();
  let token;
  do {
    const r = await idp.send(new ListUsersCommand({ UserPoolId: process.env.USER_POOL_ID, AttributesToGet: ['sub'], PaginationToken: token }));
    for (const u of r.Users || []) { const a = (u.Attributes || []).find((x) => x.Name === 'sub'); if (a) live.add(a.Value); }
    token = r.PaginationToken;
  } while (token);
  if (!live.size) return { swept: 0, note: 'no accounts listed: nothing removed' };   // never wipe on an empty answer
  const items = [];
  let start;
  do {
    const r = await db.send(new ScanCommand({ TableName: TABLE, ExclusiveStartKey: start, FilterExpression: 'begins_with(pk, :u) OR begins_with(pk, :f) OR begins_with(pk, :p) OR begins_with(pk, :n) OR begins_with(pk, :d)',
      ExpressionAttributeValues: { ':u': 'u#', ':f': 'fr#', ':p': 'p', ':n': 'n#', ':d': 'd' } }));
    items.push(...(r.Items || []));
    start = r.LastEvaluatedKey;
  } while (start);
  const gone = (s) => !!s && !live.has(s);
  const jobs = [];
  for (const it of items) {
    const [kind, rest] = [it.pk.slice(0, it.pk.indexOf('#')), it.pk.slice(it.pk.indexOf('#') + 1)];
    if ((kind === 'u' || kind === 'd') && gone(it.sub)) jobs.push(() => del(it.pk));
    else if (kind === 'dv' && gone(rest)) jobs.push(() => del(it.pk));
    else if ((kind === 'p' || kind === 'fr') && gone(rest)) jobs.push(() => del(it.pk));
    else if (kind === 'pc' && gone(it.sub)) jobs.push(() => del(it.pk));
    else if (kind === 'fr' || kind === 'n') {
      const paths = [];
      for (const part of kind === 'fr' ? ['friends', 'reqs', 'sent', 'cx'] : ['users']) for (const s of Object.keys(it[part] || {})) if (gone(s)) paths.push([part, s]);
      if (!paths.length) continue;
      if (kind === 'n' && paths.length === Object.keys(it.users || {}).length) { jobs.push(() => del(it.pk)); continue; }
      const names = {};
      const expr = paths.map(([part, s], i) => { names['#a' + i] = part; names['#b' + i] = s; return `#a${i}.#b${i}`; }).join(', ');
      jobs.push(() => db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: it.pk }, UpdateExpression: 'REMOVE ' + expr, ExpressionAttributeNames: names })).catch(() => {}));
    }
  }
  for (let i = 0; i < jobs.length; i += 20) await Promise.all(jobs.slice(i, i + 20).map((j) => j()));
  console.log('sweep: accounts', live.size, 'records checked', items.length, 'changes', jobs.length);
  return { accounts: live.size, checked: items.length, swept: jobs.length };
}

exports.handler = async (event) => {
  // The daily clean-up: only the scheduler sends this (API Gateway events always carry requestContext).
  if (!event.requestContext && event.sweep === 'deleted-accounts') return sweepDeleted();
  if (event.type === 'REQUEST' && event.methodArn) return authorize(event);
  const ctx = event.requestContext, me = ctx.connectionId;
  // Browsers always send Origin: only the Android app and the Cue Lab website may
  // connect from a browser, so other sites can't use this server through their
  // visitors. (Non-browser clients are still bound by every check below.)
  if (ctx.routeKey === '$connect') {
    const h = event.headers || {}, origin = h.Origin || h.origin;
    if (origin && !ALLOWED_ORIGINS.has(origin)) { console.log('connect refused: origin', String(origin).slice(0, 80)); return { statusCode: 403 }; }
    return { statusCode: 200 };
  }
  if (ctx.routeKey === '$disconnect') { recoverAsks.delete(me); await drop(ctx, me).catch(() => {}); await offline(ctx, me).catch(() => {}); return { statusCode: 200 }; }
  if (ctx.authorizer?.recover) { await recoveryLink(ctx, me, event.body || '').catch((e) => console.error('recover error', e.name)); return { statusCode: 200 }; }
  const sub = String(ctx.authorizer?.sub || '');
  if (!sub) return { statusCode: 403 };

  const raw = event.body || '';
  const reply = (msg) => send(ctx, me, msg);
  if (Buffer.byteLength(raw) > MAX_MESSAGE) { await reply({ t: 'error', e: 'too_big' }); return { statusCode: 200 }; }
  let m;
  try { m = JSON.parse(raw); } catch { await reply({ t: 'error', e: 'bad_json' }); return { statusCode: 200 }; }
  if (!m || typeof m !== 'object' || typeof m.a !== 'string') { await reply({ t: 'error', e: 'bad_message' }); return { statusCode: 200 }; }

  try {
    switch (m.a) {
      case 'ping': await reply({ t: 'pong' }); await touch(me, sub).catch(() => {}); break;

      // ---- Friends and who is online (friends only: nobody else can see you) ----
      case 'hello': await hello(ctx, me, sub, String(ctx.authorizer?.tag || ''), cleanName(ctx.authorizer?.name), m.on); break;
      case 'status': await setStatus(ctx, me, sub, m.on); break;
      case 'friends': await reply(await friendList(sub)); break;
      case 'addFriend': await addFriend(ctx, me, sub, m.tag); break;
      case 'find': await findPlayers(ctx, me, sub, m.q); break;
      case 'answerFriend': await answerFriend(ctx, me, sub, m.tag, m.yes === true); break;
      case 'removeFriend': await removeFriend(ctx, me, sub, m.tag); break;
      case 'cancelFriend': await cancelFriend(ctx, me, sub, m.tag); break;
      case 'invite': await invite(ctx, me, sub, m); break;
      case 'decline': await decline(ctx, me, sub, m.code); break;
      case 'device': await rememberDevice(ctx, me, sub, m); break;
      case 'forget': await forgetDevice(ctx, me, sub); break;

      case 'create': {
        if (!GAMES.has(m.game)) { await reply({ t: 'error', e: 'bad_game' }); break; }
        await leave(ctx, me);
        for (let i = 0; i < 5; i++) {
          const code = newCode();
          try {
            await db.send(new PutCommand({ TableName: TABLE, Item: { pk: 'r#' + code, host: me, hostSub: sub, joinBy: now() + JOIN_SECONDS, hostName: cleanName(ctx.authorizer?.name), game: m.game, ttl: now() + ROOM_SECONDS }, ConditionExpression: 'attribute_not_exists(pk)' }));
            await db.send(new PutCommand({ TableName: TABLE, Item: { pk: 'c#' + me, room: code, role: 'host', ttl: now() + ROOM_SECONDS } }));
            await reply({ t: 'created', code, game: m.game, expires: JOIN_SECONDS });
            return { statusCode: 200 };
          } catch (e) { if (e.name !== 'ConditionalCheckFailedException') throw e; }
        }
        await reply({ t: 'error', e: 'busy' });
        break;
      }

      case 'join': {
        const code = String(m.code ?? '').toUpperCase();
        const fail = async (e) => {
          const r = await db.send(new UpdateCommand({ TableName: TABLE, Key: { pk: 'f#' + sub }, UpdateExpression: 'ADD bad :one SET #t = :ttl', ExpressionAttributeNames: { '#t': 'ttl' }, ExpressionAttributeValues: { ':one': 1, ':ttl': now() + 3600 }, ReturnValues: 'UPDATED_NEW' }));
          await reply({ t: 'error', e });
          if ((r.Attributes?.bad ?? 0) >= MAX_BAD_JOINS) await management(ctx).send(new DeleteConnectionCommand({ ConnectionId: me })).catch(() => {});
        };
        if (!CODE.test(code)) { await fail('bad_code'); break; }
        await leave(ctx, me);
        const name = cleanName(ctx.authorizer?.name);
        let room;
        try {
          room = (await db.send(new UpdateCommand({
            TableName: TABLE, Key: { pk: 'r#' + code },
            UpdateExpression: 'SET guest = :g, guestSub = :s, guestName = :n',
            ConditionExpression: 'attribute_exists(pk) AND attribute_not_exists(guestSub) AND hostSub <> :s AND joinBy > :now AND #t > :now AND (attribute_not_exists(invited) OR invited = :s)',
            ExpressionAttributeNames: { '#t': 'ttl' }, ExpressionAttributeValues: { ':g': me, ':s': sub, ':n': name, ':now': now() },
            ReturnValues: 'ALL_NEW',
          }))).Attributes;
        } catch (e) {
          if (e.name !== 'ConditionalCheckFailedException') throw e;
          const r = await get('r#' + code);
          if (r && !r.guestSub && r.joinBy <= now()) { await reply({ t: 'error', e: 'expired' }); break; }
          await fail('not_found'); break;
        }
        await db.send(new PutCommand({ TableName: TABLE, Item: { pk: 'c#' + me, room: code, role: 'guest', ttl: room.ttl } }));
        await reply({ t: 'joined', code, game: room.game, opponent: room.hostName, you: 'guest' });
        if (room.host) await send(ctx, room.host, { t: 'opponent', name, you: 'host' });
        break;
      }

      // Take back your seat after the connection dropped (same account only).
      case 'resume': {
        const code = String(m.code ?? '').toUpperCase();
        if (!CODE.test(code)) { await reply({ t: 'error', e: 'gone' }); break; }
        const room = await get('r#' + code);
        const role = room && room.ttl > now() ? (room.hostSub === sub ? 'host' : room.guestSub === sub ? 'guest' : null) : null;
        if (!role) { await reply({ t: 'error', e: 'gone' }); break; }
        const peerRole = role === 'host' ? 'guest' : 'host';
        // Atomically claim the seat and pop held moves so none arriving concurrently are lost.
        let oldRoom;
        try {
          oldRoom = (await db.send(new UpdateCommand({
            TableName: TABLE, Key: { pk: 'r#' + code },
            UpdateExpression: `SET ${role} = :me REMOVE held_${role}`,
            ConditionExpression: 'attribute_exists(pk)',
            ExpressionAttributeValues: { ':me': me },
            ReturnValues: 'ALL_OLD',
          }))).Attributes || room;
        } catch (e) {
          if (e.name === 'ConditionalCheckFailedException') { await reply({ t: 'error', e: 'gone' }); break; }
          throw e;
        }
        const held = oldRoom['held_' + role] || [];
        if (oldRoom[role] && oldRoom[role] !== me) {
          await del('c#' + oldRoom[role]).catch(() => {});
          await management(ctx).send(new DeleteConnectionCommand({ ConnectionId: oldRoom[role] })).catch(() => {});
        }
        await db.send(new PutCommand({ TableName: TABLE, Item: { pk: 'c#' + me, room: code, role, ttl: room.ttl } }));
        const opponent = room[peerRole + 'Sub'] ? room[peerRole + 'Name'] : null;
        await reply({ t: 'resumed', code, game: room.game, role, opponent, here: !!oldRoom[peerRole] });
        for (const d of held) await reply({ t: 'move', d });
        if (oldRoom[peerRole]) await send(ctx, oldRoom[peerRole], { t: 'back' });
        break;
      }

      case 'move': {
        const sec = now(), rate = moveRates.get(me);
        if (rate && rate.sec === sec) {
          if (++rate.count > MOVE_RATE_MAX) { await reply({ t: 'error', e: 'busy' }); break; }
        } else {
          if (moveRates.size > 500) moveRates.clear();
          moveRates.set(me, { sec, count: 1 });
        }
        if (!validMove(m.d)) { await reply({ t: 'error', e: 'bad_move' }); break; }
        const link = await get('c#' + me);
        if (!link) { await reply({ t: 'error', e: 'no_room' }); break; }
        const room = await get('r#' + link.room);
        if (!room) { await reply({ t: 'left' }); break; }
        const peerRole = link.role === 'host' ? 'guest' : 'host';
        if (!room[peerRole + 'Sub']) { await reply({ t: 'error', e: 'no_opponent' }); break; }
        // Delivered now, or held until the other player comes back.
        const live = room[peerRole] && (await send(ctx, room[peerRole], { t: 'move', d: m.d }));
        if (!live && m.d.kind !== 'aim' && m.d.kind !== 'net') { // live-only messages are not kept
          await db.send(new UpdateCommand({
            TableName: TABLE, Key: { pk: 'r#' + link.room },
            UpdateExpression: `SET held_${peerRole} = list_append(if_not_exists(held_${peerRole}, :e), :d)`,
            ConditionExpression: `attribute_not_exists(held_${peerRole}) OR size(held_${peerRole}) < :max`,
            ExpressionAttributeValues: { ':e': [], ':d': [m.d], ':max': MAX_HELD },
          })).catch(() => {});
        }
        break;
      }

      case 'leave': await leave(ctx, me); await reply({ t: 'bye' }); break;

      default: await reply({ t: 'error', e: 'unknown' });
    }
  } catch (e) {
    console.error('handler error', e.name); // never log message contents
    await reply({ t: 'error', e: 'server' });
  }
  return { statusCode: 200 };
};
