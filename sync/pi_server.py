#!/usr/bin/env python3
"""
Orlin Pi server
Serves the web dashboard and handles habit/task writes with Mac sync.

Edit CONFIG below, then:
  python3 pi_server.py          # port 8080
  python3 pi_server.py 80       # port 80 (needs sudo)
"""

import gzip
import hashlib
import hmac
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
MAC_DATA = ''          # e.g. '/Users/andre/Documents/projects/orlin/data'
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
    'jpg':  'image/jpeg',
    'jpeg': 'image/jpeg',
    'gif':  'image/gif',
    'webp': 'image/webp',
    'md':   'text/markdown; charset=utf-8',
    'ico':  'image/x-icon',
}


def _mime(name: str) -> str:
    ext = name.rsplit('.', 1)[-1].lower() if '.' in name else ''
    return MIME.get(ext, 'application/octet-stream')


# ── record-level sync to the Mac ─────────────────────────────────────────────
# A JSON data file changed here is not copied over the Mac's file (that lost
# Mac changes made meanwhile, or lost the phone's if the Mac saved first).
# Instead each write leaves a patch with only what changed, data/inbox/<n>.json:
#   {"file": "habits.json", "ops": [[path, value], [path]]}   ([path] = delete)
# A path step is a dict key, or ["@", field, value] for the item of a list of
# records whose `field` is `value` (records keyed by id / name / start / date / code),
# or ["#", value] for one value in a list of plain values (set: [path, true] adds it).
# The Mac app applies patches to its own copy (AppState._applyInbox).
_KEY_FIELDS = ('id', 'name', 'start', 'date', 'code')


def _list_key(a: list, b: list):
    items = a + b
    if not items or not all(isinstance(x, dict) for x in items):
        return None
    for f in _KEY_FIELDS:
        if all(f in x for x in items):
            va = [x[f] for x in a]; vb = [x[f] for x in b]
            if len(set(map(json.dumps, va))) == len(va) and len(set(map(json.dumps, vb))) == len(vb):
                return f
    return None


def _diff(a, b, path: list, out: list) -> None:
    if a == b:
        return
    if isinstance(a, dict) and isinstance(b, dict):
        for k in list(a.keys()) + [k for k in b.keys() if k not in a]:
            if k not in b:
                out.append([path + [k]])
            elif k not in a:
                out.append([path + [k], b[k]])
            else:
                _diff(a[k], b[k], path + [k], out)
        return
    if isinstance(a, list) and isinstance(b, list):
        # Lists of distinct plain values (pinned notes, tags, parts done) are sets:
        # ["#", v] adds or removes one value, so both sides' additions survive.
        scal = (str, int, float, bool)
        if all(isinstance(x, scal) for x in a + b) and len(set(a)) == len(a) and len(set(b)) == len(b):
            for v in a:
                if v not in b:
                    out.append([path + [['#', v]]])
            for v in b:
                if v not in a:
                    out.append([path + [['#', v]], True])
            return
        f = _list_key(a, b)
        if f:
            ka = {json.dumps(x[f]): x for x in a}
            kb = {json.dumps(x[f]): x for x in b}
            for k, x in ka.items():
                step = ['@', f, x[f]]
                if k not in kb:
                    out.append([path + [step]])
                else:
                    _diff(x, kb[k], path + [step], out)
            for k, x in kb.items():
                if k not in ka:
                    out.append([path + [['@', f, x[f]]], x])
            return
    out.append([path, b])


_patch_seq = 0


def _write_patch(rel: str, old_text, new_text: str) -> None:
    """Leaves a patch for the Mac with what changed in data file [rel]."""
    global _patch_seq
    try:
        old = json.loads(old_text) if old_text else None
        new = json.loads(new_text)
    except Exception:
        return
    ops: list = []
    # A file new here is diffed against an empty one, so the Mac's copy (if it
    # has one) only gains records, never gets replaced.
    if old is None:
        old = {} if isinstance(new, dict) else [] if isinstance(new, list) else None
    _diff(old, new, [], ops)
    if not ops:
        return
    _patch_seq += 1
    name = f'{_time.time_ns()}-{os.getpid()}-{_patch_seq}.json'
    prel = f'inbox/{name}'
    p = DATA_DIR / prel
    p.parent.mkdir(parents=True, exist_ok=True)
    tmp = p.with_suffix('.part')
    tmp.write_text(json.dumps({'file': rel, 'ops': ops}, ensure_ascii=False))
    os.replace(tmp, p)
    _sync_file_to_mac(prel)


def _atomic_write(path: Path, text: str) -> None:
    """Write via tmp+rename so a crash never leaves a half-written file.
    A JSON data file also leaves a patch for the Mac (see above)."""
    rel = None
    try:
        r = path.resolve().relative_to(DATA_DIR.resolve()).as_posix()
        if r.endswith('.json') and '/' not in r:
            rel = r
    except ValueError:
        pass
    old_text = None
    if rel:
        try:
            old_text = path.read_text()
        except OSError:
            old_text = None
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
    if rel:
        try:
            _write_patch(rel, old_text, text)
        except Exception as e:
            sys.stderr.write(f'[orlin] patch for {rel} failed: {e}\n')


# Files written here that haven't reached the Mac yet (it was asleep or away).
# Kept on disk so a restart doesn't forget them; retried every 30 s, and the
# Mac's sync script pulls them before it pushes (see sync/mac_to_pi.sh).
PENDING_FILE = DATA_DIR.parent / 'sync' / 'pending.json'
_pending_lock = threading.Lock()


def _pending() -> set:
    try:
        return set(json.loads(PENDING_FILE.read_text()))
    except Exception:
        return set()


def _set_pending(rel: str, waiting: bool) -> None:
    with _pending_lock:
        p = _pending()
        if waiting == (rel in p):
            return
        (p.add if waiting else p.discard)(rel)
        _atomic_write(PENDING_FILE, json.dumps(sorted(p)))


def _push_to_mac(rel: str) -> bool:
    """rsync one file to the Mac. --update: never replace a newer Mac copy."""
    try:
        r = subprocess.run(
            ['rsync', '-az', '--update', '--timeout=10', str(DATA_DIR / rel),
             f'{MAC_USER}@{MAC_HOST}:{MAC_DATA}/{rel}'],
            timeout=15, capture_output=True,
        )
        return r.returncode == 0
    except Exception:
        return False


def _sync_file_to_mac(rel: str) -> None:
    """Push one file back to the Mac in the background. If that fails it is
    remembered and retried until it gets there. Top-level JSON data files are
    not pushed: their patches in inbox/ are (record-level merge on the Mac)."""
    if not MAC_HOST or not MAC_USER or not MAC_DATA:
        return
    if rel.endswith('.json') and '/' not in rel:
        return
    _set_pending(rel, True)

    def _run():
        if _push_to_mac(rel):
            _set_pending(rel, False)
            _drop_sent_patch(rel)

    threading.Thread(target=_run, daemon=True).start()


def _drop_sent_patch(rel: str) -> None:
    """A patch is only needed until the Mac has it (it applies and deletes its copy)."""
    if rel.startswith('inbox/'):
        try:
            (DATA_DIR / rel).unlink()
        except OSError:
            pass


def _retry_pending_loop() -> None:
    while True:
        _time.sleep(30)
        if not MAC_HOST:
            continue
        for rel in sorted(_pending()):
            if rel.endswith('.json') and '/' not in rel:
                _set_pending(rel, False)  # whole data files aren't pushed any more (patches are)
            elif not (DATA_DIR / rel).exists():
                _set_pending(rel, False)
            elif _push_to_mac(rel):
                _set_pending(rel, False)
                _drop_sent_patch(rel)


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
            # --update: a file the phone changed here more recently than the
            # Mac's copy is kept (it is still on its way to the Mac).
            ['rsync', '-az', '--update', '--timeout=15', '--exclude=cache/', src, dst],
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
            # Check habits: v=1; goal habits: v=goal (or 1 if no goal). A day
            # part-way there is filled to the goal and remembers its value in 'b';
            # unticking goes back to that value (like the Mac's toggleOn).
            goal = h.get('goal') or 1
            unit = (h.get('unit') or '').lower()
            is_check = (goal <= 1) and not unit
            target = 1.0 if is_check else float(goal)
            old = entries.get(date)
            done = old is not None and (old.get('v', 0) >= target or (h.get('quit') and old.get('v', 0) <= target))
            if done:
                before = old.get('b')
                if before:
                    entries[date] = {k: v for k, v in old.items() if k not in ('b', 'p')}
                    entries[date]['v'] = float(before)
                elif old.get('m'):
                    entries[date] = {'v': 0.0, 'm': old['m']}
                else:
                    del entries[date]
            else:
                new = {'v': target}
                if old and old.get('m'):
                    new['m'] = old['m']
                if old and old.get('v', 0) > 0 and not is_check:
                    new['b'] = float(old['v'])
                if _uses_parts(h, date):  # a full tick ticks every part
                    new['v'] = float(len(h['parts']))
                    new['p'] = list(h['parts'])
                entries[date] = new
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
            old = entries.get(date) or {}
            new_val = max(0.0, old.get('v', 0.0) + delta)
            if new_val == 0.0 and not old.get('m'):
                entries.pop(date, None)
            else:
                e = {'v': new_val}
                if old.get('m'): e['m'] = old['m']
                if old.get('p'): e['p'] = old['p']
                entries[date] = e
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
                # Done means every part is done (like the Mac's toggleTask).
                for p in t.get('parts') or []:
                    p['d'] = True
            break
    _save_tasks(tasks)
    _sync_file_to_mac('tasks.json')


def _toggle_task_part(task_id: str, i: int, today: str) -> None:
    """Ticks or unticks part i. The last part ticked finishes the task;
    unticking a part of a done task reopens it (Mac toggleTaskPart)."""
    tasks = _load_tasks()
    for t in tasks:
        if t.get('id') == task_id:
            parts = t.get('parts') or []
            if not 0 <= i < len(parts):
                raise ValueError('no such part')
            p = parts[i]
            if p.get('d'):
                p.pop('d', None)
                t.pop('doneOn', None)
            else:
                p['d'] = True
                if all(x.get('d') for x in parts):
                    t['doneOn'] = today
            break
    else:
        raise ValueError('task not found')
    _save_tasks(tasks)
    _sync_file_to_mac('tasks.json')


def _add_task(title: str, task_id: str = '', created: str = '') -> None:
    """The phone sends its own id and day, so a task added offline and ticked
    before it reached the Pi is still the same task when both arrive."""
    today = created if _re.match(r'^\d{4}-\d{2}-\d{2}$', created or '') else datetime.now(timezone.utc).strftime('%Y-%m-%d')
    task_id = task_id if _re.match(r'^[\w-]{1,40}$', task_id or '') else str(int(_time.time() * 1000))
    tasks = _load_tasks()
    if any(t.get('id') == task_id for t in tasks):
        return
    tasks.insert(0, {'id': task_id, 'title': title, 'created': today})
    _save_tasks(tasks)
    _sync_file_to_mac('tasks.json')


def _habit_period(body) -> tuple:
    """period / target from a request, like Habit.fromJson: day / 1 unless week or month (1-7 / 1-31)."""
    period = body.get('period') if body.get('period') in ('day', 'week', 'month') else 'day'
    try: target = int(body.get('target') or 1)
    except (TypeError, ValueError): target = 1
    if period == 'day': return 'day', 1
    # Days a week / month on which the daily goal is met.
    return period, max(1, min(7 if period == 'week' else 31, target))


def _add_habit(name: str, emoji: str, goal: float, unit: str, period: str = 'day', target: int = 1) -> None:
    habits = _load_habits()
    if any(h.get('name') == name for h in habits):
        raise ValueError(f'habit "{name}" already exists')
    habits.append({'name': name, 'quit': False, 'unit': unit, 'goal': goal, 'emoji': emoji, 'entries': {},
                   'period': period, 'target': target})
    _save_habits(habits)
    _sync_file_to_mac('habits.json')


def _add_event(title: str, start: str, end: str = '', color='', extra=None) -> dict:
    """New Orlin event. Colour is stored as an ARGB int, like the Mac app
    (LocalEvent.fromJson reads it as int; a "#rrggbb" string would break it)."""
    ev: dict = {'id': str(int(_time.time() * 1000)), 'title': title, 'start': start}
    if end:
        ev['end'] = end
    extra = extra or {}
    if (extra.get('note') or '').strip():
        ev['note'] = extra['note'].strip()
    if extra.get('isDeadline'):
        ev['isDeadline'] = True
    rep = extra.get('repeat') or ''
    if rep in ('daily', 'weekdays', 'weekly', 'monthly', 'custom'):
        ev['repeat'] = rep
        if rep == 'custom':
            ev['every'] = max(1, int(extra.get('every') or 1))
            ev['unit'] = extra.get('unit') if extra.get('unit') in ('day', 'week', 'month') else 'week'
            wd = sorted({int(x) for x in (extra.get('weekdays') or []) if 1 <= int(x) <= 7})
            if wd and ev['unit'] == 'week': ev['weekdays'] = wd
    if isinstance(color, str) and _re.match(r'^#?[0-9a-fA-F]{6}$', color):
        ev['color'] = 0xFF000000 | int(color.lstrip('#'), 16)
    elif isinstance(color, int):
        ev['color'] = color
    _update_json('events.json', [], lambda evs: evs + [ev])
    return ev


def _add_study_session(start: str, minutes: int, habit: str = '', note: str = '') -> None:
    """Add a timed session. habit: the minutes habit it was for; Study (the
    default, and every older session) is stored without the key. note: the
    note the timer was started from."""
    s = {'start': start, 'minutes': minutes}
    if habit and habit != 'Study':
        s['habit'] = habit
    if note:
        s['note'] = note

    def fn(sessions):
        sessions.append(s)
        sessions.sort(key=lambda x: x.get('start', ''), reverse=True)
        return sessions
    _update_json('study_sessions.json', [], fn)


# ── notes ─────────────────────────────────────────────────────────────────────
# Same file format as the Mac app (lib/core/notes.dart): YAML-ish frontmatter
# (id, title, created, modified, folder) then a blank line and the markdown.
import re as _re
_NOTE_ID = _re.compile(r'^[0-9A-Za-z_-]{1,40}$')


def _now_iso() -> str:
    return datetime.now(timezone.utc).strftime('%Y-%m-%dT%H:%M:%S.%fZ')


def _parse_note(nid: str, text: str) -> dict:
    lines = text.split('\n')
    meta = {'id': nid, 'title': nid, 'folder': '', 'created': '', 'modified': ''}
    start = 0
    if lines and lines[0].strip() == '---':
        end = next((i for i in range(1, len(lines)) if lines[i].strip() == '---'), -1)
        if end > 0:
            for l in lines[1:end]:
                if ':' not in l:
                    continue
                k, v = l.split(':', 1)
                k, v = k.strip(), v.strip()
                if k in ('title', 'folder', 'created', 'modified'):
                    meta[k] = v
            start = end + 1
            if start < len(lines) and not lines[start].strip():
                start += 1
    meta['body'] = '\n'.join(lines[start:]).rstrip()
    return meta


def _note_text(n: dict) -> str:
    out = ['---', f"id: {n['id']}", f"title: {n['title']}".replace('\n', ' '),
           f"created: {n['created']}", f"modified: {n['modified']}"]
    if n.get('folder'):
        out.append(f"folder: {n['folder']}")
    out.append('---')
    text = '\n'.join(out) + '\n'
    if n.get('body'):
        text += '\n' + n['body']
    return text


def _list_notes() -> list:
    d = DATA_DIR / 'notes'
    if not d.exists():
        return []
    out = []
    for p in d.iterdir():
        if p.is_file() and p.suffix == '.md':
            try:
                n = _parse_note(p.stem, p.read_text())
            except Exception:
                continue
            body = n.pop('body')
            # Plain-text preview: drop markup, image tags and flag comments.
            prev = _re.sub(r'!\[[^\]]*\]\([^)]*\)|<!--.*?-->|</?kw>|</?u>|[#*`~>|\[\]⚑]', '', body)
            n['preview'] = ' '.join(prev.split())[:140]
            out.append(n)
    out.sort(key=lambda n: n.get('modified', ''), reverse=True)
    return out


def _save_note(b: dict):
    """Create or update a note. If [base] (the modified stamp the phone loaded)
    no longer matches the file, the note changed elsewhere: refuse and return
    the current version so nothing is overwritten."""
    title = (b.get('title') or '').strip().replace('\n', ' ') or 'Untitled'
    folder = (b.get('folder') or '').strip().replace('\n', ' ')
    body = (b.get('body') or '').replace('\r\n', '\n').rstrip()
    nid = (b.get('id') or '').strip()
    d = DATA_DIR / 'notes'
    if nid:
        if not _NOTE_ID.match(nid):
            raise ValueError('bad id')
        p = d / f'{nid}.md'
        if not p.exists():
            raise ValueError('no such note')
        cur = _parse_note(nid, p.read_text())
        base = b.get('base')
        if base and base != cur['modified']:
            return cur, True
        created = cur['created'] or _now_iso()
    else:
        nid = str(int(_time.time() * 1000))
        p = d / f'{nid}.md'
        created = _now_iso()
    n = {'id': nid, 'title': title, 'folder': folder, 'created': created,
         'modified': _now_iso(), 'body': body}
    _atomic_write(p, _note_text(n))
    _sync_file_to_mac(f'notes/{nid}.md')
    return n, False


# ── generic data files (web tabs) ────────────────────────────────────────────
# Files the web page may read through /api/data. Writes go through the specific
# endpoints below, each a read-modify-write of the freshest copy.
_READABLE = {
    'habits': 'habits.json', 'gym': 'gym.json', 'weight': 'weight.json',
    'water': 'water.json', 'paychecks': 'paychecks.json', 'flashcards': 'flashcards.json',
    'flashcard_decks': 'flashcard_decks.json', 'review_log': 'review_log.json',
    'reselling': 'reselling.json', 'settings': 'settings.json', 'goals': 'goals.json',
    'study_sessions': 'study_sessions.json', 'habit_order': 'habit_order.json',
    'cards_to_write': 'cards_to_write.json',
    'rota': 'cache/rota_current.json', 'health_settings': 'health_settings.json',
    'favourite_foods': 'favourite_foods.json', 'exams': 'exams.json', 'calories': 'calories.json',
    'routines': 'cache/routines.json',
}
_file_lock = threading.Lock()


_mac_down_until = 0.0


def _pull_file(rel: str) -> None:
    """Fetch one file from the Mac if its copy is newer, so a write here starts
    from the latest data instead of a copy up to 30s old. Best-effort, and
    quick: while the Mac is asleep or away it is skipped for a minute after a
    failed try, instead of making every phone change wait for a timeout
    (changes still reach the Mac as patches when it is back)."""
    global _mac_down_until
    if not MAC_HOST or not MAC_USER or not MAC_DATA or _time.time() < _mac_down_until:
        return
    try:
        r = subprocess.run(
            ['rsync', '-az', '--update', '--timeout=3',
             '-e', 'ssh -o ConnectTimeout=2 -o BatchMode=yes',
             f'{MAC_USER}@{MAC_HOST}:{MAC_DATA}/{rel}', str(DATA_DIR / rel)],
            timeout=4, capture_output=True,
        )
        # 255: ssh could not connect; 23/24: the file isn't there (fine).
        if r.returncode in (255, 12, 30, 35):
            _mac_down_until = _time.time() + 60
    except Exception:
        _mac_down_until = _time.time() + 60


def _read_json(rel: str, default):
    p = DATA_DIR / rel
    if not p.exists():
        return default
    try:
        return json.loads(p.read_text())
    except Exception:
        return default


def _write_json(rel: str, obj) -> None:
    _atomic_write(DATA_DIR / rel, json.dumps(obj, indent=1, ensure_ascii=False))
    _sync_file_to_mac(rel)


def _update_json(rel: str, default, fn):
    """Pull the freshest copy, apply fn(data) -> data, write and push back."""
    with _file_lock:
        _pull_file(rel)
        data = fn(_read_json(rel, default))
        _write_json(rel, data)
        return data


def _set_workout_habit(date: str, logged: bool) -> None:
    """Tick the Workout habit when a session is logged that day; clear it when
    the day's last session goes, unless the day has a memo (habit-app log)."""
    def fn(habits):
        h = next((x for x in habits if x.get('name') == 'Workout'), None) \
            or next((x for x in habits if x.get('emoji') == '💪'), None)
        if h is None:
            return habits
        entries = h.setdefault('entries', {})
        goal = float(h.get('goal') or 1)
        old = entries.get(date)
        if logged:
            if old and float(old.get('v', 0)) >= goal:
                return habits
            e = {'v': goal}
            if old and old.get('m'):
                e['m'] = old['m']
            entries[date] = e
        elif old is not None and not old.get('m'):
            del entries[date]
        return habits
    _update_json('habits.json', [], fn)


def _uses_parts(h: dict, date: str) -> bool:
    """Whether habit h is split into parts on date (days before the parts were
    added are plain ticks; Habit.asOf / AppState.usesParts on the Mac)."""
    if not h.get('parts'):
        return False
    hist = h.get('history') or []
    return not hist or date >= hist[-1].get('until', '')


def _toggle_part(name: str, date: str, part: str) -> None:
    def fn(habits):
        for h in habits:
            if h.get('name') != name:
                continue
            entries = h.setdefault('entries', {})
            old = entries.get(date) or {}
            done = set(old.get('p') or [])
            done.symmetric_difference_update({part})
            ordered = [p for p in h.get('parts') or [] if p in done]
            if not ordered and not old.get('m'):
                entries.pop(date, None)
            else:
                e = {'v': float(len(ordered))}
                if old.get('m'): e['m'] = old['m']
                if ordered: e['p'] = ordered
                entries[date] = e
            h['entries'] = dict(sorted(entries.items()))
        return habits
    _update_json('habits.json', [], fn)


def _set_habit_value(name: str, date: str, value: float) -> None:
    def fn(habits):
        for h in habits:
            if h.get('name') == name:
                entries = h.setdefault('entries', {})
                old = entries.get(date) or {}
                if value <= 0 and not old.get('m'):
                    entries.pop(date, None)
                else:
                    e = {'v': max(0.0, float(value))}
                    if old.get('m'):
                        e['m'] = old['m']
                    if _uses_parts(h, date):
                        n = int(e['v'])
                        e['p'] = list(h['parts']) if n >= len(h['parts']) else (old.get('p') or [])[:n]
                        if not e['p']: e.pop('p')
                    elif old.get('p'):
                        e['p'] = old['p']
                    entries[date] = e
                # keep entries in date order, like the app writes them
                h['entries'] = dict(sorted(entries.items()))
                break
        return habits
    _update_json('habits.json', [], fn)


def _review_card(card: dict, correct: bool, today: str, undo: bool = False) -> None:
    """Saves a reviewed card and counts the review. With undo, [card] is the card
    as it was before the review being taken back, and the count goes down."""
    cid = card.get('id')
    def fn(cards):
        for i, c in enumerate(cards):
            if c.get('id') == cid:
                cards[i] = card
                break
        else:
            raise ValueError('card not found')
        return cards
    def bury_twin(cards):
        # Like the Mac's AppState.buryTwinOf: the other direction waits until
        # tomorrow, unless it is in the middle of learning. Not on undo.
        if undo: return cards
        twin_id = card.get('reverseOf') or (cid + '~r')
        for c in cards:
            if c.get('id') == twin_id and (card.get('reverseOf') or c.get('reverseOf') == cid):
                if not c.get('learningStep'):
                    c['buriedUntil'] = today + 'T00:00:00.000Z'
        return cards
    _update_json('flashcards.json', [], lambda cards: bury_twin(fn(cards)))
    def log(rl):
        e = rl.get(today) or [0, 0]
        if undo:
            rl[today] = [max(0, e[0] - (1 if correct else 0)), max(0, e[1] - 1)]
        else:
            rl[today] = [e[0] + (1 if correct else 0), e[1] + 1]
        return rl
    _update_json('review_log.json', {}, log)


def _load_calories() -> list:
    p = DATA_DIR / 'calories.json'
    return json.loads(p.read_text()) if p.exists() else []

def _save_calories(entries: list) -> None:
    _atomic_write(DATA_DIR / 'calories.json',
                  json.dumps(entries, indent=1, ensure_ascii=False))

def _load_health_settings() -> dict:
    p = DATA_DIR / 'health_settings.json'
    return json.loads(p.read_text()) if p.exists() else {}


class _ThreadingServer(ThreadingMixIn, HTTPServer):
    daemon_threads = True
    # The phone opens many connections at once when it loads (each its own TLS
    # handshake); the default queue of 5 dropped some, which then waited seconds.
    request_queue_size = 128


# ── password ──────────────────────────────────────────────────────────────────
# ~/orlin/sync/password holds the password (one line). Without that file the
# server is open, as before. The phone logs in once (/api/login) and keeps a
# cookie; the Mac app sends the password in an X-Orlin-Key header.
PASSWORD_FILE = Path.home() / 'orlin' / 'sync' / 'password'
_OPEN_PATHS = {'', '/index.html', '/manifest.json', '/icon.svg', '/zxing.min.js', '/sw.js',
               '/portions.json', '/foods_uk.json', '/foods_chains.json', '/api/login', '/orlin-ca.crt', '/orlin.mobileconfig'}

# HTTPS: ~/orlin/sync/tls/server.crt + server.key (signed by the home CA made on
# the Mac, ~/.orlin_ca). With them the server also answers https on port 8443.
# The phone trusts it once the CA (served at /orlin-ca.crt) is installed.
TLS_DIR = Path.home() / 'orlin' / 'sync' / 'tls'
_login_fails: dict = {}  # ip -> [timestamps]


def _password() -> str:
    try:
        return PASSWORD_FILE.read_text().strip()
    except OSError:
        return ''


def _token(pw: str) -> str:
    return hashlib.sha256(('orlin-cookie|' + pw).encode()).hexdigest()


class Handler(BaseHTTPRequestHandler):
    # A phone that drops off mid-request (sleep, lost Wi-Fi) frees its thread after this.
    timeout = 30

    def _authed(self, path: str) -> bool:
        """True if the request may go on; otherwise answers 401 itself."""
        pw = _password()
        if not pw or path in _OPEN_PATHS:
            return True
        key = self.headers.get('X-Orlin-Key', '')
        if key and hmac.compare_digest(key, pw):
            return True
        tok = _token(pw)
        for part in (self.headers.get('Cookie', '') or '').split(';'):
            k, _, v = part.strip().partition('=')
            if k == 'orlin_auth' and hmac.compare_digest(v, tok):
                return True
        # The phone also keeps the token itself (home-screen apps on iPhone lose
        # cookies): a header on fetches, ?t= on pictures.
        h = self.headers.get('X-Orlin-Token', '')
        if h and hmac.compare_digest(h, tok):
            return True
        from urllib.parse import parse_qs
        qt = (parse_qs(urlparse(self.path).query).get('t') or [''])[0]
        if qt and hmac.compare_digest(qt, tok):
            return True
        self._err(401, 'login required')
        return False

    def log_message(self, fmt, *args):
        pass  # silence access log; errors still print

    def log_error(self, fmt, *args):
        sys.stderr.write(f'[orlin] {fmt % args}\n')

    # ── routing ───────────────────────────────────────────────────────────────

    def do_OPTIONS(self):
        self._cors(200)

    def do_GET(self):
        path = urlparse(self.path).path.rstrip('/')
        if not self._authed(path):
            return

        if path in ('', '/index.html'):
            self._file(WEB_DIR / 'index.html', 'text/html')
        elif path == '/orlin-ca.crt':
            # Plain (not gzipped) DER: what the iPhone's certificate installer reads.
            self._file(TLS_DIR / 'ca.der', 'application/x-x509-ca-cert', gzip_ok=False)
        elif path == '/orlin.mobileconfig':
            # The same CA as an iOS configuration profile (Settings shows "Profile Downloaded").
            self._file(TLS_DIR / 'orlin.mobileconfig', 'application/x-apple-aspen-config', gzip_ok=False)
        elif path == '/manifest.json':
            self._file(WEB_DIR / 'manifest.json', 'application/manifest+json')
        elif path == '/portions.json':
            self._file(WEB_DIR / 'portions.json', 'application/json')
        elif path == '/foods_chains.json':
            # The Mac app's built-in food list (tool/export_foods.dart).
            self._file(WEB_DIR / 'foods_chains.json', 'application/json')
        elif path == '/foods_uk.json':
            # Bundled UK foods (CoFID 2021, Open Government Licence v3.0).
            self._file(WEB_DIR / 'foods_uk.json', 'application/json')
        elif path == '/zxing.min.js':
            # ZXing barcode reader (MIT), used to read barcodes from photos on iPhone
            self._file(WEB_DIR / 'zxing.min.js', 'text/javascript')
        elif path == '/icon.svg':
            self._file(WEB_DIR / 'icon.svg', 'image/svg+xml')
        elif path == '/sw.js':
            # Keeps the page itself on the phone so it opens without the Pi (https only).
            self._file(WEB_DIR / 'sw.js', 'text/javascript')
        elif path.startswith('/data/'):
            rel = path[6:]
            if '..' in rel:
                self._err(400, 'bad path')
                return
            self._file(DATA_DIR / rel, _mime(rel))
        elif path == '/api/pending':
            self._json(sorted(_pending()))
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
        elif path == '/api/calories':
            from urllib.parse import parse_qs
            qs = parse_qs(urlparse(self.path).query)
            date_filter = (qs.get('date') or [None])[0]
            try:
                entries = _load_calories()
                if date_filter:
                    entries = [e for e in entries if e.get('date') == date_filter]
                self._json(entries)
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/foods/usual':
            # Foods you log most, per meal and overall (newest version of each),
            # for the phone's Log food sheet (Mac: food_add.dart _yours()).
            try:
                latest, count = {}, {}
                for e in _load_calories():
                    if not e.get('name'): continue
                    for scope in (e.get('meal') or 'snack', '*'):
                        k = (scope, e['name'].lower(), e.get('unit', 'serving'))
                        count[k] = count.get(k, 0) + 1
                        cur = latest.get(k)
                        if cur is None or e.get('date', '') >= cur.get('date', ''):
                            latest[k] = e
                out = {}
                for k, e in latest.items():
                    item = {'name': e['name'], 'kcal': e.get('kcal', 0), 'qty': e.get('qty', 1),
                            'unit': e.get('unit', 'serving'), 'p': e.get('p'), 'c': e.get('c'), 'f': e.get('f'),
                            'count': count[k]}
                    out.setdefault(k[0], []).append(item)
                for v in out.values():
                    v.sort(key=lambda x: -x['count'])
                self._json({m: v[:40] for m, v in out.items()})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/health_settings':
            try:
                self._json(_load_health_settings())
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/data':
            from urllib.parse import parse_qs
            q = parse_qs(urlparse(self.path).query)
            names = [n for n in (q.get('f', [''])[0]).split(',') if n in _READABLE]
            try:
                self._json({n: _read_json(_READABLE[n], None) for n in names})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/notes':
            try:
                self._json(_list_notes())
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/notes/search':
            # Lines inside notes that contain the text (like ⌘P on the Mac):
            # one row per line, at most 3 per note, 40 in all.
            from urllib.parse import parse_qs
            q = ((parse_qs(urlparse(self.path).query).get('q') or [''])[0]).strip().lower()
            out = []
            if len(q) >= 2:
                d = DATA_DIR / 'notes'
                for p in sorted(d.glob('*.md')) if d.exists() else []:
                    try:
                        n = _parse_note(p.stem, p.read_text())
                    except Exception:
                        continue
                    per = 0
                    for i, line in enumerate((n.get('body') or '').split('\n')):
                        if q in line.lower():
                            out.append({'id': n['id'], 'title': n.get('title', ''), 'line': i, 'text': line.strip()[:200]})
                            per += 1
                            if per >= 3:
                                break
                    if len(out) >= 40:
                        break
            self._json(out)
        elif path == '/api/note':
            from urllib.parse import parse_qs
            nid = (parse_qs(urlparse(self.path).query).get('id') or [''])[0]
            if not _NOTE_ID.match(nid):
                self._err(400, 'bad id'); return
            p = DATA_DIR / 'notes' / f'{nid}.md'
            if not p.exists():
                self._err(404, 'no such note'); return
            note = _parse_note(nid, p.read_text())
            self._json(note)
        else:
            self._err(404, 'not found')

    def do_POST(self):
        path = urlparse(self.path).path
        if not self._authed(path):
            return
        body = self._body()

        if path == '/api/login':
            ip = self.client_address[0]
            now = _time.time()
            fails = [t for t in _login_fails.get(ip, []) if now - t < 600]
            if len(fails) >= 5:
                self._err(429, 'Too many tries. Wait 10 minutes.')
                return
            pw = _password()
            given = str(body.get('password', ''))
            if pw and hmac.compare_digest(given, pw):
                _login_fails.pop(ip, None)
                data = json.dumps({'ok': True, 'token': _token(pw)}).encode()
                self._cors(200)
                self.send_header('Content-Type', 'application/json')
                self.send_header('Set-Cookie',
                                 f'orlin_auth={_token(pw)}; Path=/; Max-Age=31536000; '
                                 f'Expires=Fri, 31 Dec 2037 23:59:59 GMT; HttpOnly; SameSite=Lax')
                self.send_header('Content-Length', str(len(data)))
                self.end_headers()
                self.wfile.write(data)
            else:
                fails.append(now)
                _login_fails[ip] = fails
                self._err(401, 'Wrong password')
            return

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

        elif path == '/api/task/part':
            task_id = str(body.get('id') or '').strip()
            today = str(body.get('today') or '').strip()
            try:
                i = int(body.get('i'))
            except (TypeError, ValueError):
                i = -1
            if not task_id or not today or i < 0:
                self._err(400, 'id, i and today required')
                return
            try:
                _toggle_task_part(task_id, i, today)
                self._json({'ok': True})
            except ValueError as e:
                self._err(404, str(e))
            except Exception as e:
                self._err(500, str(e))

        elif path == '/api/task/delete':
            task_id = body.get('id', '').strip()
            if not task_id:
                self._err(400, 'id required')
                return
            try:
                gone = []
                def fn(tasks):
                    gone.extend(t.get('deadlineEventId') for t in tasks
                                if t.get('id') == task_id and t.get('deadlineEventId'))
                    return [t for t in tasks if t.get('id') != task_id]
                _update_json('tasks.json', [], fn)
                if gone:
                    _update_json('events.json', [], lambda evs: [e for e in evs if e.get('id') not in gone])
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))

        elif path == '/api/task/add':
            title = body.get('title', '').strip()
            if not title:
                self._err(400, 'title required')
                return
            try:
                _add_task(title, str(body.get('id') or ''), str(body.get('created') or ''))
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))

        elif path == '/api/habit/add':
            name  = body.get('name', '').strip()
            emoji = body.get('emoji', '').strip()
            goal  = body.get('goal', 1)
            unit  = body.get('unit', '').strip()
            period, target = _habit_period(body)
            if not name:
                self._err(400, 'name required')
                return
            try:
                _add_habit(name, emoji, float(goal), unit, period, target)
                self._json({'ok': True})
            except ValueError as e:
                self._err(400, str(e))
            except Exception as e:
                self._err(500, str(e))

        elif path == '/api/event/add':
            title = body.get('title', '').strip()
            start = body.get('start', '').strip()
            end   = body.get('end', '').strip()
            color = body.get('color') or ''
            if not title or not start:
                self._err(400, 'title and start required')
                return
            try:
                ev = _add_event(title, start, end, color, body)
                if body.get('isDeadline') and body.get('addTask'):
                    # "Add it to my tasks too": a task whose deadline is this event
                    # (AppState.addDeadlineWithTask).
                    tid = 't' + str(int(_time.time() * 1e6))
                    task = {'id': tid, 'title': title, 'created': datetime.now(timezone.utc).strftime('%Y-%m-%d'),
                            'deadline': start, 'deadlineEventId': ev['id']}
                    _update_json('tasks.json', [], lambda ts: ts + [task])
                self._json({'ok': True, 'event': ev})
            except Exception as e:
                self._err(500, str(e))

        elif path == '/api/study/session':
            start2  = body.get('start', '').strip()
            minutes = body.get('minutes')
            if not start2 or minutes is None:
                self._err(400, 'start and minutes required')
                return
            try:
                _add_study_session(start2, int(minutes), str(body.get('habit') or ''), str(body.get('note') or ''))
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))

        elif path == '/api/note/save':
            try:
                note, conflict = _save_note(body)
                if conflict:
                    self._json({'ok': False, 'conflict': True, 'note': note}, 409)
                else:
                    self._json({'ok': True, 'note': note})
            except ValueError as e:
                self._err(400, str(e))
            except Exception as e:
                self._err(500, str(e))

        elif path == '/api/calories/add':
            entry = body
            if not entry.get('id') or not entry.get('name') or not entry.get('date'):
                self._err(400, 'id, name and date required'); return
            try:
                entries = _load_calories()
                entries = [e for e in entries if e.get('id') != entry['id']]
                entries.append(entry)
                _save_calories(entries)
                _sync_file_to_mac('calories.json')
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/calories/delete':
            eid = body.get('id', '').strip()
            if not eid: self._err(400, 'id required'); return
            try:
                entries = [e for e in _load_calories() if e.get('id') != eid]
                _save_calories(entries)
                _sync_file_to_mac('calories.json')
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/calories/batch':
            # Manage mode: move / copy / delete several logged foods at once.
            action = body.get('action')
            ids = set(body.get('ids') or [])
            date = body.get('date') or ''
            meal = body.get('meal') or None
            if action not in ('move', 'copy', 'delete') or not ids:
                self._err(400, 'action and ids required'); return
            if action != 'delete' and not _re.match(r'^\d{4}-\d{2}-\d{2}$', date):
                self._err(400, 'date required'); return
            try:
                def fn(entries):
                    if action == 'delete':
                        return [e for e in entries if e.get('id') not in ids]
                    if action == 'move':
                        for e in entries:
                            if e.get('id') in ids:
                                e['date'] = date
                                if meal: e['meal'] = meal
                        return entries
                    stamp = str(int(_time.time() * 1000))
                    copies = []
                    for i, e in enumerate([e for e in entries if e.get('id') in ids]):
                        c = dict(e); c['id'] = f'{stamp}_c{i}'; c['date'] = date
                        if meal: c['meal'] = meal
                        copies.append(c)
                    return entries + copies
                _update_json('calories.json', [], fn)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/favourites/add':
            f = body.get('entry') or {}
            if not f.get('name'):
                self._err(400, 'entry with name required'); return
            try:
                def fn(favs):
                    favs = [x for x in favs if not (x.get('name') == f['name'] and x.get('unit', 'serving') == f.get('unit', 'serving')
                                                    and x.get('qty', 1) == f.get('qty', 1))]
                    favs.append(f)
                    return favs
                _update_json('favourite_foods.json', [], fn)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/favourites/delete':
            fid = body.get('id', '')
            try:
                _update_json('favourite_foods.json', [], lambda favs: [x for x in favs if x.get('id') != fid])
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/health_settings/set':
            try:
                out = {k: int(body[k]) for k in ('kcal', 'protein', 'fat') if body.get(k) not in (None, '')}
                _update_json('health_settings.json', {}, lambda _: out)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/gym/add':
            sess = body.get('session') or {}
            if not sess.get('id') or not _re.match(r'^\d{4}-\d{2}-\d{2}$', sess.get('date', '')):
                self._err(400, 'session id and date required'); return
            try:
                def fn(gym):
                    gym = [g for g in gym if g.get('id') != sess['id']]
                    gym.append(sess)
                    gym.sort(key=lambda g: g.get('date', ''), reverse=True)
                    return gym
                _update_json('gym.json', [], fn)
                _set_workout_habit(sess['date'], True)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/gym/delete':
            sid = body.get('id', '')
            try:
                gone = []
                def fn(gym):
                    gone.extend(g.get('date') for g in gym if g.get('id') == sid)
                    return [g for g in gym if g.get('id') != sid]
                gym = _update_json('gym.json', [], fn)
                for d in gone:
                    if not any(g.get('date') == d for g in gym):
                        _set_workout_habit(d, False)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/weight/set':
            date = body.get('date', ''); kg = body.get('kg')
            if not _re.match(r'^\d{4}-\d{2}-\d{2}$', date):
                self._err(400, 'date required'); return
            try:
                def fn(ws):
                    ws = [w for w in ws if w.get('date') != date]
                    if kg is not None and float(kg) > 0:
                        ws.append({'date': date, 'kg': float(kg)})
                    ws.sort(key=lambda w: w['date'])
                    return ws
                _update_json('weight.json', [], fn)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/water/set':
            date = body.get('date', ''); ml = int(body.get('ml') or 0)
            if not _re.match(r'^\d{4}-\d{2}-\d{2}$', date):
                self._err(400, 'date required'); return
            try:
                def fn(w):
                    if ml > 0: w[date] = ml
                    else: w.pop(date, None)
                    return dict(sorted(w.items()))
                _update_json('water.json', {}, fn)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/paycheck/add':
            date = body.get('date', ''); amount = body.get('amount')
            if not _re.match(r'^\d{4}-\d{2}-\d{2}$', date) or amount is None:
                self._err(400, 'date and amount required'); return
            try:
                pc = {'id': str(int(_time.time() * 1000)), 'date': date, 'amount': float(amount)}
                if (body.get('notes') or '').strip():
                    pc['notes'] = body['notes'].strip()
                _update_json('paychecks.json', [], lambda ps: ps + [pc])
                self._json({'ok': True, 'paycheck': pc})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/paycheck/delete':
            pid = body.get('id', '')
            try:
                _update_json('paychecks.json', [], lambda ps: [p for p in ps if p.get('id') != pid])
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/flashcards/review':
            card = body.get('card') or {}
            today = body.get('today', '')
            if not card.get('id') or not _re.match(r'^\d{4}-\d{2}-\d{2}$', today):
                self._err(400, 'card and today required'); return
            try:
                _review_card(card, bool(body.get('correct')), today, bool(body.get('undo')))
                self._json({'ok': True})
            except ValueError as e:
                self._err(404, str(e))
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/habit/set':
            name = body.get('name', ''); date = body.get('date', '')
            if not name or not _re.match(r'^\d{4}-\d{2}-\d{2}$', date):
                self._err(400, 'name and date required'); return
            try:
                _set_habit_value(name, date, float(body.get('value') or 0))
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/flashcards/edit':
            front = (body.get('front') or '').strip(); back = (body.get('back') or '').strip()
            deck = (body.get('deck') or '').strip(); cid = body.get('id') or ''
            # Concept cards (like the Mac's card dialog): field tags, the paper, an example.
            extra = {'tags': [str(t) for t in (body.get('tags') or []) if str(t).strip()],
                     'paper': (body.get('paper') or '').strip(), 'example': (body.get('example') or '').strip()}
            to_write = body.get('toWriteId') or ''  # answering a saved question: it becomes this card
            if not front or not back:
                self._err(400, 'front and back required'); return
            def put_extra(c):
                for k, v in extra.items():
                    if k in body:
                        if v: c[k] = v
                        else: c.pop(k, None)
            try:
                out = {}
                def fn(cards):
                    if cid:
                        for c in cards:
                            if c.get('id') == cid:
                                c['front'] = front; c['back'] = back
                                if deck: c['deck'] = deck
                                else: c.pop('deck', None)
                                put_extra(c)
                                out['card'] = c
                                return cards
                        raise ValueError('card not found')
                    import random
                    nid = format(int(_time.time() * 1000), 'x') + format(random.randrange(0xfffff), '05x')
                    c = {'id': nid, 'front': front, 'back': back, 'source': 'manual',
                         'created': _now_iso(), 'interval': 0, 'easeFactor': 2.5, 'lapses': 0, 'reviews': 0}
                    if deck: c['deck'] = deck
                    put_extra(c)
                    cards.append(c)
                    out['card'] = c
                    return cards
                _update_json('flashcards.json', [], fn)
                if to_write:
                    _update_json('cards_to_write.json', [], lambda l: [x for x in l if x.get('id') != to_write])
                if deck:
                    def addDeck(ds):
                        return ds if deck in ds else sorted(ds + [deck])
                    _update_json('flashcard_decks.json', [], addDeck)
                self._json({'ok': True, 'card': out['card']})
            except ValueError as e:
                self._err(404, str(e))
            except Exception as e:
                self._err(500, str(e))
        elif path in ('/api/towrite/save', '/api/towrite/delete'):
            # Questions saved while reading, answer not written yet (AppState.saveCardToWrite).
            tid = body.get('id') or ''
            try:
                out = {}
                def fn(l):
                    if path.endswith('delete'):
                        return [x for x in l if x.get('id') != tid]
                    front = (body.get('front') or '').strip()
                    if not front:
                        raise ValueError('front required')
                    item = next((x for x in l if tid and x.get('id') == tid), None)
                    if item is None:
                        import random
                        item = {'id': format(int(_time.time() * 1000), 'x') + format(random.randrange(0xfffff), '05x'),
                                'created': _now_iso()}
                        l.append(item)
                    item['front'] = front
                    for k in ('deck', 'paper'):
                        v = (body.get(k) or '').strip()
                        if v: item[k] = v
                        else: item.pop(k, None)
                    tags = [str(t) for t in (body.get('tags') or []) if str(t).strip()]
                    if tags: item['tags'] = tags
                    else: item.pop('tags', None)
                    out['item'] = item
                    return l
                _update_json('cards_to_write.json', [], fn)
                deck = (body.get('deck') or '').strip()
                if deck and not path.endswith('delete'):
                    _update_json('flashcard_decks.json', [], lambda ds: ds if deck in ds else sorted(ds + [deck]))
                self._json({'ok': True, **out})
            except ValueError as e:
                self._err(400, str(e))
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/flashcards/delete':
            cid = body.get('id') or ''
            try:
                _update_json('flashcards.json', [], lambda cs: [c for c in cs if c.get('id') != cid])
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/flashcards/suspend':
            cid = body.get('id') or ''; val = bool(body.get('value'))
            try:
                def fn(cards):
                    for c in cards:
                        if c.get('id') == cid:
                            if val: c['suspended'] = True
                            else: c.pop('suspended', None)
                    return cards
                _update_json('flashcards.json', [], fn)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/note/image':
            import base64
            ext = (body.get('ext') or 'jpg').lower()
            if ext not in ('jpg', 'jpeg', 'png'):
                self._err(400, 'jpg or png only'); return
            try:
                raw = base64.b64decode(body.get('data') or '', validate=True)
                if not raw or len(raw) > 15 * 1024 * 1024:
                    self._err(400, 'empty or too large'); return
                name = f'{int(_time.time() * 1000)}.{ext}'
                dest = DATA_DIR / 'notes' / 'images' / name
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(raw)
                _sync_file_to_mac(f'notes/images/{name}')
                self._json({'ok': True, 'name': name})
            except Exception as e:
                self._err(500, str(e))
        elif path in ('/api/rota/use', '/api/rota/restore'):
            # A built-in plan (cache/routines.json, written by the Mac) becomes the
            # rota from today; the rota it replaces is kept in rota_previous.json.
            # Like AppState.useRoutine / restorePreviousRota on the Mac.
            today = body.get('today', '')
            if not _re.match(r'^\d{4}-\d{2}-\d{2}$', today):
                self._err(400, 'today required'); return
            try:
                with _file_lock:
                    _pull_file('settings.json')
                    st = _read_json('settings.json', {})
                    if path.endswith('use'):
                        name = body.get('name') or ''
                        r = next((x for x in _read_json('cache/routines.json', []) if x.get('name') == name), None)
                        if r is None:
                            self._err(404, 'no such routine'); return
                        # The workouts it replaces are kept, every time (like useRoutine).
                        _write_json('rota_previous.json', _read_json('cache/rota_current.json', []))
                        new = r['rota']
                        st['rotaRoutine'] = name
                    else:
                        # Swap with the kept workouts (like restorePreviousRota).
                        _pull_file('rota_previous.json')
                        new = _read_json('rota_previous.json', [])
                        if not new:
                            self._err(404, 'nothing to bring back'); return
                        _write_json('rota_previous.json', _read_json('cache/rota_current.json', []))
                        st.pop('rotaRoutine', None)
                    st['rotaStart'] = today
                    st.pop('homeInstead', None)
                    _write_json('rota.json', new)
                    if new:
                        _write_json('cache/rota_current.json', new)
                    _write_json('settings.json', st)
                self._json({'ok': True, 'rota': new, 'settings': st})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/rota/home':
            today = body.get('today', ''); title = body.get('title')
            if not _re.match(r'^\d{4}-\d{2}-\d{2}$', today):
                self._err(400, 'today required'); return
            try:
                def fn(st):
                    if title: st['homeInstead'] = f'{today}|{title}'
                    else: st.pop('homeInstead', None)
                    return st
                _update_json('settings.json', {}, fn)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/task/edit':
            # Rename a task and/or set or clear its deadline. A deadline gets a
            # red "⚑" calendar event (id td_<task id>), like the Mac app.
            tid = body.get('id') or ''
            title = (body.get('title') or '').strip()
            has_dl = 'deadline' in body
            dl = body.get('deadline') or None
            if not tid:
                self._err(400, 'id required'); return
            if dl and not _re.match(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}', dl):
                self._err(400, 'bad deadline'); return
            try:
                info = {}
                def fn(tasks):
                    for t in tasks:
                        if t.get('id') == tid:
                            if title: t['title'] = title
                            if isinstance(body.get('parts'), list):
                                # Titles in order; a kept title keeps its tick.
                                was = {p.get('t'): p.get('d') for p in t.get('parts') or []}
                                ps = [str(x).strip() for x in body['parts'] if str(x).strip()]
                                t['parts'] = [dict({'t': x}, **({'d': True} if was.get(x) else {})) for x in ps]
                                if not t['parts']: t.pop('parts')
                            if has_dl:
                                if dl:
                                    t['deadline'] = dl
                                    t.setdefault('deadlineEventId', 'td_' + tid)
                                else:
                                    t.pop('deadline', None)
                                info['old_ev'] = t.pop('deadlineEventId', None) if not dl else None
                            info['task'] = t
                            return tasks
                    raise ValueError('task not found')
                _update_json('tasks.json', [], fn)
                t = info['task']
                if has_dl or (title and t.get('deadlineEventId')):
                    evid = t.get('deadlineEventId') or info.get('old_ev')
                    def efn(evs):
                        old_ev = next((e for e in evs if e.get('id') == evid), {})
                        evs = [e for e in evs if e.get('id') != evid]
                        if t.get('deadline') and t.get('deadlineEventId'):
                            # Keeps a colour picked on the Mac's calendar.
                            evs.append({'id': evid, 'title': t['title'], 'start': t['deadline'],
                                        'color': old_ev.get('color', 4293024860), 'isDeadline': True})
                        return evs
                    if evid: _update_json('events.json', [], efn)
                self._json({'ok': True, 'task': t})
            except ValueError as e:
                self._err(404, str(e))
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/event/edit':
            # Orlin's own events: edit, delete, skip one day of a repeat, or
            # tick a day of a repeat done.
            eid = body.get('id') or ''
            if not eid:
                self._err(400, 'id required'); return
            try:
                def fn(evs):
                    if body.get('delete'):
                        return [e for e in evs if e.get('id') != eid]
                    for e in evs:
                        if e.get('id') != eid: continue
                        for k in ('title', 'start', 'end', 'note'):
                            if k in body:
                                v = (body.get(k) or '').strip() if isinstance(body.get(k), str) else body.get(k)
                                if v: e[k] = v
                                elif k in ('end', 'note'): e.pop(k, None)
                        for k, field in (('skip', 'skipDates'), ('done', 'doneDates')):
                            d = body.get(k)
                            if d and _re.match(r'^\d{4}-\d{2}-\d{2}$', d):
                                s = set(e.get(field) or [])
                                if k == 'done' and d in s: s.discard(d)
                                else: s.add(d)
                                if s: e[field] = sorted(s)
                                else: e.pop(field, None)
                        return evs
                    raise ValueError('event not found')
                _update_json('events.json', [], fn)
                if body.get('delete'):
                    def tfn(tasks):
                        for t in tasks:
                            if t.get('deadlineEventId') == eid: t.pop('deadlineEventId', None)
                        return tasks
                    _update_json('tasks.json', [], tfn)
                self._json({'ok': True})
            except ValueError as e:
                self._err(404, str(e))
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/note/delete':
            # Deleted on the Mac first: otherwise the Mac's next sync would
            # bring the note straight back. Refused while the Mac is away.
            nid = body.get('id') or ''
            if not _re.match(r'^[\w.-]+$', nid):
                self._err(400, 'id required'); return
            try:
                if MAC_HOST:
                    r = subprocess.run(['ssh', '-o', 'ConnectTimeout=5', '-o', 'BatchMode=yes',
                                        f'{MAC_USER}@{MAC_HOST}', f'rm -f "{MAC_DATA}/notes/{nid}.md"'],
                                       timeout=12, capture_output=True)
                    if r.returncode != 0:
                        self._err(503, 'The Mac is not reachable, so the note was not deleted. Try again when it is awake.'); return
                (DATA_DIR / 'notes' / f'{nid}.md').unlink(missing_ok=True)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/habit/edit':
            # Same rules as AppState.editHabit: a goal/unit change applies from
            # today; older days keep theirs through `history` (Habit.changeGoal).
            old = body.get('name') or ''
            new = (body.get('newName') or old).strip()
            today = body.get('today') or ''
            if not old or not new or not _re.match(r'^\d{4}-\d{2}-\d{2}$', today):
                self._err(400, 'name and today required'); return
            try:
                def fn(habits):
                    h = next((x for x in habits if x.get('name') == old), None)
                    if h is None: raise ValueError('habit not found')
                    if new != old and any(x.get('name') == new for x in habits):
                        raise ValueError(f'There is already a habit called "{new}".')
                    if 'emoji' in body: h['emoji'] = (body.get('emoji') or '').strip()
                    if 'period' in body and not h.get('quit'):
                        h['period'], h['target'] = _habit_period(body)
                    goal = body.get('goal')
                    if 'parts' in body:
                        ps = []
                        for x in body.get('parts') or []:
                            x = str(x).strip()
                            if x and x not in ps: ps.append(x)
                        if ps != (h.get('parts') or []):
                            if ps: goal, body['unit'] = len(ps), ''
                            elif h.get('parts'): goal, body['unit'] = 1, ''
                            if ps: h['parts'] = ps
                            else: h.pop('parts', None)
                    if goal not in (None, '') and float(goal) > 0:
                        goal = float(goal)
                        unit = (body.get('unit') if body.get('unit') is not None else h.get('unit') or '').strip()
                        if _re.match(r'^[0-9.,]+$', unit):
                            raise ValueError('The number goes in Daily goal; Unit is a word like min or pages.')
                        if unit.lower() in ('mins', 'minute', 'minutes'): unit = 'min'
                        if unit != (h.get('unit') or '') or goal != h.get('goal'):
                            hist = h.get('history') or []
                            changed_on = hist[-1]['until'] if hist else None
                            if changed_on is None or changed_on < today:
                                hist.append({'until': today, 'unit': h.get('unit') or '', 'goal': h.get('goal')})
                            h['unit'] = unit; h['goal'] = goal
                            if hist and hist[-1]['until'] == today and hist[-1]['unit'] == unit and hist[-1]['goal'] == goal:
                                hist.pop()
                            if hist: h['history'] = hist
                            else: h.pop('history', None)
                    h['name'] = new
                    return habits
                _update_json('habits.json', [], fn)
                if new != old:
                    def sfn(st):
                        for k in ('pinned', 'archived'):
                            st[k] = [new if x == old else x for x in (st.get(k) or [])]
                        return st
                    _update_json('settings.json', {}, sfn)
                    _update_json('habit_order.json', [], lambda o: [new if x == old else x for x in o])
                self._json({'ok': True})
            except ValueError as e:
                self._err(400, str(e))
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/habit/part':
            name = body.get('name') or ''; date = body.get('date') or ''; part = body.get('part') or ''
            if not name or not part or not _re.match(r'^\d{4}-\d{2}-\d{2}$', date):
                self._err(400, 'name, date and part required'); return
            try:
                _toggle_part(name, date, part)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/habit/delete':
            name = body.get('name') or ''
            try:
                _update_json('habits.json', [], lambda hs: [h for h in hs if h.get('name') != name])
                def sfn(st):
                    for k in ('pinned', 'archived'):
                        st[k] = [x for x in (st.get(k) or []) if x != name]
                    return st
                _update_json('settings.json', {}, sfn)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path in ('/api/goals/save', '/api/goals/delete', '/api/paycheck/edit'):
            # Upsert / remove one item by id in a list file.
            rel = 'paychecks.json' if 'paycheck' in path else 'goals.json'
            item = body.get('item') or {}
            iid = item.get('id') if 'save' in path or 'edit' in path else body.get('id')
            if not iid:
                self._err(400, 'id required'); return
            try:
                def fn(lst):
                    if path.endswith('delete'):
                        return [x for x in lst if x.get('id') != iid]
                    out = [item if x.get('id') == iid else x for x in lst]
                    if not any(x.get('id') == iid for x in lst): out.append(item)
                    if rel == 'paychecks.json': out.sort(key=lambda p: p.get('date', ''), reverse=True)
                    return out
                _update_json(rel, [], fn)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/settings/set':
            key = body.get('key'); val = body.get('value')
            if key not in ('cexHourlyRate', 'calendars', 'rotaStart', 'deckSettings'):
                self._err(400, 'key not allowed'); return
            if key == 'rotaStart' and not (isinstance(val, str) and _re.match(r'^\d{4}-\d{2}-\d{2}$', val)):
                self._err(400, 'bad date'); return
            if key == 'deckSettings':
                # {deck: {reverse, reverseAfterLearned}} (core/decks.dart DeckSettings).
                if not isinstance(val, dict):
                    self._err(400, 'deckSettings must be an object'); return
                val = {str(k): {'reverse': bool((v or {}).get('reverse')),
                                'reverseAfterLearned': (v or {}).get('reverseAfterLearned') is not False}
                       for k, v in val.items() if isinstance(v, dict)}
            try:
                def fn(st):
                    if key == 'rotaStart':
                        st[key] = val
                        st.pop('homeInstead', None)  # a different day's session: back to the gym
                        return st
                    if key == 'deckSettings':
                        st[key] = val
                        return st
                    st[key] = float(val or 0) if key == 'cexHourlyRate' else list(val or [])
                    return st
                st = _update_json('settings.json', {}, fn)
                self._json({'ok': True, 'settings': st})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/task/tags':
            tid = body.get('id') or ''
            tags = sorted({str(t).strip().lower() for t in (body.get('tags') or []) if str(t).strip()})
            try:
                def fn(tasks):
                    for t in tasks:
                        if t.get('id') == tid:
                            if tags: t['tags'] = tags
                            else: t.pop('tags', None)
                    return tasks
                _update_json('tasks.json', [], fn)
                if tags:
                    def sfn(st):
                        st['taskTags'] = sorted(set(st.get('taskTags') or []) | set(tags))
                        return st
                    _update_json('settings.json', {}, sfn)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/flashcards/bury':
            cid = body.get('id') or ''; today = body.get('today') or ''
            if not _re.match(r'^\d{4}-\d{2}-\d{2}$', today):
                self._err(400, 'today required'); return
            try:
                def fn(cards):
                    for c in cards:
                        if c.get('id') == cid: c['buriedUntil'] = today + 'T00:00:00.000Z'
                    return cards
                _update_json('flashcards.json', [], fn)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/decks':
            # create / rename / delete a deck, like AppState.createDeck etc.
            # Subdecks are "Parent::Child" (core/decks.dart). Rename (also used to
            # move a deck into another) carries the whole branch; delete sends the
            # deck's cards to its parent and moves its subdecks up a level.
            action = body.get('action'); sep = '::'
            clean = lambda n: sep.join(p.strip() for p in (n or '').split(sep) if p.strip())
            name = clean(body.get('name')); to = clean(body.get('to'))
            if action not in ('create', 'rename', 'delete') or not name or (action == 'rename' and not to):
                self._err(400, 'action and name required'); return
            if action == 'rename' and (to == name or to.startswith(name + sep)):
                self._err(400, "A deck can't go inside itself."); return
            parent = name.rsplit(sep, 1)[0] if sep in name else ''
            def remap(d):
                if not d: return d
                if action == 'rename':
                    if d == name: return to
                    return to + d[len(name):] if d.startswith(name + sep) else d
                if d == name: return parent
                if not d.startswith(name + sep): return d
                rest = d[len(name) + len(sep):]
                return parent + sep + rest if parent else rest
            try:
                def dfn(ds):
                    if action == 'create':
                        return sorted(ds + [name]) if name not in ds else ds
                    return sorted({remap(d) for d in ds} - {''})
                _update_json('flashcard_decks.json', [], dfn)
                if action != 'create':
                    def cfn(items):
                        for c in items:
                            if c.get('deck'):
                                nv = remap(c['deck'])
                                if nv: c['deck'] = nv
                                else: c.pop('deck', None)
                        return items
                    for f in ('flashcards.json', 'keywords.json', 'cards_to_write.json', 'exams.json'):
                        _update_json(f, [], cfn)
                    def sfn(st):
                        fd = st.get('folderDecks') or {}
                        st['folderDecks'] = {f: remap(d) for f, d in fd.items() if remap(d)}
                        order = []
                        for d in st.get('deckOrder') or []:
                            nd = '' if (action == 'delete' and d == name) else remap(d)
                            if nd and nd not in order: order.append(nd)
                        st['deckOrder'] = order
                        if st.get('deckSettings'):
                            ds = {}
                            for k, v in st['deckSettings'].items():
                                if action == 'delete' and k == name: continue
                                nk = remap(k)
                                if nk and nk not in ds: ds[nk] = v
                            st['deckSettings'] = ds
                        if st.get('collapsedDecks'):
                            st['collapsedDecks'] = sorted({remap(d) for d in st['collapsedDecks'] if d != name or action == 'rename'} - {''})
                        return st
                    _update_json('settings.json', {}, sfn)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/notes/folder':
            # create / rename / delete a notes folder (AppState.createFolder,
            # renameFolder, deleteFolder). Deleting moves its notes to no folder.
            action = body.get('action'); fpath = (body.get('path') or '').strip().strip('/')
            name = (body.get('name') or '').strip()
            if action not in ('create', 'rename', 'delete') or not fpath:
                self._err(400, 'action and path required'); return
            if action == 'rename' and (not name or '/' in name):
                self._err(400, 'A folder name can\'t be empty or contain "/".'); return
            try:
                if action == 'create':
                    def cfn(st):
                        ef = st.get('extraFolders') or []
                        if fpath not in ef: ef.append(fpath)
                        st['extraFolders'] = ef
                        return st
                    _update_json('settings.json', {}, cfn)
                    self._json({'ok': True}); return
                i = fpath.rfind('/')
                newp = (fpath[:i + 1] + name) if action == 'rename' else ''
                def move(f):
                    if f == fpath: return newp
                    if f.startswith(fpath + '/'): return (newp + f[len(fpath):]) if newp else ''
                    return f
                inside = lambda f: f == fpath or f.startswith(fpath + '/')
                def sfn(st):
                    ef = st.get('extraFolders') or []
                    st['extraFolders'] = [move(f) for f in ef if newp or not inside(f)]
                    fd = st.get('folderDecks') or {}
                    st['folderDecks'] = {move(f): d for f, d in fd.items() if newp or not inside(f)}
                    return st
                _update_json('settings.json', {}, sfn)
                moved = 0
                for n in _list_notes():
                    if inside(n.get('folder') or ''):
                        _pull_file(f"notes/{n['id']}.md")
                        full = _parse_note(n['id'], (DATA_DIR / 'notes' / f"{n['id']}.md").read_text())
                        full['folder'] = move(full.get('folder') or '')
                        full['modified'] = _now_iso()
                        _atomic_write(DATA_DIR / 'notes' / f"{n['id']}.md", _note_text(full))
                        _sync_file_to_mac(f"notes/{n['id']}.md")
                        moved += 1
                self._json({'ok': True, 'moved': moved})
            except Exception as e:
                self._err(500, str(e))
        elif path in ('/api/keyword/save', '/api/keyword/delete'):
            # Keywords in notes. A keyword with a definition is also a flashcard
            # (id kw_<id>), kept in step like AppState.setDefinition.
            k = body.get('keyword') or {}
            kid = k.get('id') if path.endswith('save') else body.get('id')
            if path.endswith('save') and not (k.get('word') or '').strip():
                self._err(400, 'word required'); return
            try:
                import random
                if path.endswith('save') and not kid:
                    kid = str(int(_time.time() * 1e6)); k['id'] = kid
                    k.setdefault('created', _now_iso())
                def kfn(kws):
                    if path.endswith('delete'): return [x for x in kws if x.get('id') != kid]
                    k['word'] = k['word'].strip()
                    for key in ('definition', 'deck', 'front', 'context', 'noteId', 'noteTitle'):
                        if not (k.get(key) or '').strip(): k.pop(key, None)
                    old = next((x for x in kws if x.get('id') == kid), None)
                    if old: k.setdefault('created', old.get('created') or _now_iso())
                    if old and old.get('aliases') and 'aliases' not in k: k['aliases'] = old['aliases']
                    if old and old.get('global') and 'global' not in k: k['global'] = True
                    return [x for x in kws if x.get('id') != kid] + [k]
                _update_json('keywords.json', [], kfn)
                cid = 'kw_' + kid
                def cfn(cards):
                    if path.endswith('delete') or not k.get('definition'):
                        return [c for c in cards if c.get('id') != cid]
                    front = k.get('front') or k['word']
                    for c in cards:
                        if c.get('id') == cid:
                            c['front'] = front; c['back'] = k['definition']
                            if k.get('deck'): c['deck'] = k['deck']
                            else: c.pop('deck', None)
                            return cards
                    c = {'id': cid, 'front': front, 'back': k['definition'], 'source': 'keyword',
                         'created': _now_iso(), 'interval': 0, 'easeFactor': 2.5, 'lapses': 0, 'reviews': 0}
                    if k.get('deck'): c['deck'] = k['deck']
                    if k.get('noteTitle'): c['tags'] = ['note:' + k['noteTitle']]
                    return cards + [c]
                _update_json('flashcards.json', [], cfn)
                self._json({'ok': True, 'keyword': k})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/exams/save':
            # An exam (same fields as the Mac's data/exams.json) and its deadline
            # event ex_<id> on the calendar, like AppState.saveExam.
            e = body.get('exam') or {}
            if not e.get('id') or not (e.get('name') or '').strip() or not _re.match(r'^\d{4}-\d{2}-\d{2}$', e.get('date') or ''):
                self._err(400, 'name and date required'); return
            try:
                ex = {'id': str(e['id']), 'name': e['name'].strip(), 'date': e['date']}
                if e.get('deck'): ex['deck'] = e['deck']
                ex['eventId'] = e.get('eventId') or f"ex_{ex['id']}"
                def fn(lst):
                    return [x for x in (lst or []) if x.get('id') != ex['id']] + [ex]
                _update_json('exams.json', [], fn)
                y, m, d = map(int, ex['date'].split('-'))
                start = datetime(y, m, d).isoformat()
                def evfn(evs):
                    evs = list(evs or [])
                    for x in evs:
                        if x.get('id') == ex['eventId']:
                            x['title'] = f"Exam: {ex['name']}"; x['start'] = start
                            return evs
                    return evs + [{'id': ex['eventId'], 'title': f"Exam: {ex['name']}", 'start': start, 'isDeadline': True}]
                _update_json('events.json', [], evfn)
                self._json({'ok': True, 'exam': ex})
            except Exception as err:
                self._err(500, str(err))
        elif path == '/api/exams/delete':
            eid = str(body.get('id') or '')
            try:
                gone = {}
                def fn(lst):
                    for x in lst or []:
                        if x.get('id') == eid: gone['ev'] = x.get('eventId')
                    return [x for x in (lst or []) if x.get('id') != eid]
                _update_json('exams.json', [], fn)
                if gone.get('ev'):
                    _update_json('events.json', [], lambda evs: [x for x in (evs or []) if x.get('id') != gone['ev']])
                self._json({'ok': True})
            except Exception as err:
                self._err(500, str(err))
        elif path == '/api/flags/save':
            # Add or change a flag dropped on a note (same fields as the Mac's
            # data/note_flags.json: id, note, x, y, type, comment, line, dy, anchor, created).
            f = body.get('flag') or {}
            if not f.get('id') or not f.get('note'):
                self._err(400, 'id and note required'); return
            if f.get('type') not in ('general', 'why', 'vs', 'eg', 'key'):
                f['type'] = 'general'
            try:
                keep = {k: f[k] for k in ('id', 'note', 'x', 'y', 'type', 'comment', 'line', 'dy', 'anchor', 'created') if k in f}
                keep.setdefault('created', _now_iso())
                if not keep.get('comment'): keep.pop('comment', None)
                def fn(lst):
                    lst = list(lst or [])
                    for i, x in enumerate(lst):
                        if x.get('id') == keep['id']:
                            lst[i] = {**x, **keep}
                            return lst
                    return lst + [keep]
                _update_json('note_flags.json', [], fn)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/flags/delete':
            fid = body.get('id') or ''
            try:
                _update_json('note_flags.json', [], lambda lst: [x for x in (lst or []) if x.get('id') != fid])
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/custom_food/add':
            # A food typed in for a barcode Open Food Facts doesn't know (same fields
            # as the Mac's custom_foods.json); one entry per barcode.
            name = str(body.get('name', '')).strip()
            code = str(body.get('code', '')).strip()
            if not name or not code:
                self._err(400, 'name and code required'); return
            try:
                food = {'name': name, 'kcal': float(body.get('kcal') or 0), 'perServing': bool(body.get('perServing', True)),
                        'servingName': str(body.get('servingName') or 'serving'), 'code': code}
                for k in ('p', 'c', 'f'):
                    if body.get(k): food[k] = float(body[k])
                def fn(lst):
                    return [x for x in (lst or []) if x.get('code') != code] + [food]
                _update_json('custom_foods.json', [], fn)
                self._json({'ok': True})
            except Exception as e:
                self._err(500, str(e))
        elif path == '/api/settings/list':
            # Add or remove one value in a settings list (pinned notes,
            # archived habits). Archiving unpins, unarchiving pins, as on the Mac.
            key = body.get('key'); val = body.get('value'); on = bool(body.get('on'))
            if key not in ('pinnedNotes', 'archived', 'kwUnlinked') or not isinstance(val, str) or not val:
                self._err(400, 'key and value required'); return
            try:
                def fn(st):
                    lst = [x for x in (st.get(key) or []) if x != val]
                    if on: lst.append(val)
                    st[key] = lst
                    if key == 'archived':
                        pin = [x for x in (st.get('pinned') or []) if x != val]
                        if not on: pin.append(val)
                        st['pinned'] = pin
                    return st
                st = _update_json('settings.json', {}, fn)
                self._json({'ok': True, 'settings': st})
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

    def _file(self, p: Path, ct: str, gzip_ok: bool = True) -> None:
        try:
            data = p.read_bytes()
            if gzip_ok and self._accepts_gzip():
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
        self.send_header('Access-Control-Allow-Headers', 'Content-Type, X-Orlin-Key, X-Orlin-Token')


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
    threading.Thread(target=_retry_pending_loop, daemon=True).start()
    crt, key = TLS_DIR / 'server.crt', TLS_DIR / 'server.key'
    if crt.exists() and key.exists() and len(sys.argv) <= 1:
        import ssl
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.load_cert_chain(str(crt), str(key))
        tls = _ThreadingServer(('', 8443), Handler)
        # Handshake in each connection's own thread, so one slow phone can't hold the others.
        tls.socket = ctx.wrap_socket(tls.socket, server_side=True, do_handshake_on_connect=False)
        threading.Thread(target=tls.serve_forever, daemon=True).start()
        print('Orlin server  https://0.0.0.0:8443')
    try:
        _ThreadingServer(('', port), Handler).serve_forever()
    except KeyboardInterrupt:
        print('\nstopped')
