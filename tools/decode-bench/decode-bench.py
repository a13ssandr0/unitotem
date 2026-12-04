#!/usr/bin/env python3
"""
Video decode on a real board, through the real viewer: what Chromium says it can decode (media capabilities, canPlayType) and what
playback costs (frames shown and dropped, longest gap between two frames, CPU of the whole board against an idle baseline).

    unitotem-manager/.venv/bin/python tools/decode-bench/decode-bench.py --host HOST --password-file FILE --videos DIR
        [--user admin] [--seconds 12] [--only h264_1080p30,vp9_1080p30] [--bind IP] [--port 8097] [--out FILE.json]

Clips: tools/decode-bench/make-videos.sh DIR. The board needs a window with a viewer (a screen connected). The run puts a page served
from this machine into a temporary playlist assigned to the first window, and puts everything back at the end. No root login: the
manager API as `--user` (admin) and ssh as `--user` for /proc/stat. Every ssh goes through tools/decode-bench/ssh-run.sh (lib.sh).
"""
import argparse
import asyncio
import json
import os
import socket
import ssl
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import urlparse

import httpx
import websockets

HERE = os.path.dirname(os.path.abspath(__file__))
EVENTS, EVENT_LOCK = [], threading.Lock()


def make_handler(videos):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *a):
            pass

        def _send(self, code, body=b'', ctype='application/octet-stream', extra=None):
            self.send_response(code)
            self.send_header('Content-Type', ctype)
            self.send_header('Content-Length', str(len(body)))
            for k, v in (extra or {}).items():
                self.send_header(k, v)
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            path = urlparse(self.path).path
            if path == '/decode.html':
                return self._send(200, open(os.path.join(HERE, 'decode.html'), 'rb').read(), 'text/html; charset=utf-8')
            if path.startswith('/v/'):
                name = os.path.basename(path)
                f = os.path.join(videos, name)
                if not os.path.isfile(f):
                    return self._send(404)
                size = os.path.getsize(f)
                ctype = 'application/json' if name.endswith('.json') else ('video/webm' if name.endswith('.webm') else 'video/mp4')
                a, b, code = 0, size - 1, 200
                rng = self.headers.get('Range')
                if rng and rng.startswith('bytes='):
                    lo, _, hi = rng[6:].partition('-')
                    a = int(lo) if lo else max(0, size - int(hi))
                    b = int(hi) if (hi and lo) else size - 1
                    b = min(b, size - 1)
                    code = 206
                with open(f, 'rb') as fh:
                    fh.seek(a)
                    data = fh.read(b - a + 1)
                extra = {'Accept-Ranges': 'bytes'}
                if code == 206:
                    extra['Content-Range'] = f'bytes {a}-{b}/{size}'
                try:
                    return self._send(code, data, ctype, extra)
                except (BrokenPipeError, ConnectionResetError):
                    return None
            return self._send(404)

        def do_POST(self):
            if urlparse(self.path).path != '/report':
                return self._send(404)
            body = self.rfile.read(int(self.headers.get('Content-Length', 0)))
            try:
                ev = json.loads(body)
            except ValueError:
                return self._send(400)
            ev['t'] = time.time()
            with EVENT_LOCK:
                EVENTS.append(ev)
            return self._send(204)

    return Handler


class Sampler:
    """/proc/stat of the board once a second, stamped with this machine's clock when the line arrives."""
    def __init__(self, ssh, target):
        self.rows, self.stop = [], False
        cmd = 'while :; do echo "$(head -1 /proc/stat) $(cat /sys/class/thermal/thermal_zone0/temp 2>/dev/null)"; sleep 1; done'
        self.proc = subprocess.Popen([ssh, target, cmd], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        threading.Thread(target=self._read, daemon=True).start()

    def _read(self):
        for line in self.proc.stdout:
            p = line.split()
            if len(p) >= 9 and p[0] == 'cpu':
                self.rows.append((time.time(), [int(x) for x in p[1:9]], int(p[11]) / 1000 if len(p) > 11 else None))

    def close(self):
        self.proc.terminate()

    def window(self, t0, t1):
        """(busy share 0..1, mean temperature) between two instants, from the samples inside them."""
        rows = [r for r in self.rows if t0 <= r[0] <= t1]
        if len(rows) < 2:
            return None, None
        a, b = rows[0][1], rows[-1][1]
        d = [y - x for x, y in zip(a, b)]
        total, idle = sum(d), d[3] + d[4]
        temps = [r[2] for r in rows if r[2] is not None]
        return (total - idle) / total if total else None, (sum(temps) / len(temps) if temps else None)


class Api:
    def __init__(self, host, user, password):
        self.host, self.user, self.password, self.frames, self.waiters = host, user, password, [], []

    async def __aenter__(self):
        ctx = ssl.create_default_context()
        ctx.check_hostname, ctx.verify_mode = False, ssl.CERT_NONE
        async with httpx.AsyncClient(verify=False, follow_redirects=False) as http:
            r = await http.post(f'https://{self.host}/auth/token', data={'username': self.user, 'password': self.password})
            cookie = '; '.join(f'{k}={v}' for k, v in r.cookies.items())
        if not cookie:
            raise SystemExit('login refused')
        self.ws = await websockets.connect(f'wss://{self.host}/ws', ssl=ctx, additional_headers={'Cookie': cookie}, max_size=None)
        self.task = asyncio.create_task(self._pump())
        return self

    async def __aexit__(self, *a):
        self.task.cancel()
        await self.ws.close()

    async def _pump(self):
        async for raw in self.ws:
            msg = json.loads(raw)
            for w in list(self.waiters):
                if w[0](msg):
                    w[1].set_result(msg)
                    self.waiters.remove(w)

    async def send(self, target, **args):
        await self.ws.send(json.dumps({'target': target, **args}))

    async def call(self, target, reply=None, timeout=20, **args):
        fut = asyncio.get_running_loop().create_future()
        self.waiters.append((lambda m: m.get('target') == (reply or target), fut))
        await self.send(target, **args)
        return await asyncio.wait_for(fut, timeout)


def local_ip_towards(host):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    s.connect((host, 9))
    ip = s.getsockname()[0]
    s.close()
    return ip


def wait_event(name, timeout, after=0):
    end = time.time() + timeout
    while time.time() < end:
        with EVENT_LOCK:
            for e in EVENTS:
                if e['event'] == name and e['t'] >= after:
                    return e
        time.sleep(0.5)
    return None


async def run(args, password):
    ssh = os.path.join(HERE, 'ssh-run.sh')
    target = f'{args.user}@{args.host}'
    os.environ['OTA_PASSWORD'] = password
    manifest = json.load(open(os.path.join(args.videos, 'manifest.json')))
    names = [c['name'] for c in manifest if not args.only or c['name'] in args.only.split(',')]
    ncpu = int(subprocess.run([ssh, target, 'nproc'], capture_output=True, text=True, timeout=60).stdout.strip() or 1)
    bind = args.bind or local_ip_towards(args.host)
    srv = ThreadingHTTPServer((bind, args.port), make_handler(args.videos))
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    sampler = Sampler(ssh, target)
    url = f'http://{bind}:{args.port}/decode.html?sec={args.seconds}&base={args.baseline}&only={",".join(names)}' + ('&rp=off' if args.no_remote_playback else '')
    async with Api(args.host, args.user, password) as api:
        views = (await api.call('Viewers/list'))['viewers']
        viewer = next(iter(views), None)
        if viewer is None or not views[viewer].get('windows'):
            raise SystemExit('this board has no viewer window (no screen connected?): nothing to play on')
        window = views[viewer]['windows'][0]
        win, before = window['window_id'], window.get('assigned_playlist')
        reply = await api.call('Scheduler/create_playlist', reply='Scheduler/playlists', name='decode-bench')
        playlist = next(p['playlist_id'] for p in reply['playlists'] if p['name'] == 'decode-bench')
        try:
            await api.send('Scheduler/add_url_assets', items=[{'url': url, 'name': 'decode-bench', 'duration': 3600, 'media_type': 0}], playlist_id=playlist)
            await asyncio.sleep(2)
            items = (await api.call('Scheduler/assets', playlist_id=playlist)).get('items', [])
            await api.send('Scheduler/edit_asset', uuid=items[0]['uuid'], playlist_id=playlist, enabled=True, duration=3600)
            await asyncio.sleep(1)
            t_assign = time.time()
            await api.send('Viewers/assign_playlist', viewer_id=viewer, window_id=win, playlist_id=playlist)
            hello = await asyncio.get_running_loop().run_in_executor(None, wait_event, 'hello', 90, t_assign)
            if not hello:
                raise SystemExit('the viewer did not load the page (no screen or window on this board?)')
            total = args.baseline + len(names) * (args.seconds + 20) + 60
            done = await asyncio.get_running_loop().run_in_executor(None, wait_event, 'done', total, t_assign)
            if not done:
                print('warning: the run did not finish in time', file=sys.stderr)
        finally:
            if before:
                await api.send('Viewers/assign_playlist', viewer_id=viewer, window_id=win, playlist_id=before)
            else:
                await api.send('Viewers/unassign_playlist', viewer_id=viewer, window_id=win)
            await asyncio.sleep(2)
            await api.send('Scheduler/delete_playlist', playlist_id=playlist)
            await asyncio.sleep(1)
    sampler.close()
    srv.shutdown()
    return summarize(ncpu, sampler)


def summarize(ncpu, sampler):
    with EVENT_LOCK:
        ev = list(EVENTS)
    first = lambda name, clip=None: next((e for e in ev if e['event'] == name and (clip is None or e.get('clip') == clip)), None)
    hello = first('hello') or {}
    b0, b1 = first('baseline_start'), first('baseline_end')
    base, base_temp = sampler.window(b0['t'], b1['t']) if b0 and b1 else (None, None)
    rows = []
    for c in [e['clip'] for e in ev if e['event'] == 'caps']:
        caps, st, en = first('caps', c), first('measure_start', c), first('end', c)
        row = {'clip': c, 'canPlayType': caps.get('canPlayType'), 'supported': caps.get('supported'), 'smooth': caps.get('smooth'),
               'powerEfficient': caps.get('powerEfficient')}
        bad = first('unplayable', c)
        if bad:
            row['unplayable'] = bad.get('error')
        if en and st:
            busy, temp = sampler.window(st['t'], en['t'])
            row.update(fps=en['fps'], shown=en['shown'], total=en['total'], dropped=en['dropped'], worstGapMs=en['worstGapMs'],
                       cores=None if busy is None else round(busy * ncpu, 2), net_cores=None if busy is None or base is None else round((busy - base) * ncpu, 2),
                       temp_c=None if temp is None else round(temp, 1))
        rows.append(row)
    return {'ua': hello.get('ua'), 'screen': hello.get('screen'), 'dpr': hello.get('dpr'), 'ncpu': ncpu,
            'baseline_cores': None if base is None else round(base * ncpu, 2), 'baseline_temp_c': base_temp, 'clips': rows}


def show(res):
    print(f"\n{res['ua']}\nscreen {res['screen']} (dpr {res['dpr']}), {res['ncpu']} cores, idle baseline {res['baseline_cores']} cores, {res['baseline_temp_c'] and round(res['baseline_temp_c'], 1)} C\n")
    print(f"{'clip':14} {'canPlay':9} {'supp':5} {'smooth':6} {'eff':5} {'fps':>6} {'drop':>9} {'gap ms':>7} {'cores':>6} {'net':>6} {'C':>5}")
    for r in res['clips']:
        drop = f"{r['dropped']}/{r['total']}" if 'dropped' in r else '-'
        print(f"{r['clip']:14} {str(r['canPlayType']) or '-':9} {str(r['supported'])[:5]:5} {str(r['smooth'])[:6]:6} {str(r['powerEfficient'])[:5]:5} "
              f"{r.get('fps', '-'):>6} {drop:>9} {r.get('worstGapMs', '-'):>7} {r.get('cores', '-'):>6} {r.get('net_cores', '-'):>6} {r.get('temp_c', '-'):>5}"
              + (f"  UNPLAYABLE: {r['unplayable']}" if 'unplayable' in r else ''))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--host', required=True)
    ap.add_argument('--user', default='admin')
    ap.add_argument('--password-file', required=True)
    ap.add_argument('--videos', required=True)
    ap.add_argument('--seconds', type=int, default=12)
    ap.add_argument('--baseline', type=int, default=8)
    ap.add_argument('--only', default='')
    ap.add_argument('--no-remote-playback', action='store_true', help='set disableRemotePlayback on the test video')
    ap.add_argument('--bind', default='')
    ap.add_argument('--port', type=int, default=8097)
    ap.add_argument('--out', default='')
    args = ap.parse_args()
    password = open(args.password_file).read().strip()
    res = asyncio.run(run(args, password))
    show(res)
    if args.out:
        json.dump(res, open(args.out, 'w'), indent=1)


if __name__ == '__main__':
    main()
