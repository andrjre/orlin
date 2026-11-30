// Exercise library: pictures and instructions from free-exercise-db
// (github.com/yuhonas/free-exercise-db, public domain / Unlicense), plus
// links to Darebee pages. Darebee's own pictures are CC BY-NC-ND and may not
// be put inside apps, so the app only links to them.

import 'dart:convert';
import 'dart:io';

const exDbBase = 'https://raw.githubusercontent.com/yuhonas/free-exercise-db/main';

class LibExercise {
  LibExercise({
    required this.id,
    required this.name,
    required this.level,
    required this.equipment,
    required this.category,
    required this.primary,
    required this.secondary,
    required this.instructions,
    required this.images,
  });

  final String id;
  final String name;
  final String level;
  final String equipment; // "body only", "dumbbell", "machine", "cable", ...
  final String category;  // "strength", "stretching", ...
  final List<String> primary;
  final List<String> secondary;
  final List<String> instructions;
  final List<String> images; // relative paths, e.g. "Pushups/0.jpg"

  factory LibExercise.fromJson(Map<String, dynamic> j) => LibExercise(
        id: j['id'] as String,
        name: j['name'] as String,
        level: (j['level'] as String?) ?? '',
        equipment: (j['equipment'] as String?) ?? 'other',
        category: (j['category'] as String?) ?? '',
        primary: [for (final m in (j['primaryMuscles'] as List? ?? [])) '$m'],
        secondary: [for (final m in (j['secondaryMuscles'] as List? ?? [])) '$m'],
        instructions: [for (final s in (j['instructions'] as List? ?? [])) '$s'],
        images: [for (final s in (j['images'] as List? ?? [])) '$s'],
      );

  String imageUrl(int i) => '$exDbBase/exercises/${images[i]}';
}

/// How one of Andre's rota exercises maps to the library.
class ExRef {
  const ExRef({this.ids = const [], this.darebee, this.howTo, this.note});

  /// Library ids with pictures (first is the main one).
  final List<String> ids;

  /// Darebee page slug (darebee.com/exercises/<slug>.html), checked to exist.
  final String? darebee;

  /// Steps written for exercises the library doesn't have.
  final List<String>? howTo;

  /// Shown under the pictures, e.g. when the picture is a close variant.
  final String? note;
}

/// Rota exercise name -> library entry. Names are the ones in rota.dart.
const exerciseRefs = <String, ExRef>{
  'Assisted pull-up': ExRef(ids: ['Band_Assisted_Pull-Up'], note: 'Pictured with a band; the gym machine is the same movement with a knee pad.'),
  'Bicep curl': ExRef(ids: ['Dumbbell_Bicep_Curl']),
  'Bodyweight tricep extension (hands on a chair)': ExRef(ids: ['Body_Tricep_Press'], darebee: 'tricep-extensions'),
  'Bulgarian split squat (back foot on the sofa)': ExRef(ids: ['Split_Squats'], note: 'Rest your back foot on the sofa behind you.'),
  'Cable crunch': ExRef(ids: ['Cable_Crunch']),
  'Cable face pull': ExRef(ids: ['Face_Pull']),
  'Cable lateral raise': ExRef(ids: ['Cable_Seated_Lateral_Raise', 'Side_Lateral_Raise']),
  'Chair dips': ExRef(ids: ['Bench_Dips'], note: 'Pictured on a bench; a sturdy chair works the same way.'),
  'Converging chest press': ExRef(ids: ['Leverage_Chest_Press']),
  'Crunches on a mat': ExRef(ids: ['Crunches'], darebee: 'crunches'),
  'Decline push-ups (feet on a chair)': ExRef(ids: ['Push-Ups_With_Feet_Elevated']),
  'Diamond push-ups': ExRef(ids: ['Push-Ups_-_Close_Triceps_Position']),
  'Dumbbell Arnold press': ExRef(ids: ['Arnold_Dumbbell_Press']),
  'Dumbbell Romanian deadlift': ExRef(ids: ['Stiff-Legged_Dumbbell_Deadlift']),
  'Dumbbell goblet squat': ExRef(ids: ['Goblet_Squat']),
  'Goblet squat': ExRef(ids: ['Goblet_Squat']),
  'Dumbbell hammer curl': ExRef(ids: ['Hammer_Curls']),
  'Dumbbell walking lunges': ExRef(ids: ['Dumbbell_Lunges']),
  'Hanging knee raise': ExRef(ids: ['Hanging_Leg_Raise'], note: 'Pictured with straight legs; bend your knees and bring them to your chest.'),
  'Hip abductor + adductor': ExRef(ids: ['Thigh_Abductor', 'Thigh_Adductor']),
  'Incline dumbbell press': ExRef(ids: ['Incline_Dumbbell_Press']),
  'Leg curl': ExRef(ids: ['Seated_Leg_Curl', 'Lying_Leg_Curls']),
  'Leg extension': ExRef(ids: ['Leg_Extensions']),
  'Leg press': ExRef(ids: ['Leg_Press']),
  'Low-to-high cable fly': ExRef(ids: ['Low_Cable_Crossover']),
  'Lying leg raise on a bench': ExRef(ids: ['Flat_Bench_Lying_Leg_Raise'], darebee: 'leg-raises'),
  'Lying leg raises': ExRef(ids: ['Flat_Bench_Lying_Leg_Raise'], darebee: 'leg-raises', note: 'Pictured on a bench; on the floor, keep your lower back pressed down.'),
  'Overhead dumbbell tricep extension': ExRef(ids: ['Standing_Dumbbell_Triceps_Extension']),
  'Pallof press': ExRef(ids: ['Pallof_Press']),
  'Pec deck': ExRef(ids: ['Butterfly']),
  'Pike push-ups, feet raised': ExRef(howTo: [
    'Put your feet on a chair or sofa and your hands on the floor, a little wider than your shoulders.',
    'Walk your hands back and lift your hips until your body makes an upside-down V, head between your arms.',
    'Bend your elbows and lower the top of your head towards the floor, just in front of your hands.',
    'Press back up until your arms are straight. Keep your hips high the whole time.',
  ]),
  'Push-ups': ExRef(ids: ['Pushups'], darebee: 'push-ups'),
  'Push-ups, 2s squeeze at the top': ExRef(ids: ['Pushups'], darebee: 'push-ups', note: 'At the top, squeeze your chest and push the floor away for 2 seconds.'),
  'Wide push-ups, slow (3s down)': ExRef(ids: ['Push-Up_Wide'], darebee: 'push-ups', note: 'Take 3 seconds on the way down.'),
  'Rear delt / pec fly': ExRef(ids: ['Reverse_Machine_Flyes', 'Butterfly']),
  'Reverse crunch': ExRef(ids: ['Reverse_Crunch'], darebee: 'reverse-crunches'),
  'Reverse lunges': ExRef(ids: ['Dumbbell_Rear_Lunge'], darebee: 'reverse-lunges', note: 'Pictured with dumbbells; at home, do it with your hands on your hips.'),
  'Seated dip': ExRef(ids: ['Dip_Machine']),
  'Seated row': ExRef(ids: ['Seated_Cable_Rows']),
  'Shoulder press machine': ExRef(ids: ['Leverage_Shoulder_Press']),
  'Side plank': ExRef(ids: ['Side_Bridge']),
  'Side-lying leg raises': ExRef(darebee: 'side-leg-raises', howTo: [
    'Lie on your side with your legs straight and stacked, head resting on your lower arm.',
    'Keep your top leg straight and toes pointing forward, and lift it as high as you can without rolling back.',
    'Pause for a second at the top, then lower it slowly.',
    'Do all the reps, then switch sides.',
  ]),
  'Single-arm dumbbell row': ExRef(ids: ['One-Arm_Dumbbell_Row']),
  'Single-leg Romanian deadlift': ExRef(ids: ['Kettlebell_One-Legged_Deadlift'], note: 'Pictured with a kettlebell; at home, do it with no weight or a filled bag.'),
  'Single-leg calf raise': ExRef(ids: ['Standing_Calf_Raises'], darebee: 'calf-raises', note: 'Stand on one foot on a step and hold a wall for balance.'),
  'Slow crunches': ExRef(ids: ['Crunches'], darebee: 'crunches', note: 'Take 2 to 3 seconds up and down.'),
  'Slow squats (3s down)': ExRef(ids: ['Bodyweight_Squat'], darebee: 'squats', note: 'Take 3 seconds on the way down.'),
  'Smith squat': ExRef(ids: ['Smith_Machine_Squat']),
  'Standing dumbbell calf raise': ExRef(ids: ['Standing_Dumbbell_Calf_Raise']),
  'Superman hold': ExRef(ids: ['Superman'], darebee: 'superman-hold'),
  'Suspension trainer knee tuck': ExRef(ids: ['Suspended_Reverse_Crunch']),
  'Suspension trainer row': ExRef(ids: ['Inverted_Row_with_Straps']),
  'Triceps extension': ExRef(ids: ['Machine_Triceps_Extension', 'Cable_Rope_Overhead_Triceps_Extension']),
  'Prone Y-raises': ExRef(howTo: [
    'Lie face down with your arms stretched out above your head in a Y shape, thumbs pointing up.',
    'Squeeze your shoulder blades down and back, and lift your arms off the floor.',
    'Hold for a second at the top, then lower slowly. Keep your forehead just off the floor.',
  ]),
  'Prone T-raises': ExRef(howTo: [
    'Lie face down with your arms straight out to the sides in a T shape, thumbs pointing up.',
    'Squeeze your shoulder blades together and lift your arms off the floor.',
    'Hold for a second at the top, then lower slowly.',
  ]),
  'Prone W-raises': ExRef(howTo: [
    'Lie face down. Bend your elbows and tuck them by your sides so your arms make a W.',
    'Squeeze your shoulder blades together and down, and lift your elbows and hands off the floor.',
    'Hold for a second at the top, then lower slowly.',
  ]),
  'Reverse snow angels': ExRef(howTo: [
    'Lie face down with your arms by your sides, palms down, hands just off the floor.',
    'Keeping your arms straight and off the floor, sweep them out to the sides and up over your head.',
    'Sweep them back down to your sides. Move slowly and keep your shoulder blades squeezed.',
  ]),
  'Wall sit': ExRef(howTo: [
    'Stand with your back flat against a wall, feet about 60 cm out from it, hip-width apart.',
    'Slide down until your thighs are parallel to the floor and your knees are over your ankles.',
    'Hold that position, arms crossed or by your sides. Do not rest your hands on your legs.',
  ]),
  'Towel curl (pull against your foot)': ExRef(howTo: [
    'Sit on a chair and loop a towel under one foot, holding an end in each hand, palms up.',
    'Curl your hands up towards your shoulders while pushing down with your foot to make it hard.',
    'Lower slowly, still resisting with your foot. Your foot sets how heavy it is.',
  ]),
  'Towel hammer curl': ExRef(howTo: [
    'Sit on a chair and loop a towel under one foot, holding an end in each hand, palms facing each other.',
    'Curl your hands up towards your shoulders while pushing down with your foot.',
    'Lower slowly, still resisting with your foot.',
  ]),
  'Towel slide leg curl': ExRef(ids: ['Ball_Leg_Curl'], howTo: [
    'Lie on your back on a smooth floor with your heels on a towel, knees bent.',
    'Lift your hips into a bridge.',
    'Keeping your hips up, slide your heels away until your legs are almost straight.',
    'Pull your heels back in towards your bum. That is one rep.',
  ], note: 'Pictured with a ball; the towel version is the same movement on the floor.'),
};

/// Looks up [name] in [exerciseRefs], ignoring case and anything in brackets.
ExRef? refFor(String name) {
  final r = exerciseRefs[name];
  if (r != null) return r;
  final lower = name.toLowerCase();
  for (final e in exerciseRefs.entries) {
    if (e.key.toLowerCase() == lower) return e.value;
  }
  final bare = lower.replaceAll(RegExp(r'\s*\(.*?\)'), '').trim();
  for (final e in exerciseRefs.entries) {
    if (e.key.toLowerCase().replaceAll(RegExp(r'\s*\(.*?\)'), '').trim() == bare) return e.value;
  }
  return null;
}

String darebeeUrl(String name, ExRef? ref) => ref?.darebee != null
    ? 'https://darebee.com/exercises/${ref!.darebee}.html'
    : 'https://duckduckgo.com/?q=${Uri.encodeQueryComponent('site:darebee.com $name')}';

/// Downloads and caches the library index and pictures under [cacheDir].
class ExerciseLibrary {
  ExerciseLibrary(this.cacheDir);
  final String cacheDir;

  List<LibExercise> all = [];
  Map<String, LibExercise> byId = {};

  File get _index => File('$cacheDir/exercises.json');

  Future<HttpClientResponse> _get(HttpClient c, String url) async {
    final req = await c.getUrl(Uri.parse(url));
    req.headers.set('User-Agent', 'OrlinApp/1.0 (personal use)');
    return req.close();
  }

  /// Loads the cached index, or downloads it (about 1 MB) the first time.
  Future<void> load() async {
    String? text;
    if (await _index.exists()) {
      text = await _index.readAsString();
    } else {
      final c = HttpClient()..connectionTimeout = const Duration(seconds: 10);
      try {
        final res = await _get(c, '$exDbBase/dist/exercises.json');
        if (res.statusCode != 200) throw HttpException('library download failed (${res.statusCode})');
        text = await res.transform(utf8.decoder).join();
        await _index.parent.create(recursive: true);
        await _index.writeAsString(text);
      } finally {
        c.close();
      }
    }
    all = [for (final j in jsonDecode(text) as List) LibExercise.fromJson(j as Map<String, dynamic>)]
      ..sort((a, b) => a.name.compareTo(b.name));
    byId = {for (final e in all) e.id: e};
  }

  /// Path of picture [i] of [e] on disk, downloading it first if needed.
  Future<File?> image(LibExercise e, int i) async {
    if (i >= e.images.length) return null;
    final f = File('$cacheDir/img/${e.images[i]}');
    if (await f.exists()) return f;
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final res = await _get(c, e.imageUrl(i));
      if (res.statusCode != 200) return null;
      final bytes = <int>[];
      await for (final chunk in res) {
        bytes.addAll(chunk);
      }
      await f.parent.create(recursive: true);
      await f.writeAsBytes(bytes);
      return f;
    } catch (_) {
      return null;
    } finally {
      c.close();
    }
  }
}
