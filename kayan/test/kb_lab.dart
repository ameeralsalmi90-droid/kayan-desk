// Starts the plans laboratory (kayan-desk-api) for a test, with its own empty folder and port.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

class KbLab {
  final Process p;
  final String url;
  final Directory dir;
  final Map seed;
  KbLab._(this.p, this.url, this.dir, this.seed);
  static final api = Platform.environment['KAYAN_DESK_API'] ?? '${Platform.environment['USERPROFILE']}/src/kayan-desk-api';
  static bool get here => File('$api/tools/lab.js').existsSync();
  static Future<KbLab> start() async {
    HttpOverrides.global = null;
    final dir = Directory.systemTemp.createTempSync('kblab');
    final s = await ServerSocket.bind('127.0.0.1', 0);
    final port = s.port;
    await s.close();
    final p = await Process.start('node', ['$api/tools/lab.js'], environment: {'KD_LAB_DATA': '${dir.path}/lab', 'KD_LAB_PORT': '$port'});
    p.stderr.transform(utf8.decoder).listen(printOnFailure);
    await p.stdout.transform(utf8.decoder).firstWhere((l) => l.contains('LAB READY')).timeout(const Duration(seconds: 20));
    return KbLab._(p, 'http://127.0.0.1:$port', dir, jsonDecode(File('$api/tools/bill-seed.json').readAsStringSync()));
  }

  String pass(String org, String user) => (seed['members'] as List).firstWhere((m) => m['org'] == org && m['user'] == user)['password'];
  String? _staff;
  Future<dynamic> admin(String act, Map body) async {
    final c = HttpClient();
    Future<dynamic> post(String path, Map b) async {
      final r = await c.postUrl(Uri.parse('$url$path'));
      r.headers.contentType = ContentType.json;
      if (_staff != null) r.headers.set('Authorization', 'Bearer $_staff');
      r.add(utf8.encode(jsonEncode(b)));
      final a = await r.close();
      final j = jsonDecode(await utf8.decodeStream(a));
      if (a.statusCode != 200) throw StateError('$path $j');
      return j;
    }

    final s = (seed['staff'] as List).first;
    _staff ??= (await post('/bill/staff/login', {'user': s['user'], 'password': s['password']}))['token'];
    try {
      return await post('/bill/admin/$act', body);
    } finally {
      c.close();
    }
  }

  Future<void> stop() async {
    final f = File('${dir.path}/lab/lab.pid');
    if (f.existsSync()) Process.killPid(int.parse(f.readAsStringSync()));
    p.kill();
    await p.exitCode;
    for (var i = 0; i < 20; i++) {
      try {
        dir.deleteSync(recursive: true);
        return;
      } catch (_) {
        await Future.delayed(const Duration(milliseconds: 100));
      }
    }
  }
}
