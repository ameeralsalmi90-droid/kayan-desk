// KAYAN VISION: rules R25 to R48. Same promise as the first 24: a pure question about known events, no verdict about a person.
import 'kv_events.dart';
import 'kv_rules.dart';
import 'kv_scale.dart';

const _r = KvVerdict.review, _a = KvVerdict.action, _u = KvVerdict.unknown;
const _sec = kvSecUnit, _min = kvMinUnit;
const _p = kvP;
const _pieces = ('قطعة', 'pieces'), _pc = ('%', '%');

Iterable<KvEvent> _sales(KvRuleView v, String cart) => v.of('sale.done').where((e) => e.s('cart') == cart && !_reversed(v, e.s('sale')));
bool _reversed(KvRuleView v, String sale) => v.of('sale.reversed').any((e) => e.s('sale') == sale);
bool _seen(KvEvent e) => e.health_ == KvHealth.good && e.clockGood && e.s('view') != 'blocked';

/// The state of one device's yes/no signal: when the present state began, and its last word.
(KvEvent, KvEvent)? _on(KvRuleView v, String type, String device, bool Function(KvEvent) on) {
  KvEvent? a, b;
  for (final e in v.of(type).where((e) => e.device == device)) {
    if (on(e)) {
      a ??= e;
      b = e;
    } else {
      a = null;
    }
  }
  return a == null ? null : (a, b!);
}

Set<String> _devices(KvRuleView v, String type) => {for (final e in v.of(type)) e.device};
KvEvent? _dev(KvRuleView v, String type, String d) => v.last(type, where: (e) => e.device == d);

/// A cold room with its own policy: when it left the allowed range, whether it is back for long enough, and whether we still hear it.
enum KvCold { good, out, returning, stale, noPolicy }

(KvCold, KvEvent, KvEvent?) kvCold(KvRuleView v, String d) {
  final last = _dev(v, 'sensor.reading', d)!, pol = _dev(v, 'sensor.policy', d);
  if (pol == null) return (KvCold.noPolicy, last, null);
  KvEvent? out, back;
  final hold = Duration(minutes: pol.n('hold_min').round()), settle = Duration(minutes: pol.n('settle_min').round());
  var raised = false;
  KvEvent? before;
  final stale = Duration(minutes: pol.n('stale_min').round());
  for (final e in v.of('sensor.reading').where((e) => e.device == d && e.health_ == KvHealth.good)) {
    final x = e.n('value');
    // silence in the middle proves nothing: a return to normal has to be seen without a break
    if (before != null && e.at.difference(before.at) > stale) back = null;
    before = e;
    if (x < pol.n('low') || x > pol.n('high')) {
      out ??= e;
      back = null;
    } else if (out != null && !raised) {
      out = null; // it never stayed long enough
    } else if (out != null && x >= pol.n('clear_low') && x <= pol.n('clear_high')) {
      back ??= e;
      if (e.at.difference(back.at) >= settle) {
        out = back = null;
        raised = false;
      }
    } else if (out != null) {
      back = null; // between the two limits: neither out nor back
    }
    if (out != null && e.at.difference(out.at) >= hold) raised = true;
  }
  if (out != null && v.now.difference(out.at) >= hold && v.now.difference(last.at) <= stale) raised = true;
  if (v.now.difference(last.at) > stale) return (KvCold.stale, last, raised ? out : null);
  return raised ? (back != null ? KvCold.returning : KvCold.out, last, out) : (KvCold.good, last, null);
}

final List<KvRule> kvRulesMore = [
  KvRule('R25', 'سلعة محتملة أسفل العربة', 'Perhaps goods under the trolley', 'ظهر شيء أسفل العربة ولم يؤكده الصندوق', 'Something is on the lower rack and the till did not confirm it', 'اطلب من الكاشير النظر أسفل العربة بلطف', 'Ask the cashier to kindly look at the lower rack',
      KvNeeds.both, [
    _p('wait', 'انتظار تأكيد الصندوق', 'Wait for the till', _sec, 60, 10, 600),
  ], {'paid_before': ('مشتريات سابقة', 'Bought before'), 'paid_elsewhere': ('دُفعت في صندوق آخر', 'Paid at another till')}, '', (v) sync* {
    for (final b in v.of('cart.bottom')) {
      final k = b.s('cart');
      if (b.b('empty') || v.last('cart.bottom', where: (e) => e.s('cart') == k) != b) continue;
      if (['paid_before', 'paid_elsewhere'].any((x) => b.b(x) && v.excuse(x)) || v.of('cart.bottom_ok').any((e) => e.s('cart') == k)) continue;
      if (v.now.difference(b.at) < v.sec('wait')) continue;
      yield !_seen(b)
          ? v.f(b, k, _u, 'أسفل العربة غير ظاهر', 'The lower rack cannot be seen', missing: 'view')
          : v.salesGap
              ? v.f(b, k, _u, 'أحداث الصناديق غير مكتملة', 'The till events are incomplete', missing: 'events')
              : v.f(b, k, _r, 'سلعة محتملة أسفل العربة دون تأكيد', 'Perhaps goods on the lower rack, not confirmed');
    }
  }),
  KvRule('R26', 'عبور منطقة الدفع دون بيع مطابق', 'Passed the tills with no matching sale', 'غياب المطابقة سبب للمراجعة، وليس دليلاً', 'A missing match is a reason to look, not a proof', 'راجع أحداث الصناديق لهذا الوقت', 'Look at the till events of this time', KvNeeds.both, [
    _p('before', 'البحث قبل العبور', 'Search before', _min, 5, 1, 30),
    _p('after', 'انتظار الفواتير المتأخرة', 'Wait for late invoices', _min, 3, 0, 60),
  ], {'delivery.service': ('خدمة توصيل', 'Delivery service'), 'cart.moved': ('تحويل لصندوق آخر', 'Moved to another till')}, '', (v) sync* {
    for (final c in v.of('pay.crossed')) {
      if (c.s('direction') != 'out' || c.b('empty') || v.now.difference(c.at) < v.min('after')) continue;
      final near = v.between(c.at.subtract(v.min('before')), c.at.add(v.min('after'))).toList();
      if (near.any((e) => e.type == 'sale.done' && (e.zone == c.zone || c.s('cart').isNotEmpty && e.s('cart') == c.s('cart')))) continue;
      if (['delivery.service', 'cart.moved'].any((t) => v.excuse(t) && near.any((e) => e.type == t && (e.zone == c.zone || e.s('cart') == c.s('cart'))))) continue;
      yield !_seen(c) || v.salesGap
          ? v.f(c, c.id, _u, 'عبور دون بيع مطابق والبيانات ناقصة', 'Passed with no matching sale; the data is incomplete', missing: _seen(c) ? 'events' : 'view')
          : v.f(c, c.id, _r, 'عبور دون بيع مطابق', 'Passed with no matching sale');
    }
  }),
  KvRule('R27', 'اختلاف محتمل بين الصنف والسلعة', 'Item may differ from the goods', 'المقارنة بالباركود والوحدة والوزن، واللون وحده لا يكفي', 'Compared by barcode, unit and weight; colour alone is never enough', 'تحقق يدوياً من الصنف والسعر', 'Check item and price by hand', KvNeeds.both, [
    _p('match', 'أقل تطابق', 'Least match', _pc, 60, 10, 95),
  ], {'substitute': ('بديل معتمد', 'Approved substitute'), 'promotion': ('عرض', 'Promotion')}, '', (v) sync* {
    for (final c in v.of('item.compare')) {
      if (c.n('match') * 100 >= v.p('match') || ['substitute', 'promotion'].any((k) => c.b(k) && v.excuse(k))) continue;
      final hard = c.data['weight_ok'] == false || c.data['unit_ok'] == false;
      yield v.f(c, '${c.s('cart')}/${c.s('line')}', hard && _seen(c) ? _r : _u, hard ? 'الصنف المسجل يختلف في الوزن أو الوحدة' : 'شكل مختلف ولا دليل من الوزن أو الوحدة',
          hard ? 'The recorded item differs in weight or unit' : 'Looks different; weight and unit say nothing', missing: hard && _seen(c) ? '' : 'weight');
    }
  }),
  KvRule('R28', 'حمولة كبيرة مقابل فاتورة محدودة', 'Large load, small invoice', 'عدد القطع الظاهرة أكبر من كمية كل فواتير السلة', 'More visible pieces than all invoices of the cart hold', 'راجع الفواتير المقسمة والعبوات قبل أي سؤال', 'Look at split invoices and packs before asking', KvNeeds.both, [
    _p('slack', 'فرق مسموح', 'Allowed difference', _pieces, 8, 0, 100),
    _p('wait', 'انتظار الفواتير', 'Wait for invoices', _min, 3, 0, 60),
  ], {'packs': ('عبوات مجمّعة', 'Multi-packs'), 'free': ('أصناف مجانية', 'Free items')}, '', (v) sync* {
    for (final l in v.of('load.estimate')) {
      final k = l.s('cart');
      if (v.last('load.estimate', where: (e) => e.s('cart') == k) != l || v.now.difference(l.at) < v.min('wait')) continue;
      final s = _sales(v, k).toList();
      num have = 0;
      for (final e in s) {
        have += e.n('quantity') + (v.excuse('packs') ? e.n('packs') : 0) + (v.excuse('free') ? e.n('free') : 0);
      }
      if (l.n('count') <= have + v.p('slack')) continue;
      final unsure = s.isEmpty || v.salesGap || !_seen(l);
      yield v.f(l, k, unsure ? _u : _r, unsure ? 'حمولة أكبر من المسجل والبيانات ناقصة' : 'حمولة أكبر من كميات الفواتير', unsure ? 'Larger than recorded; the data is incomplete' : 'Larger than the invoiced quantities',
          more: s, missing: unsure ? (_seen(l) ? 'events' : 'view') : '');
    }
  }),
  KvRule('R29', 'وحدات إضافية بعد إقفال البيع', 'Extra pieces after the sale closed', 'انتقلت قطع بعد الفاتورة دون فاتورة لاحقة', 'Pieces moved after the invoice and no later invoice came', 'اسأل عن إضافة مجانية أو فاتورة لاحقة', 'Ask about a free item or a later invoice', KvNeeds.both, [
    _p('wait', 'انتظار فاتورة لاحقة', 'Wait for a later invoice', _min, 3, 1, 60),
  ], {'free': ('إضافة مجانية', 'Free item'), 'service': ('استلام طلب', 'Order pickup')}, '', (v) sync* {
    for (final h in v.of('handed.after')) {
      final k = h.s('cart');
      final s = v.last('sale.done', before: h.at, where: (e) => e.s('cart') == k);
      if (s == null || v.now.difference(h.at) < v.min('wait')) continue;
      final free = v.excuse('free') ? s.n('free') + s.n('packs') : 0;
      if (h.n('moves') <= free || h.b('service') && v.excuse('service') || v.of('sale.done').any((e) => e.at.isAfter(s.at) && e.s('cart') == k)) continue;
      yield !_seen(h) || v.salesGap
          ? v.f(h, k, _u, 'حركة بعد البيع والبيانات ناقصة', 'Movement after the sale; the data is incomplete', more: [s], missing: _seen(h) ? 'events' : 'view')
          : v.f(h, k, _r, 'قطع إضافية بعد إقفال البيع', 'Extra pieces after the sale closed', more: [s]);
    }
  }),
  KvRule('R30', 'نشاط تجاري خارج الوردية', 'Till activity outside the shift', 'بيع أو درج والصندوق خارج وردية مسجلة', 'A sale or drawer while no shift is recorded at the till', 'راجع جدول التشغيل وتمديد الدوام', 'Look at the schedule and extensions', KvNeeds.sales, [
    _p('grace', 'سماح قبل وبعد', 'Allowance', _min, 10, 0, 120),
  ], {'shift.extended': ('تمديد معتمد', 'Approved extension'), 'settlement': ('تسوية ليلية', 'Night settlement'), 'offline': ('عمل دون اتصال', 'Worked offline')}, '', (v) sync* {
    for (final e in v.all.where((e) => (e.type == 'sale.done' || e.type == 'drawer.opened') && e.zone.isNotEmpty)) {
      final marks = v.all.where((x) => x.zone == e.zone && (x.type == 'shift.open' || x.type == 'shift.close')).toList();
      if (marks.isEmpty) {
        // one word for the till, not one for every sale
        if (v.all.where((x) => x.type == e.type && x.zone == e.zone).first == e) yield v.f(e, '${e.zone}:none', _u, 'لا توجد بيانات وردية لهذا الصندوق', 'No shift records for this till', missing: 'shift');
        continue;
      }
      final g = v.min('grace');
      final prev = marks.where((x) => !x.at.isAfter(e.at.add(g))).lastOrNull;
      if (prev != null && (prev.type == 'shift.open' || e.at.difference(prev.at) <= g)) continue;
      if (e.b('offline') && v.excuse('offline')) continue;
      if (['shift.extended', 'settlement'].any((t) => v.excuse(t) && v.of(t, zone: e.zone).any((x) => !x.at.isAfter(e.at) && (DateTime.tryParse(x.s('until'))?.isAfter(e.at) ?? false)))) continue;
      yield v.f(e, '${e.zone}@${e.id}', e.clockGood ? _r : _u, 'نشاط على الصندوق خارج الوردية', 'Till activity outside the shift', more: [if (prev != null) prev], missing: e.clockGood ? '' : 'clock');
    }
  }),
  KvRule('R31', 'تكرار ملصق وزن فريد', 'Same unique weight label sold twice', 'معرّف ملصق فريد ظهر في بيعين نهائيين', 'One unique label number is in two final sales', 'راجع الفاتورتين والملصق', 'Look at both invoices and the label', KvNeeds.sales, [
    _p('wait', 'انتظار المزامنة', 'Wait for syncing', _min, 10, 0, 240),
  ], {'label.reprinted': ('إعادة طباعة معتمدة', 'Approved reprint')}, '', (v) sync* {
    for (final i in v.of('label.issued').where((e) => e.b('unique'))) {
      final k = i.s('label');
      final byInvoice = {
        for (final l in v.of('sale.line').where((e) => e.s('label') == k && !_reversed(v, e.s('sale')) && v.of('sale.done').any((d) => d.s('sale') == e.s('sale')))) l.s('sale'): l
      };
      if (byInvoice.length < 2) continue;
      final l = byInvoice.values.toList();
      if (v.excuse('label.reprinted') && v.of('label.reprinted').any((e) => e.s('label') == k && e.b('approved'))) continue;
      if (v.salesGap || v.now.difference(l.last.received) < v.min('wait')) {
        if (v.salesGap) yield v.f(i, k, _u, 'ملصق في بيعين والمزامنة لم تكتمل', 'A label in two sales; syncing is not complete', more: l, missing: 'events');
      } else {
        yield v.f(i, k, _r, 'الملصق نفسه في فاتورتين', 'The same label is in two invoices', more: l);
      }
    }
  }),
  KvRule('R32', 'ملصق صدر ولم يرتبط ببيع', 'Label printed, never sold', 'انتهت مهلة الربط ولم يظهر الملصق في بيع', 'The time is over and the label is in no sale', 'تحقق في القسم: معاد أو تالف أو على الرف', 'Check in the department: returned, wasted or on the shelf', KvNeeds.sales, [
    _p('wait', 'مهلة الربط', 'Time to be sold', _min, 240, 10, 2880),
  ], {'label.cancelled': ('ملصق ملغى', 'Cancelled'), 'label.reweighed': ('أعيد وزنه', 'Weighed again'), 'label.wasted': ('هدر مسجل', 'Recorded waste'), 'label.returned': ('أعيد للقسم', 'Returned')}, 'check', (v) sync* {
    for (final i in v.of('label.issued').where((e) => e.b('unique'))) {
      final k = i.s('label');
      if (v.now.difference(i.at) < v.min('wait') || v.of('sale.line').any((e) => e.s('label') == k)) continue;
      if (v.all.any((e) => {'label.cancelled', 'label.reweighed', 'label.wasted', 'label.returned'}.contains(e.type) && e.s('label') == k && v.excuse(e.type))) continue;
      yield v.salesGap
          ? v.f(i, k, _u, 'ملصق بلا بيع وأحداث الصناديق ناقصة', 'A label with no sale; till events are missing', missing: 'events')
          : v.f(i, k, _r, 'ملصق صدر ولم يُبع خلال المهلة', 'A label was printed and not sold in time');
    }
  }),
  KvRule('R33', 'اختلاف الوزن أو القيمة', 'Weight or value differs', 'قيمة البيع لا تطابق الوزن والسعر والتقريب المعتمد', 'The sold value does not fit weight, price and the agreed rounding', 'راجع سبب الفرق الموضّح ثم صحّح المصدر', 'Look at the stated cause, then correct the source', KvNeeds.sales, [
    _p('slack', 'فرق مسموح', 'Allowed difference', ('هللة', 'halalas'), 1, 0, 100),
  ], {'discount': ('خصم مسجل', 'Recorded discount')}, '', (v) sync* {
    for (final l in v.of('sale.line').where((e) => e.s('label').isNotEmpty)) {
      final i = v.last('label.issued', where: (e) => e.s('label') == l.s('label'));
      if (i == null || !l.data.containsKey('total_minor')) continue;
      final key = '${l.s('sale')}/${l.s('label')}';
      final per = kvGrams[i.s('unit').isEmpty ? 'g' : i.s('unit')], per2 = kvGrams[l.s('unit').isEmpty ? 'g' : l.s('unit')];
      if (!i.data.containsKey('price_minor') || !i.data.containsKey('gross_g') || per == null || per2 == null) {
        yield v.f(l, key, _u, 'بيانات الوزن أو السعر ناقصة', 'Weight or price data is missing', more: [i], missing: 'price');
        continue;
      }
      final gross = (i.n('gross_g') * per).round(), tare = (i.n('tare_g') * per).round();
      final net = l.data.containsKey('net_g') ? (l.n('net_g') * per2).round() : gross - tare;
      final want = kvLabelTotal(
          gross: gross,
          tare: tare,
          perKg: i.n('price_minor').round(),
          discount: v.excuse('discount') ? l.n('discount_minor').round() : 0,
          taxIncluded: i.data['tax_included'] != false,
          round: KvRound.values.where((r) => r.name == i.s('rounding')).firstOrNull ?? KvRound.halfUp);
      final weight = net != gross - tare, off = l.n('total_minor').round() - want;
      if (!weight && off.abs() <= v.p('slack')) continue;
      yield v.f(l, key, _r, weight ? 'الوزن الصافي في البيع يختلف عن الملصق' : 'القيمة تختلف عن الملصق بمقدار ${off.abs()} هللة',
          weight ? 'The net weight sold differs from the label' : 'The value differs from the label by ${off.abs()} halalas', more: [i]);
    }
  }),
  KvRule('R34', 'تبريد أو رطوبة خارج النطاق', 'Cooling or humidity out of range', 'القراءة خارج نطاق هذه المعدة المعتمد مدة كافية', 'The reading stayed outside the approved range of this unit', 'افحص المعدة ميدانياً، ثم وثّق استقرار القراءة', 'Check the unit on site, then record that it is stable', KvNeeds.sensors, [], {
    'sensor.defrost': ('إزالة الجليد', 'Defrosting'),
    'maintenance': ('صيانة', 'Maintenance'),
  }, 'cooling', (v) sync* {
    for (final d in _devices(v, 'sensor.reading')) {
      final (s, last, out) = kvCold(v, d);
      if (s == KvCold.noPolicy) {
        yield v.f(last, d, _u, 'لا يوجد نطاق معتمد لهذه المعدة', 'No approved range for this unit', missing: 'policy');
        continue;
      }
      if (out == null) continue;
      if (['sensor.defrost', 'maintenance'].any((t) => v.excuse(t) && v.of(t).any((e) => e.device == d && !e.at.isAfter(out.at) && (DateTime.tryParse(e.s('until'))?.isAfter(v.now) ?? false)))) continue;
      final cal = last.data['calibrated'] == false;
      yield s == KvCold.stale
          ? v.f(out, d, _u, 'تجاوز النطاق ثم انقطعت القراءة: لا يُعدّ تعافياً', 'It left the range, then the readings stopped: this is not a recovery', more: [last], missing: 'reading')
          : v.f(out, d, cal ? _u : _a, s == KvCold.returning ? 'عادت القراءة وننتظر استقرارها' : 'القراءة خارج النطاق المعتمد',
              s == KvCold.returning ? 'The reading is back; waiting for it to settle' : 'The reading is outside the approved range', more: [last], missing: cal ? 'calibration' : '');
    }
  }),
  KvRule('R35', 'باب ثلاجة أو مخزن مفتوح', 'Fridge or store door open', 'الحساس يبلّغ أن الباب مفتوح منذ مدة', 'The sensor says the door has been open for a while', 'أرسل من يغلق الباب ويتحقق', 'Send someone to close and check', KvNeeds.sensors, [
    _p('hold', 'المدة المسموحة', 'Allowed time', _min, 5, 1, 120),
  ], {'delivery.window': ('توريد أو تعبئة', 'Delivery or refill')}, 'door', (v) sync* {
    for (final d in _devices(v, 'door.state')) {
      final o = _on(v, 'door.state', d, (e) => e.s('state') == 'open');
      if (o == null || v.now.difference(o.$1.at) < v.min('hold')) continue;
      if (v.excuse('delivery.window') && v.of('delivery.window').any((e) => (e.zone == o.$1.zone || e.device == d) && (DateTime.tryParse(e.s('until'))?.isAfter(v.now) ?? false))) continue;
      yield o.$2.health_ == KvHealth.good
          ? v.f(o.$1, d, _a, 'الباب مفتوح منذ مدة', 'The door has been open for a while')
          : v.f(o.$1, d, _u, 'الباب يبدو مفتوحاً والحساس ضعيف', 'The door seems open; the sensor is weak', missing: 'reading');
    }
  }),
  KvRule('R36', 'انقطاع كهرباء أو تسرب مياه', 'Power lost or water leak', 'إشارة مستقلة من حساس الكهرباء أو المياه', 'A signal from the power or water sensor itself', 'أبلغ الصيانة فوراً. البرنامج لا يتحكم في المعدات', 'Tell maintenance at once. The program controls no equipment', KvNeeds.sensors, [
    _p('hold', 'المدة', 'For', _sec, 20, 0, 900),
  ], {'maintenance': ('صيانة', 'Maintenance')}, 'power', (v) sync* {
    for (final (t, on, ar, en) in [
      ('power.state', (KvEvent e) => e.s('state') == 'lost', 'انقطعت الكهرباء عن المعدة', 'The power of the unit is lost'),
      ('leak.state', (KvEvent e) => e.b('wet'), 'تسرب مياه', 'Water leak'),
    ]) {
      for (final d in _devices(v, t)) {
        final o = _on(v, t, d, on);
        if (o == null || v.now.difference(o.$1.at) < v.sec('hold')) continue;
        // planned work explains power, never water
        if (t == 'power.state' && v.excuse('maintenance') && v.of('maintenance').any((e) => e.device == d && (DateTime.tryParse(e.s('until'))?.isAfter(v.now) ?? false))) continue;
        yield o.$2.health_ == KvHealth.good ? v.f(o.$1, '$t:$d', _a, ar, en) : v.f(o.$1, '$t:$d', _u, '$ar؟ الإشارة ضعيفة', '$en? The signal is weak', missing: 'reading');
      }
    }
  }),
  KvRule('R37', 'حساس متقادم أو بطارية ضعيفة', 'Sensor silent or battery low', 'عمر القراءة أو البطارية أو المعايرة خارج المقبول', 'Age of the reading, battery or calibration is not acceptable', 'افحص الحساس. حالته «غير معلوم» وليست سليمة', 'Check the sensor. Its state is unknown, not good', KvNeeds.sensors, [
    _p('age', 'أقصى عمر للقراءة', 'Oldest reading', _min, 15, 1, 1440),
    _p('battery', 'أقل بطارية', 'Least battery', _pc, 20, 1, 90),
  ], {'maintenance': ('صيانة', 'Maintenance')}, 'sensor', (v) sync* {
    for (final d in _devices(v, 'sensor.reading')) {
      final l = _dev(v, 'sensor.reading', d)!, b = _dev(v, 'sensor.battery', d);
      if (v.excuse('maintenance') && v.of('maintenance').any((e) => e.device == d && (DateTime.tryParse(e.s('until'))?.isAfter(v.now) ?? false))) continue;
      final due = DateTime.tryParse(l.s('calibration_due'));
      if (v.now.difference(l.at) > v.min('age')) {
        yield v.f(l, d, _u, 'لا قراءة حديثة: الحالة غير معلومة', 'No recent reading: the state is unknown', missing: 'reading');
      } else if (b != null && b.n('battery') < v.p('battery')) {
        yield v.f(b, d, _a, 'بطارية الحساس ضعيفة', 'The sensor battery is low');
      } else if (due != null && due.isBefore(v.now)) {
        yield v.f(l, d, _r, 'انتهى موعد معايرة الحساس', 'The calibration of the sensor is overdue');
      }
    }
  }),
  KvRule('R38', 'انخفاض وزن الرف', 'Shelf weight dropped', 'وزن الرف أقل من حده مدة متصلة', 'The shelf weighs less than its limit without a break', 'أرسل مهمة تعبئة واحدة', 'Send one refill task', KvNeeds.sensors, [
    _p('filled', 'حد الوزن', 'Weight limit', _pc, 30, 5, 95),
    _p('hold', 'المدة', 'For', _min, 5, 1, 240),
  ], {'shelf.rearranging': ('تعبئة أو إعادة ترتيب', 'Refill or rearranging'), 'packs': ('تغيّر العبوة', 'Pack changed')}, 'refill', (v) sync* {
    for (final z in v.zones('shelf.weight')) {
      // the same empty shelf seen by a camera already has its case (R09)
      final cam = v.held('shelf.state', z, (e) => e.n('filled') < .6);
      if (cam != null && cam.$3) continue;
      final h = v.held('shelf.weight', z, (e) => e.n('filled') * 100 < v.p('filled'), gap: const Duration(minutes: 10));
      if (h == null || v.now.difference(h.$1.at) < v.min('hold') || h.$2.b('packs') && v.excuse('packs')) continue;
      if (v.excuse('shelf.rearranging') && (v.last('shelf.rearranging', zone: z)?.at.isAfter(h.$1.at.subtract(const Duration(minutes: 30))) ?? false)) continue;
      yield h.$3 && h.$2.data['calibrated'] != false
          ? v.f(h.$1, z, _a, 'وزن الرف تحت الحد', 'The shelf is below its weight limit')
          : v.f(h.$1, z, _u, 'وزن منخفض والحساس غير موثوق', 'Low weight; the sensor is not reliable', missing: h.$3 ? 'calibration' : 'reading');
    }
  }),
  KvRule('R39', 'ازدحام متوقع', 'Crowd expected', 'التدفق الحالي أعلى من المعتاد لهذا اليوم والساعة', 'More people than usual for this day and hour', 'افتح صندوقاً مبكراً', 'Open a till early', KvNeeds.people, [
    _p('over', 'فوق المعتاد', 'Above usual', _pc, 30, 5, 300),
  ], {}, 'open-till', (v) sync* {
    for (final z in v.zones('crowd.forecast')) {
      final c = v.last('crowd.forecast', zone: z)!;
      final until = c.at.add(Duration(minutes: c.n('minutes').round()));
      if (c.n('normal') <= 0 || c.n('expected') < c.n('normal') * (1 + v.p('over') / 100) || !v.now.isBefore(until)) continue;
      final l = v.last('lanes.open');
      if (l != null && l.n('tills') > 0 && l.n('open') >= l.n('tills')) continue;
      yield c.b('validated')
          ? v.f(c, z, _a, 'ازدحام متوقع خلال ${c.n('minutes').round()} دقيقة', 'A crowd is expected within ${c.n('minutes').round()} minutes')
          : v.f(c, z, _u, 'توقع لم تثبت دقته بعد', 'A forecast whose accuracy is not proven yet', missing: 'accuracy');
    }
  }),
  KvRule('R40', 'تراكم عربات التسوق', 'Trolleys piling up', 'منطقة العربات ممتلئة والمدخل ناقص', 'The trolley area is full and the entrance is short', 'أعد توزيع العربات', 'Move the trolleys', KvNeeds.objects, [
    _p('full', 'نسبة الامتلاء', 'Full at', _pc, 85, 20, 100),
    _p('hold', 'المدة', 'For', _min, 10, 1, 240),
  ], {'trolley.collecting': ('الجمع جارٍ', 'Being collected')}, 'trolleys', (v) sync* {
    for (final z in v.zones('trolley.state')) {
      final h = v.held('trolley.state', z, (e) => e.n('capacity') > 0 && e.n('count') * 100 >= v.p('full') * e.n('capacity'));
      if (h == null || v.now.difference(h.$1.at) < v.min('hold')) continue;
      if (v.excuse('trolley.collecting') && v.of('trolley.collecting', zone: z).any((e) => v.now.difference(e.at) < const Duration(minutes: 20))) continue;
      yield h.$3 ? v.f(h.$1, z, _a, 'عربات متراكمة', 'Trolleys are piling up') : v.f(h.$1, z, _u, 'تراكم محتمل والرؤية متقطعة', 'Perhaps piling up; the view was interrupted', missing: 'view');
    }
  }),
  KvRule('R41', 'تأخر شاحنة عند بوابة التحميل', 'Truck waiting at the dock', 'الشاحنة تنتظر بعد موعدها ولم يُفتح الرصيف', 'The truck waits after its time and the dock is not open', 'افتح الرصيف أو أعد جدولة الاستلام', 'Open the dock or plan again', KvNeeds.sales, [
    _p('hold', 'مدة الانتظار', 'Waiting', _min, 20, 5, 480),
  ], {'until': ('وصلت قبل موعدها', 'Came early')}, 'dock', (v) sync* {
    for (final t in v.of('truck.waiting')) {
      final k = t.s('ref');
      if (v.all.any((e) => (e.type == 'dock.opened' || e.type == 'goods.arrived') && e.s('ref') == k && !e.at.isBefore(t.at))) continue;
      final due = DateTime.tryParse(t.s('until'))?.toUtc();
      final from = v.excuse('until') && due != null && due.isAfter(t.at) ? due : t.at;
      if (v.now.difference(from) < v.min('hold')) continue;
      yield due == null
          ? v.f(t, k, _u, 'شاحنة تنتظر وموعدها غير معروف', 'A truck waits; its time is unknown', missing: 'schedule')
          : v.f(t, k, _a, 'شاحنة تنتظر عند البوابة', 'A truck is waiting at the dock');
    }
  }),
  KvRule('R42', 'اختلاف تجهيز طلب', 'Order contents differ', 'المسح أظهر نقصاً أو زيادة عن بنود الطلب', 'The scan found less or more than the order', 'أكمل الناقص قبل التسليم', 'Complete it before handing over', KvNeeds.sales, [], {
    'substitute': ('بديل معتمد', 'Approved substitute'),
    'split': ('الطلب مقسّم على أكياس', 'Split into bags'),
  }, 'order', (v) sync* {
    final done = <String>{};
    for (final c in v.of('order.checked')) {
      final k = c.s('order');
      if (!done.add(k)) continue;
      final all = v.of('order.checked').where((e) => e.s('order') == k).toList(), l = all.last;
      if (v.excuse('split') && l.n('bags') > 0 && {for (final e in all) e.n('bag')}.length < l.n('bags')) continue; // more bags to come
      final off = l.n('missing') + l.n('extra');
      if (l.b('sealed') && !l.data.containsKey('missing')) {
        yield v.f(l, k, _u, 'عبوة مغلقة: محتواها غير معروف', 'A sealed pack: the contents are unknown', missing: 'scan');
      } else if (off > 0 && !(v.excuse('substitute') && l.n('substitute') >= off)) {
        yield v.f(l, k, _a, 'الطلب يختلف عن بنوده', 'The order differs from its lines');
      }
    }
  }),
  KvRule('R43', 'نقص في مساحة عرض متفق عليها', 'Agreed display not kept', 'القياس الصالح أقل من المتفق عليه', 'A valid measurement is below what was agreed', 'اعرض القياس على المراجع قبل أي مطالبة', 'Show it to a reviewer before any claim', KvNeeds.objects, [
    _p('slack', 'سماح', 'Allowance', _pc, 5, 0, 50),
    _p('coverage', 'أقل تغطية للقياس', 'Least coverage', _pc, 80, 10, 100),
  ], {'shelf.rearranging': ('إعادة ترتيب مخططة', 'Planned rearranging')}, '', (v) sync* {
    for (final k in {for (final e in v.of('display.measured')) e.s('contract')}) {
      final m = v.last('display.measured', where: (e) => e.s('contract') == k)!;
      if (v.excuse('shelf.rearranging') && v.of('shelf.rearranging', zone: m.zone).any((e) => m.at.difference(e.at).abs() < const Duration(hours: 2))) continue;
      if (m.data['valid'] != true || m.n('coverage') * 100 < v.p('coverage')) {
        yield v.f(m, k, _u, 'تعذر قياس المساحة المتفق عليها', 'The agreed display could not be measured', missing: m.s('reason').isEmpty ? 'coverage' : m.s('reason'));
      } else if (m.n('measured') < m.n('agreed') * (1 - v.p('slack') / 100)) {
        yield v.f(m, k, _r, 'المنفذ أقل من المتفق عليه', 'Less than agreed');
      }
    }
  }),
  KvRule('R44', 'تراجع أداء عرض ترويجي', 'Promotion does worse', 'فترتان متماثلتان والمبيعات أقل', 'Two alike periods and fewer sales', 'راجع مكان العرض وتوفر الصنف', 'Look at the place and the stock of the promotion', KvNeeds.sales, [
    _p('drop', 'التراجع', 'Drop', _pc, 15, 1, 100),
  ], {'stock_changed': ('تغيّر توفر الصنف', 'Stock changed'), 'price_changed': ('تغيّر السعر', 'Price changed')}, '', (v) sync* {
    for (final p in v.of('promo.measured')) {
      if (v.last('promo.measured', where: (e) => e.s('ref') == p.s('ref')) != p || p.n('change') > -v.p('drop')) continue;
      if (['stock_changed', 'price_changed'].any((k) => p.b(k) && v.excuse(k))) continue;
      yield p.b('comparable')
          ? v.f(p, p.s('ref'), _r, 'مبيعات العرض أقل من الفترة المماثلة، والسبب غير محسوم', 'The promotion sold less than the alike period; the cause is open')
          : v.f(p, p.s('ref'), _u, 'الفترتان غير متماثلتين', 'The two periods are not alike', missing: 'comparison');
    }
  }),
  KvRule('R45', 'مؤشرات صيانة استباقية', 'Early signs for maintenance', 'تكرر فقد الصورة أو إعادة الاتصال', 'The picture was lost or reconnected again and again', 'خطّط لفحص الجهاز. لا موعد عطل مؤكد', 'Plan a check. No certain date of failure', KvNeeds.health, [
    _p('times', 'عدد الانقطاعات', 'Interruptions', ('مرات', 'times'), 4, 2, 100),
    _p('hours', 'خلال', 'Within', ('ساعة', 'hours'), 24, 1, 48),
  ], {'maintenance': ('صيانة مخططة', 'Planned maintenance')}, 'camera', (v) sync* {
    for (final d in {for (final e in v.of('source.state')) e.device}) {
      final from = v.now.subtract(Duration(hours: v.p('hours').round()));
      var n = 0, good = true;
      KvEvent? first;
      for (final e in v.of('source.state').where((e) => e.device == d && !e.at.isBefore(from))) {
        final g = e.s('state') == 'good' || e.s('state') == 'still';
        final planned = v.excuse('maintenance') &&
            v.of('maintenance').any((m) => m.device == d && !m.at.isAfter(e.at) && (DateTime.tryParse(m.s('until'))?.isAfter(e.at) ?? false));
        if (good && !g && !planned) {
          n++;
          first ??= e;
        }
        good = g;
      }
      final disk = _dev(v, 'archive.state', d);
      if (disk != null && disk.s('state') == 'degraded' && good) {
        yield v.f(disk, d, _r, 'الجهاز أعلن تدهور وحدة التخزين', 'The device reports that its storage is getting worse');
      } else if (first != null && good && n >= v.p('times')) {
        // a source that is down now is a confirmed fault (R21), not a forecast
        yield v.f(first, d, _r, 'انقطع الجهاز $n مرات: يُنصح بفحصه', 'The device dropped $n times: a check is advised');
      } else if (first != null && good && n == v.p('times') - 1 && _dev(v, 'clock.state', d)?.s('state') == 'gap') {
        yield v.f(first, d, _u, 'مؤشر تدهور والسجل ناقص', 'A sign of trouble; the record is incomplete', missing: 'events');
      }
    }
  }),
  KvRule('R46', 'تعذر استرجاع عينة مصرح بها', 'Archive sample could not be read', 'قراءة اختبار قصيرة من الأرشيف لم تطابق القناة والوقت', 'A short test read did not match channel and time', 'افحص القناة والوقت وصلاحية القراءة', 'Check channel, time and reading right', KvNeeds.health, [], {}, 'camera', (v) sync* {
    for (final d in _devices(v, 'archive.sample')) {
      final e = _dev(v, 'archive.sample', d)!, s = e.s('state');
      if (s == 'ok' || s == 'unsupported') continue;
      final a = _dev(v, 'archive.state', d);
      if (a != null && a.s('state') == s) continue; // the same finding is already in R23
      yield switch (s) {
        'gap' => v.f(e, d, _a, 'فجوة في التسجيل للفترة المطلوبة', 'A gap in the recording at that time'),
        'wrong_time' || 'wrong_channel' => v.f(e, d, _a, 'العينة من وقت أو قناة أخرى', 'The sample is of another time or channel'),
        'denied' => v.f(e, d, _u, 'رُفضت القراءة: لا يعني ذلك فقد التسجيل', 'Reading was refused: the recording may be fine', missing: 'permission'),
        _ => v.f(e, d, _u, 'تعذرت قراءة العينة', 'The sample could not be read', missing: 'archive'),
      };
    }
  }),
  KvRule('R47', 'إلغاء أو عكس فاتورة بعد البيع', 'Invoice reversed after the sale', 'عُكست فاتورة مكتملة دون سبب أو موافقة', 'A finished invoice was reversed with no reason or approval', 'راجع أصل البيع ونتيجة الدفع والموافقة', 'Look at the sale, the payment and the approval', KvNeeds.sales, [
    _p('wait', 'انتظار البيانات', 'Wait for records', _min, 5, 0, 240),
  ], {'approved': ('موافقة وسبب مسجلان', 'Approved with a reason'), 'reissued': ('أعيد إصدارها', 'Issued again')}, '', (v) sync* {
    final done = <String>{};
    for (final r in v.of('sale.reversed')) {
      final k = r.s('sale');
      if (!done.add(k) || v.now.difference(r.at) < v.min('wait')) continue;
      final o = v.last('sale.done', where: (e) => e.s('sale') == k);
      if (o == null) {
        yield v.f(r, k, _u, 'عكس فاتورة لم يصل أصلها', 'A reversal whose sale has not arrived', missing: 'sale');
        continue;
      }
      if (r.b('approved') && r.s('reason').isNotEmpty && v.excuse('approved') || r.b('reissued') && v.excuse('reissued')) continue;
      yield v.f(r, k, _r, 'عُكست الفاتورة بعد إتمامها', 'The invoice was reversed after it was finished', more: [o]);
    }
  }),
  KvRule('R48', 'حذف أو خفض كمية قبل الطباعة', 'Lines removed before printing', 'تكرر الحذف أو خفض الكمية في سلة واحدة قبل الإجمالي', 'Several lines were removed or reduced in one cart before the total', 'اقرأ تاريخ السلة من أول مسح', 'Read the history of the cart from the first scan', KvNeeds.sales, [
    _p('lines', 'عدد الأسطر', 'Lines', ('سطر', 'lines'), 3, 1, 50),
    _p('fix', 'مهلة التصحيح', 'Time to correct', _sec, 60, 10, 600),
  ], {'cart.fix': ('تصحيح مسح أو وزن', 'Scan or weight corrected'), 'cart.add': ('أعيد إدخال الصنف', 'Entered again')}, '', (v) sync* {
    for (final k in {for (final e in v.all.where((e) => e.type == 'cart.remove' || e.type == 'cart.decrease')) e.s('cart')}) {
      final total = v.last('cart.total', where: (e) => e.s('cart') == k);
      final l = v.all.where((e) => (e.type == 'cart.remove' || e.type == 'cart.decrease') && e.s('cart') == k).where((r) {
        if (total != null && !total.at.isAfter(r.at)) return false; // after the total it is R04
        return !v.all.any((e) =>
            {'cart.fix', 'cart.add'}.contains(e.type) &&
            v.excuse(e.type) &&
            e.s('cart') == k &&
            (e.type == 'cart.fix' ? e.s('line') == r.s('line') : e.s('sku').isNotEmpty && e.s('sku') == r.s('sku') && !e.at.isBefore(r.at)) &&
            e.at.difference(r.at).abs() <= v.sec('fix'));
      }).toList();
      if (l.length < v.p('lines') || v.now.difference(l.last.at) < v.sec('fix')) continue;
      yield v.salesGap
          ? v.f(l.last, k, _u, 'أسطر محذوفة وتاريخ السلة ناقص', 'Lines removed; the history of the cart is incomplete', more: l, missing: 'events')
          : v.f(l.last, k, _r, 'حُذف أو خُفض ${l.length} أسطر قبل الإجمالي', '${l.length} lines removed or reduced before the total', more: l);
    }
  }),
];
