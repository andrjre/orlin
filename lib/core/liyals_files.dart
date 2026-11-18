import 'dart:io';

/// Where an item's folder of raw photos lives. The folder itself is the
/// source of truth: it moves along as the item moves through the pipeline.
///
///   liyals/toEdit/<name>   raw photos, not edited yet
///   liyals/edited/<name>   edits are done, still needs listing
///   liyals/listed/<name>   listed (or sold); out of the way
enum Stage { toEdit, edited, listed }

class LiyalsItem {
  LiyalsItem(this.name, this.stage, this.dir, this.raw, this.editedPhotos, this.listingFile);

  final String name;
  final Stage stage;
  final Directory dir;

  /// Raw photos in the item's own folder.
  final List<File> raw;

  /// Upload-ready edits from liyals/ready/<name>, when they exist.
  final List<File> editedPhotos;

  /// listing.txt, if one has been saved.
  final File? listingFile;

  /// Best photos to show: the edits if there are any, otherwise the raws.
  List<File> get photos => editedPhotos.isNotEmpty ? editedPhotos : raw;
}

class ScanResult {
  ScanResult(this.items, this.promoted, this.listedCount);

  /// Items in toEdit and edited (listed ones are only counted).
  final List<LiyalsItem> items;

  /// Names moved from toEdit to edited during this scan because edits were found.
  final List<String> promoted;
  final int listedCount;
}

class LiyalsFolders {
  LiyalsFolders(this.root, {String? affinity}) : affinityRoot = affinity;

  factory LiyalsFolders.standard() {
    final env = Platform.environment;
    final home = env['HOME'] ?? '.';
    final o = env['LIYALS_DIR'];
    return LiyalsFolders(
      (o != null && o.isNotEmpty) ? o : '$home/Documents/liyals',
      affinity: env['AFFINITY_DIR'] ?? '$home/Library/Mobile Documents/iCloud~com~canva~affinity/Documents',
    );
  }

  final String root;

  /// Affinity's iCloud documents folder (one folder of finished PNGs per item).
  final String? affinityRoot;

  Directory get toEditDir => Directory('$root/toEdit');
  Directory get editedDir => Directory('$root/edited');
  Directory get listedDir => Directory('$root/listed');
  Directory get readyDir => Directory('$root/ready');
  File get studioLauncher => File('$root/liyals-app/run.command');
  File get tracker => File('$root/liyals Tracker.xlsm');

  Directory stageDir(Stage s) => switch (s) {
        Stage.toEdit => toEditDir,
        Stage.edited => editedDir,
        Stage.listed => listedDir,
      };

  static const _imageExt = ['.jpg', '.jpeg', '.png'];

  static bool _isImage(FileSystemEntity f) =>
      f is File && _imageExt.any((x) => f.path.toLowerCase().endsWith(x));

  static String _base(FileSystemEntity e) => e.uri.pathSegments.where((s) => s.isNotEmpty).last;

  Future<List<File>> _images(Directory d) async {
    if (!await d.exists()) return [];
    final files = await d.list().where(_isImage).cast<File>().toList();
    // 1.jpg, 2.jpg, ... 10.jpg in number order; everything else by name.
    int? n(File f) => int.tryParse(_base(f).split('.').first);
    files.sort((a, b) {
      final x = n(a), y = n(b);
      if (x != null && y != null) return x.compareTo(y);
      return a.path.compareTo(b.path);
    });
    return files;
  }

  /// True when finished edits exist for [name]: upload JPGs in ready/, or a
  /// folder of exports in Affinity's iCloud documents.
  Future<bool> hasEdits(String name) async {
    if ((await _images(Directory('${readyDir.path}/$name'))).isNotEmpty) return true;
    final a = affinityRoot;
    if (a == null) return false;
    try {
      final d = Directory('$a/$name');
      return await d.exists() && !await d.list().isEmpty;
    } catch (_) {
      return false; // no permission for the iCloud folder: just skip the check
    }
  }

  /// Moves an item's folder to another stage. Never overwrites: returns false
  /// if a folder with that name is already there.
  Future<bool> move(String name, Stage from, Stage to) async {
    final src = Directory('${stageDir(from).path}/$name');
    final dst = Directory('${stageDir(to).path}/$name');
    if (!await src.exists() || await dst.exists()) return false;
    await stageDir(to).create(recursive: true);
    await src.rename(dst.path);
    return true;
  }

  /// Lists the pipeline. Items in toEdit whose edits already exist are moved
  /// to edited/ first, so toEdit only ever holds what still needs editing.
  /// Names in [keep] are left in toEdit even if edits exist (sent back for a redo).
  Future<ScanResult> scan({Set<String> keep = const {}}) async {
    final promoted = <String>[];
    for (final name in await _names(toEditDir)) {
      if (keep.contains(name)) continue;
      if (await hasEdits(name) && await move(name, Stage.toEdit, Stage.edited)) promoted.add(name);
    }
    final listedNames = Set<String>.from(await _names(listedDir));
    final items = <LiyalsItem>[
      ...await _scanStage(Stage.edited),
      ...await _scanStage(Stage.toEdit),
    ].where((i) => !listedNames.contains(i.name)).toList();
    return ScanResult(items, promoted, listedNames.length);
  }

  Future<List<String>> _names(Directory d) async {
    if (!await d.exists()) return [];
    final out = <String>[];
    await for (final e in d.list()) {
      if (e is Directory && !_base(e).startsWith('.')) out.add(_base(e));
    }
    out.sort();
    return out;
  }

  Future<List<LiyalsItem>> _scanStage(Stage stage) async {
    final out = <LiyalsItem>[];
    for (final name in await _names(stageDir(stage))) {
      out.add(await item(name, stage));
    }
    return out;
  }

  Future<LiyalsItem> item(String name, Stage stage) async {
    final dir = Directory('${stageDir(stage).path}/$name');
    final ready = Directory('${readyDir.path}/$name');
    File? listing;
    for (final p in ['${ready.path}/listing.txt', '${dir.path}/listing.txt']) {
      if (await File(p).exists()) {
        listing = File(p);
        break;
      }
    }
    return LiyalsItem(name, stage, dir, await _images(dir), await _images(ready), listing);
  }

  /// listing.txt goes next to the upload photos when ready/<name> exists,
  /// otherwise into the item's own folder.
  Future<File> listingTarget(LiyalsItem i) async {
    final ready = Directory('${readyDir.path}/${i.name}');
    return File('${(await ready.exists() ? ready : i.dir).path}/listing.txt');
  }
}
