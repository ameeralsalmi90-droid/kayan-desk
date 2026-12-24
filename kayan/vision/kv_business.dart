// KAYAN VISION: movement in the shop, promotions, supplier agreements and what the project gave back.
// Counts of places and periods only: never a visitor, never a path of one person. A missing source is said, not guessed.
import 'dart:math';

import 'kv_core.dart' show KvGate, KvPerm, KvRefused, KvSession, kvId;
import 'kv_events.dart';

/// A number or the reason why there is none.
class KvFigure {
  final double? value;
  final String ar, en;
  const KvFigure(this.value, [this.ar = '', this.en = '']);
}

class KvGateway {
  final String device, name;

  /// two counters that look at the same door share a group and are counted once
  final String group;
  const KvGateway(this.device, this.name, [this.group = '']);
}

/// Minutes inside [from, to) for which a counter gave no word.
int kvGapMinutes(List<KvEvent> events, String device, DateTime from, DateTime to, {int every = 15}) {
  final at = [for (final e in events) if (e.type == 'gate.count' && e.device == device && e.health_ == KvHealth.good && !e.at.isBefore(from) && e.at.isBefore(to)) e.at];
  var gap = 0, t = from;
  for (final x in [...at, to]) {
    final m = x.difference(t).inMinutes;
    if (m > every + 1) gap += m - every;
    t = x;
  }
  return gap;
}

(int, int, int) kvEntries(List<KvEvent> events, List<KvGateway> gates, DateTime from, DateTime to) {
  final seen = <String>{};
  var inn = 0, out = 0, gap = 0;
  for (final g in gates) {
    if (g.group.isNotEmpty && !seen.add(g.group)) continue;
    for (final e in events.where((e) => e.type == 'gate.count' && e.device == g.device && e.health_ == KvHealth.good && !e.at.isBefore(from) && e.at.isBefore(to))) {
      inn += e.n('in').round();
      out += e.n('out').round();
    }
    gap = max(gap, kvGapMinutes(events, g.device, from, to));
  }
  return (inn, out, gap);
}

class KvSalesOf {
  final int invoices, minor;
  const KvSalesOf(this.invoices, this.minor);
}

/// Which sales count: finished, in the shop, once per invoice, not fully reversed. Split payments and returns later
/// do not change the number of invoices; the amounts are before returns and as the source states them (tax included).
KvSalesOf kvSalesOf(List<KvEvent> events, DateTime from, DateTime to) {
  final undone = {for (final e in events) if (e.type == 'sale.reversed' && !e.b('partial')) e.s('sale')};
  final ids = <String>{};
  var sum = 0;
  for (final e in events.where((e) => e.type == 'sale.done' && !e.at.isBefore(from) && e.at.isBefore(to))) {
    if (e.b('online') || e.s('status') == 'test' || undone.contains(e.s('sale')) || !ids.add(e.s('sale'))) continue;
    sum += e.n('total_minor').round();
  }
  return KvSalesOf(ids.length, sum);
}

KvFigure kvPer100(int invoices, int entries, {int gapMinutes = 0}) => entries <= 0
    ? const KvFigure(null, 'لا يوجد دخول مسجل لهذه الفترة', 'No entries recorded for this period')
    : gapMinutes > 0
        ? KvFigure(null, 'عدّاد البوابة انقطع $gapMinutes دقيقة', 'The gate counter was silent for $gapMinutes minutes')
        : KvFigure(invoices / entries * 100);

KvFigure kvBasket(KvSalesOf s) => s.invoices == 0 ? const KvFigure(null, 'لا فواتير مؤهلة', 'No invoices that count') : KvFigure(s.minor / s.invoices / 100);

// ---------- map ----------

enum KvHeat { value, few, noSource, changed }

class KvCell {
  final KvHeat kind;
  final double value; // passes per hour
  const KvCell(this.kind, [this.value = 0]);
}

/// Few passes and no source look different, and numbers small enough to point at somebody are not shown.
Map<String, KvCell> kvHeatMap(List<KvEvent> events, Map<String, String> zoneDevice, DateTime from, DateTime to, {int few = 10, DateTime? layoutSince}) => {
      for (final z in zoneDevice.entries)
        z.key: () {
          if (layoutSince != null && layoutSince.isAfter(from) && layoutSince.isBefore(to)) return const KvCell(KvHeat.changed);
          final l = events.where((e) => e.type == 'gate.count' && e.device == z.value && e.health_ == KvHealth.good && !e.at.isBefore(from) && e.at.isBefore(to)).toList();
          if (l.isEmpty) return const KvCell(KvHeat.noSource);
          final n = l.fold<num>(0, (a, e) => a + e.n('in') + e.n('out'));
          return n < few ? const KvCell(KvHeat.few) : KvCell(KvHeat.value, n / max(1, to.difference(from).inMinutes) * 60);
        }()
    };

// ---------- forecast ----------

class KvForecast {
  final double expected, error, plainError;
  final int tested;
  const KvForecast(this.expected, this.error, this.plainError, this.tested);

  /// allowed to speak only after it beat "the same hour last week" on weeks it had not seen
  bool get validated => tested >= 4 && error <= plainError;
}

/// [weeks]: the same weekday and hour, oldest first. The forecast is a weighted mean of the weeks before.
KvForecast? kvForecast(List<int> weeks, {int train = 4}) {
  if (weeks.length < 2) return null;
  double guess(List<int> h) {
    final l = h.length > train ? h.sublist(h.length - train) : h;
    var s = 0.0, w = 0.0;
    for (var i = 0; i < l.length; i++) {
      s += l[i] * (i + 1);
      w += i + 1;
    }
    return s / w;
  }

  var e = 0.0, p = 0.0, n = 0;
  for (var i = train; i < weeks.length; i++) {
    e += (guess(weeks.sublist(0, i)) - weeks[i]).abs();
    p += (weeks[i - 1] - weeks[i]).abs();
    n++;
  }
  return KvForecast(guess(weeks), n == 0 ? 0 : e / n, n == 0 ? 0 : p / n, n);
}

// ---------- promotions ----------

class KvPeriod {
  final DateTime from;
  final int days, openHours, priceMinor, units, minor, invoices;
  final double stock, coverage; // parts of the time
  final String season;
  const KvPeriod(this.from, this.days, {required this.openHours, required this.priceMinor, required this.units, required this.minor, required this.invoices, this.stock = 1, this.coverage = 1, this.season = ''});
}

class KvCompare {
  final double? units, sales, basket; // change in percent
  final bool comparable;
  final List<(String, String)> doubts;
  const KvCompare(this.units, this.sales, this.basket, this.comparable, this.doubts);
}

KvCompare kvCompare(KvPeriod a, KvPeriod b) {
  final d = <(String, String)>[
    if (a.from.weekday != b.from.weekday || a.days != b.days) ('الأيام غير متماثلة', 'The days are not alike'),
    if (a.openHours != b.openHours) ('ساعات العمل مختلفة', 'Opening hours differ'),
    if (a.season != b.season) ('الموسم مختلف', 'The season differs'),
    if (a.priceMinor != b.priceMinor) ('السعر تغيّر بين الفترتين', 'The price changed between the periods'),
    if ((a.stock - b.stock).abs() > .05 || b.stock < .95) ('توفر الصنف تغيّر', 'Availability changed'),
    if (a.coverage < .9 || b.coverage < .9) ('تغطية البيانات ناقصة', 'The data is incomplete'),
  ];
  double? ch(num x, num y) => x == 0 ? null : (y - x) / x * 100;
  return KvCompare(ch(a.units, b.units), ch(a.minor, b.minor), a.invoices == 0 || b.invoices == 0 ? null : ch(a.minor / a.invoices, b.minor / b.invoices), d.isEmpty, d);
}

// ---------- suppliers ----------

enum KvMeasure { facings, area }

enum KvClaim { measured, objected, corrected, approved, rejected }

class KvAgreement {
  final String id, supplier, branch, zone, layout;
  final List<String> skus;
  final KvMeasure measure;
  final double agreed;
  final DateTime from, until;
  final int allowGap; // minutes a day that may be short
  const KvAgreement(this.id, this.supplier, this.branch, this.zone, this.layout, this.skus, this.measure, this.agreed, this.from, this.until, {this.allowGap = 30});
}

class KvMeasured {
  final DateTime at;
  final KvMeasure measure;
  final double value, coverage;
  final String layout;
  final bool blocked;
  const KvMeasured(this.at, this.measure, this.value, this.coverage, this.layout, {this.blocked = false});
}

class KvDisplayResult {
  final double? part; // measured / agreed
  final int shortMinutes;
  final double coverage;
  final String ar, en;
  const KvDisplayResult(this.part, this.shortMinutes, this.coverage, this.ar, this.en);
}

/// Facings are never turned into an area, and a hidden shelf is not a broken agreement.
KvDisplayResult kvDisplay(KvAgreement a, List<KvMeasured> all, {int every = 10}) {
  final l = [for (final m in all) if (!m.at.isBefore(a.from) && m.at.isBefore(a.until)) m];
  final ok = [for (final m in l) if (m.measure == a.measure && m.layout == a.layout && !m.blocked && m.coverage >= .8) m];
  final cover = l.isEmpty ? 0.0 : ok.length / l.length;
  if (ok.isEmpty) {
    final (ar, en) = l.any((m) => m.measure != a.measure)
        ? ('العقد بالمساحة والقياس بالواجهات: تعذر التحقق', 'Agreed by area, measured by facings: cannot be checked')
        : l.any((m) => m.layout != a.layout)
            ? ('مخطط الرف تغيّر عن نسخة العقد', 'The layout is not the one of the agreement')
            : ('المنطقة محجوبة أو بلا قياس', 'Hidden or not measured');
    return KvDisplayResult(null, 0, cover, ar, en);
  }
  final v = ok.fold<double>(0, (s, m) => s + m.value) / ok.length;
  return KvDisplayResult(v / a.agreed, ok.where((m) => m.value < a.agreed).length * every, cover, '', '');
}

// ---------- return ----------

class KvBenefit {
  final String ref, rule; // the settlement in the finance system; the rule that led to it
  final int minor;
  final bool approved;
  const KvBenefit(this.ref, this.rule, this.minor, this.approved);
}

class KvReturn {
  final int review, confirmed;
  final KvFigure percent;
  const KvReturn(this.review, this.confirmed, this.percent);
}

/// Money counts once per settlement, however many rules pointed at it, and reversals are taken off.
KvReturn kvReturn(List<KvBenefit> benefits, Map<String, int> reversed, int? cost) {
  final by = <String, KvBenefit>{};
  for (final b in benefits) {
    if (by[b.ref]?.approved != true) by[b.ref] = b;
  }
  var ok = 0, open = 0;
  for (final b in by.values) {
    if (b.approved) {
      ok += b.minor - (reversed[b.ref] ?? 0);
    } else {
      open += b.minor;
    }
  }
  return KvReturn(open, ok, cost == null || cost <= 0 ? const KvFigure(null, 'التكلفة غير مسجلة', 'The cost is not recorded') : KvFigure((ok - cost) / cost * 100));
}

// ---------- what the owner writes down ----------

/// An agreement with its measurements and the talk about them. The system measures; people object, correct and approve.
class KvDeal {
  final KvAgreement a;
  final measured = <KvMeasured>[];
  final steps = <Map>[];
  KvClaim state = KvClaim.measured;
  KvDeal(this.a);
  Map toJson() => {
        'id': a.id, 'supplier': a.supplier, 'branch': a.branch, 'zone': a.zone, 'layout': a.layout, 'skus': a.skus, 'measure': a.measure.name, 'agreed': a.agreed, //
        'from': a.from.toIso8601String(), 'until': a.until.toIso8601String(), 'state': state.name, 'steps': steps,
        'measured': [for (final m in measured) [m.at.toIso8601String(), m.measure.name, m.value, m.coverage, m.layout, m.blocked]]
      };
  static KvDeal of(Map j) => KvDeal(KvAgreement(j['id'], j['supplier'], j['branch'], j['zone'], j['layout'], (j['skus'] as List).cast<String>(), KvMeasure.values.byName(j['measure']), (j['agreed'] as num).toDouble(), DateTime.parse(j['from']), DateTime.parse(j['until'])))
    ..state = KvClaim.values.byName(j['state'])
    ..steps.addAll((j['steps'] as List).cast<Map>())
    ..measured.addAll([for (final m in j['measured']) KvMeasured(DateTime.parse(m[0]), KvMeasure.values.byName(m[1]), (m[2] as num).toDouble(), (m[3] as num).toDouble(), m[4], blocked: m[5])]);
}

/// Agreements, confirmed savings, the cost and hourly entry totals. Nothing here pays, charges or tells anybody.
class KvBooks {
  final KvGate gate;
  final deals = <KvDeal>[];
  final benefits = <KvBenefit>[];
  final reversed = <String, int>{};
  int? cost;

  /// 'branch|2026-01-05T12' → entries in that hour. Totals only, kept 120 days.
  final hours = <String, int>{};
  KvBooks(this.gate);

  void deal(KvSession s, KvAgreement a) {
    gate.need(s, KvPerm.owner, branch: a.branch);
    if (a.supplier.trim().isEmpty || a.agreed <= 0 || !a.until.isAfter(a.from)) throw const KvRefused('deal', 'أكمل اسم المورد والكمية والفترة', 'Fill in the supplier, the amount and the period');
    deals.add(KvDeal(a));
    gate.audit.add(s.user, 'deal.add', a.id);
  }

  void measure(KvSession s, KvDeal d, KvMeasured m) {
    gate.need(s, KvPerm.review, branch: d.a.branch);
    d.measured.add(m);
    if (d.state != KvClaim.measured) d.state = KvClaim.corrected; // a new number opens the talk again
    d.steps.add({'at': m.at.toIso8601String(), 'who': s.user, 'step': 'measured', 'why': '${m.value}'});
  }

  static const _next = {
    KvClaim.measured: {KvClaim.objected, KvClaim.approved, KvClaim.rejected},
    KvClaim.objected: {KvClaim.corrected, KvClaim.rejected, KvClaim.approved},
    KvClaim.corrected: {KvClaim.objected, KvClaim.approved, KvClaim.rejected},
    KvClaim.approved: <KvClaim>{},
    KvClaim.rejected: {KvClaim.objected},
  };
  void claim(KvSession s, KvDeal d, KvClaim to, String why) {
    gate.need(s, KvPerm.owner, branch: d.a.branch);
    if (!_next[d.state]!.contains(to)) throw const KvRefused('claim', 'هذه الخطوة غير متاحة الآن', 'This step is not open now');
    if (why.trim().isEmpty) throw const KvRefused('reason', 'اكتب السبب', 'Write the reason');
    if (to == KvClaim.approved && d.measured.isEmpty) throw const KvRefused('claim', 'لا يوجد قياس لاعتماده', 'There is no measurement to approve');
    d.state = to;
    d.steps.add({'at': gate.now().toIso8601String(), 'who': s.user, 'step': to.name, 'why': why.trim()});
    gate.audit.add(s.user, 'deal.${to.name}', d.a.id);
  }

  void benefit(KvSession s, String ref, String rule, int minor, {required bool approved}) {
    gate.need(s, KvPerm.owner);
    if (ref.trim().isEmpty || minor <= 0) throw const KvRefused('benefit', 'اكتب رقم التسوية والمبلغ', 'Write the settlement number and the amount');
    benefits.add(KvBenefit(ref.trim(), rule, minor, approved));
    gate.audit.add(s.user, approved ? 'benefit.confirmed' : 'benefit.review', kvId('b'));
  }

  void roll(String branch, List<KvEvent> events) {
    final sum = <String, int>{}, h0 = gate.now().toUtc();
    for (final e in events) {
      if (e.type != 'gate.count' || e.health_ != KvHealth.good) continue;
      final t = e.at.toUtc();
      if (h0.difference(t).inHours < 1) continue; // an hour that is still running is not a total
      final k = hourKey(branch, t);
      sum[k] = (sum[k] ?? 0) + e.n('in').round();
    }
    hours.addAll(sum);
    final old = h0.subtract(const Duration(days: 120));
    hours.removeWhere((k, _) => DateTime.parse('${k.split('|').last}:00:00Z').isBefore(old));
  }

  static String hourKey(String branch, DateTime t) => '$branch|${t.toUtc().toIso8601String().substring(0, 13)}';

  /// the same weekday and hour of the weeks before, oldest first, without holes
  List<int> weeks(String branch, DateTime hour, {int most = 12}) {
    final out = <int>[];
    for (var i = 1; i <= most; i++) {
      final v = hours[hourKey(branch, hour.subtract(Duration(days: 7 * i)))];
      if (v == null) break;
      out.insert(0, v);
    }
    return out;
  }

  Map toJson() => {
        'deals': [for (final d in deals) d.toJson()],
        'benefits': [for (final b in benefits) [b.ref, b.rule, b.minor, b.approved]],
        'reversed': reversed,
        'cost': cost,
        'hours': hours
      };
  void load(Map j) {
    deals.addAll([for (final d in j['deals']) KvDeal.of(d)]);
    benefits.addAll([for (final b in j['benefits']) KvBenefit(b[0], b[1], b[2], b[3])]);
    reversed.addAll(Map<String, int>.from(j['reversed']));
    cost = j['cost'];
    hours.addAll(Map<String, int>.from(j['hours']));
  }
}
