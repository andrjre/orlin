import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Where one in-cell picture sits inside the tracker's zip.
class PictureRef {
  PictureRef(this.entry, this.offset, this.compSize, this.method, this.size, this.crc);

  /// e.g. xl/media/image12.png
  final String entry;
  final int offset, compSize, method, size, crc;

  /// Stable name for a thumbnail cache: changes whenever the picture does.
  String get cacheKey => '${crc.toRadixString(16)}_$size';
}

/// Read-only view of liyals Tracker.xlsm (Sheet1). The file is ~100MB of
/// in-cell pictures, so only the small XML parts are pulled out of the zip
/// (pictures are read one at a time on demand); nothing is ever written back.
var _idSeq = 0;

/// A new unique row id (time-based, with a counter for rows made in the same microsecond).
String newRowId() => '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${(_idSeq++).toRadixString(36)}';

class TrackerRow {
  TrackerRow({
    String? id,
    required this.sheetRow,
    required this.name,
    required this.status,
    this.putUp,
    this.sold,
    this.bought,
    this.price,
    this.profit,
    this.platform = '',
    this.picture,
    this.picturePath,
    Map<int, String>? relisted,
  })  : id = id ?? newRowId(),
        relisted = relisted ?? {};

  /// Stable identity. Names repeat (three "True Religion Black Zip-up"s), so
  /// edits and deletes go by this, never by name.
  final String id;

  /// Row number in the sheet (2 = first data row).
  final int sheetRow;
  final String name;
  final PictureRef? picture;
  /// Local file path for app-managed row pictures (copied into data/pictures/).
  final String? picturePath;

  /// Put Up / Need 2 Ship / Shipped / Delivered
  final String status;
  final DateTime? putUp;
  final DateTime? sold;
  final double? bought;
  final double? price;
  final double? profit;
  final String platform;
  /// Relists done: stage (days up, 21 / 42) -> yyyy-mm-dd it was relisted.
  final Map<int, String> relisted;

  bool get isLive => status.toLowerCase() == 'put up';
  bool get toShip => status.toLowerCase() == 'need 2 ship';
  bool get isSold => ['need 2 ship', 'shipped', 'delivered'].contains(status.toLowerCase());
  bool get isSaving => status.toLowerCase() == 'saving';

  double? get margin => (price != null && price! > 0 && profit != null) ? profit! / price! : null;

  int? daysUp(DateTime today) => putUp == null ? null : today.difference(putUp!).inDays;

  int? get daysToSell => (putUp != null && sold != null) ? sold!.difference(putUp!).inDays : null;

  /// The sheet's UPTIME column: days from put up to sold, or to today if unsold.
  int? uptime(DateTime today) => putUp == null ? null : (sold ?? today).difference(putUp!).inDays;

  /// sheetRow == 0 means this row was created in the app, not read from Excel.
  bool get isAppEntry => sheetRow == 0;

  TrackerRow copyWith({
    int? sheetRow,
    String? name, String? status, DateTime? putUp, DateTime? sold,
    double? bought, double? price, double? profit, String? platform,
    Object? picturePath = _sentinel,
  }) => TrackerRow(
    id: id,
    sheetRow: sheetRow ?? this.sheetRow,
    name: name ?? this.name,
    status: status ?? this.status,
    putUp: putUp ?? this.putUp,
    sold: sold ?? this.sold,
    bought: bought ?? this.bought,
    price: price != null ? price : this.price,
    profit: profit != null ? profit : this.profit,
    platform: platform ?? this.platform,
    picture: picture,
    picturePath: picturePath == _sentinel ? this.picturePath : picturePath as String?,
    relisted: Map.of(relisted),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'status': status,
    if (putUp != null) 'putUp': putUp!.toIso8601String(),
    if (sold != null) 'sold': sold!.toIso8601String(),
    if (bought != null) 'bought': bought,
    if (price != null) 'price': price,
    if (profit != null) 'profit': profit,
    if (platform.isNotEmpty) 'platform': platform,
    if (picturePath != null) 'picturePath': picturePath,
    if (relisted.isNotEmpty) 'relisted': {for (final e in relisted.entries) '${e.key}': e.value},
  };

  factory TrackerRow.app({
    required String name,
    double? bought,
    String platform = '',
    DateTime? putUp,
  }) => TrackerRow(
    sheetRow: 0,
    name: name,
    status: 'Put Up',
    putUp: putUp ?? DateTime.now(),
    bought: bought,
    platform: platform,
  );

  factory TrackerRow.fromJson(Map<String, dynamic> j) => TrackerRow(
    id: j['id'] as String?,
    sheetRow: 0,
    name: j['name'] as String? ?? '',
    status: j['status'] as String? ?? 'Put Up',
    putUp: j['putUp'] != null ? DateTime.parse(j['putUp'] as String) : null,
    sold: j['sold'] != null ? DateTime.parse(j['sold'] as String) : null,
    bought: (j['bought'] as num?)?.toDouble(),
    price: (j['price'] as num?)?.toDouble(),
    profit: (j['profit'] as num?)?.toDouble(),
    platform: j['platform'] as String? ?? '',
    picturePath: j['picturePath'] as String?,
    relisted: {
      for (final e in (j['relisted'] as Map<String, dynamic>? ?? const {}).entries)
        if (int.tryParse(e.key) != null) int.parse(e.key): e.value as String,
    },
  );
}

const _sentinel = Object();

const _sheetPart = 'xl/worksheets/sheet1.xml';
const _stringsPart = 'xl/sharedStrings.xml';
const _metaPart = 'xl/metadata.xml';
const _rvPart = 'xl/richData/rdrichvalue.xml';
const _rvRelPart = 'xl/richData/richValueRel.xml';
const _rvRelRelsPart = 'xl/richData/_rels/richValueRel.xml.rels';

Future<List<TrackerRow>> readTracker(String path) async {
  final zip = await _ZipDir.open(path);
  try {
    final sheet = await zip.text(_sheetPart);
    if (sheet == null) throw const FormatException('Tracker has no Sheet1');
    final strings = _sharedStrings(await zip.text(_stringsPart) ?? '');
    List<PictureRef?> pictures = const [];
    try {
      pictures = _pictureTable(
        await zip.text(_metaPart) ?? '',
        await zip.text(_rvPart) ?? '',
        await zip.text(_rvRelPart) ?? '',
        await zip.text(_rvRelRelsPart) ?? '',
        zip,
      );
    } catch (_) {
      // Pictures are a nicety: a layout Excel changes should never break the table.
    }
    return _rows(sheet, strings, pictures);
  } finally {
    await zip.close();
  }
}

/// Reads one picture's bytes straight out of the tracker file.
Future<Uint8List?> readTrackerPicture(String path, PictureRef ref) async {
  final f = await File(path).open();
  try {
    final lh = await _read(f, ref.offset, 30);
    if (lh.length < 30 || _u32(lh, 0) != 0x04034b50) return null;
    final data = await _read(f, ref.offset + 30 + _u16(lh, 26) + _u16(lh, 28), ref.compSize);
    if (ref.method == 0) return data;
    if (ref.method == 8) return Uint8List.fromList(ZLibDecoder(raw: true).convert(data));
    return null;
  } finally {
    await f.close();
  }
}

/// In-cell pictures: a cell's vm="N" points (1-based) into valueMetadata,
/// which points into futureMetadata, then a rich value, then a relationship,
/// then the image file. Returns the picture for each vm index (index 0 unused).
List<PictureRef?> _pictureTable(String meta, String rv, String rvRel, String rels, _ZipDir zip) {
  final future = RegExp(r'<futureMetadata[^>]*>(.*?)</futureMetadata>', dotAll: true).firstMatch(meta)?.group(1) ?? '';
  final rvb = [for (final m in RegExp(r'<xlrd:rvb i="(\d+)"').allMatches(future)) int.parse(m.group(1)!)];
  final value = RegExp(r'<valueMetadata[^>]*>(.*?)</valueMetadata>', dotAll: true).firstMatch(meta)?.group(1) ?? '';
  final vm = [for (final m in RegExp(r'<rc t="\d+" v="(\d+)"').allMatches(value)) int.parse(m.group(1)!)];
  final relIndex = [
    for (final m in RegExp(r'<rv [^>]*>\s*<v>(\d+)</v>').allMatches(rv)) int.parse(m.group(1)!),
  ];
  final relIds = [for (final m in RegExp(r'<rel r:id="([^"]+)"').allMatches(rvRel)) m.group(1)!];
  final targets = <String, String>{};
  for (final m in RegExp(r'<Relationship ([^>]*)/?>').allMatches(rels)) {
    final a = m.group(1)!;
    final id = RegExp(r'Id="([^"]+)"').firstMatch(a)?.group(1);
    final t = RegExp(r'Target="([^"]+)"').firstMatch(a)?.group(1);
    if (id != null && t != null) targets[id] = t.startsWith('../') ? 'xl/${t.substring(3)}' : 'xl/richData/$t';
  }
  final out = <PictureRef?>[null];
  for (final k in vm) {
    PictureRef? ref;
    if (k < rvb.length && rvb[k] < relIndex.length && relIndex[rvb[k]] < relIds.length) {
      ref = zip.entries[targets[relIds[relIndex[rvb[k]]]]];
    }
    out.add(ref);
  }
  return out;
}

// ---------------------------------------------------------------- xlsx parsing

final _si = RegExp(r'<si>(.*?)</si>', dotAll: true);
final _t = RegExp(r'<t[^>]*>(.*?)</t>', dotAll: true);
final _row = RegExp(r'<row [^>]*>(.*?)</row>', dotAll: true);
final _cell = RegExp(r'<c r="([A-Z]+)\d+"([^>]*?)(?:/>|>(.*?)</c>)', dotAll: true);
final _v = RegExp(r'<v>(.*?)</v>', dotAll: true);
final _is = RegExp(r'<is>(.*?)</is>', dotAll: true);

List<String> _sharedStrings(String xml) =>
    [for (final m in _si.allMatches(xml)) _unescape(_t.allMatches(m.group(1)!).map((t) => t.group(1)!).join())];

String _unescape(String s) => s
    .replaceAllMapped(RegExp(r'&#(x?)([0-9a-fA-F]+);'),
        (m) => String.fromCharCode(int.parse(m.group(2)!, radix: m.group(1)!.isEmpty ? 10 : 16)))
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

final _rowNum = RegExp(r'<row [^>]*\br="(\d+)"');
final _vmAttr = RegExp(r'\bvm="(\d+)"');

List<TrackerRow> _rows(String sheet, List<String> strings, List<PictureRef?> pictures) {
  final out = <TrackerRow>[];
  var first = true;
  for (final r in _row.allMatches(sheet)) {
    if (first) {
      first = false; // header
      continue;
    }
    final cells = <String, String>{};
    PictureRef? picture;
    for (final c in _cell.allMatches(r.group(1)!)) {
      final col = c.group(1)!;
      if (col.length > 1 || col.compareTo('K') > 0) continue; // A..K only
      final attrs = c.group(2)!, inner = c.group(3) ?? '';
      if (col == 'A') {
        final vm = int.tryParse(_vmAttr.firstMatch(attrs)?.group(1) ?? '');
        if (vm != null && vm < pictures.length) picture = pictures[vm];
        continue;
      }
      String? val;
      if (attrs.contains('t="inlineStr"')) {
        final i = _is.firstMatch(inner);
        if (i != null) val = _unescape(_t.allMatches(i.group(1)!).map((t) => t.group(1)!).join());
      } else {
        val = _v.firstMatch(inner)?.group(1);
        if (val != null && attrs.contains('t="s"')) val = strings[int.parse(val)];
        if (val != null && attrs.contains('t="str"')) val = _unescape(val);
      }
      if (val != null) cells[col] = val.trim();
    }
    final name = cells['B'] ?? '';
    final status = cells['C'] ?? '';
    if (name.isEmpty || status.isEmpty) continue;
    out.add(TrackerRow(
      sheetRow: int.tryParse(_rowNum.firstMatch(r.group(0)!)?.group(1) ?? '') ?? out.length + 2,
      name: name.replaceAll(RegExp(r'\s+'), ' '),
      picture: picture,
      status: status,
      putUp: _date(cells['D']),
      sold: _date(cells['E']),
      bought: double.tryParse(cells['G'] ?? ''),
      price: double.tryParse(cells['H'] ?? ''),
      profit: double.tryParse(cells['I'] ?? ''),
      platform: cells['J'] ?? '',
    ));
  }
  return out;
}

/// Excel serial date -> UTC day.
DateTime? _date(String? v) {
  final n = double.tryParse(v ?? '');
  if (n == null || n < 1) return null;
  return DateTime.utc(1899, 12, 30).add(Duration(days: n.floor()));
}

// ---------------------------------------------------------------- minimal zip reader

int _u16(Uint8List b, int o) => b[o] | (b[o + 1] << 8);
int _u32(Uint8List b, int o) => b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);

Future<Uint8List> _read(RandomAccessFile f, int offset, int length) async {
  await f.setPosition(offset);
  return f.read(length);
}

/// A zip's table of contents, with entries read on demand (never the whole archive).
class _ZipDir {
  _ZipDir(this._f, this.entries);

  final RandomAccessFile _f;
  final Map<String, PictureRef> entries;

  static Future<_ZipDir> open(String path) async {
    final f = await File(path).open();
    try {
      final size = await f.length();
      final tailLen = size < 66000 ? size : 66000;
      final tail = await _read(f, size - tailLen, tailLen);
      var eocd = -1;
      for (var i = tail.length - 22; i >= 0; i--) {
        if (_u32(tail, i) == 0x06054b50) {
          eocd = i;
          break;
        }
      }
      if (eocd < 0) throw const FormatException('Not a zip file');
      final cdSize = _u32(tail, eocd + 12), cdOffset = _u32(tail, eocd + 16);
      final cd = await _read(f, cdOffset, cdSize);
      final entries = <String, PictureRef>{};
      var p = 0;
      while (p + 46 <= cd.length && _u32(cd, p) == 0x02014b50) {
        final nameLen = _u16(cd, p + 28), extraLen = _u16(cd, p + 30), commentLen = _u16(cd, p + 32);
        final name = utf8.decode(cd.sublist(p + 46, p + 46 + nameLen));
        entries[name] = PictureRef(
            name, _u32(cd, p + 42), _u32(cd, p + 20), _u16(cd, p + 10), _u32(cd, p + 24), _u32(cd, p + 16));
        p += 46 + nameLen + extraLen + commentLen;
      }
      return _ZipDir(f, entries);
    } catch (_) {
      await f.close();
      rethrow;
    }
  }

  Future<String?> text(String name) async {
    final e = entries[name];
    if (e == null) return null;
    final lh = await _read(_f, e.offset, 30);
    if (_u32(lh, 0) != 0x04034b50) throw FormatException('Bad zip entry $name');
    final data = await _read(_f, e.offset + 30 + _u16(lh, 26) + _u16(lh, 28), e.compSize);
    final bytes = e.method == 8 ? ZLibDecoder(raw: true).convert(data) : (e.method == 0 ? data : null);
    if (bytes == null) throw FormatException('Unsupported compression in $name');
    return utf8.decode(bytes);
  }

  Future<void> close() => _f.close();
}

// ---------------------------------------------------------------- folder matching

const _colourWords = {
  'black', 'white', 'grey', 'gray', 'navy', 'blue', 'red', 'green', 'khaki', 'brown', 'beige', 'cream',
  'purple', 'pink', 'yellow', 'orange', 'burgundy', 'maroon', 'olive', 'tan', 'silver', 'gold', 'charcoal',
};

/// Best-guess tracker row for an item folder like "championHoodieNavy1":
/// the first brand word and the colour must both appear in the tracker name.
/// Returns null when nothing (or more than one row) matches.
TrackerRow? matchFolder(String folder, List<TrackerRow> rows) {
  final words = RegExp(r'[A-Z]?[a-z]+|[A-Z]+(?![a-z])')
      .allMatches(folder.replaceAll(RegExp(r'\d+$'), ''))
      .map((m) => m.group(0)!.toLowerCase())
      .toList();
  if (words.length < 2) return null;
  final colour = _colourWords.contains(words.last) ? words.last : null;
  final brand = words.first;
  if (colour == null) return null;
  bool has(String name, String w) => RegExp('(^|[^a-z])${RegExp.escape(w)}([^a-z]|\$)').hasMatch(name);
  final hits = rows.where((r) {
    final n = r.name.toLowerCase();
    return has(n, brand) && has(n, colour);
  }).toList();
  if (hits.isEmpty) return null;
  // Prefer the live listing if the same brand+colour also sold before.
  final live = hits.where((r) => r.isLive).toList();
  if (live.length == 1) return live.first;
  return hits.length == 1 ? hits.first : null;
}
