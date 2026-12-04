/// Applies a patch the Pi left in data/inbox (see sync/pi_server.py,
/// "record-level sync"): only what the phone changed, so changes made on the
/// Mac meanwhile are kept.
///
/// Each op is `[path, value]` (set) or `[path]` (delete). A path step is a map
/// key, or `["@", field, value]`: the record in a list whose [field] is [value],
/// or `["#", value]`: one value in a list of plain values (set to add, delete to remove).
dynamic applyPatchOps(dynamic root, List ops) {
  for (final raw in ops) {
    final op = raw as List;
    final path = op[0] as List;
    final del = op.length < 2;
    final value = del ? null : op[1];
    if (path.isEmpty) {
      if (!del) root = value;
      continue;
    }
    root ??= _isRecordStep(path.first) ? <dynamic>[] : <String, dynamic>{};
    var cur = root;
    var ok = true;
    for (var i = 0; i < path.length - 1 && ok; i++) {
      final next = _child(cur, path[i], create: !del, nextIsRecord: _isRecordStep(path[i + 1]));
      if (next == null) ok = false;
      cur = next;
    }
    if (!ok) continue; // deleting something already gone
    _setLast(cur, path.last, del, value);
  }
  return root;
}

bool _isRecordStep(dynamic step) =>
    step is List && ((step.length == 3 && step[0] == '@') || (step.length == 2 && step[0] == '#'));
bool _isValueStep(dynamic step) => step is List && step.length == 2 && step[0] == '#';

dynamic _child(dynamic cur, dynamic step, {required bool create, required bool nextIsRecord}) {
  dynamic fresh() => nextIsRecord ? <dynamic>[] : <String, dynamic>{};
  if (_isRecordStep(step) && cur is List) {
    final f = step[1], v = step[2];
    for (final x in cur) {
      if (x is Map && x[f] == v) return x;
    }
    if (!create) return null;
    final item = <String, dynamic>{f as String: v};
    cur.add(item);
    return item;
  }
  if (step is String && cur is Map) {
    final x = cur[step];
    if (x != null) return x;
    if (!create) return null;
    return cur[step] = fresh();
  }
  return null;
}

void _setLast(dynamic cur, dynamic step, bool del, dynamic value) {
  if (_isValueStep(step) && cur is List) {
    final v = step[1];
    if (del) {
      cur.remove(v);
    } else if (!cur.contains(v)) {
      cur.add(v);
    }
    return;
  }
  if (_isRecordStep(step) && cur is List) {
    final f = step[1], v = step[2];
    final i = cur.indexWhere((x) => x is Map && x[f] == v);
    if (del) {
      if (i >= 0) cur.removeAt(i);
    } else if (i >= 0) {
      cur[i] = value;
    } else {
      cur.add(value);
    }
  } else if (step is String && cur is Map) {
    if (del) {
      cur.remove(step);
    } else {
      cur[step] = value;
    }
  }
}
