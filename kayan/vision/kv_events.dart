// KAYAN VISION: what happened, in one agreed form. Sales events and picture events are two separate paths that meet
// only inside the rule engine, and only where that meeting is permitted.
import 'dart:convert';

import 'package:crypto/crypto.dart';

enum KvSourceKind { pos, erp, lite, inventory, kitchen, store, hr, sensor, camera, vision, system, lab }

/// How a fact is known. A command to open the drawer, the drawer's own sensor and a guess from a picture are never the same thing.
enum KvSignal { command, sensor, record, deviceAnalytics, localAnalysis, simulated }

enum KvHealth { good, weak, lost }

class KvEvent {
  static const schema = 'kayan.vision.event/1';

  /// Whoever reads the lists below decides the meaning of an event, so an unknown type is refused, not guessed.
  static const types = {
    // drawer and cash
    'drawer.command', 'drawer.opened', 'drawer.closed', 'cash.sale', 'cash.refund', 'cash.deposit', 'cash.payout', 'cash.custody', 'cash.count',
    'maintenance', 'shift.handover',
    // cart
    'cart.total', 'cart.remove', 'cart.fix', 'cart.quantity', 'cart.returned', 'cart.cancel', 'price.change', 'pay.request', 'pay.result', 'refund.paid',
    // stock, shelves, receiving
    'stock.available', 'shelf.state', 'shelf.reference', 'shelf.rearranging', 'promo.start', 'label.checked', 'goods.arrived', 'goods.stored',
    // service, kitchen
    'queue.count', 'lanes.open', 'service.waiting', 'service.covered', 'lane.closed', 'order.ready', 'order.scheduled', 'order.delivered', 'order.cancelled',
    'order.explained',
    // place
    'zone.presence', 'pack.moves', 'aisle.state', 'phone.seen', 'attire.state', 'motion', 'schedule.exception',
    // sales after the total, shifts
    'cart.add', 'cart.decrease', 'cart.moved', 'sale.done', 'sale.line', 'sale.printed', 'sale.reprinted', 'sale.reversed', 'shift.open', 'shift.close', 'shift.extended', 'settlement',
    // the way out of the till
    'cart.bottom', 'cart.bottom_ok', 'pay.crossed', 'delivery.service', 'item.compare', 'load.estimate', 'handed.after',
    // scales
    'label.issued', 'label.reprinted', 'label.reweighed', 'label.cancelled', 'label.wasted', 'label.returned', 'label.scanned',
    // sensors
    'sensor.policy', 'sensor.reading', 'sensor.battery', 'sensor.defrost', 'door.state', 'power.state', 'leak.state', 'shelf.weight', 'delivery.window',
    // movement, trolleys, yard
    'gate.count', 'crowd.forecast', 'trolley.state', 'trolley.collecting', 'truck.waiting', 'dock.opened', 'order.checked',
    // suppliers and promotions
    'display.measured', 'promo.measured', 'task.verified',
    // health
    'source.state', 'view.state', 'archive.state', 'archive.sample', 'clock.state', 'link.state',
  };

  /// Names used in the contract that already have a form here.
  static const aliases = {
    'basket.line_removed': 'cart.remove',
    'sale.finalized': 'sale.done',
    'invoice.reversed': 'sale.reversed',
    'drawer.open_confirmed': 'drawer.opened',
    'drawer.open_requested': 'drawer.command',
    'scale.label_issued': 'label.issued',
    'inventory.availability_changed': 'stock.available',
  };

  /// Facts that come from looking at people. They need their own permit, whoever produced them.
  static const people = {'zone.presence', 'pack.moves', 'queue.count', 'service.waiting', 'service.covered', 'phone.seen', 'attire.state', 'motion', 'pay.crossed', 'handed.after', 'gate.count'};
  static const objects = {'shelf.state', 'aisle.state', 'cart.bottom', 'item.compare', 'load.estimate', 'trolley.state', 'display.measured'};
  static const health = {'source.state', 'view.state', 'archive.state', 'archive.sample', 'clock.state', 'link.state'};

  final String id, branch, zone, device, type;
  final KvSourceKind kind;
  final KvSignal signal;
  final KvHealth health_;
  final DateTime at, received; // UTC
  final int sequence, revision;
  final bool clockGood;
  final Map<String, Object?> data;
  KvEvent(
      {required this.id,
      required this.kind,
      required this.branch,
      this.zone = '',
      this.device = '',
      required this.type,
      required DateTime at,
      DateTime? received,
      this.sequence = 0,
      this.revision = 0,
      this.clockGood = true,
      required this.signal,
      KvHealth health = KvHealth.good,
      this.data = const {}})
      : at = at.toUtc(),
        received = (received ?? at).toUtc(),
        health_ = health;

  bool get visual => signal == KvSignal.deviceAnalytics || signal == KvSignal.localAnalysis || people.contains(type) || objects.contains(type);
  num n(String k) => data[k] is num ? data[k] as num : 0;
  String s(String k) => '${data[k] ?? ''}';
  bool b(String k) => data[k] == true;

  /// A name, a phone or a card in an event is refused at the door instead of being hidden later.
  static const _private = ['name', 'employee', 'cashier', 'customer', 'phone', 'mobile', 'card', 'pan', 'iban', 'email', 'face', 'image', 'video', 'plate', 'password'];
  static const _allowed = {
    'ref', 'cart', 'order', 'item', 'line', 'sku', 'amount', 'quantity', 'count', 'open', 'waiting', 'covered', 'present', 'view', 'state', 'filled', 'order_match', 'reference_ok', //
    'status', 'method', 'original', 'mixed', 'remaining', 'policy', 'limit', 'percent', 'approved', 'promotion', 'loyalty', 'channel', 'received_before', 'reason', 'after', 'until', 'partial',
    'inspected', 'blocked', 'working_device', 'break', 'visible', 'wearing', 'courier', 'made', 'version', 'confirmed', 'skew_ms', 'version_ok', 'moves', 'tills', 'place', 'match', //
    'sale', 'label', 'unique', 'gross_g', 'tare_g', 'net_g', 'price_minor', 'total_minor', 'tax_included', 'discount_minor', 'rounding', 'barcode', 'replaces', 'packs', 'free', 'direction', 'service',
    'paid_before', 'paid_elsewhere', 'empty', 'unit_ok', 'weight_ok', 'substitute', 'offline', 'reissued', 'refund', 'measure', 'value', 'unit', 'low', 'high', 'clear_low', 'clear_high', 'hold_min',
    'settle_min', 'stale_min', 'battery', 'calibrated', 'calibration_due', 'wet', 'in', 'out', 'expected', 'normal', 'capacity', 'minutes', 'error', 'validated', 'missing', 'extra', 'bags', 'bag',
    'sealed', 'contract', 'agreed', 'measured', 'coverage', 'valid', 'change', 'comparable', 'cause', 'price_changed', 'stock_changed', 'window', 'online', 'split', 'tax_minor'
  };

  static KvEvent parse(Map j, DateTime now) {
    Never bad(String w) => throw FormatException(w);
    if (j['schema'] != schema) bad('schema');
    final id = '${j['event_id'] ?? ''}', named = '${j['event_type'] ?? ''}', type = aliases[named] ?? named;
    if (!RegExp(r'^[\w\-:.]{4,80}$').hasMatch(id)) bad('event_id');
    if (!types.contains(type)) bad('event_type');
    final d = Map<String, Object?>.from(j['data'] ?? {});
    for (final e in d.entries) {
      if (_private.any((p) => e.key.toLowerCase().contains(p)) || !_allowed.contains(e.key)) bad('data.${e.key}');
      if (e.value is! num && e.value is! bool && (e.value is! String || (e.value as String).length > 60)) bad('data.${e.key}');
      if (e.value is String && RegExp(r'(\d[ -]?){12,}|@').hasMatch(e.value as String)) bad('data.${e.key}');
    }
    final at = DateTime.tryParse('${j['occurred_at_utc']}');
    if (at == null || !at.isUtc) bad('occurred_at_utc');
    if (at.isAfter(now.add(const Duration(minutes: 5)))) bad('occurred_at_utc');
    T pick<T extends Enum>(List<T> v, String k) => v.where((e) => e.name == '${j[k]}').firstOrNull ?? bad(k);
    return KvEvent(
        id: id,
        kind: pick(KvSourceKind.values, 'source_kind'),
        branch: '${j['branch_ref'] ?? bad('branch_ref')}',
        zone: '${j['zone_ref'] ?? ''}',
        device: '${j['device_ref'] ?? ''}',
        type: type,
        at: at,
        received: now.toUtc(),
        sequence: j['sequence'] is int ? j['sequence'] : bad('sequence'),
        revision: j['revision'] is int ? j['revision'] : 0,
        clockGood: j['clock_quality'] != 'bad',
        signal: pick(KvSignal.values, 'signal_source'),
        health: pick(KvHealth.values, 'source_health'),
        data: d);
  }

  Map<String, Object?> toJson() => {
        'schema': schema,
        'event_id': id,
        'source_kind': kind.name,
        'branch_ref': branch,
        'zone_ref': zone,
        'device_ref': device,
        'event_type': type,
        'occurred_at_utc': at.toIso8601String(),
        'received_at_utc': received.toIso8601String(),
        'sequence': sequence,
        'revision': revision,
        'clock_quality': clockGood ? 'good' : 'bad',
        'signal_source': signal.name,
        'source_health': health_.name,
        'data': data,
      };
}

/// Same key, same words? A repeat is ignored; the same key with other words is a conflict to look at.
bool kvSame(KvEvent a, KvEvent b) => a.type == b.type && a.at == b.at && a.zone == b.zone && a.device == b.device && jsonEncode(a.data) == jsonEncode(b.data);

/// The signature every connected system puts on a message: HMAC-SHA256 over time, nonce and the exact body.
String kvSign(List<int> key, String at, String nonce, String body) => Hmac(sha256, key).convert(utf8.encode('$at\n$nonce\n$body')).toString();
