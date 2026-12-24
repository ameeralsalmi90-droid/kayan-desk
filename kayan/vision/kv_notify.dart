// KAYAN VISION: who would be told, when, and what happens when nobody answers. In this version nothing leaves the
// computer: every notice stays in this list and is marked as a rehearsal.
import 'kv_core.dart';
import 'kv_engine.dart';

class KvNotice {
  final String id, caseId, ar, en;
  final KvPriority priority;
  final DateTime at;
  String to;
  DateTime? due, ackAt;
  String ackBy;
  bool escalated, cancelled;
  KvNotice(this.id, this.caseId, this.ar, this.en, this.priority, this.at, this.to, this.due, {this.ackAt, this.ackBy = '', this.escalated = false, this.cancelled = false});
  bool get waiting => ackAt == null && !cancelled;
  Map toJson() => {
        'id': id,
        'case': caseId,
        'ar': ar,
        'en': en,
        'p': priority.name,
        'at': at.toIso8601String(),
        'to': to,
        'due': due?.toIso8601String(),
        'ackAt': ackAt?.toIso8601String(),
        'ackBy': ackBy,
        'esc': escalated,
        'off': cancelled
      };
  static KvNotice of(Map j) => KvNotice(j['id'], j['case'], j['ar'], j['en'], KvPriority.values.byName(j['p']), DateTime.parse(j['at']), j['to'], DateTime.tryParse(j['due'] ?? ''),
      ackAt: DateTime.tryParse(j['ackAt'] ?? ''), ackBy: j['ackBy'], escalated: j['esc'], cancelled: j['off']);
}

/// Quiet for a while: always with an end, a reason and a name. The case itself is still written down.
class KvMute {
  final String by, why, branch, rule, device;
  final DateTime from, until;
  KvMute(this.by, this.why, this.from, this.until, {this.branch = '', this.rule = '', this.device = ''});
  bool covers(KvCase c, DateTime t) {
    if (t.isBefore(from) || !t.isBefore(until)) return false;
    final dev = c.evidence.isEmpty ? '' : c.evidence.first.device;
    if (branch.isNotEmpty && c.branch != branch || rule.isNotEmpty && c.rule != rule || device.isNotEmpty && dev != device) return false;
    // something critical is only quiet when it was named itself
    return c.priority != KvPriority.critical || rule.isNotEmpty || device.isNotEmpty;
  }

  Map toJson() => {'by': by, 'why': why, 'branch': branch, 'rule': rule, 'device': device, 'from': from.toIso8601String(), 'until': until.toIso8601String()};
  static KvMute of(Map j) => KvMute(j['by'], j['why'], DateTime.parse(j['from']), DateTime.parse(j['until']), branch: j['branch'], rule: j['rule'], device: j['device']);
}

class KvNotifier {
  final DateTime Function() now;
  final list = <KvNotice>[];
  final mutes = <KvMute>[];
  KvNotifier(this.now);

  /// minutes to answer, first reader, then who comes next. Roles only, never names.
  static const plan = {
    KvPriority.critical: (5, 'duty', 'duty_substitute'),
    KvPriority.high: (15, 'branch_manager', 'owner'),
    KvPriority.normal: (0, 'zone_lead', ''),
    KvPriority.low: (0, 'daily_summary', ''),
  };
  static const roles = {
    'duty': ('المناوب', 'Person on duty'),
    'duty_substitute': ('بديل المناوب', 'Substitute on duty'),
    'branch_manager': ('مدير الفرع', 'Branch manager'),
    'owner': ('المالك', 'Owner'),
    'zone_lead': ('مسؤول المنطقة', 'Zone lead'),
    'daily_summary': ('الملخص اليومي', 'Daily summary'),
    'shift_supervisor': ('مشرف الوردية', 'Shift supervisor'),
  };

  void mute(KvGate gate, KvSession s, KvMute m) {
    gate.need(s, KvPerm.rules, branch: m.branch.isEmpty ? null : m.branch);
    if (m.why.trim().isEmpty) throw const KvRefused('reason', 'اكتب سبب الكتم', 'Write why it should be quiet');
    if (!m.until.isAfter(m.from) || m.until.difference(m.from) > const Duration(days: 14)) throw const KvRefused('time', 'حدد نهاية للكتم خلال 14 يوماً', 'Choose an end within 14 days');
    if ('${m.branch}${m.rule}${m.device}'.isEmpty) throw const KvRefused('scope', 'حدد فرعاً أو قاعدة أو جهازاً', 'Choose a branch, a rule or a device');
    mutes.add(m);
    gate.audit.add(s.user, 'mute', '${m.branch}/${m.rule}/${m.device}');
  }

  /// true when someone would really be told now
  bool raise(KvEngine g, KvCase c, {bool escalated = false}) {
    final t = now();
    if (mutes.any((m) => m.covers(c, t))) {
      _held.add(c.id);
      return false;
    }
    if (!escalated && list.any((n) => n.caseId == c.id && n.waiting)) return false;
    final p = plan[c.priority]!;
    list.add(KvNotice(kvId('n'), c.id, c.ar, c.en, c.priority, t, escalated ? (p.$3.isEmpty ? 'branch_manager' : p.$3) : p.$2, p.$1 == 0 ? null : t.add(Duration(minutes: p.$1)), escalated: escalated));
    return c.priority != KvPriority.low;
  }

  final _held = <String>{};

  void tick(KvEngine g) {
    final t = now();
    // nobody answered: once to the next person, never in circles
    for (final n in list.where((n) => n.waiting && !n.escalated && n.due != null && !t.isBefore(n.due!))) {
      n.escalated = true;
      n.to = plan[n.priority]!.$3;
      g.gate.audit.add('system', 'notice.escalate', n.caseId);
    }
    // the quiet time ended and the matter is still open
    for (final id in List.of(_held)) {
      final c = g.cases.where((c) => c.id == id).firstOrNull;
      if (c == null || !c.open) {
        _held.remove(id);
      } else if (!mutes.any((m) => m.covers(c, t))) {
        _held.remove(id);
        if (raise(g, c)) g.onAlert?.call(c);
      }
    }
  }

  void ack(KvGate gate, KvSession s, KvNotice n) {
    n
      ..ackAt = now()
      ..ackBy = s.user;
    gate.audit.add(s.user, 'notice.ack', n.caseId);
  }

  void ackCase(String id, String who) {
    for (final n in list.where((n) => n.caseId == id && n.waiting)) {
      n
        ..ackAt = now()
        ..ackBy = who;
    }
  }

  void cancel(Set<String> cases) {
    for (final n in list.where((n) => cases.contains(n.caseId) && n.waiting)) {
      n.cancelled = true;
    }
    _held.removeAll(cases);
  }

  /// The low ones, once a day, per branch and rule.
  Map<(String, String), int> digest(KvEngine g, DateTime day) {
    final o = <(String, String), int>{};
    for (final n in list.where((n) => n.priority == KvPriority.low && n.at.toLocal().day == day.day && n.at.toLocal().month == day.month)) {
      final c = g.cases.where((c) => c.id == n.caseId).firstOrNull;
      if (c != null) o.update((c.branch, c.rule), (x) => x + 1, ifAbsent: () => 1);
    }
    return o;
  }

  Map toJson() => {'list': [for (final n in list) n.toJson()], 'mutes': [for (final m in mutes) m.toJson()], 'held': [..._held]};
  void load(Map j) {
    list.addAll([for (final n in j['list']) KvNotice.of(n)]);
    mutes.addAll([for (final m in j['mutes']) KvMute.of(m)]);
    _held.addAll((j['held'] as List).cast<String>());
  }
}
