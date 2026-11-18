#!/usr/bin/env python3
"""
Orlin Pi server
Serves the web dashboard and handles habit/task writes with Mac sync.

Edit CONFIG below, then:
  python3 pi_server.py          # port 8080
  python3 pi_server.py 80       # port 80 (needs sudo)
"""

import gzip
import json
import os
import subprocess
import sys
import tempfile
import threading
import time as _time
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, HTTPServer
from socketserver import ThreadingMixIn
from pathlib import Path
from urllib.parse import urlparse

# ── CONFIG ────────────────────────────────────────────────────────────────────
# Pi paths (defaults assume ~/orlin/)
DATA_DIR = Path.home() / 'orlin' / 'data'
WEB_DIR  = Path.home() / 'orlin' / 'web'

# Mac SSH target — set these after running setup_ssh.sh
# Leave MAC_HOST empty to disable write-back sync.
MAC_USER = ''          # e.g. 'andre'
MAC_HOST = ''          # e.g. 'andres-mac.local' or '192.168.1.5'
MAC_DATA = ''          # e.g. '/Users/andre/Documents/orlin/data'
# ─────────────────────────────────────────────────────────────────────────────

# ── OPTIONAL CONFIG FILE ──────────────────────────────────────────────────────
# ~/orlin/sync/pi_server.conf: KEY=VALUE lines (no spaces around =, no quotes)
# Keys: MAC_USER, MAC_HOST, MAC_DATA
# This file is never committed; create it once on the Pi so scp deployments
# of pi_server.py never wipe these values.
_conf_file = Path.home() / 'orlin' / 'sync' / 'pi_server.conf'
if _conf_file.exists():
    for _line in _conf_file.read_text().splitlines():
        _line = _line.strip()
        if not _line or _line.startswith('#') or '=' not in _line:
            continue
        _k, _v = _line.split('=', 1)
        _k = _k.strip(); _v = _v.strip()
        if _k == 'MAC_USER': MAC_USER = _v
        elif _k == 'MAC_HOST': MAC_HOST = _v
        elif _k == 'MAC_DATA': MAC_DATA = _v
# ─────────────────────────────────────────────────────────────────────────────

MIME = {
    'json': 'application/json',
    'ics':  'text/calendar',
    'html': 'text/html',
    'js':   'text/javascript',
    'css':  'text/css',
    'png':  'image/png',
    'ico':  'image/x-icon',
}


def _mime(name: str) -> str:
    ext = name.rsplit('.', 1)[-1].lower() if '.' in name else ''
    return MIME.get(ext, 'application/octet-stream')


def _atomic_write(path: Path, text: str) -> None:
    """Write via tmp+rename so a crash never leaves a half-written file."""
    path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=path.name + '.tmp')
    try:
        with os.fdopen(fd, 'w') as f:
            f.write(text)
        os.replace(tmp, path)
    except Exception:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


def _sync_file_to_mac(rel: str) -> None:
    """Push one file back to the Mac asynchronously (best-effort)."""
    if not MAC_HOST or not MAC_USER or not MAC_DATA:
        return
    src = str(DATA_DIR / rel)
    dst = f'{MAC_USER}@{MAC_HOST}:{MAC_DATA}/{rel}'

    def _run():
        try:
            subprocess.run(
                ['rsync', '-az', '--timeout=10', src, dst],
                timeout=15, capture_output=True,
            )
        except Exception:
            pass

    threading.Thread(target=_run, daemon=True).start()


def _merge_habits(pi_habits: list, mac_habits: list) -> list:
    """Merge habits: Mac is authoritative for metadata; keep any entry from either side."""
    mac_map = {h.get('name'): h for h in mac_habits}
    pi_map  = {h.get('name'): h for h in pi_habits}
    result = []
    seen = set()
    for h in mac_habits:
        name = h.get('name')
        seen.add(name)
        pi_h = pi_map.get(name)
        if pi_h is None:
            result.append(h)
            continue
        mac_entries = h.get('entries', {})
        pi_entries  = pi_h.get('entries', {})
        merged = dict(mac_entries)
        for date, entry in pi_entries.items():
            if date not in merged:
                merged[date] = entry
            else:
                # Both have this date — keep higher value (safe for check and measure)
                mac_v = merged[date].get('v', 0)
                pi_v  = entry.get('v', 0)
                if pi_v > mac_v:
                    merged[date] = entry
        combined = dict(h)
        combined['entries'] = merged
        result.append(combined)
    # Habits that exist only on Pi (created from phone, not yet on Mac)
    for h in pi_habits:
        if h.get('name') not in seen:
            result.append(h)
    return result


def _pull_from_mac() -> str:
    """Rsync Mac data → Pi data, then merge habits so no phone ticks are lost."""
    if not MAC_HOST or not MAC_USER or not MAC_DATA:
        return 'sync disabled (MAC_HOST not set)'
    # Save Pi's current habits before rsync overwrites them
    habits_path = DATA_DIR / 'habits.json'
    pi_habits_before: list = []
    if habits_path.exists():
        try:
            pi_habits_before = json.loads(habits_path.read_text())
        except Exception:
            pass
    src = f'{MAC_USER}@{MAC_HOST}:{MAC_DATA}/'
    dst = str(DATA_DIR) + '/'
    try:
        r = subprocess.run(
            ['rsync', '-az', '--timeout=15', '--exclude=cache/', src, dst],
            timeout=20, capture_output=True, text=True,
        )
        if r.returncode != 0:
            return r.stderr.strip() or 'rsync error'
    except Exception as e:
        return str(e)
    # Merge Pi's pre-sync habits back so phone ticks survive
    if pi_habits_before and habits_path.exists():
        try:
            mac_habits = json.loads(habits_path.read_text())
            merged = _merge_habits(pi_habits_before, mac_habits)
            _atomic_write(habits_path, json.dumps(merged, indent=1, ensure_ascii=False))
        except Exception:
            pass  # merge failed — rsync result still on disk, no data lost
    return 'ok'


def _load_habits() -> list:
    p = DATA_DIR / 'habits.json'
    if not p.exists():
        return []
    return json.loads(p.read_text())


def _save_habits(habits: list) -> None:
    _atomic_write(DATA_DIR / 'habits.json',
                  json.dumps(habits, indent=1, ensure_ascii=False))


def _toggle_habit(name: str, date: str) -> None:
    habits = _load_habits()
    for h in habits:
        if h.get('name') == name:
            entries = h.setdefault('entries', {})
            if date in entries:
                del entries[date]
            else:
                # Check habits: v=1; goal habits: v=goal (or 1 if no goal)
                goal = h.get('goal') or 1
                unit = (h.get('unit') or '').lower()
                is_check = (goal <= 1) and not unit
                entries[date] = {'v': 1.0 if is_check else float(goal)}
            break
    _save_habits(habits)
    _sync_file_to_mac('habits.json')


def _load_tasks() -> list:
    p = DATA_DIR / 'tasks.json'
    if not p.exists():
        return []
    return json.loads(p.read_text())


def _save_tasks(tasks: list) -> None:
    _atomic_write(DATA_DIR / 'tasks.json',
                  json.dumps(tasks, indent=1, ensure_ascii=False))


def _step_habit(name: str, date: str, delta: float) -> None:
    habits = _load_habits()
    for h in habits:
        if h.get('name') == name:
            entries = h.setdefault('entries', {})
            current = (entries.get(date) or {}).get('v', 0.0)
            new_val = max(0.0, current + delta)
            if new_val == 0.0:
                entries.pop(date, None)
            else:
                entries[date] = {'v': new_val}
            break
    _save_habits(habits)
    _sync_file_to_mac('habits.json')


def _toggle_task(task_id: str, today: str) -> None:
    tasks = _load_tasks()
    for t in tasks:
        if t.get('id') == task_id:
            if t.get('doneOn'):
                t.pop('doneOn', None)
            else:
                t['doneOn'] = today
            break
    _save_tasks(tasks)
    _sync_file_to_mac('tasks.json')


def _add_task(title: str) -> None:
    today = datetime.now(timezone.utc).strftime('%Y-%m-%d')
    task_id = str(int(_time.time() * 1000))
    tasks = _load_tasks()
    tasks.insert(0, {'id': task_id, 'title': title, 'created': today})
    _save_tasks(tasks)
    _sync_file_to_mac('tasks.json')


def _add_habit(name: str, emoji: str, goal: float, unit: str) -> None:
    habits = _load_habits()
    if any(h.get('name') == name for h in habits):
        raise ValueError(f'habit "{name}" already exists')
    habits.append({'name': name, 'quit': False, 'unit': unit, 'goal': goal, 'emoji': emoji, 'entries': {}})
    _save_habits(habits)
    _sync_file_to_mac('habits.json')


def _add_study_session(start: str, minutes: int) -> None:
    p = DATA_DIR / 'study_sessions.json'
    sessions: list = json.loads(p.read_text()) if p.exists() else []
    sessions.append({'start': start, 'minutes': minutes})
    sessions.sort(key=lambda s: s.get('start', ''), reverse=True)
    _atomic_write(p, json.dumps(sessions, indent=1, ensure_ascii=False))
    _sync_file_to_mac('study_sessions.json')


def _add_event(title: str, start: str, end: str = '', color: str = '') -> None:
    event_id = str(int(_time.time() * 1000))
    events_path = DATA_DIR / 'events.json'
    events: list = []
    if events_path.exists():
        try:
            events = json.loads(events_path.read_text())
        except Exception:
            events = []
    ev: dict = {'id': event_id, 'title': title, 'start': start}
    if end:
        ev['end'] = end
    if color:
        ev['color'] = color
    events.append(ev)
    _atomic_write(events_path, json.dumps(events, indent=1, ensure_ascii=False))
    _sync_file_to_mac('events.json')


class _ThreadingServer(ThreadingMixIn, HTTPServer):
    daemon_threads = True


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass  # silence access log; errors still print

    def log_error(self, fmt, *args):
        sys.stderr.write(f'[orlin] {fmt % args}\n')

    # ── routing ───────────────────────────────────────────────────────────────

    def do_OPTIONS(self):
        self._cors(200)

    def do_GET(self):
        path = urlparse(self.path).path.rstrip('/')

        if path in ('', '/index.html'):
            self._file(WEB_DIR / 'index.html', 'text/html')
        elif path == '/manifest.json':
            self._file(WEB_DIR / 'manifest.json', 'application/manifest+json')
        elif path == '/icon.svg':
            self._file(WEB_DIR / 'icon.svg', 'image/svg+xml')
        elif path.startswith('/data/'):
            rel = path[6:]
            if '..' in rel:
                self._err(400, 'bad path')
                return
            self._file(DATA_DIR / rel, _mime(rel))
        elif path == '/api/ping':
            self._json({'ok': True})
        elif path == '/api/sync':
            result = _pull_from_mac()
            self._json({'ok': result == 'ok', 'result': result})
        elif path == '/api/all':
            try:
                def _read(name):
                    p = DATA_DIR / name
                    return json.loads(p.read_text()) if p.exists() else None
                today = datetime.now(timezone.utc).strftime('%Y-%m-%d')
                # Strip habit history — only send today's entry
                raw_habits = _read('habits.json') or []
                slim_habits = []
                for h in raw_habits:
                    sh = {k: v for k, v in h.items() if k != 'entries'}
                    entries = h.get('entries', {})
                    slim_entries = {}
                    if today in entries:
                        slim_entries[today] = entries[today]
                    if entries:
                        last_key = max(entries.keys())
                        if last_key != today:
                            slim_entries[last_key] = entries[last_key]
                    sh['entries'] = slim_entries
                    slim_habits.append(sh)
                # Read iCal cache files
                cache_dir = DATA_DIR / 'cache'
                ical_cache = {}
                if cache_dir.exists():
                    for f in cache_dir.iterdir():
                        if f.name.startswith('calendar_') and f.name.endswith('.ics'):
                            feed_id = f.name[len('calendar_'):-len('.ics')]
                            ical_cache[feed_id] = f.read_text()
                self._json({
                    'habits':   slim_habits,
                    'tasks':    _read('tasks.json') or [],
                    'settings': _read('settings.json') or {},
                    'events':   _read('events.json') or [],
                    'ical':     ical_cache,
                })
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/notes':
            notes_dir = DATA_DIR / 'notes'
            if not notes_dir.exists():
                self._json([])
                return
            files = sorted(p.name for p in notes_dir.iterdir()
                           if p.is_file() and p.suffix == '.md')
            self._json(files)
        else:
            self._err(404, 'not found')

    def do_POST(self):
        path = urlparse(self.path).path
        body = self._body()

        if path == '/api/tick':
            name = body.get('name', '').strip()
            date = body.get('date', '').strip()
            if not name or not date:
                self._err(400, 'name and date required')
                return
            try:
                _toggle_habit(name, date)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))

        elif path == '/api/task':
            task_id = body.get('id', '').strip()
            today   = body.get('today', '').strip()
            if not task_id or not today:
                self._err(400, 'id and today required')
                return
            try:
                _toggle_task(task_id, today)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))

        elif path == '/api/habit/step':
            name  = body.get('name', '').strip()
            date  = body.get('date', '').strip()
            delta = body.get('delta')
            if not name or not date or delta is None:
                self._err(400, 'name, date and delta required')
                return
            try:
                _step_habit(name, date, float(delta))
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))

        elif path == '/api/task/delete':
            task_id = body.get('id', '').strip()
            if not task_id:
                self._err(400, 'id required')
                return
            try:
                tasks = _load_tasks()
                tasks = [t for t in tasks if t.get('id') != task_id]
                _save_tasks(tasks)
                _sync_file_to_mac('tasks.json')
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))

        elif path == '/api/task/add':
            title = body.get('title', '').strip()
            if not title:
                self._err(400, 'title required')
                return
            try:
                _add_task(title)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))

        elif path == '/api/habit/add':
            name  = body.get('name', '').strip()
            emoji = body.get('emoji', '').strip()
            goal  = body.get('goal', 1)
            unit  = body.get('unit', '').strip()
            if not name:
                self._err(400, 'name required')
                return
            try:
                _add_habit(name, emoji, float(goal), unit)
                self._json({'ok': True})
            except ValueError as e:
                self._err(400, str(e))
            except Exception as e:
                self._err(500, str(e))

        elif path == '/api/event/add':
            title = body.get('title', '').strip()
            start = body.get('start', '').strip()
            end   = body.get('end', '').strip()
            color = body.get('color', '').strip()
            if not title or not start:
                self._err(400, 'title and start required')
                return
            try:
                _add_event(title, start, end, color)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))

        elif path == '/api/study/session':
            start2   = body.get('start', '').strip()
            minutes = body.get('minutes')
            if not start2 or minutes is None:
                self._err(400, 'start and minutes required')
                return
            try:
                _add_study_session(start2, int(minutes))
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))

        else:
            self._err(404, 'not found')

    # ── helpers ───────────────────────────────────────────────────────────────

    def _body(self) -> dict:
        try:
            length = int(self.headers.get('Content-Length', 0))
            return json.loads(self.rfile.read(length)) if length else {}
        except Exception:
            return {}

    def _accepts_gzip(self) -> bool:
        return 'gzip' in self.headers.get('Accept-Encoding', '')

    def _file(self, p: Path, ct: str) -> None:
        try:
            data = p.read_bytes()
            if self._accepts_gzip():
                data = gzip.compress(data, compresslevel=6)
                self._cors(200)
                self.send_header('Content-Type', ct)
                self.send_header('Content-Encoding', 'gzip')
            else:
                self._cors(200)
                self.send_header('Content-Type', ct)
            self.send_header('Content-Length', str(len(data)))
            self.end_headers()
            self.wfile.write(data)
        except FileNotFoundError:
            self._err(404, 'file not found')

    def _json(self, obj: dict, code: int = 200) -> None:
        data = json.dumps(obj).encode()
        if self._accepts_gzip():
            data = gzip.compress(data, compresslevel=6)
            self._cors(code)
            self.send_header('Content-Type', 'application/json')
            self.send_header('Content-Encoding', 'gzip')
        else:
            self._cors(code)
            self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def _err(self, code: int, msg: str) -> None:
        self._json({'ok': False, 'error': msg}, code)

    def _cors(self, code: int) -> None:
        self.send_response(code)
        self.send_header('Access-Control-Allow-Origin', '*')
        self.send_header('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
        self.send_header('Access-Control-Allow-Headers', 'Content-Type')


if __name__ == '__main__':
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8080
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    WEB_DIR.mkdir(parents=True, exist_ok=True)
    print(f'Orlin server  http://0.0.0.0:{port}')
    print(f'  data  → {DATA_DIR}')
    print(f'  web   → {WEB_DIR}')
    if not MAC_HOST:
        print('  sync  → disabled (set MAC_USER/MAC_HOST/MAC_DATA in pi_server.py)')
    else:
        print(f'  sync  → {MAC_USER}@{MAC_HOST}:{MAC_DATA}')
    try:
        _ThreadingServer(('', port), Handler).serve_forever()
    except KeyboardInterrupt:
        print('\nstopped')
