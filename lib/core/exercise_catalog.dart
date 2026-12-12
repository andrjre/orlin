// Exercise catalogue: Orlin's own drawings (tool/exercise_art.py) and steps.

import 'dart:convert';

import 'exercise_catalog.g.dart';

class CatExercise {
  CatExercise(this.id, this.name, this.group, this.where, this.art, this.steps, this.darebee,
      {this.kit, this.easier = const [], this.harder = const []});
  final String id;
  final String name;
  final String group; // Chest, Back, Shoulders, Arms, Legs, Core
  final String where; // home (no kit) | bar (pull-up / dip bars) | gym
  /// What it needs, when that isn't obvious from [where].
  final String? kit;
  /// Ids of easier and harder versions (the progression ladder).
  final List<String> easier;
  final List<String> harder;

  /// Bodyweight: home or bar.
  bool get calisthenics => where != 'gym';
  String get whereShort => switch (where) { 'home' => 'Home', 'bar' => 'Bar', _ => 'Gym' };
  String get whereLong => kit ?? switch (where) { 'home' => 'Home, no equipment', 'bar' => 'Pull-up bar', _ => 'Gym' };
  final String art;
  final List<String> steps;
  final String? darebee; // darebee.com/exercises/<slug>.html, when one exists

  String get darebeeUrl => darebee != null
      ? 'https://darebee.com/exercises/$darebee.html'
      : 'https://duckduckgo.com/?q=${Uri.encodeQueryComponent('site:darebee.com $name')}';
}

/// Drawing op lists: frames[0] start, frames[1] finish.
typedef ArtFrames = List<List<List<num>>>;

class ExerciseCatalog {
  ExerciseCatalog._(this.all, this.byId, this._rota, this.art);

  final List<CatExercise> all;
  final Map<String, CatExercise> byId;
  final Map<String, String> _rota;
  final Map<String, ArtFrames> art;

  static ExerciseCatalog? _i;
  static ExerciseCatalog get instance => _i ??= _load();

  static ExerciseCatalog _load() {
    final j = jsonDecode(exerciseCatalogJson) as Map<String, dynamic>;
    final all = [
      for (final e in j['exercises'] as List)
        CatExercise(e['id'], e['name'], e['group'], e['where'], e['art'],
            [for (final s in e['steps'] as List) '$s'], e['darebee'] as String?,
            kit: e['kit'] as String?,
            easier: [for (final x in (e['easier'] as List?) ?? const []) '$x'],
            harder: [for (final x in (e['harder'] as List?) ?? const []) '$x']),
    ];
    final art = <String, ArtFrames>{
      for (final e in (j['art'] as Map<String, dynamic>).entries)
        e.key: [
          for (final frame in e.value as List)
            [for (final op in frame as List) [for (final v in op as List) v as num]],
        ],
    };
    return ExerciseCatalog._(all, {for (final e in all) e.id: e},
        (j['rota'] as Map<String, dynamic>).cast<String, String>(), art);
  }

  /// The catalogue entry for a rota exercise name, ignoring case and brackets.
  CatExercise? forRotaName(String name) {
    final id = _rota[name] ?? _rota.entries.where((e) => _bare(e.key) == _bare(name)).firstOrNull?.value;
    if (id != null) return byId[id];
    // Else an exercise of that name ("Pull-ups" finds Pull-up).
    final b = _bare(name).replaceAll(RegExp(r's$'), '');
    return all.where((e) => _bare(e.name).replaceAll(RegExp(r's$'), '') == b).firstOrNull;
  }

  static String _bare(String s) => s.toLowerCase().replaceAll(RegExp(r'\s*\(.*?\)'), '').trim();
}
