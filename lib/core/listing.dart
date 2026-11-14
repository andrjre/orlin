/// Dart port of liyals-app/listing.py. The description wording is Andre's
/// fixed template: only placeholders are filled, nothing is reworded.
class ItemType {
  const ItemType(this.label, this.title, this.phrase, this.tag, this.parcel, this.men, this.women,
      [this.verified = const []]);

  final String label, title, phrase, tag, parcel, men, women;

  /// Genders whose category path is confirmed in the liyals workflow notes.
  final List<String> verified;
}

const itemTypes = <String, ItemType>{
  'hoodie': ItemType('Hoodie', 'Hoodie', 'hoodie', 'hoodie', 'Medium',
      'Men > Clothing > Jumpers & sweaters > Hoodies & sweaters',
      'Women > Clothing > Jumpers & sweaters > Hoodies & sweatshirts', ['men', 'women']),
  'zipup': ItemType('Zip-up hoodie', 'Zip-up', 'zip-up', 'zipup', 'Medium',
      'Men > Clothing > Jumpers & sweaters > Zip-through hoodies & sweaters',
      'Women > Clothing > Jumpers & sweaters > Hoodies & sweatshirts', ['men', 'women']),
  'puffer': ItemType('Puffer jacket', 'Puffer Jacket', 'puffer jacket', 'puffer', 'Medium',
      'Men > Outerwear > Jackets > Puffer jackets', 'Women > Outerwear > Jackets > Puffer jackets', ['men']),
  'bomber': ItemType('Bomber jacket', 'Bomber Jacket', 'bomber jacket', 'bomber', 'Medium',
      'Men > Outerwear > Jackets > Bomber jackets', 'Women > Outerwear > Jackets > Bomber jackets'),
  'field': ItemType('Field / utility jacket', 'Field Jacket', 'field jacket', 'fieldjacket', 'Medium',
      'Men > Outerwear > Jackets > Field & utility jackets',
      'Women > Outerwear > Jackets > Field & utility jackets', ['men']),
  'jacket': ItemType('Other jacket', 'Jacket', 'jacket', 'jacket', 'Medium', 'Men > Outerwear > Jackets',
      'Women > Outerwear > Jackets'),
  'jumper': ItemType('Jumper / sweater', 'Jumper', 'jumper', 'jumper', 'Medium', 'Men > Jumpers & sweaters',
      'Women > Jumpers & sweaters'),
  'tee': ItemType('T-shirt / polo', 'T-shirt', 't-shirt', 'tshirt', 'Small', 'Men > T-shirts', 'Women > Tops & t-shirts'),
  'trousers': ItemType('Trousers', 'Trousers', 'trousers', 'trousers', 'Medium', 'Men > Trousers', 'Women > Trousers'),
  'other': ItemType('Other', 'Item', 'item', 'vintage', 'Medium', '', ''),
};

/// Form keys, same names as the Python studio uses.
const listingFields = [
  'brand', 'type', 'gender', 'colour', 'size_tag', 'fits_like', 'condition', 'flaws', 'pit', 'length',
  'selling_point', 'cost', 'price_vinted',
];

String conditionLabel(int n) => n >= 8 ? 'Very good' : (n >= 6 ? 'Good' : 'Satisfactory');

String _titleCase(String s) => s
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase())
    .join(' ');

class Listing {
  Listing({
    required this.title,
    required this.description,
    required this.category,
    required this.categoryVerified,
    required this.size,
    required this.condition,
    required this.parcel,
    required this.colour,
    required this.missing,
    required this.checks,
  });

  final String title, description, category, size, condition, parcel, colour;
  final bool categoryVerified;
  final List<String> missing, checks;

  /// Same layout as liyals studio's ready/<name>/listing.txt.
  String toFile(Map<String, String> f) => 'TITLE: $title\nCATEGORY: $category\nSIZE: $size\n'
      'CONDITION: $condition\nPARCEL: $parcel\nCOLOUR: $colour\n'
      'PRICE VINTED: ${f['price_vinted'] ?? ''}\nPRICE DEPOP: ${f['price_depop'] ?? ''}\n\n$description\n';
}

Listing buildListing(Map<String, String> f) {
  String g(String k) => (f[k] ?? '').trim();
  final t = itemTypes[g('type')] ?? itemTypes['other']!;
  final gender = (g('gender') == 'women') ? 'women' : 'men';
  final brand = g('brand');
  final colour = _titleCase(g('colour'));
  final size = g('size_tag'), fits = g('fits_like'), pit = g('pit'), length = g('length'), flaws = g('flaws');
  final sp = g('selling_point').replaceAll(RegExp(r'\.+$'), '');
  final condNum = double.tryParse(g('condition'));
  final cond = condNum?.toInt();

  final missing = <String>[
    if (brand.isEmpty) 'brand',
    if (colour.isEmpty) 'colour',
    if (size.isEmpty) 'size on tag',
    if (fits.isEmpty) 'fits like',
    if (cond == null) 'condition',
  ];
  final word = cond != null ? conditionLabel(cond) : '[INSERT]';
  var intro =
      'Vintage ${colour.isEmpty ? '[INSERT]' : colour} ${brand.isEmpty ? '[INSERT]' : brand} ${t.phrase} in ${word.toLowerCase()} condition';
  intro += (sp.isNotEmpty ? ', $sp' : '') + '.';
  final condTxt = '${cond ?? '[INSERT]'}/10${flaws.isNotEmpty ? ' ($flaws)' : ''}';

  final lines = <String>[
    intro,
    '',
    '📐 Size on Tag: ${size.isEmpty ? '[INSERT]' : size}',
    '📏 Fits Like: ${fits.isEmpty ? '[INSERT]' : fits}',
    '🎨 Colour: ${colour.isEmpty ? '[INSERT]' : colour}',
    '☑️ Condition: $condTxt',
  ];
  if (pit.isNotEmpty || length.isNotEmpty) {
    lines.addAll(['', 'Measurements:']);
    if (pit.isNotEmpty) lines.add('↔️ Pit to Pit: $pit');
    if (length.isNotEmpty) lines.add('↕️ Length: $length');
  }
  var tag = brand.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  if (tag.isEmpty) tag = 'brand';
  lines.addAll([
    '',
    '📦 Fast dispatch (Same or next day)',
    '💯 Open to reasonable offers & bundle discounts!',
    '🫧 Items are clean & looked after',
    '',
    '👀 Check out my page for more vintage & streetwear!',
    '🐻‍❄️ Drop a message with any questions.',
    '',
    '#$tag #streetwear #y2k #vintage #${t.tag}',
  ]);

  final checks = <String>[
    if (!t.verified.contains(gender))
      'Category path is a best guess: confirm it on the Vinted form (changing category resets brand, size and condition).',
    if (t.parcel == 'Small') 'Parcel size Small is a guess for this type: check it.',
    if (brand.toLowerCase().startsWith('dc')) 'DC listings need logo and care-label photos or Vinted may hide them.',
  ];
  final cat = gender == 'women' ? t.women : t.men;
  return Listing(
    title: 'Vintage $colour $brand ${t.title}'.replaceAll(RegExp(r'\s+'), ' ').trim(),
    description: lines.join('\n'),
    category: cat.isEmpty ? '(choose on Vinted)' : cat,
    categoryVerified: t.verified.contains(gender),
    size: size,
    condition: word,
    parcel: t.parcel,
    colour: colour,
    missing: missing,
    checks: checks,
  );
}

const _colours = {
  'black', 'white', 'grey', 'gray', 'navy', 'blue', 'red', 'green', 'khaki', 'brown', 'beige', 'cream',
  'purple', 'pink', 'yellow', 'orange', 'burgundy', 'maroon', 'olive', 'tan', 'silver', 'gold', 'charcoal',
};
const _typeWords = {
  'hoodie': 'hoodie', 'zipup': 'zipup', 'zip': 'zipup', 'puffer': 'puffer', 'bomber': 'bomber',
  'jacket': 'jacket', 'fleece': 'jacket', 'coat': 'jacket', 'jumper': 'jumper', 'sweater': 'jumper',
  'sweatshirt': 'jumper', 'tee': 'tee', 'tshirt': 'tee', 'shirt': 'tee', 'polo': 'tee', 'trousers': 'trousers',
  'jeans': 'trousers', 'pants': 'trousers', 'field': 'field',
};
const _brandNames = {
  'dc': 'DC Shoes', 'truereligion': 'True Religion', 'tommyhilfiger': 'Tommy Hilfiger', 'tommy': 'Tommy Hilfiger',
  'ralphlauren': 'Ralph Lauren', 'polo': 'Ralph Lauren', 'thenorthface': 'The North Face', 'tnf': 'The North Face',
  'nike': 'Nike', 'adidas': 'Adidas', 'carhartt': 'Carhartt', 'dickies': 'Dickies', 'champion': 'Champion',
  'burton': 'Burton', 'abercrombie': 'Abercrombie & Fitch', 'animal': 'Animal', 'stussy': 'Stussy',
};

/// Best-guess fields from a folder name like "dcZipupBlack4" or "abercrombiePufferNavy1".
/// Only fills brand, type and colour; everything else is Andre's to enter.
Map<String, String> guessFromName(String folder) {
  final base = folder.replaceAll(RegExp(r'\d+$'), '');
  final words = RegExp(r'[A-Z]?[a-z]+|[A-Z]+(?![a-z])')
      .allMatches(base)
      .map((m) => m.group(0)!.toLowerCase())
      .toList();
  final out = <String, String>{};
  if (words.isEmpty) return out;
  if (_colours.contains(words.last)) {
    out['colour'] = _titleCase(words.removeLast());
  }
  final ti = words.indexWhere((w) => _typeWords.containsKey(w));
  final brandWords = ti >= 0 ? words.sublist(0, ti) : words;
  if (ti >= 0) out['type'] = _typeWords[words[ti]]!;
  if (brandWords.isNotEmpty) {
    final key = brandWords.join();
    out['brand'] = _brandNames[key] ?? _titleCase(brandWords.join(' '));
  }
  return out;
}
