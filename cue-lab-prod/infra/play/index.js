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
// - The function's IAM role can only touch its own table and connections.
'use strict';
const crypto = require('crypto');
const { DynamoDBClient } = require('@aws-sdk/client-dynamodb');
const { DynamoDBDocumentClient, GetCommand, PutCommand, UpdateCommand, DeleteCommand } = require('@aws-sdk/lib-dynamodb');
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
const MOVE_RATE_MAX = 20;          // max move frames per second per connection (in-memory burst guard)
const moveRates = new Map();       // connectionId -> { sec, count }

const now = () => Math.floor(Date.now() / 1000);
const newCode = () => { let s = ''; for (const b of crypto.randomBytes(8)) s += ALPHABET[b & 31]; return s; };
const cleanName = (n) => String(n ?? '').replace(/[^\p{L}\p{N} ._-]/gu, '').trim().slice(0, 16) || 'Player';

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
  const claims = await verifyIdToken(event.queryStringParameters?.token).catch(() => null);
  if (!claims) throw new Error('Unauthorized');
  return { principalId: claims.sub, policyDocument: { Version: '2012-10-17', Statement: [{ Action: 'execute-api:Invoke', Effect: 'Allow', Resource: event.methodArn }] }, context: { name: cleanName(claims.name), sub: claims.sub } };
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

exports.handler = async (event) => {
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
  if (ctx.routeKey === '$disconnect') { await drop(ctx, me).catch(() => {}); return { statusCode: 200 }; }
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
      case 'ping': await reply({ t: 'pong' }); break;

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
            ConditionExpression: 'attribute_exists(pk) AND attribute_not_exists(guestSub) AND hostSub <> :s AND joinBy > :now AND #t > :now',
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
        const oldRoom = (await db.send(new UpdateCommand({
          TableName: TABLE, Key: { pk: 'r#' + code },
          UpdateExpression: `SET ${role} = :me REMOVE held_${role}`,
          ExpressionAttributeValues: { ':me': me },
          ReturnValues: 'ALL_OLD',
        }))).Attributes || room;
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
