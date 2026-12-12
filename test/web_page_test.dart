import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// The phone page's scripts share one global scope: a name declared twice
// (a const in two blocks) stops the whole page loading. Parse them together.
void main() {
  test('the phone page scripts parse together', () async {
    final node = ['/opt/homebrew/bin/node', '/usr/local/bin/node'].where((p) => File(p).existsSync()).firstOrNull;
    if (node == null) return markTestSkipped('node not installed');
    const js = r'''
const h = require('fs').readFileSync('web/index.html', 'utf8');
const re = /<script(?![^>]*(src|type="application\/json"))[^>]*>([\s\S]*?)<\/script>/g;
let m, all = '';
while ((m = re.exec(h))) all += m[2] + '\n;\n';
new Function(all);
''';
    final r = await Process.run(node, ['-e', js]);
    expect(r.exitCode, 0, reason: r.stderr as String);
  });
}
