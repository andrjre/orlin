import 'dart:convert';
import 'dart:io';

class FoodEntry {
  FoodEntry({
    required this.id,
    required this.date,
    required this.name,
    required this.kcal,
    this.quantity = 1.0,
    this.unit = 'serving',
  });

  final String id;
  String date;     // yyyy-mm-dd
  String name;
  double kcal;     // kcal per 1 unit/serving
  double quantity;
  String unit;

  double get total => kcal * quantity;

  Map<String, dynamic> toJson() => {
    'id': id,
    'date': date,
    'name': name,
    'kcal': kcal,
    if (quantity != 1.0) 'qty': quantity,
    if (unit != 'serving') 'unit': unit,
  };

  factory FoodEntry.fromJson(Map<String, dynamic> j) => FoodEntry(
    id: j['id'] as String,
    date: j['date'] as String,
    name: j['name'] as String,
    kcal: (j['kcal'] as num).toDouble(),
    quantity: (j['qty'] as num?)?.toDouble() ?? 1.0,
    unit: (j['unit'] as String?) ?? 'serving',
  );
}

// Open Food Facts result
class OffProduct {
  const OffProduct({required this.name, required this.kcalPer100g});
  final String name;
  final double kcalPer100g;
}

Future<List<OffProduct>> searchFood(String query) async {
  if (query.trim().isEmpty) return [];
  final client = HttpClient();
  client.connectionTimeout = const Duration(seconds: 8);
  try {
    final uri = Uri.https('world.openfoodfacts.org', '/cgi/search.pl', {
      'search_terms': query.trim(),
      'json': '1',
      'page_size': '50',
      'fields': 'product_name,nutriments',
      'sort_by': 'unique_scans_n',
      'lc': 'en',
      'cc': 'gb',
    });
    final req = await client.getUrl(uri);
    req.headers.set('User-Agent', 'OrlinApp/1.0 - open source personal productivity app');
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    final data = jsonDecode(body) as Map<String, dynamic>;
    final products = (data['products'] as List?) ?? [];
    final out = <OffProduct>[];
    for (final p in products) {
      final name = (p['product_name'] as String?)?.trim() ?? '';
      if (name.isEmpty) continue;
      final nut = p['nutriments'] as Map<String, dynamic>?;
      if (nut == null) continue;
      final k = (nut['energy-kcal_100g'] as num?)?.toDouble() ??
                (nut['energy-kcal'] as num?)?.toDouble();
      if (k == null || k <= 0) continue;
      out.add(OffProduct(name: name, kcalPer100g: k));
    }
    return out;
  } catch (_) {
    return [];
  } finally {
    client.close();
  }
}
