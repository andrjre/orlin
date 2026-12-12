import 'dart:convert';
import 'dart:io';

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orlin/app_state.dart';
import 'package:orlin/core/finance.dart';
import 'package:orlin/core/liyals_files.dart';
import 'package:orlin/core/models.dart';
import 'package:orlin/core/store.dart';
import 'package:orlin/ui/liyals_page.dart';
import 'package:orlin/ui/theme.dart';

const shots = String.fromEnvironment('SHOTS');

void main() {
  const today = '2026-12-11'; // a Friday
  final reselling = [
    {'status': 'Delivered', 'putUp': '2026-11-30T00:00:00.000', 'sold': '2026-12-09T00:00:00.000', 'profit': 20.5},
    {'status': 'Shipped', 'putUp': '2026-12-01T00:00:00.000', 'sold': '2026-12-07T00:00:00.000', 'profit': 10},
    {'status': 'Need 2 Ship', 'sold': '2026-12-02T00:00:00.000', 'profit': 7.25},
    {'status': 'Put Up', 'putUp': '2026-12-01T00:00:00.000', 'sold': '2026-12-08T00:00:00.000', 'profit': 99},
    {'status': 'Delivered', 'putUp': '2026-08-01T00:00:00.000', 'sold': '2026-09-01T00:00:00.000', 'profit': 5},
  ];
  final paychecks = [
    {'date': '2026-12-05', 'amount': 120.0},
    {'date': '2026-12-10', 'amount': 80.4},
    {'date': '2026-11-28', 'amount': 95},
  ];

  test('weeks run Monday to Sunday, this week first', () {
    final w = weeklyMoney(reselling: reselling, paychecks: paychecks, today: today);
    expect(w, hasLength(12));
    expect((w[0].monday, w[0].sold, w[0].profit, w[0].avgDaysToSell, w[0].pay, w[0].total),
        ('2026-12-07', 2, 30.5, 7.5, 80.4, 110.9));
    expect((w[1].monday, w[1].sold, w[1].profit, w[1].avgDaysToSell, w[1].pay), ('2026-11-30', 1, 7.25, null, 120.0));
    expect((w[2].sold, w[2].pay), (0, 95.0));
  });

  test('the phone adds up the same weeks', () async {
    final node = ['/opt/homebrew/bin/node', '/usr/local/bin/node'].where((p) => File(p).existsSync()).firstOrNull;
    if (node == null) return markTestSkipped('node not installed');
    final tmp = Directory.systemTemp.createTempSync('money_core');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final days = ['2026-12-11', '2026-12-07', '2026-12-13', '2026-09-02'];
    final f = File('${tmp.path}/f.json')
      ..writeAsStringSync(jsonEncode({'calls': [for (final d in days) [reselling, paychecks, d]]}));
    final r = await Process.run(node, ['tool/web_core.mjs', 'money-core', 'weeklyMoney', f.path]);
    expect(r.exitCode, 0, reason: r.stderr as String);
    final js = jsonDecode(r.stdout as String) as List;
    for (var i = 0; i < days.length; i++) {
      final d = weeklyMoney(reselling: reselling, paychecks: paychecks, today: days[i]);
      expect([for (final w in js[i] as List) [w['monday'], w['sold'], (w['profit'] as num).toDouble(), (w['avgDaysToSell'] as num?)?.toDouble(), (w['pay'] as num).toDouble()]],
          [for (final w in d) [w.monday, w.sold, w.profit, w.avgDaysToSell, w.pay]], reason: days[i]);
    }
  });

  testWidgets('Stats shows the weeks as a table', (t) async {
    if (shots.isNotEmpty) {
      await t.runAsync(() async {
        final f = File('/System/Library/Fonts/SFNS.ttf').readAsBytesSync();
        for (final fam in ['Roboto', '.AppleSystemUIFont', 'SF Pro Text']) {
          await (FontLoader(fam)..addFont(Future.value(ByteData.view(f.buffer)))).load();
        }
        await (FontLoader('MaterialIcons')..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
      });
    }
    final tmp = Directory.systemTemp.createTempSync('orlin_money');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final today = dayOnly(DateTime.now());
    String day(int n) => '${ymd(today.subtract(Duration(days: n)))}T00:00:00.000';
    late AppState s;
    await t.runAsync(() async {
      final d = Directory('${tmp.path}/data')..createSync(recursive: true);
      File('${d.path}/habits.json').writeAsStringSync(jsonEncode([]));
      File('${d.path}/reselling.json').writeAsStringSync(jsonEncode([
        for (var i = 0; i < 9; i++)
          {'id': 'r$i', 'name': 'Item $i', 'status': 'Delivered', 'putUp': day(i * 6 + 9), 'sold': day(i * 6), 'price': 30, 'profit': 12.5 + i},
      ]));
      File('${d.path}/paychecks.json').writeAsStringSync(jsonEncode([
        for (var i = 0; i < 6; i++) {'id': 'p$i', 'date': ymd(today.subtract(Duration(days: i * 14 + 2))), 'amount': 180.0},
      ]));
      s = AppState(DataStore(tmp.path), LiyalsFolders('${tmp.path}/liyals'));
      await s.init();
    });
    t.view.physicalSize = const Size(1000, 1300);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(RepaintBoundary(key: const ValueKey('root'), child: MaterialApp(theme: buildTheme(),
        home: Scaffold(body: ResellingStats(state: s)))));
    await t.pump();
    expect(find.text('WEEK OF'), findsOneWidget);
    expect(find.text('12 weeks'), findsOneWidget);
    if (shots.isNotEmpty) {
      await t.runAsync(() async {
        final b = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('root')));
        final img = await b.toImage(pixelRatio: 1);
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('$shots/money_weeks.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    s.dispose();
  });
}
