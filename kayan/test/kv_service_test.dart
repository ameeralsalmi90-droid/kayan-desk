// KAYAN VISION: the working service against its own laboratory recorder: real sockets, real decoder, drawn pictures.
import 'dart:io';

import 'package:flutter_hbb/kayan/vision/kv_core.dart';
import 'package:flutter_hbb/kayan/vision/kv_rules.dart';
import 'package:flutter_hbb/kayan/vision/kv_service.dart';
import 'package:flutter_hbb/kayan/vision/kv_stream.dart';
import 'package:flutter_test/flutter_test.dart';

Matcher refused(String c) => throwsA(isA<KvRefused>().having((e) => e.code, 'code', c));
Future<void> until(bool Function() ok, String what, {int s = 20}) async {
  final w = Stopwatch()..start();
  while (!ok()) {
    if (w.elapsed.inSeconds > s) fail('no $what after $s s');
    await Future.delayed(const Duration(milliseconds: 50));
  }
}

void main() {
  late Directory dir;
  late KvService s;
  final secrets = KvMemorySecrets();
  setUpAll(() async {
    HttpOverrides.global = null;
    dir = Directory.systemTemp.createTempSync('kvsvc');
  });
  tearDownAll(() async {
    kvLabAllowed = false;
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('V01 V20 opened: everything off, nothing runs; customer build has no laboratory', () async {
    kvLabAllowed = false;
    s = await KvService.open(dir, secrets: secrets);
    expect((s.openStreams, s.sources.length, s.labOn), (0, 0, false));
    expect([for (final f in s.features.entries) if (f.value) f.key], ['live']);
    expect(s.engine.settings.values.any((r) => r.on), isFalse);
    await expectLater(s.startLab(), refused('no-lab'));
    expect(() => s.switchRole('technician'), refused('no-lab'));
    await expectLater(s.probe(branch: 'b', name: 'x', kind: KvKind.ip, host: '192.168.1.9', port: 554, user: 'a', password: 'b', path: '/x'), refused('lab-only'));
    await expectLater(s.probe(branch: 'b', name: 'x', kind: KvKind.battery, host: 'x', port: 1, user: '', password: ''), refused('kind'));
    kvLabAllowed = true;
  });

  test('V02 V03 V04 add, compatibility, live, archive with its own time', () async {
    final w = Stopwatch()..start();
    await s.startLab();
    // ignore: avoid_print
    print('TIMING lab start + probe ${w.elapsedMilliseconds} ms');
    expect(s.sources.map((x) => x.channels.length), [4, 1]);
    final n = s.sources.first;
    KvCap cap(int i, String k) => n.channels[i].caps[k]!.$1;
    expect([for (final k in ['live', 'sub', 'archive', 'clock']) cap(0, k)], everyElement(KvCap.tested));
    expect(cap(3, 'archive'), KvCap.unsupported);
    expect(s.sources.last.channels.first.caps['archive']!.$1, KvCap.unsupported);
    final v = s.view(n, n.channels[0]), v2 = s.view(n, n.channels[0]);
    expect((s.openStreams, identical(v.stream, v2.stream)), (1, true));
    await until(() => v.stream.state == KvLive.live, 'picture');
    // ignore: avoid_print
    print('TIMING first live picture ${w.elapsedMilliseconds} ms from the start');
    s.drop(v2);
    expect(s.openStreams, 1);
    final from = DateTime.now().toUtc().subtract(const Duration(minutes: 5));
    final a = s.view(n, n.channels[0], from: from, to: from.add(const Duration(seconds: 45)));
    await until(() => a.stream.frame.value?.source != null, 'archive picture');
    expect(a.stream.frame.value!.source!.difference(from).inSeconds.abs(), lessThan(6));
    expect(() => s.view(n, n.channels[3], from: from), refused('none'));
    s.drop(a);
    s.drop(v);
    expect(s.openStreams, 0);
    expect(File('${dir.path}/state.json').existsSync() && File('${dir.path}/state.json').readAsStringSync().contains(secrets.get('local/lab-nvr')!), isFalse);
  });

  test('V05 frozen, lost, back; V22 the worker dies; a refused right closes at once', () async {
    final n = s.sources.first, v = s.view(n, n.channels[1]);
    await until(() => v.stream.state == KvLive.live, 'picture');
    await Future.delayed(const Duration(seconds: 4)); // it has to be seen moving before it can be called stuck
    s.lab('frozen', true);
    await until(() => v.stream.state == KvLive.frozen, 'frozen mark', s: 25);
    s.lab('frozen', false);
    await until(() => v.stream.state == KvLive.live, 'live again');
    s.lab('offline', true);
    await until(() => v.stream.state == KvLive.lost || v.stream.state == KvLive.missing, 'lost mark', s: 25);
    s.lab('offline', false);
    await until(() => v.stream.state == KvLive.live, 'reconnect', s: 40);
    await until(() => s.engine.cases.any((c) => c.rule == 'R21') || s.engine.events('lab-1').any((e) => e.type == 'source.state'), 'source event');
    v.stream.crash();
    await until(() => v.stream.state != KvLive.live, 'crash mark');
    await until(() => v.stream.state == KvLive.live, 'restart after a crash', s: 25);
    s.switchRole('technician');
    expect((s.openStreams, v.taken?.code), (0, 'permission'));
    expect(() => s.view(n, n.channels[1]), refused('permission'));
    expect(s.seen(), isEmpty);
    s.switchRole('owner');
    final x = s.view(n, n.channels[1]);
    s.feature('live', false);
    expect((x.closed, s.openStreams), (true, 0));
    s.feature('live', true);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('V10 V11 the empty shelf is seen in the picture; moved and covered cameras hold the judgement', () async {
    final z = s.zones.firstWhere((z) => z.id == 'lab-milk'), v = s.view(s.sources.first, s.channel(z.channel)!);
    await until(() => v.stream.state == KvLive.live && s.lastLook(z.channel) != null, 'picture');
    await until(() => s.site(z).points.isNotEmpty, 'site check');
    s.calibrate(z);
    s.watch(z.channel);
    expect(s.openStreams, 1, reason: 'the analysis shares the stream');
    s.lab('shelf', .95);
    await until(() => s.engine.events('lab-1').any((e) => e.type == 'shelf.state' && e.zone == 'lab-milk' && (e.n('filled') ?? 1) < .3), 'measured empty shelf', s: 30);
    final e = s.engine.events('lab-1').lastWhere((e) => e.type == 'shelf.state');
    expect((e.signal.name, e.data.containsKey('image')), ('localAnalysis', false));
    s.lab('moved', true);
    await until(() => !z.calibrated, 'moved mark', s: 30);
    s.lab('moved', false);
    s.unwatch(z.channel);
    expect(s.openStreams, 1);
    s.drop(v);
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('stream limit is said, not hidden; stop frees everything; settings stay; reopening', () async {
    final n = s.sources.first, open = [for (final c in n.channels) s.view(n, c)];
    final small = await KvService.open(Directory('${dir.path}/small'), secrets: KvMemorySecrets(), budget: 1);
    await small.startLab(compact: true);
    small.view(small.sources.first, small.sources.first.channels[0]);
    expect(() => small.view(small.sources.first, small.sources.first.channels[1]), refused('limit'));
    await small.close();
    expect(open.length, 4);
    s.stopAll();
    expect(s.openStreams, 0);
    s.lab('drawer.sensor', true);
    s.save();
    final zones = s.zones.length;
    await s.close();
    final t = File('${dir.path}/state.json').readAsStringSync();
    expect(t.contains('127.0.0.1'), isFalse, reason: 'laboratory sources are not kept');
    final again = await KvService.open(dir, secrets: secrets);
    expect((again.zones.length, again.openStreams, again.engine.settings['R09']!.on, again.audit.intact), (zones, 0, true, true));
    expect(kvRules.length, 48);
    await again.close();
    File('${dir.path}/state.json').writeAsStringSync('{broken');
    final hurt = await KvService.open(dir, secrets: secrets);
    expect(hurt.sources, isEmpty);
    expect(dir.listSync().any((f) => f.path.endsWith('.bad.json')), isTrue);
    await hurt.close();
  }, timeout: const Timeout(Duration(minutes: 2)));
}
