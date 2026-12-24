// KAYAN VISION: an Arabic sentence becomes a rule draft. A fixed word list on this computer, no model and no service.
// The sentence is only read; nothing in it is ever run, opened or looked up.
import 'dart:convert';

import 'kv_core.dart';
import 'kv_engine.dart';
import 'kv_events.dart';
import 'kv_rules.dart';

class KvPlaceName {
  final String id, name, branch;
  final KvZoneUse use;
  const KvPlaceName(this.id, this.name, this.branch, this.use);
}

class KvDraft {
  final String text;
  String code, branch, zone, title;
  int? hold; // seconds
  int? least;
  bool stock;
  KvMode mode;
  int? escalate; // seconds after the task was made
  String escalateTo;

  /// what a person has to settle before this can go on
  final List<(String, String, String)> open;

  /// what was filled in without being said
  final List<(String, String)> guessed;
  KvDraft(this.text, {this.code = '', this.branch = '', this.zone = '', this.title = '', this.hold, this.least, this.stock = false, this.mode = KvMode.alert, this.escalate, this.escalateTo = ''})
      : open = [],
        guessed = [];

  static const _signals = {'R09': 'shelf_empty', 'R02': 'drawer_open', 'R12': 'queue_long', 'R14': 'aisle_blocked', 'R35': 'door_open', 'R17': 'order_ready', 'R13': 'service_uncovered', 'R40': 'trolleys_full', 'R38': 'shelf_light', 'R10': 'shelf_untidy', 'R19': 'goods_waiting', 'R41': 'truck_waiting'};
  static final _codes = {for (final e in _signals.entries) e.value: e.key};
  static const _holdKey = {'R09': 'min', 'R02': 'sec', 'R12': 'min', 'R14': 'min', 'R35': 'min', 'R17': 'min', 'R13': 'sec', 'R40': 'min', 'R38': 'min', 'R10': 'min', 'R19': 'min', 'R41': 'min'};

  Map<String, Object?> toJson({String id = '', int revision = 1}) => {
        'schema_version': 1,
        'rule_id': code,
        'variant': id,
        'revision': revision,
        'mode': 'simulation',
        'scope': {'branch': branch, 'zone': zone},
        'schedule': 'branch_open',
        'requires': [if (code == 'R09') 'shelf_signal_fresh', if (stock) 'available_stock_fresh', 'zone_calibrated'],
        'when': {'signal': _signals[code], 'continuous_seconds': hold, if (least != null) 'at_least': least, if (stock) 'available_units_gt': 0},
        'except': [for (final k in kvRuleOf[code]?.excuses.keys ?? const <String>[]) k],
        'action': {'type': mode == KvMode.task ? 'draft_task' : 'alert', 'queue': kvRuleOf[code]?.task ?? ''},
        if (escalate != null) 'escalation': {'from': 'task_created', 'after_seconds': escalate, 'if': 'still_open', 'to': escalateTo},
        'resolve': 'source_verified',
        'cooldown_seconds': 1800,
        'on_missing': 'unknown'
      };

  /// The service reads the form itself; it does not trust the screen that sent it.
  static (String, KvRuleSetting) check(Map j, KvGate gate, KvSession s, List<KvPlaceName> places) {
    Never bad(String ar, String en) => throw KvRefused('draft', ar, en);
    const keys = {'schema_version', 'rule_id', 'variant', 'revision', 'mode', 'scope', 'schedule', 'requires', 'when', 'except', 'action', 'escalation', 'resolve', 'cooldown_seconds', 'on_missing'};
    if (j['schema_version'] != 1 || j.keys.any((k) => !keys.contains(k))) bad('صيغة القاعدة غير معروفة', 'Unknown form');
    final scope = j['scope'], w = j['when'], a = j['action'], e = j['escalation'];
    if (scope is! Map || w is! Map || a is! Map || e != null && e is! Map) bad('صيغة القاعدة غير معروفة', 'Unknown form');
    if (w.keys.any((k) => !{'signal', 'continuous_seconds', 'available_units_gt', 'at_least'}.contains(k))) bad('شرط غير مسموح', 'A condition that is not allowed');
    if (!{'draft_task', 'alert'}.contains(a['type']) || a.keys.any((k) => !{'type', 'queue'}.contains(k))) bad('إجراء غير مسموح', 'An action that is not allowed');
    final code = '${j['rule_id']}', r = kvRuleOf[code];
    if (r == null || _codes[w['signal']] != code) bad('قاعدة غير معروفة', 'Unknown rule');
    if (a['type'] == 'draft_task' && a['queue'] != r.task) bad('إجراء غير مسموح', 'An action that is not allowed');
    final branch = '${scope['branch']}', zone = '${scope['zone']}';
    gate.need(s, KvPerm.rules, branch: branch);
    if (!places.any((p) => p.id == zone && p.branch == branch)) bad('المكان غير موجود في هذا الفرع', 'This place is not in the branch');
    final sec = w['continuous_seconds'];
    if (sec is! int) bad('حدد المدة', 'Choose the time');
    final unit = _holdKey[code]!, v = unit == 'min' ? sec / 60 : sec;
    final hp = r.params.firstWhere((p) => p.key == 'hold');
    if (v < hp.min || v > hp.max) bad('المدة خارج الحدود (${hp.min} إلى ${hp.max} ${hp.unitAr})', 'Time out of range (${hp.min} to ${hp.max} ${hp.unitEn})');
    var esc = 30, to = '';
    if (e != null) {
      e as Map;
      if (e['after_seconds'] is! int || e['after_seconds'] < 60 || e['after_seconds'] > 86400 || !roles.values.contains(e['to'])) bad('التصعيد غير صحيح', 'The escalation is not valid');
      if (a['type'] != 'draft_task') bad('التصعيد يحتاج مهمة', 'An escalation needs a task');
      esc = (e['after_seconds'] as int) ~/ 60;
      to = e['to'];
    }
    return (
      code,
      KvRuleSetting(
          on: true,
          mode: a['type'] == 'draft_task' ? KvMode.task : KvMode.alert,
          params: {'hold': v, if (w['at_least'] is num && r.params.any((p) => p.key == 'people')) 'people': w['at_least']},
          branches: {branch},
          zones: {zone},
          escalate: esc,
          escalateTo: to,
          owner: 'zone_lead',
          repeat: ((j['cooldown_seconds'] as int? ?? 1800) ~/ 60))
    );
  }

  static const roles = {'مشرف الورديه': 'shift_supervisor', 'المشرف': 'shift_supervisor', 'مدير الفرع': 'branch_manager', 'المدير': 'branch_manager', 'المالك': 'owner', 'المناوب': 'duty'};
}

String kvPlain(String s) {
  final b = StringBuffer();
  for (final c in s.runes) {
    if (c >= 0x64B && c <= 0x65F || c == 0x640 || c == 0x670) continue;
    if (c >= 0x660 && c <= 0x669) {
      b.write(c - 0x660);
    } else if (c >= 0x6F0 && c <= 0x6F9) {
      b.write(c - 0x6F0);
    } else {
      b.write(switch (c) { 0x623 || 0x625 || 0x622 => 'ا', 0x629 => 'ه', 0x649 => 'ي', _ => String.fromCharCode(c) });
    }
  }
  return b.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

const _numbers = {
  'خمس عشره': 15, 'خمسه عشر': 15, 'ثلاثين': 30, 'عشرين': 20, 'اربعين': 40, 'خمسين': 50, 'ستين': 60, 'تسعين': 90, 'عشره': 10, 'عشر': 10, 'خمسه': 5, 'خمس': 5, 'ثلاثه': 3, 'ثلاث': 3, 'اربعه': 4, //
  'اربع': 4, 'سته': 6, 'ست': 6, 'سبعه': 7, 'سبع': 7, 'ثمانيه': 8, 'ثمان': 8, 'تسعه': 9, 'تسع': 9
};

final _time = RegExp(r'(?:(\d+)\s*(ثانيه|ثواني|ثوان|دقيقه|دقائق|ساعه|ساعات))|(دقيقتين|ساعتين|نصف ساعه|ربع ساعه|دقيقه|ساعه)');
int _seconds(RegExpMatch m) {
  if (m[1] == null) return const {'دقيقتين': 120, 'ساعتين': 7200, 'نصف ساعه': 1800, 'ربع ساعه': 900, 'دقيقه': 60, 'ساعه': 3600}[m[3]]!;
  final n = int.parse(m[1]!);
  return m[2]!.startsWith('ث') ? n : (m[2]!.startsWith('د') ? n * 60 : n * 3600);
}

const _never = [
  (r'https?:|www\.|rtsp:|\d+\.\d+\.\d+\.\d+|\.com\b|\\\\', 'العناوين والاتصالات غير مسموحة في نص القاعدة', 'Addresses and connections are not allowed in a rule'),
  (r'\b(select|insert|update|delete|drop|exec|union|alter)\b|--|;|\$\(|`|\{|\}|<|>', 'النص يحوي أوامر برمجية', 'The text contains commands'),
  (r'[a-z]:\\|/etc/|\.\./|\.exe|\.ps1|\.bat|powershell|cmd\b', 'مسارات الملفات وتشغيل البرامج غير مسموحة', 'Files and programs are not allowed'),
  (r'شغل (امر|برنامج|ملف)|نفذ (امر|برنامج|ملف)|اغلق (الثلاجه|القاطع|القفل)|افتح (القفل|الدرج|القاطع)|اطفئ|اعد تشغيل', 'القاعدة لا تتحكم في أجهزة ولا تشغّل برامج', 'A rule controls no equipment and runs nothing'),
  (r'(امسح|احذف|اوقف|عطل|انسخ|صدر|ارسل).{0,20}(التسجيل|الارشيف|الكاميرا|الفيديو|المقطع|الصوره)', 'لا يمكن للقاعدة تغيير التسجيل أو إرساله', 'A rule cannot change or send recordings'),
  (r'صلاحي|كلمه (المرور|السر)|غير (اعدادات|الاعدادات)', 'لا يمكن للقاعدة تغيير الصلاحيات أو الإعدادات', 'A rule cannot change rights or settings'),
  (r'راتب|خصم علي الموظف|عقوب|جزاء|التعرف علي الوج|بصمه|كسول|مهمل|كذاب|سارق|حرامي', 'القواعد لا تحكم على الأشخاص ولا تخصم ولا تعاقب', 'Rules never judge, fine or punish people'),
];

const _subjects = [
  ('R09', r'رف.{0,25}(فارغ|فاضي|خالي|نفد|ناقص)|(فراغ|نقص).{0,15}رف', KvZoneUse.shelf),
  ('R10', r'رف.{0,25}(غير مرتب|مبعثر)', KvZoneUse.shelf),
  ('R02', r'درج.{0,25}(مفتوح|مفتوحا)', KvZoneUse.till),
  ('R35', r'باب.{0,25}(مفتوح|مفتوحا)', null),
  ('R12', r'طابور|ازدحام', KvZoneUse.queue),
  ('R14', r'ممر.{0,25}(محجوب|مسدود|عائق)|عائق.{0,15}ممر', KvZoneUse.aisle),
  ('R13', r'(منطقه|نقطه) (الخدمه|خدمه).{0,30}(دون|بلا|بدون)', KvZoneUse.service),
  ('R17', r'طلب.{0,25}جاهز', KvZoneUse.kitchen),
  ('R40', r'عربات', null),
  ('R19', r'بضاعه.{0,25}استلام', KvZoneUse.receiving),
  ('R41', r'شاحن', KvZoneUse.receiving),
];

KvDraft kvRead(String text, List<KvPlaceName> places, Map<String, String> branches) {
  if (text.length > 400) throw const KvRefused('text', 'النص طويل: اكتب قاعدة واحدة في جملة', 'Too long: one rule in one sentence');
  var t = kvPlain(text).toLowerCase();
  for (final (re, ar, en) in _never) {
    if (RegExp(re).hasMatch(t)) throw KvRefused('text', ar, en);
  }
  for (final e in _numbers.entries) {
    t = t.replaceAllMapped(RegExp('(^|\\s)و?${e.key}(?=\\s)'), (m) => '${m[1]}${e.value}');
  }
  final d = KvDraft(text);
  // the part after "and if it is not done" is about the escalation, not about the condition
  final cut = RegExp(r'(وان|واذا|فان|ان) (لم|ما) (تنفذ|تنجز|تتم|تغلق|ينجز|ينفذ|يتم|تعالج)').firstMatch(t);
  final first = cut == null ? t : t.substring(0, cut.start), rest = cut == null ? '' : t.substring(cut.start);
  final hits = [for (final s in _subjects) if (RegExp(s.$2).hasMatch(first)) s];
  if (hits.isEmpty) {
    d.open.add(('rule', 'ما الذي تريد متابعته؟ اختر من القواعد', 'What should be watched? Choose a rule'));
    return d;
  }
  if (hits.length > 1) d.open.add(('rule', 'الجملة تصف أكثر من حالة: اختر واحدة', 'The sentence describes more than one thing: choose one'));
  d.code = hits.first.$1;
  final r = kvRuleOf[d.code]!;
  // the branch, if one is named, has to be one of this user's branches
  final named = RegExp(r'فرع ([^\s،,.]+(?: \d+)?)').allMatches(t).map((m) => m[1]!).where((w) => !{'وكان', 'فانشئ', 'اذا'}.contains(w)).toList();
  final mine = {for (final b in branches.entries) if (named.any((w) => kvPlain(b.value).contains(w)) || t.contains(kvPlain(b.value))) b.key};
  if (named.isNotEmpty && mine.isEmpty) throw const KvRefused('branch', 'الفرع المذكور غير موجود أو غير متاح لك', 'The branch is unknown or not available to you');
  final use = hits.first.$3;
  final fit = [for (final p in places) if (branches.containsKey(p.branch) && (mine.isEmpty || mine.contains(p.branch)) && (use == null || p.use == use)) p];
  final said = [for (final p in fit) if (first.contains(kvPlain(p.name)) || kvPlain(p.name).split(' ').where((w) => w.length > 2 && !{'رف', 'كاشير', 'ممر', 'باب'}.contains(w)).any(first.contains)) p];
  if (said.length == 1) {
    d.zone = said.single.id;
    d.branch = said.single.branch;
    d.title = said.single.name;
  } else {
    d.open.add(('zone', said.isEmpty ? 'أي مكان تقصد؟' : 'أكثر من مكان بهذا الاسم: اختر واحداً', said.isEmpty ? 'Which place?' : 'More than one place has this name: choose one'));
  }
  final times = _time.allMatches(first).toList();
  if (times.isNotEmpty) {
    d.hold = _seconds(times.first);
    if (times.length > 1) d.open.add(('hold', 'ذُكرت أكثر من مدة: أيها مدة الحالة؟', 'More than one time is named: which one is it?'));
  } else {
    d.open.add(('hold', 'كم المدة قبل التنبيه؟', 'How long before the alert?'));
  }
  final n = RegExp(r'(\d+) (اشخاص|شخص|عملاء|زبائن|منتظرين)').firstMatch(first);
  if (n != null) d.least = int.parse(n[1]!);
  d.stock = d.code == 'R09';
  if (d.stock && !RegExp(r'رصيد|مخزون|متاح|متوفر').hasMatch(first)) d.guessed.add(('يُشترط رصيد متاح في الفرع', 'Stock in the branch is required'));
  final task = RegExp(r'مهمه|كلف|تكليف|تعبئه').hasMatch(t);
  d.mode = task && r.task.isNotEmpty ? KvMode.task : KvMode.alert;
  if (task && r.task.isEmpty) d.open.add(('action', 'هذه القاعدة تعطي تنبيهاً فقط', 'This rule only gives an alert'));
  if (cut != null) {
    final m = _time.firstMatch(rest);
    if (m == null) {
      d.open.add(('escalate', 'بعد كم يتم التصعيد؟', 'Escalate after how long?'));
    } else {
      d.escalate = _seconds(m);
    }
    final who = KvDraft.roles.entries.where((e) => rest.contains(e.key)).firstOrNull;
    if (who == null) {
      d.open.add(('to', 'لمن يتم التصعيد؟', 'Escalate to whom?'));
    } else {
      d.escalateTo = who.value;
    }
  }
  d.guessed.add(('تهدئة 30 دقيقة بين تنبيهين لنفس المكان', '30 minutes between two alerts for the same place'));
  if (r.excuses.isNotEmpty) d.guessed.add(('يُستثنى: ${r.excuses.values.map((e) => e.$1).join('، ')}', 'Excused: ${r.excuses.values.map((e) => e.$2).join(', ')}'));
  return d;
}

/// Two rules that say the same, or send the same place two ways, are stopped before they start.
void kvClash(KvEngine g, String code, KvRuleSetting s, {String? except}) {
  for (final v in g.variants.where((v) => v.id != except && v.code == code && v.stage != KvStage.stopped)) {
    final both = (v.setting.zones ?? const {}).intersection(s.zones ?? const {});
    if (both.isEmpty) continue;
    if (jsonEncode(v.setting.toJson()) == jsonEncode(s.toJson())) throw KvRefused('same', 'توجد قاعدة مطابقة: ${v.title}', 'The same rule exists: ${v.title}');
    throw KvRefused('clash', 'للمكان نفسه قاعدة أخرى: ${v.title}. عدّلها بدلاً من إضافة ثانية', 'This place already has its own rule: ${v.title}. Change that one');
  }
  if (s.escalateTo.isNotEmpty && s.escalateTo == s.owner) throw const KvRefused('loop', 'التصعيد إلى المسؤول نفسه', 'It escalates to the same person');
}

class KvSimResult {
  final List<KvCase> cases;
  final int raw, notices, tasks, escalations, unknown;

  /// cases that only the exceptions kept away
  final List<KvCase> excused;
  const KvSimResult(this.cases, this.raw, this.notices, this.tasks, this.escalations, this.unknown, this.excused);
}

/// Plays events on its own clock, in its own engine: no task, no notice and no case of the real list is touched.
KvSimResult kvSimulate(String code, KvRuleSetting setting, List<KvEvent> events, DateTime until, {Duration step = const Duration(seconds: 1), List<(DateTime, void Function(KvEngine))> acts = const []}) {
  KvEngine play(KvRuleSetting s, void Function(int) raw) {
    final branch = events.first.branch;
    var t = events.map((e) => e.received).reduce((a, b) => a.isBefore(b) ? a : b);
    final g = KvEngine(KvGate('sim', const [1], KvAudit(null), now: () => t), now: () => t)..branches[branch] = KvBranch(branch, branch, lab: true);
    g.settings[code] = s.copy()..on = true;
    final q = [...events]..sort((a, b) => a.received.compareTo(b.received)), todo = [...acts]..sort((a, b) => a.$1.compareTo(b.$1));
    var i = 0, k = 0, count = 0;
    while (!t.isAfter(until)) {
      while (i < q.length && !q[i].received.isAfter(t)) {
        g.add(q[i++]);
      }
      while (k < todo.length && !todo[k].$1.isAfter(t)) {
        todo[k++].$2(g);
      }
      g.run();
      count += g.cases.where((c) => c.open).length;
      t = t.add(step);
    }
    raw(count);
    return g;
  }

  var raw = 0;
  final a = play(setting, (n) => raw = n);
  final b = play(setting.copy()..excusesOff.addAll(kvRuleOf[code]!.excuses.keys), (_) {});
  final keys = {for (final c in a.cases) c.key};
  return KvSimResult(a.cases, raw, a.notices.list.length, a.local.tasks.length, a.cases.where((c) => c.escalated).length, a.cases.where((c) => c.status == KvStatus.unknown).length, [
    for (final c in b.cases)
      if (!keys.contains(c.key)) c
  ]);
}
