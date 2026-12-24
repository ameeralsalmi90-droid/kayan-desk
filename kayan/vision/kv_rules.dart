// KAYAN VISION: rules R01 to R24 (R25 to R48 are in kv_rules_more.dart). Each rule is a pure question about the events known so far: the same events always give
// the same answer, so a late event corrects an open case instead of making a second one.
// No rule judges a person, a motive or a pay cut; the strongest word is "needs a look".
import 'kv_events.dart';
import 'kv_rules_more.dart';

enum KvVerdict { review, action, unknown }

/// What a rule wants to be allowed for real (not laboratory) material.
enum KvNeeds { sales, objects, people, both, health, sensors }

class KvFinding {
  final String key; // what it is about; one open case per key
  final KvVerdict verdict;
  final String ar, en;
  final String branch, zone;
  final DateTime at;
  final List<KvEvent> evidence;
  final String missing; // why it could not be decided
  const KvFinding(this.key, this.verdict, this.ar, this.en, {required this.branch, this.zone = '', required this.at, this.evidence = const [], this.missing = ''});
}

class KvParam {
  final String key, ar, en, unitAr, unitEn;
  final num def, min, max;
  const KvParam(this.key, this.ar, this.en, this.unitAr, this.unitEn, this.def, this.min, this.max);
}

const kvSecUnit = ('ثانية', 'seconds'), kvMinUnit = ('دقيقة', 'minutes');
const _sec = kvSecUnit, _min = kvMinUnit;
KvParam kvP(String k, String ar, String en, (String, String) u, num d, num a, num b) => KvParam(k, ar, en, u.$1, u.$2, d, a, b);
const _p = kvP;

class KvRule {
  final String code, ar, en, whyAr, whyEn, doAr, doEn;
  final KvNeeds needs;
  final List<KvParam> params;

  /// event types that explain the situation and can be switched off by the shop
  final Map<String, (String, String)> excuses;

  /// '' = no task; otherwise the kind of task it may open
  final String task;
  final bool personal; // about how a person works: off in every template
  final Iterable<KvFinding> Function(KvRuleView v) ask;
  const KvRule(this.code, this.ar, this.en, this.whyAr, this.whyEn, this.doAr, this.doEn, this.needs, this.params, this.excuses, this.task, this.ask, {this.personal = false});
}

/// What a rule can see: the events of one branch in time order, the settings and the clock.
class KvRuleView {
  final String branch;
  final List<KvEvent> all;
  final DateTime now;
  final num Function(String key) p;
  final bool Function(String type) excuse;
  KvRuleView(this.branch, this.all, this.now, this.p, this.excuse);

  Duration sec(String k) => Duration(milliseconds: (p(k) * 1000).round());
  Duration min(String k) => Duration(milliseconds: (p(k) * 60000).round());
  Iterable<KvEvent> of(String type, {String? zone}) => all.where((e) => e.type == type && (zone == null || e.zone == zone));
  Iterable<KvEvent> between(DateTime a, DateTime b) => all.where((e) => !e.at.isBefore(a) && !e.at.isAfter(b));
  Set<String> zones(String type) => {for (final e in of(type)) e.zone};
  KvEvent? last(String type, {String? zone, DateTime? before, bool Function(KvEvent e)? where}) {
    KvEvent? r;
    for (final e in of(type, zone: zone)) {
      if ((before == null || !e.at.isAfter(before)) && (where == null || where(e))) r = e;
    }
    return r;
  }

  /// Work on a device explains a fault only until its own end; without an end, for an hour.
  bool repair(String device, KvEvent fault) => of('maintenance').any((e) {
        if (e.device != device) return false;
        final until = DateTime.tryParse(e.s('until'));
        return until == null ? !e.at.isBefore(fault.at.subtract(const Duration(hours: 1))) : until.isAfter(now) || !e.at.isAfter(fault.at) && until.isAfter(fault.at) && now.difference(until) < const Duration(minutes: 5);
      });

  /// Facts from the tills are known to be missing (a numbered event never came, or the till link is down).
  bool get salesGap {
    final open = <String, bool>{};
    for (final e in all) {
      if (e.type == 'clock.state' && (e.device.startsWith('pos:') || e.device.startsWith('lab:'))) open[e.device] = e.s('state') == 'gap';
      if (e.type == 'source.state' && e.device == 'pos') open['pos'] = e.s('state') != 'good';
    }
    return open.values.any((v) => v);
  }

  KvFinding f(KvEvent e, String subject, KvVerdict v, String ar, String en, {List<KvEvent> more = const [], String missing = '', DateTime? at}) =>
      KvFinding(subject, v, ar, en, branch: branch, zone: e.zone, at: at ?? e.at, evidence: [e, ...more], missing: missing);

  /// The latest state of a place and since when it has been like that without a break.
  /// A gap or a weak source ends the certainty, not the state.
  (KvEvent first, KvEvent last, bool sure)? held(String type, String zone, bool Function(KvEvent) on, {Duration gap = const Duration(minutes: 3)}) {
    KvEvent? first, last;
    var sure = true;
    for (final e in of(type, zone: zone)) {
      if (e.health_ != KvHealth.good || !e.clockGood) {
        if (first != null) sure = false;
        continue;
      }
      if (on(e)) {
        if (first == null) sure = true;
        if (last != null && e.at.difference(last.at) > gap) sure = false;
        first ??= e;
        last = e;
      } else {
        first = last = null;
      }
    }
    if (first == null) return null;
    if (now.difference(last!.at) > gap) sure = false;
    // the same place was not visible for a while
    if (all.any((e) => (e.type == 'source.state' || e.type == 'view.state') && (e.zone == zone || e.device.isNotEmpty && e.device == first!.device) && e.s('state') != 'good' && !e.at.isBefore(first!.at))) sure = false;
    return (first, last, sure);
  }
}

const _r = KvVerdict.review, _a = KvVerdict.action, _u = KvVerdict.unknown;

Iterable<KvFinding> _bySubject(KvRuleView v, String type, Iterable<KvFinding> Function(String zone) f) sync* {
  for (final z in v.zones(type)) {
    yield* f(z);
  }
}

final List<KvRule> kvRules = [..._first, ...kvRulesMore];

final List<KvRule> _first = [
  KvRule('R01', 'فتح درج بلا حركة نقدية', 'Drawer opened with no cash movement', 'لم تظهر حركة نقدية قريبة من وقت فتح الدرج', 'No cash movement near the time the drawer opened',
      'راجع سجل الصندوق والعهدة لهذا الوقت', 'Look at the till and custody records for this time', KvNeeds.sales, [
    _p('window', 'البحث قبل الفتح وبعده', 'Search before and after', _sec, 45, 10, 300),
    _p('late', 'انتظار الحركات المتأخرة', 'Wait for late records', _sec, 60, 0, 900),
  ], {
    'maintenance': ('صيانة', 'Maintenance'),
    'cash.count': ('جرد الصندوق', 'Cash count'),
    'shift.handover': ('تسليم وردية', 'Shift handover'),
  }, '', (v) sync* {
    for (final o in v.all.where((e) => e.type == 'drawer.opened' || e.type == 'drawer.command')) {
      final sensor = o.type == 'drawer.opened';
      // the order to open and the drawer's own answer are one opening
      if (!sensor && v.of('drawer.opened', zone: o.zone).any((e) => e.at.difference(o.at).abs() <= const Duration(seconds: 5))) continue;
      if (v.now.difference(o.at) < v.sec('window') + v.sec('late')) continue;
      final near = v.between(o.at.subtract(v.sec('window')), o.at.add(v.sec('window'))).where((e) => e.zone == o.zone);
      if (near.any((e) => e.type.startsWith('cash.') && (e.type != 'cash.count' || v.excuse('cash.count')))) continue;
      if (near.any((e) => {'maintenance', 'shift.handover'}.contains(e.type) && v.excuse(e.type))) continue;
      final cmd = sensor ? v.last('drawer.command', zone: o.zone, before: o.at.add(const Duration(seconds: 5)), where: (e) => o.at.difference(e.at).abs() <= const Duration(seconds: 5)) : null;
      // the key is the opening itself, so a sensor report that follows a printer command raises the same case
      final key = '${o.zone}@${(cmd ?? o).id}';
      if (!o.clockGood || o.health_ != KvHealth.good) {
        yield v.f(o, key, _u, 'فتح درج بتوقيت غير موثوق', 'Drawer opened, but the time is not reliable', missing: 'clock');
      } else {
        yield v.f(o, key, sensor ? _r : _u, sensor ? 'فُتح الدرج دون حركة نقدية مرتبطة' : 'طُلب فتح الدرج، ولم يؤكد الحساس أنه فُتح',
            sensor ? 'The drawer opened with no related cash movement' : 'The drawer was told to open; no sensor confirmed it',
            more: [if (cmd != null) cmd], missing: sensor ? '' : 'sensor');
      }
    }
  }),
  KvRule('R02', 'الدرج بقي مفتوحاً', 'Drawer left open', 'حساس الدرج لم يبلّغ عن إغلاقه خلال المدة', 'The drawer sensor did not report closing in time', 'اطلب من المشرف التحقق من الدرج', 'Ask the supervisor to check the drawer', KvNeeds.sales, [
    _p('hold', 'المدة المسموحة', 'Allowed time', _sec, 60, 10, 900),
  ], {'shift.handover': ('تسليم وردية', 'Shift handover'), 'cash.count': ('جرد الصندوق', 'Cash count')}, 'check', (v) sync* {
    for (final z in v.zones('drawer.opened')) {
      final o = v.last('drawer.opened', zone: z)!;
      if (v.of('drawer.closed', zone: z).any((e) => !e.at.isBefore(o.at)) || v.now.difference(o.at) < v.sec('hold')) continue;
      if (v.between(o.at.subtract(const Duration(minutes: 2)), v.now).any((e) => e.zone == z && (e.type == 'shift.handover' || e.type == 'cash.count') && v.excuse(e.type))) continue;
      final lost = v.last('source.state', zone: z);
      if (lost != null && lost.s('state') != 'good' && !lost.at.isBefore(o.at)) {
        yield v.f(o, '$z@${o.id}', _u, 'انقطع حساس الدرج بعد فتحه', 'The drawer sensor was lost after it opened', more: [lost], missing: 'source');
      } else {
        yield v.f(o, '$z@${o.id}', _a, 'الدرج مفتوح منذ مدة', 'The drawer has been open for a while');
      }
    }
  }),
  KvRule('R03', 'مرتجع نقدي يحتاج مراجعة', 'Cash return to look at', 'لم يظهر أحد في منطقة تسلّم المرتجع وقت الصرف', 'Nobody was seen at the return point when the money was paid', 'راجع مستند المرتجع ووقت استلام البضاعة',
      'Look at the return document and when the goods came back', KvNeeds.both, [
    _p('before', 'قبل الصرف', 'Before paying', _min, 3, 1, 30),
    _p('after', 'بعد الصرف', 'After paying', _min, 1, 0, 30),
  ], {'received_before': ('استُلمت البضاعة سابقاً', 'Goods received earlier')}, '', (v) sync* {
    for (final r in v.of('cash.refund')) {
      if ({'online', 'delivery'}.contains(r.s('channel')) || r.b('received_before') && v.excuse('received_before')) continue;
      if (v.now.difference(r.at) < v.min('after') + const Duration(seconds: 30)) continue;
      final a = r.at.subtract(v.min('before')), b = r.at.add(v.min('after'));
      final seen = v.between(a, b).where((e) => e.type == 'zone.presence' && e.zone == r.zone).toList();
      if (seen.any((e) => e.b('present') && e.health_ == KvHealth.good)) continue;
      final clear = seen.where((e) => e.health_ == KvHealth.good && e.clockGood && e.s('view') != 'blocked').length;
      final blind = v.between(a, b).any((e) => (e.type == 'view.state' || e.type == 'source.state') && e.zone == r.zone && e.s('state') != 'good');
      if (clear < 2 || blind || clear < seen.length || !r.clockGood) {
        yield v.f(r, r.s('ref'), _u, 'مرتجع نقدي لم تتضح منطقته', 'A cash return whose area could not be seen', more: seen, missing: 'view');
      } else {
        yield v.f(r, r.s('ref'), _r, 'مرتجع نقدي دون ظهور أحد في منطقة التسلّم', 'A cash return with nobody seen at the return point', more: seen);
      }
    }
  }),
  KvRule('R04', 'حذف صنف بعد الإجمالي', 'Item removed after the total', 'حُذف سطر بعد إظهار الإجمالي وقبل إصدار الفاتورة', 'A line was removed after the total was shown and before the invoice', 'راجع مراحل السلة، والمبلغ ليس خسارة',
      'Look at the steps of the cart; the amount is not a loss', KvNeeds.sales, [
    _p('fix', 'مهلة التصحيح', 'Time to correct', _sec, 60, 10, 600),
  ], {'cart.fix': ('تصحيح: مسح مزدوج أو تغيير وحدة أو وزن', 'Correction: double scan, unit or weight')}, '', (v) sync* {
    for (final r in v.of('cart.remove')) {
      final c = r.s('cart');
      final total = v.last('cart.total', before: r.at, where: (e) => e.s('cart') == c);
      if (total == null || v.now.difference(r.at) < v.sec('fix')) continue;
      if (v.excuse('cart.fix') && v.of('cart.fix').any((e) => e.s('cart') == c && e.s('line') == r.s('line') && e.at.difference(r.at).abs() <= v.sec('fix'))) continue;
      yield v.f(r, '$c/${r.s('line')}', _r, 'حُذف صنف بعد ظهور الإجمالي', 'An item was removed after the total was shown', more: [total]);
    }
  }),
  KvRule('R05', 'حركة تعبئة لا تطابق السلة', 'Packing does not match the cart', 'عدد القطع التي مرّت إلى التعبئة أكبر من كمية السلة', 'More pieces moved to packing than the cart holds', 'اطلب عدّ القطع بلطف قبل الدفع أو راجع السلة',
      'Kindly count the pieces before payment or look at the cart', KvNeeds.both, [
    _p('slack', 'فرق مسموح', 'Allowed difference', ('قطعة', 'pieces'), 2, 0, 20),
  ], {'cart.returned': ('أصناف أعيدت إلى السلة', 'Items put back')}, '', (v) sync* {
    for (final m in v.of('pack.moves')) {
      final c = m.s('cart');
      final q = v.last('cart.quantity', where: (e) => e.s('cart') == c);
      if (q == null) {
        yield v.f(m, c, _u, 'لا توجد كمية للسلة للمقارنة', 'No cart quantity to compare with', missing: 'cart');
        continue;
      }
      // later reports of the same cart replace earlier ones
      if (v.last('pack.moves', where: (e) => e.s('cart') == c) != m) continue;
      final back = v.excuse('cart.returned') ? v.of('cart.returned').where((e) => e.s('cart') == c).fold<num>(0, (a, e) => a + e.n('quantity')) : 0;
      if (m.n('moves') - back <= q.n('quantity') + v.p('slack')) continue;
      if (m.health_ != KvHealth.good || m.n('match') > 0 && m.n('match') < .7) {
        yield v.f(m, c, _u, 'عدد الحركات غير واضح', 'The count of moves is not clear', more: [q], missing: 'view');
      } else {
        yield v.f(m, c, _r, 'قطع أكثر من كمية السلة', 'More pieces than the cart holds', more: [q]);
      }
    }
  }),
  KvRule('R06', 'تعديل سعر أو خصم غير معتاد', 'Unusual price change or discount', 'خصم فوق الحد دون عرض أو ولاء أو موافقة مسجلة', 'A discount above the limit with no promotion, loyalty or approval on record', 'راجع سبب الخصم وصلاحيته', 'Look at the reason and the authority for it',
      KvNeeds.sales, [
    _p('percent', 'حد الخصم', 'Discount limit', ('%', '%'), 15, 1, 100),
  ], {'promotion': ('عرض ساري', 'Running promotion'), 'loyalty': ('ولاء', 'Loyalty'), 'approved': ('موافقة مسجلة', 'Recorded approval')}, '', (v) sync* {
    for (final c in v.of('price.change')) {
      if (c.n('percent') <= v.p('percent') || ['promotion', 'loyalty', 'approved'].any((k) => c.b(k) && v.excuse(k))) continue;
      final unsure = !c.data.containsKey('approved');
      yield v.f(c, '${c.s('cart')}/${c.s('line')}', unsure ? _u : _r, unsure ? 'خصم كبير ولم يصل بيان الموافقة' : 'خصم فوق الحد دون سبب مسجل',
          unsure ? 'A large discount; the approval record did not arrive' : 'A discount above the limit with no recorded reason', missing: unsure ? 'approval' : '');
    }
  }),
  KvRule('R07', 'بيع شبكة وردّ نقدي', 'Card sale paid back in cash', 'الدفع الأصلي بالبطاقة والردّ نقداً', 'The sale was paid by card and returned in cash', 'راجع سياسة المرتجعات والدفع الأصلي', 'Look at the return policy and the first payment', KvNeeds.sales, [], {
    'policy': ('مسموح في سياسة المتجر', 'Allowed by the shop policy')
  }, '', (v) sync* {
    for (final r in v.of('refund.paid').where((e) => e.s('method') == 'cash')) {
      if (r.b('policy') && v.excuse('policy')) continue;
      final o = r.s('original');
      if (o == 'cash') continue;
      if (o == 'mixed' && r.n('amount') <= r.n('remaining')) continue; // the cash part of a mixed payment covers it
      if (o.isEmpty) {
        yield v.f(r, r.s('ref'), _u, 'ردّ نقدي دون مرجع للدفع الأصلي', 'A cash return with no reference to the first payment', missing: 'payment');
      } else {
        yield v.f(r, r.s('ref'), _r, 'دفع أصلي بالبطاقة وردّ نقدي', 'Paid by card, returned in cash');
      }
    }
  }),
  KvRule('R08', 'إلغاء سلة بعد طلب التحصيل', 'Cart cancelled after asking for payment', 'أُلغيت السلة بعد إرسال طلب الدفع إلى الجهاز', 'The cart was cancelled after the payment was requested', 'طابق نتيجة الدفع يدوياً، ولا يُعاد خصم أو ردّ آلياً',
      'Match the payment result by hand; nothing is charged or returned by itself', KvNeeds.sales, [
    _p('wait', 'انتظار نتيجة الدفع', 'Wait for the result', _min, 5, 1, 60),
  ], {}, '', (v) sync* {
    for (final c in v.of('cart.cancel')) {
      final k = c.s('cart');
      final q = v.last('pay.request', before: c.at, where: (e) => e.s('cart') == k);
      if (q == null) continue;
      final r = v.last('pay.result', where: (e) => e.s('cart') == k && !e.at.isBefore(q.at));
      if (r != null && r.s('status') == 'declined') continue;
      if (r != null && r.s('status') == 'approved') {
        yield v.f(c, k, _a, 'أُلغيت السلة والدفع مقبول: تحتاج تسوية', 'Cancelled although the payment was approved: needs settling', more: [q, r]);
      } else if (v.now.difference(c.at) >= v.min('wait')) {
        yield v.f(c, k, _u, 'نتيجة الدفع لم تصل بعد', 'The payment result has not arrived', more: [q], missing: 'payment');
      }
    }
  }),
  KvRule('R09', 'رف فارغ والرصيد متاح', 'Empty shelf, stock available', 'فراغ مستمر في مكان الصنف والمخزون فيه رصيد بعد الحجوزات', 'The place stays empty while stock is available after reservations', 'أرسل مهمة تعبئة واحدة وتحقق من عودة البضاعة',
      'Send one refill task and check that the goods are back', KvNeeds.objects, [
    _p('filled', 'يُعدّ فارغاً تحت', 'Counts as empty below', ('%', '%'), 60, 5, 95),
    _p('hold', 'مدة الفراغ', 'Empty for', _min, 10, 1, 240),
    _p('stock', 'أقل رصيد متاح', 'Least stock', ('قطعة', 'pieces'), 1, 1, 1000),
  ], {'shelf.rearranging': ('إعادة ترتيب', 'Rearranging')}, 'refill', (v) => _bySubject(v, 'shelf.state', (z) sync* {
        final h = v.held('shelf.state', z, (e) => e.n('filled') * 100 < v.p('filled'));
        if (h == null || h.$2.at.difference(h.$1.at) < v.min('hold') && v.now.difference(h.$1.at) < v.min('hold')) return;
        if (v.excuse('shelf.rearranging') && (v.last('shelf.rearranging', zone: z)?.at.isAfter(h.$1.at.subtract(const Duration(minutes: 30))) ?? false)) return;
        final st = v.last('stock.available', where: (e) => e.s('sku') == h.$2.s('sku'));
        if (!h.$3) {
          yield v.f(h.$1, z, _u, 'رف يبدو فارغاً والرؤية غير مكتملة', 'The shelf looks empty but the view was interrupted', missing: 'view');
        } else if (st == null || st.health_ != KvHealth.good || v.now.difference(st.at) > const Duration(hours: 4)) {
          yield v.f(h.$1, z, _u, 'رف فارغ ورصيده غير معروف', 'The shelf is empty and its stock is unknown', missing: 'stock');
        } else if (st.n('quantity') < v.p('stock')) {
          yield v.f(h.$1, z, _r, 'رف فارغ ولا رصيد: افحص التوريد', 'The shelf is empty and there is no stock: look at supply', more: [st], missing: 'supply');
        } else {
          yield v.f(h.$1, z, _a, 'رف فارغ والرصيد متاح', 'The shelf is empty and stock is available', more: [st]);
        }
      })),
  KvRule('R10', 'رف غير مرتب', 'Shelf out of order', 'واجهة الرف تختلف عن صورة العرض المعتمد من الزاوية نفسها', 'The front differs from the approved display seen from the same angle', 'اطلب من المسؤول إلقاء نظرة وترتيب الواجهة', 'Ask the person in charge to look and tidy up', KvNeeds.objects, [
    _p('match', 'أقل تطابق', 'Least match', ('%', '%'), 70, 20, 99),
    _p('hold', 'المدة', 'For', _min, 20, 1, 480),
  ], {'shelf.rearranging': ('إعادة ترتيب', 'Rearranging')}, 'tidy', (v) => _bySubject(v, 'shelf.state', (z) sync* {
        // an emptied shelf belongs to R09
        final h = v.held('shelf.state', z, (e) => e.data.containsKey('order_match') && e.n('filled') >= .6 && e.n('order_match') * 100 < v.p('match'));
        if (h == null || v.now.difference(h.$1.at) < v.min('hold')) return;
        final ref = v.last('shelf.reference', zone: z);
        if (v.excuse('shelf.rearranging') && (v.last('shelf.rearranging', zone: z)?.at.isAfter(h.$1.at.subtract(const Duration(minutes: 30))) ?? false)) return;
        if (!h.$3 || ref == null || !ref.b('reference_ok')) {
          yield v.f(h.$1, z, _u, 'اختلاف في الرف دون مرجع موثوق', 'The shelf differs but there is no reliable reference', missing: ref == null ? 'reference' : 'view');
        } else {
          yield v.f(h.$1, z, _r, 'واجهة الرف تختلف عن العرض المعتمد', 'The shelf front differs from the approved display');
        }
      })),
  KvRule('R11', 'ترتيب لم يتغير مع العرض', 'Display not changed for the promotion', 'بدأ العرض وترتيب الرف ليس على نسخته المعتمدة', 'The promotion started and the shelf is not on its approved version', 'امسح باركود الملصقات للتأكد من السعر والصنف',
      'Scan the labels to confirm price and item', KvNeeds.objects, [
    _p('grace', 'مهلة بعد بداية العرض', 'Time after the start', _min, 60, 5, 1440),
  ], {'label.checked': ('مُسحت الملصقات', 'Labels scanned')}, 'labels', (v) sync* {
    for (final p in v.of('promo.start')) {
      if (v.now.difference(p.at) < v.min('grace')) continue;
      if (v.excuse('label.checked') && v.of('label.checked', zone: p.zone).any((e) => !e.at.isBefore(p.at))) continue;
      final ref = v.last('shelf.reference', zone: p.zone);
      if (ref == null) {
        yield v.f(p, '${p.zone}@${p.s('version')}', _u, 'لا توجد نسخة عرض معتمدة للمقارنة', 'No approved display version to compare with', missing: 'reference');
      } else if (ref.s('version') != p.s('version')) {
        yield v.f(p, '${p.zone}@${p.s('version')}', _a, 'العرض بدأ والرف على النسخة السابقة', 'The promotion started, the shelf is on the old version', more: [ref]);
      }
    }
  }),
  KvRule('R12', 'طابور طويل', 'Long queue', 'عدد المنتظرين فوق الحد مدة متصلة', 'More people waiting than the limit, without a break', 'اقترح فتح صندوق إضافي حسب المتاحين', 'Suggest opening another till if staff are available', KvNeeds.people, [
    _p('people', 'عدد المنتظرين', 'People waiting', ('أشخاص', 'people'), 5, 2, 50),
    _p('hold', 'المدة', 'For', _min, 3, 1, 60),
  ], {}, 'open-till', (v) => _bySubject(v, 'queue.count', (z) sync* {
        final h = v.held('queue.count', z, (e) => e.n('count') >= v.p('people'));
        if (h == null || v.now.difference(h.$1.at) < v.min('hold')) return;
        final l = v.last('lanes.open');
        if (l != null && l.n('tills') > 0 && l.n('open') >= l.n('tills')) return; // every till is already open
        yield h.$3
            ? v.f(h.$1, z, _a, 'طابور طويل منذ مدة', 'A long queue for a while', more: [if (l != null) l])
            : v.f(h.$1, z, _u, 'طابور محتمل والرؤية متقطعة', 'Perhaps a queue; the view was interrupted', missing: 'view');
      })),
  KvRule('R13', 'منطقة خدمة بلا تغطية', 'Service point not covered', 'انتظار متصل دون من يخدم', 'Someone keeps waiting and nobody serves', 'أرسل من يغطي المنطقة', 'Send someone to cover the point', KvNeeds.people, [
    _p('hold', 'مدة الانتظار', 'Waiting for', _sec, 90, 15, 1800),
  ], {'lane.closed': ('الصندوق مغلق', 'Till closed'), 'break': ('استراحة', 'Break')}, 'cover', (v) => _bySubject(v, 'service.waiting', (z) sync* {
        final h = v.held('service.waiting', z, (e) => e.b('waiting'));
        if (h == null || v.now.difference(h.$1.at) < v.sec('hold')) return;
        final c = v.last('service.covered', zone: z), x = v.last('lane.closed', zone: z);
        if (c != null && c.b('covered')) return;
        if (x != null && (v.excuse('lane.closed') && !x.b('break') || v.excuse('break') && x.b('break'))) return;
        yield !h.$3 || c == null
            ? v.f(h.$1, z, _u, 'انتظار والتغطية غير معروفة', 'Waiting; the cover is unknown', missing: 'view')
            : v.f(h.$1, z, _a, 'انتظار دون تغطية', 'Waiting without cover', more: [c]);
      })),
  KvRule('R14', 'ممر محجوب', 'Aisle blocked', 'عائق ثابت في الممر مدة متصلة', 'Something stays in the aisle', 'أرسل من يتحقق من الممر ويخليه', 'Send someone to check and clear the aisle', KvNeeds.objects, [
    _p('hold', 'المدة', 'For', _min, 3, 1, 120),
  ], {}, 'clear', (v) => _bySubject(v, 'aisle.state', (z) sync* {
        final h = v.held('aisle.state', z, (e) => e.b('blocked'));
        if (h == null || v.now.difference(h.$1.at) < v.min('hold')) return;
        yield h.$3 ? v.f(h.$1, z, _a, 'عائق ثابت في الممر', 'Something stays in the aisle') : v.f(h.$1, z, _u, 'عائق محتمل والرؤية متقطعة', 'Perhaps blocked; the view was interrupted', missing: 'view');
      })),
  KvRule('R15', 'احتمال استخدام هاتف', 'Perhaps a phone in the work area', 'رؤية جهاز لا تعني استخدامه، والتمييز بين الهاتف وجهاز الجرد صعب', 'Seeing a device does not mean using it, and a stock scanner looks the same', 'تذكير عام للفريق عند الحاجة، دون تسمية أحد',
      'A general reminder to the team if needed, naming nobody', KvNeeds.people, [
    _p('hold', 'المدة', 'For', _min, 5, 2, 60),
  ], {'working_device': ('جهاز عمل: جرد أو دفع', 'Work device'), 'break': ('استراحة', 'Break')}, '', (v) => _bySubject(v, 'phone.seen', (z) sync* {
        final h = v.held('phone.seen', z, (e) => e.b('visible'));
        if (h == null || v.now.difference(h.$1.at) < v.min('hold')) return;
        if (h.$2.b('working_device') || h.$2.b('break')) return;
        // never a violation: without a clear answer from the device there is nothing to say
        yield v.f(h.$1, z, h.$3 && h.$2.data['working_device'] == false ? _r : _u, 'جهاز ظاهر في منطقة العمل', 'A device is visible in the work area', missing: h.$2.data['working_device'] == false ? '' : 'kind');
      }), personal: true),
  KvRule('R16', 'التحقق من عنصر الزي', 'Work item check', 'عنصر عمل محدد غير ظاهر في منطقة محددة', 'A named work item is not visible in a named area', 'ذكّر الفريق بمتطلبات المنطقة', 'Remind the team of what the area needs', KvNeeds.people, [
    _p('hold', 'المدة', 'For', _min, 5, 1, 60),
  ], {}, '', (v) => _bySubject(v, 'attire.state', (z) sync* {
        final h = v.held('attire.state', z, (e) => e.data['wearing'] == false);
        if (h == null || v.now.difference(h.$1.at) < v.min('hold')) return;
        if (!h.$2.b('visible') || !h.$3) return; // hidden behind something: no opinion at all
        yield v.f(h.$1, z, _r, 'عنصر العمل المطلوب غير ظاهر', 'The required work item is not visible');
      }), personal: true),
  KvRule('R17', 'طلب مطبخ جاهز تأخر تسليمه', 'Ready order not handed over', 'الطلب جاهز ولم يُسلَّم خلال المدة', 'The order is ready and was not handed over in time', 'ذكّر بالتسليم أو تابع المندوب', 'Remind to hand over or follow the courier', KvNeeds.sales, [
    _p('hold', 'المدة بعد الجاهزية', 'After ready', _min, 10, 1, 120),
  ], {'courier': ('المندوب لم يصل', 'Courier not here yet')}, 'handover', (v) sync* {
    for (final r in v.of('order.ready')) {
      final k = r.s('order');
      if (v.of('order.delivered').any((e) => e.s('order') == k) || v.of('order.cancelled').any((e) => e.s('order') == k)) continue;
      final s = v.last('order.scheduled', where: (e) => e.s('order') == k);
      final due = DateTime.tryParse(s?.s('until') ?? '')?.toUtc();
      final from = due != null && due.isAfter(r.at) ? due : r.at;
      if (v.now.difference(from) < v.min('hold')) continue;
      if (r.data['courier'] == false && v.excuse('courier')) {
        yield v.f(r, k, _u, 'طلب جاهز ينتظر المندوب', 'Ready, waiting for the courier', missing: 'courier');
      } else {
        yield v.f(r, k, _a, 'طلب جاهز لم يُسلَّم', 'Ready but not handed over');
      }
    }
  }),
  KvRule('R18', 'إلغاء وجبة بعد تجهيزها', 'Meal cancelled after it was made', 'أُلغي الطلب بعد جاهزيته دون بيان', 'The order was cancelled after it was ready, with no note', 'أضف سبب الإلغاء أو سجّل الهدر', 'Add the reason or record the waste', KvNeeds.sales, [
    _p('wait', 'انتظار البيان', 'Wait for a note', _min, 10, 0, 240),
  ], {'order.explained': ('إعادة تحضير أو نقل طاولة أو ضيافة أو هدر مسجل', 'Remade, moved, on the house or recorded waste')}, '', (v) sync* {
    for (final c in v.of('order.cancelled')) {
      final k = c.s('order');
      final r = v.last('order.ready', before: c.at, where: (e) => e.s('order') == k);
      if (r == null && c.data['made'] != true) {
        if (!c.data.containsKey('made')) yield v.f(c, k, _u, 'إلغاء دون معرفة هل جُهزت الوجبة', 'Cancelled; it is unknown whether it was made', missing: 'kitchen');
        continue;
      }
      if (v.now.difference(c.at) < v.min('wait') || v.excuse('order.explained') && v.of('order.explained').any((e) => e.s('order') == k)) continue;
      yield v.f(c, k, _r, 'أُلغيت وجبة بعد تجهيزها دون بيان', 'A made meal was cancelled with no note', more: [if (r != null) r]);
    }
  }),
  KvRule('R19', 'بضاعة بقيت في الاستلام', 'Goods left at receiving', 'وصلت البضاعة ولم تُخزَّن خلال المدة', 'The goods arrived and were not stored in time', 'أرسل مهمة تحقق عبر تطبيق المخزون', 'Send a check task through the stock app', KvNeeds.sales, [
    _p('hold', 'المدة', 'For', _min, 120, 10, 2880),
  ], {'inspected': ('قيد الفحص', 'Under inspection')}, 'check', (v) sync* {
    for (final a in v.of('goods.arrived')) {
      final k = a.s('ref');
      if (v.last('goods.arrived', where: (e) => e.s('ref') == k) != a || v.now.difference(a.at) < v.min('hold')) continue;
      final st = v.of('goods.stored').where((e) => e.s('ref') == k).toList();
      if (st.any((e) => !e.b('partial'))) continue;
      if (a.data['inspected'] == false && v.excuse('inspected')) {
        yield v.f(a, k, _u, 'بضاعة تنتظر الفحص', 'Goods waiting for inspection', missing: 'inspection');
      } else {
        yield v.f(a, k, _a, st.isEmpty ? 'بضاعة لم تُخزَّن بعد' : 'خُزّن جزء من البضاعة فقط', st.isEmpty ? 'Goods not stored yet' : 'Only part of the goods was stored', more: st);
      }
    }
  }),
  KvRule('R20', 'حركة في منطقة مقيدة خارج الوقت', 'Movement in a closed area after hours', 'رُصدت حركة خارج ساعات التشغيل', 'Movement outside working hours', 'أبلغ المشرف ليتحقق', 'Tell the supervisor to check', KvNeeds.people, [
    _p('open', 'يبدأ العمل', 'Opens at', ('الساعة', 'o’clock'), 7, 0, 23),
    _p('close', 'ينتهي العمل', 'Closes at', ('الساعة', 'o’clock'), 23, 1, 24),
  ], {'schedule.exception': ('توريد أو تنظيف أو صيانة معتمدة', 'Approved delivery, cleaning or maintenance')}, 'check', (v) sync* {
    for (final z in v.zones('motion')) {
      KvEvent? first;
      for (final m in v.of('motion', zone: z)) {
        final h = m.at.toLocal().hour;
        if (h >= v.p('open') && h < v.p('close')) continue;
        if (v.excuse('schedule.exception') &&
            v.of('schedule.exception').any((e) => (e.zone == z || e.zone.isEmpty) && !e.at.isAfter(m.at) && (DateTime.tryParse(e.s('until'))?.isAfter(m.at) ?? false))) continue;
        // movement within half an hour is one visit
        if (first != null && m.at.difference(first.at) < const Duration(minutes: 30)) continue;
        first = m;
        yield m.health_ == KvHealth.good && m.clockGood
            ? v.f(m, '$z@${m.id}', _a, 'حركة خارج ساعات التشغيل', 'Movement outside working hours')
            : v.f(m, '$z@${m.id}', _u, 'حركة محتملة وإشارة الجهاز ضعيفة', 'Perhaps movement; the signal of the device is weak', missing: 'view');
      }
    }
  }),
  KvRule('R21', 'كاميرا منقطعة أو بث متجمد', 'Camera lost or picture stuck', 'توقفت الصور أو تكررت الصورة نفسها', 'Pictures stopped or the same picture repeats', 'افحص الكهرباء والشبكة عند الكاميرا', 'Check power and network at the camera', KvNeeds.health, [
    _p('hold', 'المدة', 'For', _sec, 30, 5, 900),
  ], {'maintenance': ('صيانة', 'Maintenance')}, 'camera', (v) sync* {
    for (final d in {for (final e in v.of('source.state')) e.device}) {
      KvEvent? first, last;
      for (final e in v.of('source.state').where((e) => e.device == d)) {
        if (e.s('state') == 'good') {
          first = null;
        } else {
          first ??= e;
        }
        last = e;
      }
      if (first == null || v.now.difference(first.at) < v.sec('hold')) continue;
      if (v.excuse('maintenance') && v.repair(d, first)) continue;
      final s = last!.s('state');
      if (s == 'still') {
        yield v.f(first, d, _u, 'المشهد ساكن ولا دليل على توقف البث', 'The scene is still; nothing shows that the stream stopped', missing: 'movement');
      } else {
        yield v.f(first, d, _a, s == 'frozen' ? 'الصورة متجمدة' : 'الكاميرا منقطعة', s == 'frozen' ? 'The picture is stuck' : 'The camera is lost');
      }
    }
  }),
  KvRule('R22', 'عدسة محجوبة أو زاوية متغيرة', 'Lens covered or camera turned', 'المشهد يختلف عن مرجع الزاوية المحفوظ', 'The view differs from the saved reference', 'نظّف العدسة أو أعد المعايرة', 'Clean the lens or calibrate again', KvNeeds.health, [
    _p('hold', 'المدة', 'For', _sec, 20, 5, 900),
  ], {'maintenance': ('صيانة', 'Maintenance')}, 'camera', (v) sync* {
    for (final d in {for (final e in v.of('view.state')) e.device}) {
      KvEvent? first, last;
      for (final e in v.of('view.state').where((e) => e.device == d)) {
        if (e.s('state') == 'good') {
          first = null;
        } else {
          first ??= e;
        }
        last = e;
      }
      if (first == null || v.now.difference(first.at) < v.sec('hold')) continue;
      if (v.excuse('maintenance') && v.repair(d, first)) continue;
      switch (last!.s('state')) {
        case 'covered':
          yield v.f(first, d, _a, 'العدسة محجوبة', 'The lens is covered');
        case 'moved':
          yield v.f(first, d, _a, 'تغيرت زاوية الكاميرا: أعد المعايرة', 'The camera was turned: calibrate again');
        case 'dark':
          yield v.f(first, d, _u, 'الإضاءة ضعيفة', 'Too dark to see', missing: 'light');
        default:
          yield v.f(first, d, _u, 'المشهد مختلف والسبب غير واضح', 'The view changed; the cause is not clear', missing: 'view');
      }
    }
  }),
  KvRule('R23', 'بث يعمل وأرشيف غير متاح', 'Live works, archive not available', 'لا يمكن قراءة الأرشيف من الجهاز', 'The archive cannot be read from the device', 'افتح التشخيص المحلي وافحص صلاحية القراءة والقرص', 'Open the local diagnosis: reading right and disk', KvNeeds.health, [
    _p('hold', 'المدة', 'For', _min, 10, 1, 240),
  ], {}, 'camera', (v) sync* {
    for (final d in {for (final e in v.of('archive.state')) e.device}) {
      final e = v.last('archive.state', where: (e) => e.device == d)!;
      if ({'good', 'unsupported'}.contains(e.s('state')) || v.now.difference(e.at) < v.min('hold')) continue;
      // only the recorder itself may say that recording stopped
      yield e.s('state') == 'stopped' && e.b('confirmed')
          ? v.f(e, d, _a, 'أكد الجهاز توقف التسجيل', 'The device confirmed that recording stopped')
          : v.f(e, d, _u, 'تعذرت قراءة الأرشيف، ولا يعني ذلك توقف التسجيل', 'The archive could not be read; recording may still be running', missing: e.s('state') == 'denied' ? 'permission' : 'archive');
    }
  }),
  KvRule('R24', 'اختلاف التوقيت أو أحداث ناقصة', 'Clock differs or events missing', 'ساعة الجهاز بعيدة عن الوقت الصحيح أو فُقدت أحداث منه', 'The device clock is off, or events from it are missing', 'اضبط ساعة الجهاز ثم أعد التقييم', 'Set the clock of the device, then evaluate again',
      KvNeeds.health, [
    _p('skew', 'فرق مسموح', 'Allowed difference', _sec, 2, 1, 60),
  ], {}, 'camera', (v) sync* {
    for (final d in {for (final e in v.of('clock.state')) e.device}) {
      final e = v.last('clock.state', where: (e) => e.device == d)!;
      if (e.s('state') == 'gap') {
        yield v.f(e, d, _u, 'أحداث مفقودة من الجهاز', 'Events are missing from the device', missing: 'events');
      } else if (!e.data.containsKey('skew_ms')) {
        yield v.f(e, d, _u, 'لم تُقَس ساعة الجهاز', 'The device clock was not measured', missing: 'clock');
      } else if (e.n('skew_ms').abs() > v.p('skew') * 1000) {
        yield v.f(e, d, _a, 'ساعة الجهاز غير صحيحة', 'The device clock is wrong');
      }
    }
  }),
];

final Map<String, KvRule> kvRuleOf = {for (final r in kvRules) r.code: r};
