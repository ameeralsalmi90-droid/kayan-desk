// KAYAN VISION: R01 to R48 in four situations each, and the acceptance scenarios that need no picture and no window.
import 'dart:convert';

import 'package:flutter_hbb/kayan/vision/kv_analysis.dart';
import 'package:flutter_hbb/kayan/vision/kv_builder.dart';
import 'package:flutter_hbb/kayan/vision/kv_business.dart';
import 'package:flutter_hbb/kayan/vision/kv_core.dart';
import 'package:flutter_hbb/kayan/vision/kv_engine.dart';
import 'package:flutter_hbb/kayan/vision/kv_events.dart';
import 'package:flutter_hbb/kayan/vision/kv_inbox.dart';
import 'package:flutter_hbb/kayan/vision/kv_incident.dart';
import 'package:flutter_hbb/kayan/vision/kv_notify.dart';
import 'package:flutter_hbb/kayan/vision/kv_owner.dart';
import 'package:flutter_hbb/kayan/vision/kv_rules.dart';
import 'package:flutter_hbb/kayan/vision/kv_scale.dart';
import 'package:flutter_hbb/kayan/vision/kv_scenarios.dart';
import 'package:flutter_test/flutter_test.dart';

final t0 = DateTime(2026, 1, 5, 12).toUtc();
var _n = 0;

class World {
  DateTime t = t0;
  late final gate = KvGate('shop-a', List.filled(32, 7), KvAudit(null), now: () => t);
  late final KvEngine g = KvEngine(gate, now: () => t)
    ..branches['b1'] = KvBranch('b1', 'الفرع التجريبي 1', lab: true)
    ..branches['b2'] = KvBranch('b2', 'الفرع التجريبي 2', lab: true);
  late final me = gate.open(gate.issue('owner', {...KvPerm.values}));
  final alerts = <String>[];
  World() {
    g.onAlert = (c) => alerts.add(c.rule);
  }
  void on(String code, {KvMode mode = KvMode.alert, KvPriority p = KvPriority.normal, Map<String, num>? params, int escalate = 30}) =>
      g.settings[code] = KvRuleSetting(on: true, mode: mode, priority: p, params: params, escalate: escalate);
  KvEvent ev(String type, num s, [Map<String, Object?> d = const {}, String zone = 'z', String dev = 'x', KvSignal sig = KvSignal.simulated, String branch = 'b1', num late = 0]) {
    final at = t0.add(Duration(milliseconds: (s * 1000).round()));
    return KvEvent(id: 'ev-${_n++}', kind: KvSourceKind.lab, branch: branch, zone: zone, device: dev, type: type, at: at, received: at.add(Duration(seconds: late.round())), signal: sig, data: d);
  }

  KvEvent add(String type, num s, [Map<String, Object?> d = const {}, String zone = 'z', String dev = 'x', KvSignal sig = KvSignal.simulated, String branch = 'b1', num late = 0]) {
    final e = ev(type, s, d, zone, dev, sig, branch, late);
    g.add(e);
    return e;
  }

  void at(num s) {
    t = t0.add(Duration(milliseconds: (s * 1000).round()));
    g.run();
  }

  List<KvCase> of(String code) => [for (final c in g.cases) if (c.rule == code) c];
}

Matcher refused(String code) => throwsA(isA<KvRefused>().having((e) => e.code, 'code', code));

void main() {
  group('rules', () {
    test('48 rules, one code each, all off at first', () {
      expect(kvRules.map((r) => r.code).toList(), [for (var i = 1; i <= 48; i++) 'R${'$i'.padLeft(2, '0')}']);
      final g = World().g;
      expect(g.settings.length, 48);
      expect(g.settings.values.any((s) => s.on), isFalse);
      expect([for (final r in kvRules) if (r.personal) r.code], ['R15', 'R16']);
    });
    for (final r in kvRules) {
      test('${r.code}: raises, excused, missing, off', () {
        List<KvCase> play(KvExample x, {bool on = true, bool excuses = true}) {
          final s = kvScenario(r.code, x);
          final g = KvEngine(KvGate('t', [1], KvAudit(null), now: () => s.now), now: () => s.now)..branches['ex'] = KvBranch('ex', 'ex', lab: true);
          g.settings[r.code] = KvRuleSetting(on: on, excusesOff: excuses ? null : r.excuses.keys.toSet());
          s.events.forEach(g.add);
          g.run();
          g.run(); // asking again never makes a second case
          return g.cases;
        }

        final up = play(KvExample.raises);
        expect(up, isNotEmpty);
        expect(up.map((c) => c.key).toSet().length, up.length);
        expect(up.every((c) => c.verdict != KvVerdict.unknown), isTrue);
        expect(play(KvExample.excused), isEmpty);
        final miss = play(KvExample.missing);
        // R04 and R16 say nothing at all when the needed part is missing; the others say "could not be checked"
        expect(miss.every((c) => c.status == KvStatus.unknown && c.missing.isNotEmpty), isTrue);
        if (r.code != 'R04' && r.code != 'R16') expect(miss, isNotEmpty);
        expect(play(KvExample.raises, on: false), isEmpty);
      });
    }
  });

  group('sales', () {
    test('V06 command, then sensor, then late custody: one case, no second alert', () {
      final w = World()..on('R01');
      w.add('drawer.command', 0, {}, 'till1');
      w.at(120);
      expect(w.of('R01').single.status, KvStatus.unknown);
      expect(w.of('R01').single.missing, 'sensor');
      w.add('drawer.opened', 1, {}, 'till1', 'd', KvSignal.sensor);
      w.at(130);
      expect(w.of('R01').single.verdict, KvVerdict.review);
      w.add('cash.custody', 20, {}, 'till1');
      w.at(140);
      expect(w.of('R01').single.status, KvStatus.justified);
      expect(w.alerts.length, 1);
    });
    test('V07 online return, hidden area, clear area', () {
      final w = World()..on('R03');
      w.add('cash.refund', 200, {'ref': 'A', 'channel': 'online'}, 'ra');
      w.add('cash.refund', 200, {'ref': 'B', 'channel': 'shop'}, 'rb');
      w.add('cash.refund', 200, {'ref': 'C', 'channel': 'shop'}, 'rc');
      for (var s = 30; s < 260; s += 20) {
        w.add('zone.presence', s, {'present': false, 'view': 'blocked'}, 'rb');
        w.add('zone.presence', s, {'present': false, 'view': 'clear'}, 'rc');
      }
      w.at(400);
      expect({for (final c in w.of('R03')) c.zone: c.status}, {'rb': KvStatus.unknown, 'rc': KvStatus.fresh});
    });
    test('V08 removal after the total, double scan and unit change; no money is counted as a loss', () {
      final w = World()..on('R04');
      w.add('cart.total', 0, {'cart': 'K'});
      w.add('cart.remove', 10, {'cart': 'K', 'line': 1, 'amount': 20});
      w.add('cart.remove', 12, {'cart': 'K', 'line': 2, 'amount': 20});
      w.add('cart.fix', 14, {'cart': 'K', 'line': 2, 'reason': 'double-scan'});
      w.add('cart.remove', 16, {'cart': 'K', 'line': 3});
      w.add('cart.fix', 17, {'cart': 'K', 'line': 3, 'reason': 'unit'});
      w.at(200);
      expect(w.of('R04').single.key, endsWith('K/1'));
      expect(jsonEncode(w.g.save()), isNot(contains('loss')));
    });
    test('V23 cancel before paying, reversal after it, reprint', () {
      final w = World()..on('R08')..on('R47');
      w.add('cart.cancel', 0, {'cart': 'K1'});
      w.add('sale.done', 10, {'cart': 'K2', 'sale': 'S2', 'total_minor': 5000, 'quantity': 2});
      w.add('sale.reprinted', 20, {'sale': 'S2'});
      w.add('sale.done', 30, {'cart': 'K3', 'sale': 'S3', 'total_minor': 7000, 'quantity': 1});
      w.add('sale.reversed', 40, {'sale': 'S3'});
      w.at(900);
      expect(w.of('R08'), isEmpty);
      final c = w.of('R47').single;
      expect(c.evidence.map((e) => e.type), ['sale.reversed', 'sale.done']);
      final s = kvSalesOf(w.g.events('b1'), t0, t0.add(const Duration(hours: 1)));
      expect((s.invoices, s.minor), (1, 5000));
    });
    test('V24 packs, two invoices, another till, free item; only the unexplained load is looked at', () {
      final w = World()..on('R28')..on('R26');
      w.add('load.estimate', 0, {'cart': 'K1', 'count': 40});
      w.add('sale.done', 10, {'cart': 'K1', 'sale': 'S1', 'quantity': 8, 'packs': 12});
      w.at(60);
      expect(w.of('R28'), isEmpty, reason: 'waits for the other invoice');
      w.add('sale.done', 70, {'cart': 'K1', 'sale': 'S2', 'quantity': 14, 'free': 1}, 'till2');
      w.add('load.estimate', 80, {'cart': 'K9', 'count': 40});
      w.add('sale.done', 85, {'cart': 'K9', 'sale': 'S9', 'quantity': 3});
      w.add('pay.crossed', 100, {'direction': 'out', 'cart': 'K1'}, 'till1');
      w.at(700);
      expect(w.of('R28').single.key, endsWith('K9'));
      expect(w.of('R28').single.verdict, KvVerdict.review);
      expect(w.of('R26'), isEmpty);
    });
  });

  group('scales', () {
    test('V25 equal labels without a number are never "the same"; a unique one sold twice is looked at once', () {
      final w = World()..on('R31');
      for (final l in ['P1', 'P2']) {
        w.add('label.issued', 0, {'label': l, 'unique': false, 'gross_g': 500, 'price_minor': 3000});
      }
      w.add('label.issued', 0, {'label': 'U1', 'unique': true, 'gross_g': 500, 'price_minor': 3000});
      for (final (l, s) in [('P1', 'S1'), ('P1', 'S2'), ('U1', 'S3'), ('U1', 'S4')]) {
        w.add('sale.line', 60, {'label': l, 'sale': s});
        if (s != 'S4') w.add('sale.done', 61, {'sale': s, 'quantity': 1});
      }
      w.at(2000);
      expect(w.of('R31'), isEmpty, reason: 'the second sale is not final');
      w.add('sale.done', 2001, {'sale': 'S4', 'quantity': 1});
      w.at(2100);
      expect(w.of('R31').single.key, endsWith('U1'));
    });
    test('V26 reprint, reweigh, removed and scanned again, two tills while offline', () {
      final w = World()..on('R31')..on('R32');
      w.add('label.issued', 0, {'label': 'A', 'unique': true});
      w.add('label.reprinted', 5, {'label': 'A', 'approved': true});
      w.add('label.issued', 0, {'label': 'B', 'unique': true});
      w.add('label.reweighed', 30, {'label': 'B', 'reason': 'more'});
      w.add('label.issued', 31, {'label': 'B2', 'unique': true, 'replaces': 'B'});
      w.add('sale.line', 60, {'label': 'B2', 'sale': 'S1', 'cart': 'K'});
      w.add('sale.line', 80, {'label': 'B2', 'sale': 'S1', 'cart': 'K'});
      w.add('sale.done', 90, {'sale': 'S1', 'cart': 'K', 'quantity': 1});
      w.add('sale.line', 60, {'label': 'A', 'sale': 'S2'});
      w.add('sale.done', 90, {'sale': 'S2', 'quantity': 1});
      // the other till sold it too, and tells us 40 minutes later; its events are known to be missing until then
      w.add('clock.state', 95, {'state': 'gap'}, '', 'lab:till2');
      w.at(20000);
      expect(w.g.cases, isEmpty);
      w.add('sale.done', 85, {'sale': 'S3', 'quantity': 1}, 'till2', 'x', KvSignal.simulated, 'b1', 20000);
      w.add('sale.line', 84, {'label': 'B2', 'sale': 'S3'}, 'till2', 'x', KvSignal.simulated, 'b1', 20000);
      w.at(20010);
      expect(w.of('R31').single.status, KvStatus.unknown);
      w.add('clock.state', 20011, {'state': 'good'}, '', 'lab:till2');
      w.at(21000);
      expect(w.of('R31').single.verdict, KvVerdict.review);
      expect(w.of('R32'), isEmpty);
    });
    test('V27 weight and price codes, units, tare, tax in and out, rounding', () {
      final a = KvBarcode.read(KvBarcode.make('21', '00123', 1250))!, b = KvBarcode.read(KvBarcode.make('22', '00123', 3249))!;
      expect((a.item, a.grams, a.minor, b.grams, b.minor), ('00123', 1250, null, null, 3249));
      expect(KvBarcode.read('2100123012501'), isNull, reason: 'wrong check digit');
      expect(KvBarcode.read('6281000000007'), isNull, reason: 'an ordinary product is not a weighed one');
      expect(kvLabelTotal(gross: 1010, tare: 10, perKg: 2599), 2599);
      expect(kvLabelTotal(gross: 333, perKg: 2599), 865);
      expect(kvLabelTotal(gross: 333, perKg: 2599, round: KvRound.down), 865);
      expect(kvLabelTotal(gross: 335, perKg: 2599, round: KvRound.five), 870);
      expect(kvLabelTotal(gross: 1000, perKg: 1000, taxIncluded: false), 1150);
      expect(kvLabelTotal(gross: 1000, perKg: 1150), 1150, reason: 'tax is not added twice');
      final w = World()..on('R33');
      w.add('label.issued', 0, {'label': 'A', 'gross_g': .333, 'unit': 'kg', 'price_minor': 2599, 'tax_included': true});
      w.add('sale.line', 5, {'label': 'A', 'sale': 'S1', 'total_minor': 865, 'net_g': 333});
      w.add('label.issued', 0, {'label': 'B', 'gross_g': 335, 'price_minor': 2599, 'rounding': 'five'});
      w.add('sale.line', 5, {'label': 'B', 'sale': 'S1', 'total_minor': 870});
      w.add('label.issued', 0, {'label': 'C', 'gross_g': 1000, 'price_minor': 1000, 'tax_included': false});
      w.add('sale.line', 5, {'label': 'C', 'sale': 'S1', 'total_minor': 1150});
      w.at(10);
      expect(w.g.cases, isEmpty);
    });
  });

  group('shelf, sources, incidents', () {
    void shelf(World w, int a, int b, double f) {
      for (var s = a; s <= b; s += 60) {
        w.add('shelf.state', s, {'filled': f, 'sku': 'M'}, 'milk');
      }
    }

    test('V10 ten minutes empty, one task, refill, check; no stock means supply', () {
      final w = World()..on('R09', mode: KvMode.task);
      w.add('stock.available', 0, {'sku': 'M', 'quantity': 18});
      shelf(w, 0, 540, .1);
      w.at(599);
      expect(w.g.cases, isEmpty);
      shelf(w, 600, 900, .1);
      w.at(600);
      w.at(900);
      expect(w.g.local.tasks.length, 1);
      w.g.finish(w.me, w.g.local.tasks.single.id, '6281');
      expect(w.of('R09').single.status, KvStatus.reviewing, reason: 'the word of a person is not yet the proof');
      shelf(w, 960, 1020, .95);
      w.at(1021);
      expect(w.of('R09').single.status, KvStatus.closed);
      final x = World()..on('R09', mode: KvMode.task);
      x.add('stock.available', 0, {'sku': 'M', 'quantity': 0});
      shelf(x, 0, 660, .1);
      x.at(661);
      expect((x.g.local.tasks.length, x.of('R09').single.missing), (0, 'supply'));
    });
    test('R09 and R38 on one shelf: one task', () {
      final w = World()..on('R09', mode: KvMode.task)..on('R38', mode: KvMode.task);
      w.add('stock.available', 0, {'sku': 'M', 'quantity': 18});
      for (var s = 0; s <= 420; s += 60) {
        w.add('shelf.weight', s, {'filled': .1}, 'milk');
      }
      w.at(421);
      shelf(w, 0, 900, .1);
      w.at(901);
      expect(w.g.local.tasks.length, 1);
    });
    test('V09 V14 lost numbers and a wrong clock hold the judgement; the past is not tied to the new angle', () {
      final w = World()..on('R24');
      KvEvent n(int seq, {int rev = 0}) => KvEvent(
          id: 'pos-$seq', kind: KvSourceKind.lab, branch: 'b1', zone: 'till1', device: 'p1', type: 'sale.done', at: t0.add(Duration(seconds: seq)), signal: KvSignal.simulated, sequence: seq, revision: rev, data: {'sale': 'S$seq'});
      w.g.add(n(1));
      w.g.add(n(3));
      w.at(10);
      expect(w.g.cases, isEmpty, reason: 'a short wait first');
      w.at(200);
      expect(w.of('R24').single.missing, 'events');
      expect(w.g.add(n(3)), isFalse);
      w.g.add(n(2));
      w.at(210);
      final z = KvZone(id: 'z1', branch: 'b1', channel: 'c', name: 'رف', use: KvZoneUse.shelf, area: const KvRect(0, 0, 1, 1), from: t0, to: t0.add(const Duration(hours: 1)));
      expect((z.activeAt(t0), z.activeAt(t0.add(const Duration(hours: 2)))), (true, false));
      w.add('clock.state', 300, {'state': 'measured', 'skew_ms': 7000}, '', 'cam');
      w.at(301);
      expect(w.of('R24').last.verdict, KvVerdict.action);
    });
    test('V28 too warm, silent, back and forth, stable', () {
      final w = World()..on('R34', mode: KvMode.task);
      w.add('sensor.policy', 0, {'low': 0, 'high': 5, 'clear_low': 0, 'clear_high': 4, 'hold_min': 10, 'settle_min': 10, 'stale_min': 5}, 'cold', 'f1');
      void temp(int a, int b, num v) {
        for (var m = a; m <= b; m++) {
          w.add('sensor.reading', m * 60, {'measure': 'temp', 'unit': 'C', 'value': v}, 'cold', 'f1');
          w.at(m * 60 + 1);
        }
      }

      temp(1, 8, 3);
      temp(9, 14, 8);
      expect(w.g.cases, isEmpty);
      temp(15, 22, 8);
      expect(w.g.local.tasks.length, 1);
      w.at(40 * 60);
      expect(w.of('R34').single.verdict, KvVerdict.unknown, reason: 'silence is not a recovery');
      temp(41, 45, 3);
      temp(46, 47, 4.5);
      temp(48, 50, 6);
      temp(51, 58, 3);
      expect(w.of('R34').single.open, isTrue);
      temp(59, 64, 3);
      expect(w.of('R34').single.status, KvStatus.closed);
      expect((w.g.cases.length, w.g.local.tasks.length), (1, 1));
    });
    test('V29 planned delivery keeps the door quiet, not the leak; battery is its own state; no commands exist', () {
      final w = World()..on('R35')..on('R36', p: KvPriority.critical)..on('R37');
      final until = t0.add(const Duration(hours: 1)).toIso8601String();
      w.add('door.state', 0, {'state': 'open'}, 'cold', 'door1');
      w.add('delivery.window', 0, {'until': until}, 'cold');
      w.add('maintenance', 0, {'until': until}, 'cold', 'leak1');
      w.add('leak.state', 5, {'wet': true}, 'cold', 'leak1');
      w.add('sensor.reading', 6, {'value': 3}, 'cold', 'f1');
      w.add('sensor.battery', 6, {'battery': 5}, 'cold', 'f1');
      w.at(600);
      expect({for (final c in w.g.cases) c.rule}, {'R36', 'R37'});
      expect([for (final r in kvRules) r.task].any((t) => t.contains('switch') || t.contains('unlock')), isFalse);
    });
    test('V30 one confirmed fault, 46 devices, partial recovery; the cold room stays visible', () {
      final w = World()..on('R21')..on('R34', p: KvPriority.high);
      final members = {for (var i = 0; i < 32; i++) 'cam$i', for (var i = 0; i < 12; i++) 'till$i', 'nvr1', 'nvr2'};
      w.g.links.add(KvLink('sw1', 'b1', 'محوّل الشبكة 1', members));
      w.add('sensor.policy', 0, {'low': 0, 'high': 5, 'clear_low': 0, 'clear_high': 4, 'hold_min': 1, 'settle_min': 1, 'stale_min': 5}, 'cold', 'f1');
      for (var s = 0; s <= 180; s += 30) {
        w.add('sensor.reading', s, {'value': 9}, 'cold', 'f1');
      }
      w.add('link.state', 1, {'state': 'down', 'confirmed': true}, '', 'sw1');
      for (final m in members) {
        w.add('source.state', 2, {'state': 'lost'}, '', m);
      }
      w.at(180);
      final i = w.g.incidents.single;
      expect((i.members.length, i.count(KvMember.down), i.sure), (46, 46, true));
      expect(w.of('R21').length, 46);
      expect(w.of('R21').every((c) => c.parent == i.id), isTrue);
      expect(w.alerts, ['R34']);
      w.add('link.state', 200, {'state': 'up', 'confirmed': true}, '', 'sw1');
      for (final m in members.take(45)) {
        w.add('source.state', 201, {'state': 'good'}, '', m);
      }
      w.at(230);
      expect((i.open, i.count(KvMember.back)), (true, 45));
      w.add('source.state', 240, {'state': 'good'}, '', members.last);
      w.at(241);
      expect(i.open, isFalse);
      w.add('link.state', 300, {'state': 'down', 'confirmed': true}, '', 'sw1');
      w.at(301);
      expect((w.g.incidents.length, i.open, i.times), (1, true, 2));
    });
    test('things that only happen together are called likely, and hide nothing', () {
      final w = World()..on('R21');
      w.g.links.add(KvLink('sw1', 'b1', 'محوّل', {'a', 'b', 'c', 'd'}));
      for (final m in ['a', 'b', 'c']) {
        w.add('source.state', 2, {'state': 'lost'}, '', m);
      }
      w.at(60);
      expect(w.g.incidents.single.sure, isFalse);
      expect(w.g.cases.any((c) => c.parent != null), isFalse);
    });
    test('V44 getting worse, planned work, then down', () {
      final w = World()..on('R21')..on('R45');
      for (var i = 0; i < 6; i++) {
        final planned = i < 2;
        if (planned) w.add('maintenance', i * 600, {'until': t0.add(Duration(seconds: i * 600 + 300)).toIso8601String()}, '', 'c1');
        w.add('source.state', i * 600 + 10, {'state': 'lost'}, '', 'c1');
        w.add('source.state', i * 600 + 25, {'state': 'good'}, '', 'c1');
      }
      w.at(3700);
      expect(w.of('R21'), isEmpty);
      expect(w.of('R45').single.ar, contains('4'));
      w.add('source.state', 3800, {'state': 'lost'}, '', 'c1');
      w.at(3900);
      expect(w.of('R21').single.verdict, KvVerdict.action);
      expect(w.of('R45').single.open, isFalse);
    });
    test('V15 no stock connector: nobody assumes stock, other rules go on', () {
      final w = World()..on('R09', mode: KvMode.task)..on('R02');
      shelf(w, 0, 700, .1);
      w.add('drawer.opened', 0, {}, 'till1', 'd', KvSignal.sensor);
      w.at(701);
      expect(w.of('R09').single.missing, 'stock');
      expect(w.of('R02').single.verdict, KvVerdict.action);
      expect(w.g.local.tasks, isEmpty);
    });
  });

  group('alerts', () {
    test('V31 season, quiet time, answer, escalation, late task', () {
      final w = World()..on('R02', p: KvPriority.high, mode: KvMode.task, escalate: 20)..on('R36', p: KvPriority.critical);
      expect(() => w.g.notices.mute(w.gate, w.me, KvMute('x', '', w.t, w.t.add(const Duration(hours: 1)), branch: 'b1')), refused('reason'));
      expect(() => w.g.notices.mute(w.gate, w.me, KvMute('x', 'y', w.t, w.t.add(const Duration(days: 40)), branch: 'b1')), refused('time'));
      expect(() => w.g.notices.mute(w.gate, w.me, KvMute('x', 'y', w.t, w.t.add(const Duration(days: 1)))), refused('scope'));
      w.g.notices.mute(w.gate, w.me, KvMute('owner', 'جرد', w.t, w.t.add(const Duration(minutes: 5)), branch: 'b1'));
      w.add('drawer.opened', 0, {}, 'till1', 'd', KvSignal.sensor);
      w.add('leak.state', 0, {'wet': true}, 'cold', 'leak1');
      w.at(100);
      expect(w.alerts, ['R36'], reason: 'quiet for the branch never covers something critical');
      expect(w.of('R02').single.open, isTrue, reason: 'quiet is not off');
      w.at(301);
      expect(w.alerts, ['R36', 'R02']);
      w.at(402);
      final n = w.g.notices.list.firstWhere((n) => n.priority == KvPriority.critical);
      expect((n.to, n.escalated), ('duty_substitute', true));
      final m = w.g.notices.list.firstWhere((n) => n.priority == KvPriority.high);
      w.g.notices.ack(w.gate, w.me, m);
      w.at(1100);
      expect(m.escalated, isFalse);
      w.at(1301);
      w.at(1400);
      expect(w.of('R02').single.steps.where((s) => s.ar.contains('مهلتها')).length, 1);
      expect(w.of('R02').single.escalated, isTrue);
      final s = KvRuleSetting(on: true, fromHour: 8, toHour: 22, seasons: [KvSeason(DateTime(2026, 2, 18), DateTime(2026, 3, 20), 13, 3)]);
      expect((s.inHours(DateTime(2026, 1, 1, 9)), s.inHours(DateTime(2026, 3, 1, 9)), s.inHours(DateTime(2026, 3, 1, 1))), (true, false, true));
    });
    test('an old fact that arrives late is judged but wakes nobody', () {
      final w = World()..on('R02');
      w.add('drawer.opened', 0, {}, 'till1', 'd', KvSignal.sensor, 'b1', 9000);
      w.at(9001);
      expect(w.of('R02').single.late, isTrue);
      expect(w.alerts, isEmpty);
    });
    test('low priority goes to the daily summary', () {
      final w = World()..on('R02', p: KvPriority.low);
      w.add('drawer.opened', 0, {}, 'till1', 'd', KvSignal.sensor);
      w.at(100);
      expect(w.alerts, isEmpty);
      expect(w.g.notices.digest(w.g, w.t), {('b1', 'R02'): 1});
    });
  });

  group('writing a rule in Arabic', () {
    const places = [
      KvPlaceName('milk', 'رف الحليب', 'b1', KvZoneUse.shelf),
      KvPlaceName('rice', 'رف الأرز', 'b1', KvZoneUse.shelf),
      KvPlaceName('rice2', 'رف الأرز البسمتي', 'b1', KvZoneUse.shelf),
      KvPlaceName('till1', 'كاشير 01', 'b1', KvZoneUse.till),
      KvPlaceName('front', 'طابور المدخل', 'b1', KvZoneUse.queue),
    ];
    const mine = {'b1': 'الفرع التجريبي 1'};
    const milk = 'إذا ظل رف الحليب فارغًا عشر دقائق وكان هناك رصيد متاح في الفرع فأنشئ مهمة تعبئة، وإن لم تُنفّذ خلال 15 دقيقة من إنشائها فأبلغ مشرف الوردية.';
    KvRuleSetting set(World w, String s) => KvDraft.check(kvRead(s, places, mine).toJson(), w.gate, w.me, places).$2;

    test('V32 the milk sentence: 599, 600, then 15 minutes', () {
      final d = kvRead(milk, places, mine);
      expect(d.open, isEmpty);
      expect((d.code, d.zone, d.hold, d.stock, d.mode, d.escalate, d.escalateTo), ('R09', 'milk', 600, true, KvMode.task, 900, 'shift_supervisor'));
      final j = d.toJson();
      expect((j['when'] as Map)['continuous_seconds'], 600);
      expect((j['mode'], j['on_missing']), ('simulation', 'unknown'));
      World go({bool done = false}) {
        final w = World();
        final v = KvVariant('v-1', 'R09', 'الحليب', set(w, milk));
        w.g.variants.add(v);
        for (final s in [KvStage.silent, KvStage.pending, KvStage.active]) {
          w.g.stage(w.me, v, s);
        }
        w.add('stock.available', 0, {'sku': 'M', 'quantity': 18}, 'milk');
        for (var s = 0; s <= 1800; s += 60) {
          w.add('shelf.state', s, {'filled': done && s > 1200 ? .95 : .05, 'sku': 'M'}, 'milk');
        }
        w.at(599);
        expect(w.g.local.tasks, isEmpty);
        w.at(600);
        w.at(700);
        expect(w.g.local.tasks.length, 1);
        if (done) w.g.finish(w.me, w.g.local.tasks.single.id, '');
        w.at(1499);
        expect(w.g.cases.any((c) => c.escalated), isFalse);
        w.at(1501);
        w.at(1800);
        return w;
      }

      final w = go();
      expect(w.g.cases.single.steps.where((s) => s.ar.contains('shift_supervisor')).length, 1);
      expect(w.g.local.tasks.length, 1);
      expect(go(done: true).g.cases.single.escalated, isFalse);
    });
    test('Arabic digits, seconds, half an hour, people', () {
      expect(kvRead('نبهني إذا بقي درج كاشير 01 مفتوحا ٤٥ ثانية', places, mine).hold, 45);
      expect(kvRead('إذا كان رف الحليب فاضي نصف ساعة نبهني', places, mine).hold, 1800);
      final q = kvRead('إذا زاد طابور المدخل عن ٧ أشخاص لمدة ٤ دقائق فنبه المدير', places, mine);
      expect((q.code, q.least, q.hold, q.zone), ('R12', 7, 240, 'front'));
      expect(set(World(), 'إذا زاد طابور المدخل عن ٧ أشخاص لمدة ٤ دقائق فنبه المدير').params, {'hold': 4.0, 'people': 7});
    });
    test('V33 unclear asks; commands, addresses, files, other branches and judging people are refused', () {
      List<String> asks(String s) => [for (final o in kvRead(s, places, mine).open) o.$1];
      expect(asks('إذا كان الرف فارغ نبهني'), containsAll(['zone', 'hold']));
      expect(asks('إذا كان رف الأرز فارغ عشر دقائق نبهني'), ['zone']);
      expect(asks('راقب المحل'), ['rule']);
      for (final s in [
        'إذا كان رف الحليب فارغ عشر دقائق افتح http://10.0.0.5/x',
        'إذا كان رف الحليب فارغ عشر دقائق; DROP TABLE x',
        r'إذا كان رف الحليب فارغ عشر دقائق شغل برنامج C:\x.exe',
        'إذا كان رف الحليب فارغ عشر دقائق أرسل الفيديو للمالك',
        'إذا كان رف الحليب فارغ عشر دقائق غيّر صلاحيات المشرف',
        'إذا بقي درج كاشير 01 مفتوحا دقيقة خصم على الموظف',
        'إذا كان باب المخزن مفتوح دقيقة أغلق القفل',
      ]) {
        expect(() => kvRead(s, places, mine), refused('text'), reason: s);
      }
      expect(() => kvRead('إذا كان رف الحليب في فرع جدة فارغ عشر دقائق نبهني', places, mine), refused('branch'));
      // the service looks at the form itself
      final w = World(), j = kvRead(milk, places, mine).toJson();
      Map x(void Function(Map m) f) {
        final m = jsonDecode(jsonEncode(j)) as Map;
        f(m);
        return m;
      }

      for (final m in [
        x((m) => m['run'] = 'calc'),
        x((m) => m['action']['type'] = 'http'),
        x((m) => m['when']['signal'] = 'x'),
        x((m) => m['when']['sql'] = '1'),
        x((m) => m['scope']['zone'] = 'other'),
        x((m) => m['when']['continuous_seconds'] = 5),
        x((m) => m['escalation']['to'] = 'someone@x'),
      ]) {
        expect(() => KvDraft.check(m, w.gate, w.me, places), refused('draft'));
      }
      final other = w.gate.open(w.gate.issue('lead', {KvPerm.rules}, branches: {'b2'}));
      expect(() => KvDraft.check(j, w.gate, other, places), refused('permission'));
    });
    test('V34 two versions compared, one stopped, back to the old one', () {
      final w = World();
      final a = set(w, milk), b = set(w, milk.replaceFirst('عشر دقائق', 'عشرين دقيقة'));
      final ev = [
        w.ev('stock.available', 0, {'sku': 'M', 'quantity': 5}, 'milk'),
        for (var s = 0; s <= 1500; s += 60) w.ev('shelf.state', s, {'filled': s > 900 && s < 1000 ? .9 : .05, 'sku': 'M'}, 'milk')
      ];
      final ra = kvSimulate('R09', a, ev, t0.add(const Duration(seconds: 1500)), step: const Duration(seconds: 10));
      final rb = kvSimulate('R09', b, ev, t0.add(const Duration(seconds: 1500)), step: const Duration(seconds: 10));
      expect((ra.tasks, rb.tasks), (1, 0));
      expect(ra.raw, greaterThan(ra.notices));
      expect(w.g.cases, isEmpty);
      final v = KvVariant('v-1', 'R09', 'الحليب', a);
      w.g.variants.add(v);
      expect(() => w.g.stage(w.me, v, KvStage.active), refused('stage'));
      expect(() => kvClash(w.g, 'R09', a), refused('same'));
      expect(() => kvClash(w.g, 'R09', b), refused('clash'));
      final writer = w.gate.open(w.gate.issue('w', {KvPerm.rules}));
      w.g.stage(writer, v, KvStage.silent);
      w.g.stage(writer, v, KvStage.pending);
      expect(() => w.g.stage(writer, v, KvStage.active), refused('permission'));
      w.g.stage(w.me, v, KvStage.active);
      ev.forEach(w.g.add);
      w.at(700);
      final c = w.g.cases.single;
      expect(c.revision, 1);
      w.g.revise(w.me, v, b, 'أطول');
      expect((v.revision, v.stage), (2, KvStage.draft));
      expect(w.g.notices.list.every((n) => n.cancelled), isTrue);
      w.g.restore(w.me, v, 1);
      expect((v.revision, v.setting.params['hold']), (3, 10.0));
      expect((c.revision, w.g.cases.length), (1, 1));
    });
  });

  group('business', () {
    final day = t0, end = t0.add(const Duration(hours: 1));
    List<KvEvent> gate(World w, String d, int perQuarter, {List<int> skip = const []}) =>
        [for (var q = 0; q < 4; q++) if (!skip.contains(q)) w.ev('gate.count', q * 900 + 890, {'in': perQuarter, 'out': 1}, 'door', d)];
    test('V35 V37 70 invoices for 100 entries, or the reason why not', () {
      expect(kvPer100(875, 1250).value, 70);
      expect((kvPer100(875, 0).value, kvPer100(875, 1250, gapMinutes: 30).value), (null, null));
      expect(kvPer100(3, 2).value, 150, reason: 'not a share of people');
      final w = World();
      final ev = [
        w.ev('sale.done', 10, {'sale': 'S1', 'total_minor': 10000, 'split': true}),
        w.ev('sale.done', 11, {'sale': 'S1', 'total_minor': 10000}),
        w.ev('sale.done', 20, {'sale': 'S2', 'total_minor': 5000}),
        w.ev('sale.done', 30, {'sale': 'S3', 'total_minor': 9000, 'online': true}),
        w.ev('sale.done', 40, {'sale': 'S4', 'total_minor': 100, 'status': 'test'}),
        w.ev('sale.done', 50, {'sale': 'S5', 'total_minor': 7000}),
        w.ev('sale.reversed', 60, {'sale': 'S5'}),
        w.ev('sale.reversed', 60, {'sale': 'S2', 'partial': true}),
      ];
      final s = kvSalesOf(ev, day, end);
      expect((s.invoices, s.minor, kvBasket(s).value), (2, 15000, 75.0));
    });
    test('V36 overlapping doors, few people, no source, a new layout', () {
      final w = World();
      final ev = [...gate(w, 'g1', 20), ...gate(w, 'g2', 20), ...gate(w, 'z1', 1), ...gate(w, 'g3', 5, skip: [1, 2])];
      expect(kvEntries(ev, const [KvGateway('g1', 'أ', 'door'), KvGateway('g2', 'ب', 'door')], day, end), (80, 4, 0));
      expect(kvEntries(ev, const [KvGateway('g3', 'ج')], day, end).$3, greaterThan(0));
      final m = kvHeatMap(ev, const {'a': 'g1', 'b': 'z1', 'c': 'none'}, day, end);
      expect((m['a']!.kind, m['b']!.kind, m['c']!.kind), (KvHeat.value, KvHeat.few, KvHeat.noSource));
      expect(m['b']!.value, 0);
      expect(kvHeatMap(ev, const {'a': 'g1'}, day, end, layoutSince: day.add(const Duration(minutes: 5)))['a']!.kind, KvHeat.changed);
    });
    test('V38 a forecast speaks only after it was right before; trolleys and the truck are their own cases', () {
      final f = kvForecast([50, 60, 48, 62, 50, 61, 49, 60, 52])!;
      expect(f.validated, isTrue);
      expect(f.error, lessThan(f.plainError));
      expect(kvForecast([10, 20, 30, 40, 50, 60, 70, 80, 90])!.validated, isFalse);
      expect(kvForecast([10, 20, 30])!.validated, isFalse);
      final w = World()..on('R39')..on('R40', mode: KvMode.task)..on('R41', mode: KvMode.task);
      w.add('crowd.forecast', 600, {'expected': 90, 'normal': 55, 'minutes': 30, 'validated': f.validated}, 'tills');
      for (var s = 0; s <= 900; s += 60) {
        w.add('trolley.state', s, {'count': 29, 'capacity': 30}, 'park');
      }
      w.add('truck.waiting', 0, {'ref': 'PO1', 'until': t0.add(const Duration(minutes: 30)).toIso8601String()}, 'dock');
      w.at(901);
      expect({for (final c in w.g.cases) c.rule: c.zone}, {'R39': 'tills', 'R40': 'park'});
      w.at(30 * 60 + 1201);
      expect(w.of('R41').single.verdict, KvVerdict.action);
    });
    test('V39 split order, approved substitute, sealed pack, proven shortage', () {
      final w = World()..on('R42', mode: KvMode.task);
      w.add('order.checked', 0, {'order': 'O1', 'bags': 2, 'bag': 1, 'missing': 2});
      w.add('order.checked', 0, {'order': 'O2', 'missing': 1, 'substitute': 1});
      w.add('order.checked', 0, {'order': 'O3', 'sealed': true});
      w.at(10);
      expect({for (final c in w.g.cases) c.key.split('|').last: c.status}, {'O3': KvStatus.unknown});
      w.add('order.checked', 20, {'order': 'O1', 'bags': 2, 'bag': 2, 'missing': 1});
      w.at(21);
      expect(w.g.cases.last.verdict, KvVerdict.action);
      expect(w.g.local.tasks.length, 1);
    });
    test('V40 facings are not an area, hidden is not broken', () {
      KvAgreement a(KvMeasure m) => KvAgreement('C1', 'مورد تجريبي', 'b1', 'milk', 'v1', const ['M'], m, 10, day, end);
      KvMeasured m(int min, double v, {bool blocked = false, String layout = 'v1'}) => KvMeasured(day.add(Duration(minutes: min)), KvMeasure.facings, v, .95, layout, blocked: blocked);
      final ok = kvDisplay(a(KvMeasure.facings), [m(0, 10), m(10, 6), m(20, 8), m(30, 0, blocked: true)]);
      expect((ok.part, ok.shortMinutes, ok.coverage), (.8, 20, .75));
      final area = kvDisplay(a(KvMeasure.area), [m(0, 6)]);
      expect((area.part, area.ar.contains('تعذر')), (null, true));
      expect(kvDisplay(a(KvMeasure.facings), [m(0, 0, blocked: true)]).part, isNull);
      expect(kvDisplay(a(KvMeasure.facings), [m(0, 9, layout: 'v2')]).part, isNull);
    });
    test('V41 price and stock changed: shown as doubts, not as an effect', () {
      final a = KvPeriod(DateTime(2026, 1, 4), 7, openHours: 16, priceMinor: 1000, units: 100, minor: 100000, invoices: 50);
      final b = KvPeriod(DateTime(2026, 1, 11), 7, openHours: 16, priceMinor: 800, units: 130, minor: 104000, invoices: 52, stock: .7);
      final c = kvCompare(a, b);
      expect((c.units, c.comparable, c.doubts.length), (30.0, false, 2));
      expect(kvCompare(a, KvPeriod(DateTime(2026, 1, 11), 7, openHours: 16, priceMinor: 1000, units: 80, minor: 80000, invoices: 50)).comparable, isTrue);
    });
    test('V42 one settlement of 300 seen by three rules, 50 reversed, cost 100: 250 and 150%', () {
      final l = [for (final r in ['R03', 'R07', 'R47']) KvBenefit('ST-1', r, 30000, true), const KvBenefit('ST-2', 'R04', 9900, false)];
      final x = kvReturn(l, {'ST-1': 5000}, 10000);
      expect((x.confirmed, x.review, x.percent.value), (25000, 9900, 150.0));
      expect(kvReturn(l, {}, null).percent.value, isNull);
      expect(kvReturn(l, {}, 0).percent.value, isNull);
    });
  });

  group('rights and connection', () {
    test('V12 V45 two companies, technician, role change, emergency', () {
      final a = World(), b = KvGate('shop-b', List.filled(32, 9), KvAudit(null), now: () => a.t);
      expect(() => b.open(a.gate.issue('owner', {KvPerm.live})), refused('permission'));
      a.on('R02');
      a.add('drawer.opened', 0, {}, 'till1', 'd', KvSignal.sensor);
      a.add('drawer.opened', 0, {}, 'till1', 'd', KvSignal.sensor, 'b2');
      a.at(100);
      final tech = a.gate.open(a.gate.issue('tech', {KvPerm.health}));
      expect(kvNeeds(a.g, tech), isEmpty);
      expect(a.g.casesFor(tech), isEmpty);
      final lead = a.gate.open(a.gate.issue('lead', {KvPerm.review, KvPerm.live, KvPerm.emergency}, branches: {'b1'}));
      expect(kvNeeds(a.g, lead).map((n) => n.branch.id), ['b1']);
      final hidden = a.g.cases.firstWhere((c) => c.branch == 'b2');
      expect(() => a.g.open(lead, hidden.id), refused('permission'));
      expect(() => a.g.open(lead, 'c-nothing'), refused('permission'), reason: 'the same answer, so nothing is given away');
      bool may(KvTileKind k, String ref, String br) => kvTileOpen(a.g, lead, KvTile(k, ref, br), (p) => false);
      expect((may(KvTileKind.camera, 'c', 'b1'), may(KvTileKind.camera, 'c', 'b2'), may(KvTileKind.sales, '', 'b1'), may(KvTileKind.screen, '1', 'b1')), (true, false, false, false));
      final e = KvEmergency(a.gate)..start(lead, 'b1', life: const Duration(hours: 9));
      expect(e.on, isTrue);
      expect(() => e.start(lead, 'b2'), refused('permission'));
      a.at(1901);
      expect(e.on, isFalse);
      a.gate.revoke('lead');
      expect(kvNeeds(a.g, lead), isEmpty);
      expect(a.gate.audit.intact, isTrue);
    });
    test('V13 real people, pictures and copies are refused by the service', () {
      final w = World();
      w.g.branches['real'] = KvBranch('real', 'فرع حقيقي');
      KvEvent real(String type) => KvEvent(id: 'r-${_n++}', kind: KvSourceKind.vision, branch: 'real', zone: 'q', type: type, at: w.t, signal: KvSignal.localAnalysis, data: const {'count': 9});
      expect(() => w.g.add(real('queue.count')), refused('permit'));
      expect(() => w.g.add(real('shelf.state')), refused('permit'));
      expect(() => w.g.add(w.ev('sale.done', 0, {}, 'z', 'x', KvSignal.simulated, 'real')), refused('lab'));
      expect(() => w.gate.needPermit(w.me, KvUse.export, 'b1', lab: true), refused('export'));
      for (final d in [
        {'employee_name': 'x'},
        {'image': 'x'},
        {'reason': 'call 0501234567890'},
        {'ref': 'a@b.c'}
      ]) {
        final j = w.ev('sale.done', 0).toJson()..['data'] = d;
        expect(() => KvEvent.parse(j, w.t), throwsFormatException);
      }
    });
    test('V46 queue full, closed and opened again, repeats and conflicts', () {
      final w = World()..on('R02');
      final small = KvEngine(w.gate, now: () => w.t, most: 50)..branches['b1'] = w.g.branches['b1']!;
      for (var i = 0; i < 80; i++) {
        small.add(w.ev('sale.done', i, {'sale': 'S$i'}));
      }
      expect((small.events('b1').length, small.dropped), (50, 30));
      expect(small.coverageFrom('b1'), isNotNull);
      final o = w.ev('drawer.opened', 90, {}, 'till1', 'd', KvSignal.sensor);
      small.settings['R02'] = KvRuleSetting(on: true);
      small.add(o);
      w.t = t0.add(const Duration(seconds: 200));
      small.run();
      expect(small.cases.length, 1);
      final back = KvEngine(w.gate, now: () => w.t, most: 50)
        ..branches['b1'] = w.g.branches['b1']!
        ..load(jsonDecode(jsonEncode(small.save())));
      expect(back.add(o), isFalse);
      back.run();
      expect((back.cases.length, back.events('b1').length, back.coverageFrom('b1') != null), (1, small.events('b1').length, true));
      KvEvent r(int rev, int q) => KvEvent(id: 'stock-1', kind: KvSourceKind.lab, branch: 'b1', type: 'stock.available', at: t0.add(const Duration(seconds: 150)), signal: KvSignal.simulated, revision: rev, data: {'sku': 'M', 'quantity': q});
      expect([back.add(r(1, 5)), back.add(r(1, 5)), back.add(r(1, 9)), back.add(r(1, 9)), back.add(r(2, 7)), back.add(r(1, 5))], [true, false, false, false, true, false]);
      expect(back.conflicts.length, 1);
      expect(back.events('b1').where((e) => e.type == 'stock.available').single.n('quantity'), 7);
    });
    test('the signed door: wrong key, old message, repeat, out of scope', () {
      final w = World();
      final d = KvInbox(w.g, now: () => w.t)..keys['pos1'] = KvLinkKey('pos1', [5, 6, 7], {KvSourceKind.lab}, {'b1'});
      Map<String, Object?> send(Map e, {List<int> key = const [5, 6, 7], String nonce = 'nonce-0001', DateTime? at}) {
        final b = jsonEncode({'events': [e]}), t = (at ?? w.t).toUtc().toIso8601String();
        return d.take('pos1', t, nonce, kvSign(key, t, nonce, b), b);
      }

      Matcher fails(int c) => throwsA(isA<(int, String)>().having((e) => e.$1, 'code', c));
      final e = w.ev('sale.done', 0, {'sale': 'S1'}).toJson();
      expect(() => send(e, key: [1]), fails(401));
      expect(() => send(e, at: w.t.subtract(const Duration(hours: 1))), fails(401));
      String what(Map r) => ((r['results'] as List).single as Map)['result'];
      expect(what(send(e)), 'accepted');
      expect(() => send(e), fails(409));
      expect(what(send(e, nonce: 'nonce-0002')), 'repeated');
      expect(what(send(w.ev('sale.done', 0, {}, 'z', 'x', KvSignal.simulated, 'b2').toJson(), nonce: 'nonce-0003')), 'refused');
      final named = w.ev('sale.done', 1, {'sale': 'S2'}).toJson()..['event_type'] = 'sale.finalized';
      expect(what(send(named, nonce: 'nonce-0004')), 'accepted');
    });
  });
}
