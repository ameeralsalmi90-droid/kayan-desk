// KAYAN plans in the program against the real laboratory service: licence, seats, no network, turned clocks, revocation.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_hbb/kayan/plans/kb_client.dart';
import 'package:flutter_hbb/kayan/plans/kb_license.dart';
import 'package:flutter_hbb/kayan/vision/kv_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kb_lab.dart';

void main() {
  late KbLab lab;
  const smart = {'desk': 4, 'cameras': 12, 'analytics': 2, 'pos': true};
  var wall = DateTime.now();
  KbPlans open(String dev, {KvSecrets? s, File? f}) => KbPlans(secrets: s ?? KvMemorySecrets(), device: dev, url: lab.url, file: f, wall: () => wall);
  Matcher err(String c) => throwsA(isA<KbError>().having((e) => e.code, 'code', c));
  setUpAll(() async {
    kvLabAllowed = true;
    lab = await KbLab.start();
  });
  tearDownAll(() async => lab.stop());

  Future<KbPlans> owner() async {
    final o = open('owner-pc');
    await o.signIn('lab-a', 'owner', lab.pass('lab-a', 'owner'));
    return o;
  }

  Future<void> buy(KbPlans o, String branch, Map need) async {
    final q = await o.post('/bill/quote', {
      'branches': [
        {'branch': branch, 'need': need}
      ],
      'term': 'monthly'
    });
    final x = await o.post('/bill/order', {'key': KbPlans.newKey(), 'quote': q['id'], 'total': q['total'], 'method': 'mada', 'accept': true});
    await o.post('/bill/sim/pay', {'id': x['id'], 'result': 'paid'});
  }

  Future<KbPlans> link(KbPlans o, String dev, String branch, {String? replaces, KvSecrets? s, File? f}) async {
    final d = open(dev, s: s, f: f);
    final c = await o.post('/bill/link', {'device': dev, 'branch': branch, 'replaces': replaces});
    final id = await d.claim('lab-a', c['code'], dev);
    await o.post('/bill/link/approve', {'id': id});
    await d.renew();
    return d;
  }

  test('after the computer stood still longer than the service keeps a quiet connection, the first request still arrives', () async {
    final o = await owner();
    sleep(const Duration(milliseconds: 6500)); // nothing runs, as with a sleeping computer: the closing by the service is not seen
    await o.signIn('lab-a', 'owner', lab.pass('lab-a', 'owner'));
    sleep(const Duration(milliseconds: 6500));
    await o.refresh();
    expect(o.reachable, isTrue);
  });

  test('a customer build accepts nothing from the laboratory and asks nobody', () async {
    kvLabAllowed = false;
    try {
      final p = open('x');
      await expectLater(p.refresh(), err('off'));
      expect(KbLicense.read('{}', '', key: kKbPublicKey, lab: false, org: 'a', device: 'b'), isNull);
      expect((p.rights.cameras, p.has('file_transfer'), p.enforce), (1, true, false));
    } finally {
      kvLabAllowed = true;
    }
    expect(() => KbPlans(secrets: KvMemorySecrets(), device: 'x', url: 'http://example.com'), throwsArgumentError);
  });

  test('buy, limits, seats, offline, clocks, end', () async {
    final o = await owner(), sec = KvMemorySecrets(), f = File('${lab.dir.path}/pc/plans.json');
    await expectLater(open('zz').signIn('lab-a', 'owner', 'wrong-password'), err('bad login'));
    final a = await link(o, 'till-pc-1', 'lab-1', s: sec, f: f);
    expect((a.rights.desk, a.rights.cameras), (0, 1));
    expect(a.has('live_grid'), isTrue, reason: 'only compared until KAYAN switches the limits on');
    expect(a.shadow, contains('live_grid'));
    await buy(o, 'lab-1', smart);
    await lab.admin('flags', {'enforce': true});
    await a.renew();
    expect((a.enforce, a.rights.desk, a.rights.cameras, a.rights.analytics, a.has('place_rules'), a.has('sensors')), (true, 4, 16, 2, true, false));
    // S14 on two computers
    final b = await link(o, 'till-pc-2', 'lab-1');
    for (final s in ['1', '2', '3', '4']) {
      expect(await a.take('desk', s), isNull);
    }
    expect(await a.take('desk', '4'), isNull, reason: 'a second window of the same screen');
    expect(await b.take('desk', '5'), KbWhy.full);
    expect(await b.take('desk', '4'), isNull);
    a.leave('desk', '4');
    a.leave('desk', '4');
    b.leave('desk', '4');
    await Future.delayed(const Duration(milliseconds: 200));
    expect(await b.take('desk', '5'), isNull);

    // another file, another signature, another computer
    final l = a.license!, key = jsonDecode(f.readAsStringSync())['key'];
    expect(kbVerify(l.payload, l.sig, key), isTrue);
    expect(kbVerify(l.payload.replaceFirst('"desk":4', '"desk":9'), l.sig, key), isFalse);
    expect(KbLicense.read(l.payload, l.sig, key: key, lab: true, org: 'lab-b', device: 'till-pc-1'), isNull);
    expect(KbLicense.read(l.payload, l.sig, key: key, lab: false, org: 'lab-a', device: 'till-pc-1'), isNull);

    // no network: goes on, not longer than allowed, whatever happens to the clock (S19)
    KbPlans off() => KbPlans(secrets: sec, device: 'till-pc-1', url: 'http://127.0.0.1:9', file: f, wall: () => wall);
    var p = off();
    expect(p.rights.cameras, 16);
    await p.renew();
    expect((p.reachable, p.rights.cameras), (false, 16));
    expect(await p.take('desk', 'a'), isNull);
    wall = wall.add(const Duration(days: 6));
    expect(p.rights.cameras, 16);
    await p.renew();
    wall = wall.subtract(const Duration(days: 30)); // turned back, and the program started again
    p = off();
    expect(p.rights.cameras, 16);
    wall = wall.add(const Duration(days: 31, hours: 1));
    p = off();
    expect(p.rights.cameras, 1);
    await p.renew();
    wall = wall.subtract(const Duration(days: 31));
    p = off();
    expect((p.rights.cameras, p.has('support'), p.has('file_transfer')), (1, true, true), reason: 'the seven days do not begin again');
    // a changed file only loses the licence
    final j = jsonDecode(f.readAsStringSync());
    j['seen'] = 0;
    f.writeAsStringSync(jsonEncode(j));
    expect(off().license, isNull);
    wall = DateTime.now();

    // S20 back online after the owner removed the computer
    final c = await link(o, 'till-pc-3', 'lab-1');
    expect(c.rights.cameras, 16);
    await o.post('/bill/unlink', {'device': 'till-pc-3'});
    await c.renew();
    expect((c.revoked, c.linked, c.rights.cameras, c.has('support')), (true, false, 1, true));

    // the plan ends by its own date, also without a new answer
    final end = DateTime.fromMillisecondsSinceEpoch((await o.get('/bill/me'))['sub']['end'], isUtc: true);
    expect(b.license!.rights(end.subtract(const Duration(seconds: 1))).cameras, 1, reason: 'offline stops before the end');
    expect(b.license!.endOf(b.now()), b.license!.offline);
  });

  test('S21 fewer places than set up: the owner chooses, nothing starts by itself', () async {
    final o = await owner(), a = await link(o, 'till-pc-9', 'lab-1');
    expect(a.license!.inside('desk', 'x', 3, a.now()), isTrue);
    expect(a.license!.inside('desk', 'x', 9, a.now()), isFalse);
    await o.post('/bill/select', {'branch': 'lab-1', 'kind': 'desk', 'list': ['x', 'y']});
    await a.renew();
    expect([for (final s in ['x', 'z']) a.license!.inside('desk', s, 9, a.now())], [true, false]);
    await expectLater(o.post('/bill/select', {'branch': 'lab-1', 'kind': 'desk', 'list': ['1', '2', '3', '4', '5']}), err('limit'));
  });
}
