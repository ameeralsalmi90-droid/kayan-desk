// KAYAN VISION: for every rule an example that raises it, one that is excused and one with something missing.
// The "test the rule" button and the automatic tests run the same examples through the same engine code.
import 'kv_events.dart';

enum KvExample { raises, excused, missing }

class KvScenario {
  final List<KvEvent> events;
  final DateTime now;
  final String ar, en;
  const KvScenario(this.events, this.now, this.ar, this.en);
}

int _n = 0;

KvScenario kvScenario(String code, KvExample x) {
  final t0 = DateTime(2026, 1, 5, 12).toUtc();
  final l = <KvEvent>[];
  KvEvent ev(String type, num s, [Map<String, Object?> d = const {}, KvSignal g = KvSignal.simulated, KvHealth h = KvHealth.good, String dev = 'x', bool clock = true]) {
    final e = KvEvent(id: 'ex-${_n++}', kind: KvSourceKind.lab, branch: 'ex', zone: 'z', device: dev, type: type, at: t0.add(Duration(milliseconds: (s * 1000).round())), signal: g, health: h, clockGood: clock, data: d);
    l.add(e);
    return e;
  }

  void each(String type, int from, int to, int step, Map<String, Object?> d) {
    for (var s = from; s <= to; s += step) {
      ev(type, s, d);
    }
  }

  KvScenario end(num s, String ar, String en) => KvScenario(l..sort((a, b) => a.at.compareTo(b.at)), t0.add(Duration(milliseconds: (s * 1000).round())), ar, en);
  final up = x == KvExample.raises, no = x == KvExample.excused;
  switch (code) {
    case 'R01':
      if (up || no) ev('drawer.opened', 0);
      if (no) ev('cash.payout', 20);
      if (x == KvExample.missing) ev('drawer.command', 0, {}, KvSignal.command);
      return end(200, up ? 'فتح مؤكد من الحساس دون أي حركة' : no ? 'صرف نقدي مسجل بعد 20 ثانية' : 'أمر طابعة فقط دون حساس', up ? 'Confirmed opening, no movement' : no ? 'A payout recorded 20 seconds later' : 'Printer command only, no sensor');
    case 'R02':
      ev('drawer.opened', 0);
      if (no) ev('shift.handover', 10);
      if (x == KvExample.missing) ev('source.state', 20, {'state': 'lost'});
      return end(120, up ? 'مفتوح منذ دقيقتين' : no ? 'أثناء تسليم الوردية' : 'انقطع حساس الدرج', up ? 'Open for two minutes' : no ? 'During the shift handover' : 'The drawer sensor was lost');
    case 'R03':
      ev('cash.refund', 200, {'ref': 'RT-1', 'amount': 40, 'channel': no ? 'online' : 'shop'});
      each('zone.presence', 30, 250, 20, {'present': false, 'view': x == KvExample.missing ? 'blocked' : 'clear'});
      return end(400, up ? 'المنطقة واضحة ولم يظهر أحد' : no ? 'مرتجع طلب إلكتروني' : 'المنطقة محجوبة', up ? 'Clear view, nobody seen' : no ? 'Return of an online order' : 'The area was blocked');
    case 'R04':
      if (x != KvExample.missing) ev('cart.total', 0, {'cart': 'K1', 'amount': 90});
      ev('cart.remove', 10, {'cart': 'K1', 'line': 3, 'amount': 20});
      if (no) ev('cart.fix', 14, {'cart': 'K1', 'line': 3, 'reason': 'double-scan'});
      return end(200, up ? 'حذف بعد الإجمالي' : no ? 'تصحيح مسح مزدوج' : 'لم يصل حدث الإجمالي: لا حكم', up ? 'Removed after the total' : no ? 'A double scan corrected' : 'The total never arrived: no opinion');
    case 'R05':
      if (x != KvExample.missing) ev('cart.quantity', 0, {'cart': 'K1', 'quantity': 6});
      if (no) ev('cart.returned', 5, {'cart': 'K1', 'quantity': 4});
      ev('pack.moves', 30, {'cart': 'K1', 'moves': 11, 'match': .9});
      return end(60, up ? '11 حركة مقابل 6 قطع' : no ? 'أعيدت 4 قطع إلى السلة' : 'لا كمية للسلة', up ? '11 moves for 6 pieces' : no ? '4 pieces were put back' : 'No cart quantity');
    case 'R06':
      ev('price.change', 0, {'cart': 'K1', 'line': 1, 'percent': 40, 'promotion': no, if (x != KvExample.missing) 'approved': false});
      return end(5, up ? 'خصم 40% دون سبب' : no ? 'ضمن عرض ساري' : 'لم يصل بيان الموافقة', up ? '40% off with no reason' : no ? 'Inside a promotion' : 'The approval record did not arrive');
    case 'R07':
      ev('refund.paid', 0, {'ref': 'RT-1', 'method': 'cash', 'amount': 50, 'remaining': 80, if (x != KvExample.missing) 'original': up ? 'card' : 'mixed'});
      return end(5, up ? 'دفع بطاقة وردّ نقدي' : no ? 'دفع مختلط والجزء النقدي يكفي' : 'لا مرجع للدفع', up ? 'Card, returned in cash' : no ? 'Mixed payment, the cash part covers it' : 'No payment reference');
    case 'R08':
      ev('pay.request', 0, {'cart': 'K1'});
      ev('cart.cancel', 30, {'cart': 'K1'});
      if (x != KvExample.missing) ev('pay.result', 40, {'cart': 'K1', 'status': up ? 'approved' : 'declined'});
      return end(600, up ? 'الدفع قُبل بعد الإلغاء' : no ? 'رفض مزود الدفع' : 'النتيجة غير معروفة', up ? 'Approved after cancelling' : no ? 'Declined by the provider' : 'The result is unknown');
    case 'R09':
      each('shelf.state', 0, 720, 60, {'filled': .2, 'sku': 'A1'});
      if (x != KvExample.missing) ev('stock.available', 5, {'sku': 'A1', 'quantity': 24});
      if (no) ev('shelf.rearranging', 1);
      return end(730, up ? 'فراغ 12 دقيقة والرصيد 24' : no ? 'أثناء إعادة الترتيب' : 'الرصيد غير معروف', up ? 'Empty for 12 minutes, 24 in stock' : no ? 'During rearranging' : 'The stock is unknown');
    case 'R10':
      each('shelf.state', 0, 1500, 60, {'filled': .95, 'order_match': .4, 'sku': 'A1'});
      if (x != KvExample.missing) ev('shelf.reference', 0, {'reference_ok': true, 'version': 'v1'});
      if (no) ev('shelf.rearranging', 1);
      return end(1510, up ? 'تطابق 40% منذ 25 دقيقة' : no ? 'أثناء إعادة الترتيب' : 'لا مرجع معتمد', up ? '40% match for 25 minutes' : no ? 'During rearranging' : 'No approved reference');
    case 'R11':
      if (x != KvExample.missing) ev('shelf.reference', 0, {'reference_ok': true, 'version': 'v1'});
      ev('promo.start', 60, {'version': 'v2'});
      if (no) ev('label.checked', 600);
      return end(7200, up ? 'الرف على النسخة السابقة' : no ? 'مُسحت الملصقات' : 'لا نسخة معتمدة', up ? 'Still the old version' : no ? 'Labels scanned' : 'No approved version');
    case 'R12':
      each('queue.count', 0, 240, 20, {'count': 7});
      ev('lanes.open', 1, {'open': no ? 4 : 1, 'tills': 4});
      if (x == KvExample.missing) ev('source.state', 100, {'state': 'lost'});
      return end(245, up ? '7 منتظرين 4 دقائق وصندوق واحد' : no ? 'كل الصناديق مفتوحة' : 'انقطعت الكاميرا', up ? '7 waiting 4 minutes, one till' : no ? 'Every till is open' : 'The camera was lost');
    case 'R13':
      each('service.waiting', 0, 160, 20, {'waiting': true});
      if (x != KvExample.missing) ev('service.covered', 1, {'covered': false});
      if (no) ev('lane.closed', 2, {'break': false});
      return end(165, up ? 'انتظار دون تغطية' : no ? 'الصندوق مغلق' : 'التغطية غير معروفة', up ? 'Waiting, not covered' : no ? 'The till is closed' : 'The cover is unknown');
    case 'R14':
      each('aisle.state', 0, 300, 20, {'blocked': true});
      if (no) each('aisle.state', 110, 300, 40, {'blocked': false});
      if (x == KvExample.missing) ev('view.state', 100, {'state': 'dark'});
      return end(302, up ? 'عائق ثابت 5 دقائق' : no ? 'عربة عابرة' : 'الإضاءة ضعفت', up ? 'Something there for 5 minutes' : no ? 'A trolley passing' : 'It went dark');
    case 'R15':
      each('phone.seen', 0, 400, 30, {'visible': true, if (up) 'working_device': false, if (no) 'working_device': true});
      return end(405, up ? 'الجهاز نفسه أكد أنه ليس جهاز عمل' : no ? 'جهاز جرد' : 'لا يمكن التمييز', up ? 'The source says it is not a work device' : no ? 'A stock scanner' : 'It cannot be told apart');
    case 'R16':
      each('attire.state', 0, 400, 30, {'item': 'vest', 'wearing': false, 'visible': up});
      return end(405, up ? 'العنصر غير ظاهر والرؤية واضحة' : 'الجزء المطلوب محجوب: لا حكم', up ? 'Not worn, clear view' : 'The part is hidden: no opinion');
    case 'R17':
      if (no) ev('order.scheduled', 0, {'order': 'O1', 'until': t0.add(const Duration(hours: 2)).toIso8601String()});
      ev('order.ready', 1, {'order': 'O1', if (x == KvExample.missing) 'courier': false});
      return end(900, up ? 'جاهز منذ 15 دقيقة' : no ? 'طلب مجدول لاحقاً' : 'المندوب لم يصل', up ? 'Ready for 15 minutes' : no ? 'Scheduled for later' : 'The courier has not arrived');
    case 'R18':
      if (x != KvExample.missing) ev('order.ready', 0, {'order': 'O1'});
      ev('order.cancelled', 60, {'order': 'O1'});
      if (no) ev('order.explained', 100, {'order': 'O1', 'reason': 'remake'});
      return end(1000, up ? 'إلغاء بعد التجهيز دون بيان' : no ? 'إعادة تحضير مسجلة' : 'لا يُعرف هل جُهزت', up ? 'Cancelled after it was made' : no ? 'A recorded remake' : 'Unknown whether it was made');
    case 'R19':
      ev('goods.arrived', 0, {'ref': 'PO-1', if (x == KvExample.missing) 'inspected': false});
      if (no) ev('goods.stored', 600, {'ref': 'PO-1', 'partial': false});
      return end(9000, up ? 'لم تُخزَّن منذ ساعتين ونصف' : no ? 'خُزّنت' : 'تنتظر الفحص', up ? 'Not stored for 2.5 hours' : no ? 'Stored' : 'Waiting for inspection');
    case 'R20':
      final s = 13 * 3600; // one in the morning
      ev('motion', s, {}, KvSignal.simulated, x == KvExample.missing ? KvHealth.weak : KvHealth.good);
      if (no) ev('schedule.exception', s - 600, {'reason': 'cleaning', 'until': t0.add(Duration(seconds: s + 3600)).toIso8601String()});
      return end(s + 60, up ? 'حركة الساعة 1 ليلاً' : no ? 'تنظيف معتمد' : 'إشارة الجهاز ضعيفة', up ? 'Movement at 1 am' : no ? 'Approved cleaning' : 'A weak signal');
    case 'R21':
      if (no) ev('maintenance', 0);
      ev('source.state', 1, {'state': x == KvExample.missing ? 'still' : 'frozen'});
      return end(60, up ? 'الصورة نفسها تتكرر' : no ? 'أثناء الصيانة' : 'المشهد ساكن فقط', up ? 'The same picture repeats' : no ? 'During maintenance' : 'Only a still scene');
    case 'R22':
      if (no) ev('maintenance', 0);
      ev('view.state', 1, {'state': x == KvExample.missing ? 'dark' : 'moved'});
      return end(60, up ? 'تغيرت الزاوية' : no ? 'أثناء الصيانة' : 'الإضاءة ضعيفة', up ? 'The camera was turned' : no ? 'During maintenance' : 'Too dark');
    case 'R23':
      ev('archive.state', 0, {'state': up ? 'stopped' : no ? 'unsupported' : 'denied', 'confirmed': up});
      return end(900, up ? 'أكد المسجل توقف التسجيل' : no ? 'الجهاز لا يدعم الأرشيف أصلاً' : 'لا صلاحية لقراءة الأرشيف', up ? 'The recorder confirmed it stopped' : no ? 'The device never had an archive' : 'No right to read the archive');
    case 'R24':
      ev('clock.state', 0, {'state': 'measured', if (x != KvExample.missing) 'skew_ms': up ? 7000 : 800});
      return end(5, up ? 'فرق 7 ثوانٍ' : no ? 'فرق أقل من الحد' : 'لم تُقَس الساعة', up ? '7 seconds off' : no ? 'Less than the limit' : 'Not measured');
    case 'R25':
      ev('cart.bottom', 0, {'cart': 'K1', 'empty': false, 'paid_before': no, 'view': x == KvExample.missing ? 'blocked' : 'clear'});
      return end(120, up ? 'شيء أسفل العربة دون تأكيد' : no ? 'مشتريات سابقة' : 'الجزء السفلي محجوب', up ? 'Something below, not confirmed' : no ? 'Bought before' : 'The lower part is hidden');
    case 'R26':
      ev('pay.crossed', 300, {'direction': 'out', 'cart': 'K1'});
      if (no) ev('sale.done', 200, {'cart': 'K1', 'sale': 'S1', 'quantity': 4});
      if (x == KvExample.missing) ev('clock.state', 250, {'state': 'gap'}, KvSignal.record, KvHealth.good, 'lab:till');
      return end(700, up ? 'عبور ولا فاتورة' : no ? 'فاتورة قبل العبور' : 'أحداث الصندوق ناقصة', up ? 'Passed, no invoice' : no ? 'An invoice just before' : 'Till events are missing');
    case 'R27':
      ev('item.compare', 0, {'cart': 'K1', 'line': 2, 'match': .3, 'substitute': no, if (x != KvExample.missing) 'weight_ok': false});
      return end(5, up ? 'الوزن لا يطابق الصنف' : no ? 'بديل معتمد' : 'شكل فقط دون وزن', up ? 'The weight does not fit the item' : no ? 'Approved substitute' : 'Looks only, no weight');
    case 'R28':
      ev('load.estimate', 0, {'cart': 'K1', 'count': 30});
      if (x != KvExample.missing) ev('sale.done', 10, {'cart': 'K1', 'sale': 'S1', 'quantity': 6, 'packs': no ? 18 : 0});
      return end(400, up ? '30 قطعة و6 مسجلة' : no ? 'عبوات مجمّعة' : 'الفاتورة لم تصل', up ? '30 pieces, 6 recorded' : no ? 'Multi-packs' : 'The invoice has not arrived');
    case 'R29':
      ev('sale.done', 0, {'cart': 'K1', 'sale': 'S1', 'quantity': 3, 'free': no ? 2 : 0});
      ev('handed.after', 20, {'cart': 'K1', 'moves': 2, 'view': x == KvExample.missing ? 'blocked' : 'clear'});
      return end(400, up ? 'قطعتان بعد الفاتورة' : no ? 'صنفان مجانيان' : 'المشهد محجوب', up ? 'Two pieces after the invoice' : no ? 'Two free items' : 'The view is blocked');
    case 'R30':
      if (x != KvExample.missing) {
        ev('shift.open', -30000);
        ev('shift.close', -3600);
      }
      if (no) ev('shift.extended', -3500, {'until': t0.add(const Duration(hours: 1)).toIso8601String()});
      ev('sale.done', 0, {'cart': 'K1', 'sale': 'S1', 'quantity': 1});
      return end(10, up ? 'بيع بعد ساعة من الإغلاق' : no ? 'تمديد معتمد' : 'لا بيانات وردية', up ? 'A sale an hour after closing' : no ? 'Approved extension' : 'No shift records');
    case 'R31':
      ev('label.issued', 0, {'label': 'L1', 'unique': true, 'gross_g': 500, 'price_minor': 4000});
      for (final i in [1, 2]) {
        ev('sale.line', i * 60, {'label': 'L1', 'sale': 'S$i', 'cart': 'K$i'});
        ev('sale.done', i * 60 + 1, {'sale': 'S$i', 'cart': 'K$i', 'quantity': 1});
      }
      if (no) ev('sale.reversed', 200, {'sale': 'S2', 'reason': 'x'});
      if (x == KvExample.missing) ev('clock.state', 210, {'state': 'gap'}, KvSignal.record, KvHealth.good, 'lab:till');
      return end(1200, up ? 'المعرّف نفسه في فاتورتين' : no ? 'إحدى الفاتورتين عُكست' : 'المزامنة ناقصة', up ? 'One number in two invoices' : no ? 'One of them was reversed' : 'Syncing is incomplete');
    case 'R32':
      ev('label.issued', 0, {'label': 'L1', 'unique': true});
      if (no) ev('label.reweighed', 60, {'label': 'L1', 'replaces': 'L1'});
      if (x == KvExample.missing) ev('clock.state', 210, {'state': 'gap'}, KvSignal.record, KvHealth.good, 'lab:till');
      return end(15000, up ? 'لم يُبع خلال 4 ساعات' : no ? 'أعيد وزنه' : 'أحداث الصندوق ناقصة', up ? 'Not sold in 4 hours' : no ? 'Weighed again' : 'Till events are missing');
    case 'R33':
      ev('label.issued', 0, {'label': 'L1', 'gross_g': 1010, 'tare_g': 10, if (x != KvExample.missing) 'price_minor': 2599, 'tax_included': true});
      ev('sale.line', 60, {'label': 'L1', 'sale': 'S1', 'total_minor': up ? 2899 : 2599});
      return end(65, up ? 'فرق 3 ريالات' : no ? 'القيمة مطابقة بعد خصم العبوة' : 'السعر غير معروف', up ? '3 riyals off' : no ? 'Equal after the tare' : 'The price is unknown');
    case 'R34':
      if (x != KvExample.missing) {
        ev('sensor.policy', 0, {'low': 0, 'high': 5, 'clear_low': 0, 'clear_high': 4, 'hold_min': 10, 'settle_min': 10, 'stale_min': 5});
      }
      if (no) ev('sensor.defrost', 30, {'until': t0.add(const Duration(hours: 1)).toIso8601String()});
      each('sensor.reading', 60, 1500, 120, {'measure': 'temp', 'unit': 'C', 'value': 9});
      return end(1510, up ? '9 درجات منذ 24 دقيقة' : no ? 'إزالة جليد مجدولة' : 'لا نطاق معتمد', up ? '9 degrees for 24 minutes' : no ? 'Planned defrosting' : 'No approved range');
    case 'R35':
      ev('door.state', 0, {'state': 'open'}, KvSignal.sensor, x == KvExample.missing ? KvHealth.weak : KvHealth.good);
      if (no) ev('delivery.window', 10, {'until': t0.add(const Duration(hours: 1)).toIso8601String()});
      return end(600, up ? 'مفتوح 10 دقائق' : no ? 'أثناء التوريد' : 'الحساس ضعيف', up ? 'Open for 10 minutes' : no ? 'During a delivery' : 'A weak sensor');
    case 'R36':
      ev('power.state', 0, {'state': 'lost'}, KvSignal.sensor, x == KvExample.missing ? KvHealth.weak : KvHealth.good);
      if (no) ev('maintenance', 0, {'until': t0.add(const Duration(hours: 1)).toIso8601String()});
      return end(60, up ? 'الحساس أكد الانقطاع' : no ? 'صيانة مخططة' : 'إشارة ضعيفة', up ? 'The sensor confirmed it' : no ? 'Planned maintenance' : 'A weak signal');
    case 'R37':
      ev('sensor.reading', 0, {'measure': 'temp', 'value': 3});
      if (up || no) ev('sensor.battery', 10, {'battery': up ? 8 : 80});
      return end(x == KvExample.missing ? 3600 : 60, up ? 'البطارية 8%' : no ? 'قراءة حديثة وبطارية جيدة' : 'لا قراءة منذ ساعة', up ? 'Battery 8%' : no ? 'Fresh reading, good battery' : 'No reading for an hour');
    case 'R38':
      each('shelf.weight', 0, 600, 120, {'filled': .1, 'calibrated': x != KvExample.missing});
      if (no) ev('shelf.rearranging', 5);
      return end(610, up ? 'الوزن 10% منذ 10 دقائق' : no ? 'التعبئة جارية' : 'الحساس غير معاير', up ? '10% for 10 minutes' : no ? 'Being refilled' : 'Not calibrated');
    case 'R39':
      ev('crowd.forecast', 0, {'expected': 90, 'normal': no ? 85 : 50, 'minutes': 30, 'validated': x != KvExample.missing});
      return end(30, up ? '90 متوقع والمعتاد 50' : no ? 'قريب من المعتاد' : 'لم تثبت دقة التوقع', up ? '90 expected, 50 usual' : no ? 'Close to usual' : 'Accuracy not proven');
    case 'R40':
      each('trolley.state', 0, 840, 60, {'count': 28, 'capacity': 30});
      if (no) ev('trolley.collecting', 700);
      if (x == KvExample.missing) ev('source.state', 400, {'state': 'lost'});
      return end(850, up ? '28 من 30 منذ 14 دقيقة' : no ? 'الجمع جارٍ' : 'انقطعت الكاميرا', up ? '28 of 30 for 14 minutes' : no ? 'Being collected' : 'The camera was lost');
    case 'R41':
      ev('truck.waiting', 0, {'ref': 'PO-1', if (x != KvExample.missing) 'until': t0.add(Duration(minutes: no ? 60 : 0)).toIso8601String()});
      return end(1800, up ? 'تنتظر 30 دقيقة بعد موعدها' : no ? 'وصلت قبل موعدها' : 'الموعد غير معروف', up ? '30 minutes after its time' : no ? 'Came early' : 'The time is unknown');
    case 'R42':
      ev('order.checked', 0, {'order': 'O1', if (x != KvExample.missing) 'missing': 1, if (x == KvExample.missing) 'sealed': true, if (no) 'substitute': 1});
      return end(10, up ? 'المسح أظهر نقص صنف' : no ? 'بديل معتمد' : 'عبوة مغلقة', up ? 'The scan shows one missing' : no ? 'Approved substitute' : 'Sealed pack');
    case 'R43':
      ev('display.measured', 0, {'contract': 'C1', 'measure': 'facings', 'agreed': 10, 'measured': no ? 10 : 6, 'coverage': .95, 'valid': x != KvExample.missing});
      return end(5, up ? '6 واجهات من 10' : no ? 'مطابق للعقد' : 'المنطقة محجوبة', up ? '6 facings of 10' : no ? 'As agreed' : 'The area is hidden');
    case 'R44':
      ev('promo.measured', 0, {'ref': 'P1', 'change': -30, 'comparable': x != KvExample.missing, 'stock_changed': no});
      return end(5, up ? 'أقل 30% من فترة مماثلة' : no ? 'نفد الصنف خلال الفترة' : 'الفترتان مختلفتان', up ? '30% under an alike period' : no ? 'It was out of stock' : 'The periods differ');
    case 'R45':
      for (var i = 0; i < (x == KvExample.missing ? 3 : 5); i++) {
        if (no) ev('maintenance', i * 600 - 5, {'until': t0.add(Duration(seconds: i * 600 + 100)).toIso8601String()});
        ev('source.state', i * 600, {'state': 'lost'});
        ev('source.state', i * 600 + 60, {'state': 'good'});
      }
      if (x == KvExample.missing) ev('clock.state', 1900, {'state': 'gap'});
      return end(4000, up ? '5 انقطاعات قصيرة' : no ? 'أثناء صيانة مخططة' : 'سجل الجهاز ناقص', up ? '5 short interruptions' : no ? 'During planned work' : 'The record is incomplete');
    case 'R46':
      ev('archive.sample', 0, {'state': up ? 'gap' : no ? 'ok' : 'denied'});
      return end(5, up ? 'فجوة في الفترة المطلوبة' : no ? 'القناة والوقت مطابقان' : 'رُفضت القراءة', up ? 'A gap at that time' : no ? 'Channel and time fit' : 'Reading refused');
    case 'R47':
      if (x != KvExample.missing) ev('sale.done', 0, {'sale': 'S1', 'cart': 'K1', 'quantity': 2});
      ev('sale.reversed', 600, {'sale': 'S1', if (no) 'approved': true, if (no) 'reason': 'wrong-item'});
      return end(1200, up ? 'عكس دون سبب' : no ? 'سبب وموافقة' : 'أصل البيع لم يصل', up ? 'Reversed with no reason' : no ? 'Reason and approval' : 'The sale has not arrived');
    case 'R48':
      for (var i = 0; i < 3; i++) {
        ev('cart.remove', i * 10, {'cart': 'K1', 'line': i, 'sku': 'A$i'});
        if (no) ev('cart.add', i * 10 + 5, {'cart': 'K1', 'sku': 'A$i'});
      }
      if (x == KvExample.missing) ev('clock.state', 40, {'state': 'gap'}, KvSignal.record, KvHealth.good, 'lab:till');
      return end(200, up ? 'حذف 3 أسطر' : no ? 'أعيد إدخالها' : 'تاريخ السلة ناقص', up ? '3 lines removed' : no ? 'Entered again' : 'The history is incomplete');
  }
  throw ArgumentError(code);
}
