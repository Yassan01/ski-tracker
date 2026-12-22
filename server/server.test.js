import assert from 'node:assert/strict';
import { randomBytes } from 'node:crypto';
import { test } from 'node:test';
import { createApp, memberId } from './server.js';

const newKey = () => randomBytes(32).toString('base64url');
const newGroup = () => randomBytes(16).toString('hex');
const box = (text) => Buffer.from(text.padEnd(30, '.')).toString('base64');

async function start(t, options) {
  const server = createApp(options);
  await new Promise((done) => server.listen(0, '127.0.0.1', done));
  t.after(() => { server.closeAllConnections(); server.close(); });
  const base = `http://127.0.0.1:${server.address().port}`;
  return async (method, path, { key, body } = {}) => {
    const response = await fetch(base + path, {
      method,
      headers: key ? { authorization: `Bearer ${key}` } : {},
      body: body === undefined ? undefined : typeof body === 'string' ? body : JSON.stringify(body)
    });
    const text = await response.text();
    return { status: response.status, headers: response.headers, text, json: text.startsWith('{') ? JSON.parse(text) : undefined };
  };
}

test('friends see each other, and only inside their group', async (t) => {
  const call = await start(t);
  const group = newGroup(), anna = newKey(), ben = newKey();
  await call('PUT', `/groups/${group}/${memberId(anna)}`, { key: anna, body: { box: box('anna') } });
  const answer = await call('PUT', `/groups/${group}/${memberId(ben)}`, { key: ben, body: { box: box('ben') } });
  assert.equal(answer.status, 200);
  assert.deepEqual(answer.json.members, [{ id: memberId(anna), box: box('anna') }, { id: memberId(ben), box: box('ben') }]);
  assert.deepEqual((await call('GET', `/groups/${newGroup()}`)).json.members, []);
});

test('a new position replaces the old one', async (t) => {
  const call = await start(t);
  const path = `/groups/${newGroup()}`, key = newKey();
  for (const text of ['first', 'second']) await call('PUT', `${path}/${memberId(key)}`, { key, body: { box: box(text) } });
  assert.deepEqual((await call('GET', path)).json.members, [{ id: memberId(key), box: box('second') }]);
});

test('nobody can move or remove someone else', async (t) => {
  const call = await start(t);
  const path = `/groups/${newGroup()}`, anna = newKey(), ben = newKey();
  await call('PUT', `${path}/${memberId(anna)}`, { key: anna, body: { box: box('anna') } });
  assert.equal((await call('PUT', `${path}/${memberId(anna)}`, { key: ben, body: { box: box('fake') } })).status, 403);
  assert.equal((await call('DELETE', `${path}/${memberId(anna)}`, { key: ben })).status, 403);
  assert.equal((await call('DELETE', `${path}/${memberId(anna)}`)).status, 403);
  assert.deepEqual((await call('GET', path)).json.members, [{ id: memberId(anna), box: box('anna') }]);
});

test('leaving removes the position right away', async (t) => {
  const call = await start(t);
  const path = `/groups/${newGroup()}`, key = newKey();
  await call('PUT', `${path}/${memberId(key)}`, { key, body: { box: box('here') } });
  assert.equal((await call('DELETE', `${path}/${memberId(key)}`, { key })).status, 200);
  assert.deepEqual((await call('GET', path)).json.members, []);
});

test('positions are forgotten after two hours', async (t) => {
  let clock = 0;
  const call = await start(t, { now: () => clock });
  const path = `/groups/${newGroup()}`, key = newKey();
  await call('PUT', `${path}/${memberId(key)}`, { key, body: { box: box('here') } });
  clock = 119 * 60_000;
  assert.equal((await call('GET', path)).json.members.length, 1);
  clock = 121 * 60_000;
  assert.equal((await call('GET', path)).json.members.length, 0);
});

test('groups and memory stay limited', async (t) => {
  const call = await start(t, { maxGroups: 2, maxMembers: 2 });
  const paths = [1, 2, 3].map(() => `/groups/${newGroup()}`);
  const join = (path, key = newKey()) => call('PUT', `${path}/${memberId(key)}`, { key, body: { box: box('x') } });
  const first = newKey();
  assert.equal((await join(paths[0], first)).status, 200);
  assert.equal((await join(paths[0])).status, 200);
  assert.equal((await join(paths[0])).status, 409);
  assert.equal((await join(paths[0], first)).status, 200, 'a member of a full group can still update');
  await join(paths[1]);
  await join(paths[2]);
  assert.equal((await call('GET', paths[0])).json.members.length, 0, 'the quietest group makes room');
  assert.equal((await call('GET', paths[2])).json.members.length, 1);
});

test('nonsense is turned away', async (t) => {
  const call = await start(t);
  const key = newKey(), path = `/groups/${newGroup()}/${memberId(key)}`;
  for (const body of ['', 'nope', '{}', { box: 5 }, { box: 'short' }, { box: '<script>alert(1)</script>aaaa' }, { box: 'A'.repeat(1500) }, { box: 'A'.repeat(5000) }]) {
    assert.equal((await call('PUT', path, { key, body })).status, 400, JSON.stringify(body).slice(0, 40));
  }
  assert.equal((await call('GET', '/groups/short')).status, 404);
  assert.equal((await call('GET', '/')).status, 404);
  assert.equal((await call('GET', `${path}/extra`)).status, 404);
  assert.equal((await call('POST', path, { key, body: { box: box('x') } })).status, 405);
  assert.equal((await call('GET', '//')).status < 600, true);
  assert.equal((await call('GET', '/health')).json.app, 'ski-friends');
});

test('the invite page never receives the key and only runs its own script', async (t) => {
  const call = await start(t);
  const page = await call('GET', '/join');
  assert.equal(page.status, 200);
  assert.match(page.text, /skitracker:\/\/join/);
  assert.match(page.headers.get('content-security-policy'), /script-src 'sha256-/);
  assert.equal(page.headers.get('referrer-policy'), 'no-referrer');
});
