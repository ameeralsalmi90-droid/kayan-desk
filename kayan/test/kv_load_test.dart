// What one computer really carries: 1, 4, 9 and 16 drawn cameras at once, then all closed. Also V43, a gap is not a refusal.
import 'dart:io';

import 'package:flutter_hbb/kayan/vision/kv_core.dart';
import 'package:flutter_hbb/kayan/vision/kv_lab.dart';
import 'package:flutter_hbb/kayan/vision/kv_service.dart';
import 'package:flutter_hbb/kayan/vision/kv_stream.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kv_service_test.dart' show refused, until;

/// processor seconds of this whole test process: decoder, page and the laboratory recorder together
Future<double> cpu() async => double.parse('${(await Process.run('powershell', ['-NoProfile', '-Command', '(Get-Process -Id $pid).CPU.ToString([cultureinfo]::InvariantCulture)'])).stdout}'.trim());

/// four recorders of four channels: one drawing isolate alone would measure the drawing, not the program
Future<List<KvLab>> four() => Future.wait([
      for (var k = 0; k < 4; k++)
        KvLab.start(KvLabConfig(user: 'u', password: 'p', onvif: false, channels: [for (var i = 1; i <= 16; i++) if ((i - 1) % 4 == k) KvLabChannel('c$i', 'c$i', i.isOdd ? 'till' : 'shelf')]))
    ]);
Uri of(List<KvLab> labs, int i) => Uri.parse('rtsp://127.0.0.1:${labs[(i - 1) % 4].rtsp}/live/c$i/sub');

void main() {
  setUpAll(() {
    HttpOverrides.global = null;
    kvLabAllowed = true;
  });
  tearDownAll(() => kvLabAllowed = false);

  test('V16 V47 1, 4, 9, 16 channels: pictures, processor, memory, network; closing gives everything back', () async {
    final labs = await four();
    final rows = <String>[];
    for (final n in [1, 4, 9, 16]) {
      final all = [for (var i = 1; i <= n; i++) KvStream(of(labs, i), 'u', 'p', width: 640, fps: 8)..start()];
      final w = Stopwatch()..start();
      await until(() => all.every((s) => s.state == KvLive.live), '$n live', s: 40);
      final first = w.elapsedMilliseconds;
      await Future.delayed(const Duration(seconds: 2));
      final c0 = await cpu(), p0 = [for (final s in all) s.pictures], b0 = all.fold<int>(0, (a, s) => a + s.bytes);
      w.reset();
      await Future.delayed(const Duration(seconds: 6));
      final sec = w.elapsedMilliseconds / 1000, c = (await cpu() - c0) / sec * 100;
      final fps = [for (var i = 0; i < n; i++) (all[i].pictures - p0[i]) / sec], mb = ProcessInfo.currentRss / 1048576;
      rows.add('$n | $first ms | ${(fps.reduce((a, b) => a + b) / n).toStringAsFixed(1)} avg, ${fps.reduce((a, b) => a < b ? a : b).toStringAsFixed(1)} min | ${c.toStringAsFixed(0)}% of one core | ${mb.toStringAsFixed(0)} MB | ${((all.fold<int>(0, (a, s) => a + s.bytes) - b0) * 8 / sec / 1e6).toStringAsFixed(2)} Mbit/s');
      expect(all.every((s) => s.state == KvLive.live), isTrue);
      expect(fps.reduce((a, b) => a < b ? a : b), greaterThan(2));
      for (final s in all) {
        s.stop();
        s.dispose();
      }
    }
    await Future.delayed(const Duration(seconds: 2));
    for (final l in labs) {
      expect((await l.stats())['sessions'], 0, reason: 'the recorder sees no session left');
      await l.stop();
    }
    // ignore: avoid_print
    print('LOAD (debug build, 22 logical processors)\nLOAD ' + rows.join('\nLOAD '));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('V47 sixteen channels opened and closed again and again: every one comes back, no session and no memory stays', () async {
    final labs = await four(), mb = <int>[];
    for (var r = 0; r < 5; r++) {
      final all = [for (var i = 1; i <= 16; i++) KvStream(of(labs, i), 'u', 'p', width: 640, fps: 8)..start()];
      await until(() => all.every((s) => s.state == KvLive.live), 'round $r', s: 15);
      for (final s in all) {
        s.stop();
        s.dispose();
      }
      await Future.delayed(const Duration(milliseconds: 1200));
      for (final l in labs) {
        expect((await l.stats())['sessions'], 0, reason: 'round $r');
      }
      mb.add(ProcessInfo.currentRss >> 20);
    }
    // ignore: avoid_print
    print('LOAD reopen, MB after each round: $mb');
    expect(mb.last - mb[1], lessThan(150));
    for (final l in labs) {
      await l.stop();
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('a JPEG camera keeps up with its own clock', () async {
    final lab = await KvLab.start(const KvLabConfig(user: 'u', password: 'p', onvif: false, channels: [KvLabChannel('k', 'k', 'kitchen', codec: 'JPEG', archive: false)]));
    final s = KvStream(Uri.parse('rtsp://127.0.0.1:${lab.rtsp}/live/k/main'), 'u', 'p')..start();
    await until(() => s.state == KvLive.live, 'picture');
    final n = s.pictures, w = Stopwatch()..start();
    await Future.delayed(const Duration(seconds: 6));
    // at most two pictures are on the way at any time, so this speed also bounds how late the picture is
    expect((s.pictures - n) / (w.elapsedMilliseconds / 1000), greaterThan(3));
    s.stop();
    s.dispose();
    await lab.stop();
  });

  test('V43 archive: a gap says "nothing recorded", a missing right says so, and the recorder goes on', () async {
    final dir = Directory.systemTemp.createTempSync('kvgap'), s = await KvService.open(dir, secrets: KvMemorySecrets());
    await s.startLab();
    final n = s.sources.first, old = DateTime.now().toUtc().subtract(const Duration(hours: 9));
    final v = s.view(n, n.channels[0], from: old, to: old.add(const Duration(seconds: 30)));
    await until(() => v.stream.state == KvLive.missing, 'gap');
    s.drop(v);
    s.switchRole('technician');
    expect(() => s.view(n, n.channels[0], from: old), refused('permission'));
    s.switchRole('owner');
    final l = s.view(n, n.channels[0]);
    await until(() => l.stream.state == KvLive.live, 'live after both');
    await s.close();
    dir.deleteSync(recursive: true);
  });
}
