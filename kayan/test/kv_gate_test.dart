// Stage 0 of KAYAN-VISION-BRANCHES-PLAN: do the cameras of the program work through a gate in the branch?
// Drawn laboratory cameras on this computer; the gate is a test helper and the KAYAN DESK link is imitated.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_hbb/kayan/vision/kv_lab.dart';
import 'package:flutter_hbb/kayan/vision/kv_onvif.dart';
import 'package:flutter_hbb/kayan/vision/kv_rtsp.dart';
import 'package:flutter_hbb/kayan/vision/kv_stream.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kv_gate_lab.dart';
import 'kv_service_test.dart' show until;

Future<KvLab> nvr(String name, int n, {bool onvif = false}) =>
    KvLab.start(KvLabConfig(model: name, user: 'u', password: 'p', onvif: onvif, channels: [for (var i = 1; i <= n; i++) KvLabChannel('c$i', '$name $i', i.isOdd ? 'till' : 'shelf')]));
KvStream cam(String at, int i) => KvStream(Uri.parse('rtsp://$at/live/c$i/sub'), 'u', 'p', width: 640, fps: 8);
void end(Iterable<KvStream> l) {
  for (final s in l) {
    s.stop();
    s.dispose();
  }
}

// two minutes of measuring, so only when asked: KD_GATE=1
final _skip = Platform.environment['KD_GATE'] == '1' ? null : 'KD_GATE=1 runs it';

void main() {
  setUpAll(() => HttpOverrides.global = null);
  // ignore: avoid_print
  void say(String s) => print('GATE $s');

  test('two branches with the same address: each camera from its own branch, and nothing but the listed device', () async {
    final a = await nvr('NVR-A', 2, onvif: true), b = await nvr('NVR-B', 2, onvif: true);
    // the same address inside both branches, as routers give it out
    final ga = await KvGateBranch.start(token: 'ta', allow: {'192.168.1.50:554': a.rtsp, '192.168.1.50:${a.http}': a.http, '192.168.1.50:${a.rtsp}': a.rtsp});
    final gb = await KvGateBranch.start(token: 'tb', allow: {'192.168.1.50:554': b.rtsp, '192.168.1.50:${b.http}': b.http});
    final till = await ServerSocket.bind('127.0.0.1', 0); // the till next to the recorder: never listed
    final oa = await KvGateOffice.start(branch: ga.port, token: 'ta', doors: {
      '127.0.0.2:554': '192.168.1.50:554',
      '127.0.0.2:${a.http}': '192.168.1.50:${a.http}',
      '127.0.0.2:${a.rtsp}': '192.168.1.50:${a.rtsp}',
      '127.0.0.2:14330': '192.168.1.10:1433',
      '127.0.0.2:${till.port}': '127.0.0.1:${till.port}',
    });
    final ob = await KvGateOffice.start(branch: gb.port, token: 'tb', doors: {'127.0.0.3:554': '192.168.1.50:554', '127.0.0.3:${b.http}': '192.168.1.50:${b.http}'});
    for (final (ip, l, name) in [('127.0.0.2', a, 'NVR-A'), ('127.0.0.3', b, 'NVR-B')]) {
      final o = KvOnvif(Uri.parse('http://$ip:${l.http}/onvif/device_service'), 'u', 'p');
      await o.clock();
      expect((await o.identity())['model'], name);
      if (l == a) {
        await o.discover();
        final p = await o.profiles(), u = await o.stream(p.firstWhere((x) => x.token == 'c1_sub'));
        expect(u.host, '127.0.0.2', reason: 'the picture too comes through the gate');
        final s = KvStream(u, 'u', 'p')..start();
        await until(() => s.state == KvLive.live, 'found by ONVIF, seen through the gate');
        end([s]);
      }
      o.close();
    }
    final s = [cam('127.0.0.2:554', 1), cam('127.0.0.3:554', 1)]..forEach((x) => x.start());
    await until(() => s.every((x) => x.state == KvLive.live), 'both branches');
    end(s);
    var reached = 0;
    till.listen((_) => reached++);
    for (final p in [14330, till.port]) {
      final x = await Socket.connect('127.0.0.2', p);
      expect(await x.isEmpty.timeout(const Duration(seconds: 3)), isTrue, reason: 'closed without a byte');
    }
    expect(reached, 0);
    expect((await ga.stats())['refused'], ['192.168.1.10:1433', '127.0.0.1:${till.port}']);
    // a wrong word opens nothing
    final bad = await KvGateOffice.start(branch: gb.port, token: 'guess', doors: {'127.0.0.4:554': '192.168.1.50:554'});
    final n = cam('127.0.0.4:554', 1)..start();
    await until(() => n.state == KvLive.lost, 'refusal');
    expect(n.pictures, 0);
    expect((await gb.stats())['refused'], contains('login'));
    end([n]);
    await Future.delayed(const Duration(milliseconds: 1500));
    expect(((await ga.stats())['cameras'], (await gb.stats())['cameras']), (0, 0), reason: 'closing the page ends the sending');
    expect((await b.stats())['sessions'], 0);
    say('two branches, one address: right recorder each; till and SQL refused; wrong word refused');
    for (final x in [oa, ob, bad]) {
      x.stop();
    }
    ga.stop();
    gb.stop();
    await till.close();
    await a.stop();
    await b.stop();
  }, timeout: const Timeout(Duration(minutes: 1)), skip: _skip);

  test('speed: 16 cameras of 4 branches, without a gate, on a direct line and on a relayed line', () async {
    final l = await Future.wait([for (var i = 0; i < 4; i++) nvr('NVR$i', 4)]);
    var net = 0; // every round its own addresses: the doors of the round before may still be closing
    Future<void> run(String name, int delay, int kbps, {bool gate = true}) async {
      net++;
      final br = <KvGateBranch>[], of = <KvGateOffice>[];
      if (gate) {
        for (var i = 0; i < 4; i++) {
          br.add(await KvGateBranch.start(token: 't$i', allow: {'192.168.1.50:554': l[i].rtsp}, delay: delay, kbps: kbps));
        }
        of.addAll(await Future.wait([for (var i = 0; i < 4; i++) KvGateOffice.start(branch: br[i].port, token: 't$i', doors: {'127.1.$net.${i + 1}:554': '192.168.1.50:554'}, delay: delay)]));
      }
      final s = [for (var i = 0; i < 4; i++) for (var k = 1; k <= 4; k++) cam(gate ? '127.1.$net.${i + 1}:554' : '127.0.0.1:${l[i].rtsp}', k)];
      final w = Stopwatch()..start();
      final first = List.filled(16, 0);
      for (var i = 0; i < 16; i++) {
        s[i].addListener(() {
          if (first[i] == 0 && s[i].state == KvLive.live) first[i] = w.elapsedMilliseconds;
        });
        s[i].start();
      }
      await until(() => first.every((x) => x > 0), name, s: 25);
      await Future.delayed(const Duration(seconds: 2));
      for (final b in br) {
        await b.stats(); // the longest queue is counted from here
      }
      final p = [for (final x in s) x.pictures], b0 = s.fold<int>(0, (n, x) => n + x.bytes);
      w.reset();
      await Future.delayed(const Duration(seconds: 7));
      final sec = w.elapsedMilliseconds / 1000, fps = [for (var i = 0; i < 16; i++) (s[i].pictures - p[i]) / sec];
      final mbit = (s.fold<int>(0, (n, x) => n + x.bytes) - b0) * 8 / sec / 1e6;
      final late = [for (final b in br) (await b.stats())['late'] as int];
      first.sort();
      say('$name | first picture ${first[8]} ms middle, ${first.last} ms last | ${(fps.reduce((a, b) => a + b) / 16).toStringAsFixed(1)} pictures/s, least ${fps.reduce((a, b) => a < b ? a : b).toStringAsFixed(1)} | ${mbit.toStringAsFixed(2)} Mbit/s all, ${(mbit / 16).toStringAsFixed(2)} each${gate ? ' | longest queue in a branch ${late.reduce((a, b) => a > b ? a : b)} ms' : ''}');
      expect(s.every((x) => x.state == KvLive.live), isTrue, reason: name);
      end(s);
      await Future.delayed(const Duration(milliseconds: 1500));
      for (final x in of) {
        x.stop();
      }
      for (final x in br) {
        x.stop();
      }
    }

    await run('no gate', 0, 0, gate: false);
    await run('direct: 20 ms, 10 Mbit/s up', 20, 10000);
    await run('relayed: 90 ms, 5 Mbit/s up', 90, 5000);
    for (final x in l) {
      await x.stop();
    }
  }, timeout: const Timeout(Duration(minutes: 2)), skip: _skip);

  test('the internet of the branch goes and comes back', () async {
    final l = await nvr('NVR', 2), g = await KvGateBranch.start(token: 't', allow: {'192.168.1.50:554': l.rtsp}, delay: 40, kbps: 8000);
    final o = await KvGateOffice.start(branch: g.port, token: 't', doors: {'127.0.2.1:554': '192.168.1.50:554'}, delay: 40);
    Future<(int, int)> cut(int seconds, bool nudge) async {
      final s = [cam('127.0.2.1:554', 1), cam('127.0.2.1:554', 2)]..forEach((x) => x.start());
      await until(() => s.every((x) => x.state == KvLive.live), 'live');
      final w = Stopwatch()..start();
      g.on(false);
      await until(() => s.every((x) => x.state != KvLive.live), 'loss shown');
      final seen = w.elapsedMilliseconds;
      await Future.delayed(Duration(milliseconds: seconds * 1000 - seen));
      final sub = o.link.stream.listen((up) {
        if (up && nudge) for (final x in s) x.retry();
      });
      g.on(true);
      w.reset();
      await until(() => s.every((x) => x.state == KvLive.live), 'back', s: 32);
      final back = w.elapsedMilliseconds;
      await sub.cancel();
      end(s);
      await Future.delayed(const Duration(milliseconds: 1200));
      return (seen, back);
    }

    final a = await cut(16, false), b = await cut(16, true);
    say('cut for 16 s | loss shown after ${a.$1} ms | back after ${a.$2} ms as the program is now, ${b.$2} ms when the link says it is back');
    expect(a.$2, lessThan(12000)); // two seconds for the link, ten for the picture
    expect(b.$2, lessThan(3000));
    o.stop();
    g.stop();
    await l.stop();
  }, timeout: const Timeout(Duration(minutes: 2)), skip: _skip);

  test('a line too slow for the cameras: what the picture does', () async {
    final l = await nvr('NVR', 4), g = await KvGateBranch.start(token: 't', allow: {'192.168.1.50:554': l.rtsp}, delay: 40, kbps: 600);
    final o = await KvGateOffice.start(branch: g.port, token: 't', doors: {'127.0.3.1:554': '192.168.1.50:554'}, delay: 40);
    final s = [for (var i = 1; i <= 4; i++) cam('127.0.3.1:554', i)..start()];
    await Future.delayed(const Duration(seconds: 12));
    final p = [for (final x in s) x.pictures], b0 = (await g.stats())['bytes'] as int;
    await Future.delayed(const Duration(seconds: 6));
    final z = await g.stats();
    say('600 kbit/s for 4 cameras | states ${[for (final x in s) x.state.name].join(',')} | ${[for (var i = 0; i < 4; i++) ((s[i].pictures - p[i]) / 6).toStringAsFixed(1)].join('/')} pictures/s | queue ${z['late']} ms | sent ${((z['bytes'] - b0) * 8 / 6000).toStringAsFixed(0)} kbit/s');
    end(s);
    o.stop();
    g.stop();
    await l.stop();
  }, timeout: const Timeout(Duration(minutes: 1)), skip: _skip);

  test('weight of real cameras: 16 streams of 0.5 and of 2 Mbit/s through the gates', () async {
    // plain bytes at the speed of a real sub stream; the drawn cameras are far lighter than real ones
    var kb = 0;
    final srv = await ServerSocket.bind('127.0.0.1', 0);
    srv.listen((s) {
      s.done.catchError((_) {});
      final t = Timer.periodic(const Duration(milliseconds: 100), (_) => s.add(Uint8List(kb * 100 ~/ 8)));
      s.listen((_) {}, onDone: t.cancel, onError: (_) => t.cancel());
    });
    var net = 0;
    for (final each in [500, 2000]) {
      kb = each;
      net++;
      final g = [for (var i = 0; i < 4; i++) await KvGateBranch.start(token: 't', allow: {'192.168.1.50:554': srv.port}, delay: 40, kbps: 4 * each * 5 ~/ 4)];
      final o = await Future.wait([for (var i = 0; i < 4; i++) KvGateOffice.start(branch: g[i].port, token: 't', doors: {'127.2.$net.${i + 1}:554': '192.168.1.50:554'}, delay: 40)]);
      final got = List.filled(16, 0), open = <Socket>[];
      for (var i = 0; i < 16; i++) {
        open.add(await Socket.connect('127.2.$net.${i ~/ 4 + 1}', 554)..listen((d) => got[i] += d.length, onError: (_) {}));
      }
      await Future.delayed(const Duration(seconds: 2));
      for (final x in g) {
        await x.stats();
      }
      final a = [...got], w = Stopwatch()..start(), c0 = ProcessInfo.currentRss >> 20;
      await Future.delayed(const Duration(seconds: 6));
      final sec = w.elapsedMilliseconds / 1000, m = [for (var i = 0; i < 16; i++) (got[i] - a[i]) * 8 / sec / 1e6];
      final late = [for (final x in g) (await x.stats())['late'] as int];
      say('16 x ${each / 1000} Mbit/s | arrived ${m.reduce((a, b) => a + b).toStringAsFixed(1)} of ${16 * each / 1000} Mbit/s, least ${m.reduce((a, b) => a < b ? a : b).toStringAsFixed(2)} | longest queue ${late.reduce((a, b) => a > b ? a : b)} ms | memory +${(ProcessInfo.currentRss >> 20) - c0} MB');
      expect(m.reduce((a, b) => a < b ? a : b), greaterThan(each / 1000 * .9));
      for (final x in open) {
        x.destroy();
      }
      for (final x in o) {
        x.stop();
      }
      for (final x in g) {
        x.stop();
      }
    }
    await srv.close();
  }, timeout: const Timeout(Duration(minutes: 1)), skip: _skip);

  test('a recorder that answers with its inner address is refused today: the gate needs the real address of the device', () async {
    final srv = await ServerSocket.bind('127.0.0.1', 0);
    srv.listen((s) => s.listen((d) {
          final n = RegExp(r'CSeq: (\d+)').firstMatch(latin1.decode(d))?[1];
          const sdp = 'v=0\r\ns=x\r\nm=video 0 RTP/AVP 96\r\na=rtpmap:96 H264/90000\r\na=control:track1\r\n';
          s.write('RTSP/1.0 200 OK\r\nCSeq: $n\r\nContent-Base: rtsp://192.168.1.50:554/live/\r\nContent-Type: application/sdp\r\nContent-Length: ${sdp.length}\r\n\r\n$sdp');
        }));
    final r = KvRtsp(Uri.parse('rtsp://127.0.0.1:${srv.port}/live'), 'u', 'p', onUnit: (_) {});
    await expectLater(r.open(), throwsA(isA<KvRtspException>().having((e) => e.fail, 'fail', KvFail.notAllowed)));
    await r.close();
    await srv.close();
    say('inner address in the answer: refused (to solve in stage 1)');
  }, skip: _skip);
}
