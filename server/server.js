// Passes positions between friends using Ski Tracker.
//
// The phones encrypt everything with a key that only travels in the invite link, after the #, which browsers never
// send. This server sees random ids and locked boxes. It keeps the newest box per person, in memory only, and forgets
// it after two hours.
import { createHash } from 'node:crypto';
import { createServer } from 'node:http';
import { pathToFileURL } from 'node:url';

const ID = /^[0-9a-f]{32}$/;
const BOX = /^[A-Za-z0-9+/]{20,1200}={0,2}$/;

/** The member id is a hash of the member's own key, so nobody else in the group can move or remove them. */
export const memberId = (key) => createHash('sha256').update(key).digest('hex').slice(0, 32);

const joinScript = `
const key = location.hash.slice(1);
const open = document.getElementById('open');
if (/^[A-Za-z0-9_-]{43}$/.test(key)) {
  open.href = 'skitracker://join?server=' + encodeURIComponent(location.origin) + '&key=' + key;
} else {
  open.remove();
  document.getElementById('text').textContent = 'This invite link is incomplete. Ask your friend to send it again.';
}`;

const joinPage = `<!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>Join on Ski Tracker</title>
<style>
body { margin: 0; min-height: 100vh; display: grid; place-content: center; gap: 24px; padding: 24px; box-sizing: border-box;
  background: #EEF2F5; color: #10161D; font: 18px/1.4 -apple-system, system-ui, sans-serif; max-width: 420px; margin: auto; }
h1 { font-size: 44px; line-height: 1; margin: 0; letter-spacing: -0.02em; }
p { margin: 0; color: #51606E; }
a { background: #10161D; color: #fff; text-decoration: none; font-weight: 700; padding: 18px 24px; border-radius: 20px; text-align: center; }
</style>
<h1>Ski together</h1>
<p id="text">A friend invited you to see each other on the mountain. You need Ski Tracker on your iPhone.</p>
<a id="open" href="#">Open in Ski Tracker</a>
<script>${joinScript}</script>
</html>
`;

const joinPolicy = [
  "default-src 'none'",
  "style-src 'unsafe-inline'",
  `script-src 'sha256-${createHash('sha256').update(joinScript).digest('base64')}'`,
  "base-uri 'none'",
  "frame-ancestors 'none'"
].join('; ');

export function createApp({ now = Date.now, keepFor = 2 * 3600_000, maxGroups = 2000, maxMembers = 30 } = {}) {
  /** Group id to a map of member id to { box, time }. The group used last is at the end. */
  const groups = new Map();

  function current(id) {
    const group = groups.get(id);
    if (!group) return undefined;
    for (const [member, { time }] of group) if (now() - time > keepFor) group.delete(member);
    if (group.size === 0) {
      groups.delete(id);
      return undefined;
    }
    return group;
  }

  function sweep() {
    for (const id of [...groups.keys()]) current(id);
  }

  const list = (id) => ({ members: [...(current(id) ?? [])].map(([member, { box }]) => ({ id: member, box })) });

  function put(id, member, box) {
    const group = current(id) ?? new Map();
    if (!group.has(member) && group.size >= maxMembers) return false;
    group.set(member, { box, time: now() });
    groups.delete(id);
    groups.set(id, group);
    if (groups.size > maxGroups) sweep();
    // Still full: the group that was quiet the longest makes room.
    if (groups.size > maxGroups) groups.delete(groups.keys().next().value);
    return true;
  }

  async function body(request, limit = 2000) {
    let text = '';
    for await (const part of request) {
      text += part;
      if (text.length > limit) return undefined;
    }
    try {
      return JSON.parse(text);
    } catch {
      return undefined;
    }
  }

  async function answer(request) {
    const path = new URL(request.url, 'http://server').pathname;
    if (request.method === 'GET' && path === '/health') return [200, { app: 'ski-friends' }];
    if (request.method === 'GET' && path === '/join') return [200, joinPage];

    const [, root, group, member, more] = path.split('/');
    if (root !== 'groups' || !ID.test(group ?? '') || more !== undefined) return [404, { error: 'not found' }];
    if (member === undefined) {
      return request.method === 'GET' ? [200, list(group)] : [405, { error: 'method not allowed' }];
    }
    if (!ID.test(member)) return [404, { error: 'not found' }];
    const key = /^Bearer ([A-Za-z0-9_-]{43})$/.exec(request.headers.authorization ?? '')?.[1];
    if (!key || memberId(key) !== member) return [403, { error: 'not your place in the group' }];

    if (request.method === 'PUT') {
      const box = (await body(request))?.box;
      if (typeof box !== 'string' || !BOX.test(box)) return [400, { error: 'bad box' }];
      return put(group, member, box) ? [200, list(group)] : [409, { error: 'group is full' }];
    }
    if (request.method === 'DELETE') {
      current(group)?.delete(member);
      current(group);
      return [200, {}];
    }
    return [405, { error: 'method not allowed' }];
  }

  const server = createServer(async (request, response) => {
    let status = 500, content = { error: 'server error' };
    try {
      [status, content] = await answer(request);
    } catch {
      // A bad address or a phone that lost signal halfway. Nothing is logged, on purpose.
    }
    const page = typeof content === 'string';
    response.writeHead(status, {
      'content-type': page ? 'text/html; charset=utf-8' : 'application/json',
      'cache-control': 'no-store',
      'referrer-policy': 'no-referrer',
      'x-content-type-options': 'nosniff',
      ...(page && { 'content-security-policy': joinPolicy }),
      ...(!request.complete && { connection: 'close' })
    });
    response.end(page ? content : JSON.stringify(content));
  });
  server.requestTimeout = 20_000;
  const timer = setInterval(sweep, 600_000).unref();
  server.on('close', () => clearInterval(timer));
  return server;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const port = Number(process.env.PORT ?? 8080);
  const server = createApp().listen(port, () => console.log(`Friends server on port ${port}`));
  for (const signal of ['SIGINT', 'SIGTERM']) process.on(signal, () => server.close(() => process.exit(0)));
}
