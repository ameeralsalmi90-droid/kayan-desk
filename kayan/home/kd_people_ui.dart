// KAYAN DESK users: who may enter, with which role, in which branches and at what times, and what each person sees.
// The service checks everything again; hiding a button here is never the protection.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart' hide Dialog;
import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_plans_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_vision_ui.dart';
import 'package:flutter_hbb/desktop/pages/kd_wall_ui.dart';
import 'package:flutter_hbb/kayan/plans/kb_client.dart';

const _plus = '<path d="M12 4.500v15M4.500 12h15"/>';
const _x = '<path d="M5 5l14 14M19 5L5 19"/>';
const _days = [('أحد', 'Sun'), ('اثنين', 'Mon'), ('ثلاثاء', 'Tue'), ('أربعاء', 'Wed'), ('خميس', 'Thu'), ('جمعة', 'Fri'), ('سبت', 'Sat')];
String _clock(int m) => '${'${m ~/ 60}'.padLeft(2, '0')}:${'${m % 60}'.padLeft(2, '0')}';

/// Sends; when the service wants the password of the person who does this once more, asks for it and sends again.
Future<dynamic> kbSure(BuildContext context, KbPlans p, String path, Map body) async {
  try {
    return await p.post(path, body);
  } on KbError catch (e) {
    if (e.code != 'password_again' || !context.mounted) rethrow;
    final t = TextEditingController();
    final ok = await kvDialog<bool>(context, kdT('أكّد كلمة مرورك', 'Confirm your password'), width: 380, (context, set) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(kdT('هذه الخطوة تمنح صلاحيات واسعة.', 'This step gives wide rights.')),
          const SizedBox(height: 8),
          KvField(t, kdT('كلمة مرورك', 'Your password'), ltr: true, secret: true, width: 260),
        ]), actions: (context, set) => [KbAct(KdIcons.shield, kdT('تأكيد', 'Confirm'), main: true, () async { await p.post('/pos/stepup', {'password': t.text}); if (context.mounted) Navigator.pop(context, true); })]);
    t.dispose();
    if (ok != true) rethrow;
    return p.post(path, body);
  }
}

class KdPeople extends StatefulWidget {
  final KbPlans p;
  const KdPeople(this.p, {Key? key}) : super(key: key);
  @override
  State<KdPeople> createState() => _KdPeopleState();
}

class _KdPeopleState extends State<KdPeople> {
  Map? d;
  Object? err;
  int part = 0; // people, roles, log
  String find = '', user = '', role = '', only = '';
  final many = <String>{};
  KbPlans get p => widget.p;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await p.get('/pos/people');
      if (mounted) setState(() { d = r; err = null; });
    } catch (e) {
      if (mounted) setState(() => err = e);
    }
  }

  List get people => d!['people'];
  List get roles => d!['roles'];
  Map<String, String> get roleNames => {for (final r in roles) r['id']: kdT(r['ar'], r['en'])};
  Map<String, String> get branchNames => {for (final b in d!['branches']) b['id']: b['name']};
  Map<String, String> get permNames => {for (final g in d!['groups']) for (final x in g[3]) x[0]: kdT(x[1], x[2])};

  (String, Color) _state(Map m) => m['disabled'] == true
      ? (kdT('موقوف', 'Stopped'), kvGrey)
      : m['until'] != null && kbAt(m['until']).isBefore(DateTime.now())
          ? (kdT('انتهت مدته', 'Ended'), kvGrey)
          : m['ready'] != true
              ? (kdT('لم يدخل بعد', 'Not joined yet'), kvAmber)
              : m['inTime'] != true
                  ? (kdT('خارج وقته', 'Outside hours'), kvAmber)
                  : (m['sessions'] as List).isNotEmpty
                      ? (kdT('داخل الآن', 'Signed in'), kvGreen)
                      : (kdT('فعّال', 'Active'), kvGreen);

  @override
  Widget build(BuildContext context) {
    if (d == null) return Center(child: err == null ? const CircularProgressIndicator() : KvWhy(err!, again: _load));
    final c = KdColors.of(context), owner = d!['owner'] == true;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
          child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final (i, t) in [(0, kdT('الأشخاص (${people.length})', 'People (${people.length})')), (1, kdT('الأدوار (${roles.length})', 'Roles (${roles.length})')), if (owner) (2, kdT('سجل التغييرات', 'Changes'))]) ChoiceChip(visualDensity: VisualDensity.compact, label: Text(t), selected: part == i, onSelected: (_) => setState(() => part = i)),
            if (part == 0) KdBtn(icon: _plus, main: true, text: kdT('مستخدم جديد', 'New user'), onTap: () => _edit(null)),
            if (part == 1 && owner) KdBtn(icon: _plus, main: true, text: kdT('دور جديد', 'New role'), onTap: () => _role(null)),
            KdIconButton(icon: KdIcons.refresh, label: kdT('تحديث', 'Refresh'), color: c.accentText, size: 16, onTap: _load),
            if (part == 0 && many.isNotEmpty) ..._bulk(),
          ])),
      Expanded(child: switch (part) { 0 => _list(c), 1 => _roles(c, owner), _ => _log(c) }),
    ]);
  }

  // ---------- people ----------
  List<Widget> _bulk() {
    Future<void> go(Map set) async {
      final r = await kbSure(context, p, '/pos/people/many', {'users': many.toList(), 'set': set});
      kvSay(kdT('طُبّق على ${r['done']} مستخدم', 'Applied to ${r['done']} users'));
      many.clear();
      await _load();
    }

    return [
      KvPill(kdT('${many.length} محدد', '${many.length} chosen'), kdCardGold),
      KvDrop<String>(value: '', width: 150, items: {'': kdT('تغيير الدور إلى…', 'Change role to…'), for (final e in roleNames.entries) if (e.key != 'owner') e.key: e.value}, onPick: (v) => v.isEmpty ? null : go({'role': v}).catchError(kvSay)),
      KbAct(KdIcons.eyeOff, kdT('إيقاف', 'Stop'), () => go({'disabled': true})),
      KbAct(KdIcons.target, kdT('تفعيل', 'Switch on'), () => go({'disabled': false})),
      TextButton(onPressed: () => setState(many.clear), child: Text(kdT('إلغاء التحديد', 'Clear'))),
    ];
  }

  Widget _list(KdColors c) {
    final l = [
      for (final m in people)
        if ((find.isEmpty || '${m['display']} ${m['user']}'.toLowerCase().contains(find.toLowerCase())) && (only.isEmpty || m['role'] == only)) m
    ];
    final m = people.where((m) => m['user'] == user).firstOrNull ?? l.firstOrNull;
    return LayoutBuilder(builder: (context, b) {
      final list = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: SizedBox(height: 32, child: TextField(onChanged: (v) => setState(() => find = v), style: const TextStyle(fontSize: 13.5), decoration: InputDecoration(isDense: true, hintText: kdT('بحث بالاسم', 'Search by name'), contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)))))),
          const SizedBox(width: 6),
          KvDrop<String>(value: only, width: 124, items: {'': kdT('كل الأدوار', 'All roles'), ...roleNames}, onPick: (v) => setState(() => only = v)),
        ]),
        const SizedBox(height: 6),
        Expanded(
            child: ListView(children: [
          for (final x in l)
            KvRow('${x['display']}',
                sub: '${roleNames[x['role']] ?? x['role']} · ${(x['branches'] as List).contains('*') ? kdT('كل الفروع', 'All branches') : (x['branches'] as List).map((b) => branchNames[b] ?? b).join('، ')}',
                on: x['user'] == m?['user'],
                lead: Row(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(width: 26, child: Checkbox(visualDensity: VisualDensity.compact, value: many.contains(x['user']), onChanged: x['user'] == d!['me'] ? null : (v) => setState(() => v! ? many.add(x['user']) : many.remove(x['user'])))),
                  CircleAvatar(radius: 14, backgroundColor: c.select, child: Text('${x['display']}'.characters.first, style: TextStyle(fontSize: 13, color: c.accentText))),
                ]),
                end: [KvPill(_state(x).$1, _state(x).$2)],
                onTap: () => setState(() => user = x['user'])),
          if (l.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text(kdT('لا نتائج', 'Nothing found'), textAlign: TextAlign.center)),
        ])),
      ]);
      return Padding(
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(width: b.maxWidth < 800 ? b.maxWidth * .45 : 390, child: KvCard(fill: true, child: list)),
            const SizedBox(width: 8),
            Expanded(child: m == null ? const SizedBox() : _person(c, m)),
          ]));
    });
  }

  Widget _person(KdColors c, Map m) {
    final self = m['user'] == d!['me'], can = !self && (d!['owner'] == true || m['base'] != 'owner'), h = m['hours'], s = m['sessions'] as List;
    final (w, col) = _state(m);
    return KvCard(
        fill: true,
        title: '${m['display']}',
        end: [KvPill(w, col)],
        child: ListView(children: [
          Wrap(spacing: 8, runSpacing: 6, children: [
            if (can) KdBtn(icon: KdIcons.gear, main: true, text: kdT('تعديل', 'Edit'), onTap: () => _edit(m)),
            if (can) KdBtn(icon: KdIcons.paste, text: kdT('نسخة لمستخدم جديد', 'Copy to a new user'), onTap: () => _edit(null, like: m)),
            if (can && m['disabled'] != true) KbAct(KdIcons.link, m['ready'] == true ? kdT('رمز لتغيير كلمة المرور', 'Code for a new password') : kdT('رمز الدعوة', 'Invitation code'), () => _invite(m)),
            if (can) KbAct(m['disabled'] == true ? KdIcons.target : KdIcons.eyeOff, m['disabled'] == true ? kdT('تفعيل', 'Switch on') : kdT('إيقاف', 'Stop'), () async { await kbSure(context, p, '/pos/people/save', {'user': m['user'], 'disabled': m['disabled'] != true, 'rev': m['rev']}); await _load(); }),
            if (self) KvPill(kdT('هذا حسابك. يعدّله مالك آخر.', 'This is you. Another owner changes it.'), kvGrey),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 18, runSpacing: 6, children: [
            for (final (t, v) in [
              (kdT('اسم الدخول', 'User name'), '${m['user']}'),
              (kdT('الدور', 'Role'), '${roleNames[m['role']]}'),
              (kdT('الفروع', 'Branches'), (m['branches'] as List).contains('*') ? kdT('كل الفروع', 'All') : (m['branches'] as List).map((b) => branchNames[b] ?? b).join('، ')),
              (kdT('الكاميرات', 'Cameras'), m['channels'] == null ? kdT('كل كاميرات فروعه', 'All in the branches') : kdT('${(m['channels'] as List).length} محددة', '${(m['channels'] as List).length} chosen')),
              (kdT('ينتهي', 'Ends'), m['until'] == null ? kdT('دون نهاية', 'No end') : kvDay(kbAt(m['until']))),
              (kdT('أوقات الدخول', 'Hours'), h == null ? kdT('أي وقت', 'Any time') : '${_clock(h['from'])} - ${_clock(h['to'])} · ${(h['days'] as List).map((i) => kdT(_days[i].$1, _days[i].$2)).join('، ')}'),
            ])
              KvLabel(t, Text(v, style: TextStyle(fontSize: 14, color: c.ink))),
          ]),
          const Divider(height: 20),
          Text(kdT('ماذا يستطيع هذا المستخدم؟', 'What can this person do?'), style: TextStyle(fontWeight: FontWeight.w500, color: c.accentText)),
          const SizedBox(height: 4),
          _sees(c, Map<String, dynamic>.from(m['effective'])),
          Text(kdT('هذه صلاحيته كشخص. تحتاج الكاميرات أيضاً أن تكون ضمن الباقة وأن يكون للفرع تصريح ساري.', 'These are the person’s rights. Cameras also need to be in the plan, and the branch needs a valid permit.'), style: TextStyle(fontSize: 12, height: 1.6, color: c.muted)),
          const Divider(height: 20),
          Row(children: [Expanded(child: Text(kdT('الأجهزة الداخل منها الآن', 'Where the person is signed in'), style: TextStyle(fontWeight: FontWeight.w500, color: c.accentText))), if (s.isNotEmpty && !self) KbAct(_x, kdT('إخراج من الكل', 'Sign out everywhere'), () async { await p.post('/pos/people/end', {'user': m['user']}); await _load(); })]),
          if (s.isEmpty) Text(kdT('لا توجد جلسة مفتوحة', 'No open session'), style: TextStyle(color: c.muted)),
          for (final x in s) KvRow('${x['device'] ?? kdT('جهاز غير معروف', 'Unknown device')}', sub: kdT('دخل ${kvDay(kbAt(x['made']))} · آخر نشاط ${kvAgo(DateTime.now().difference(kbAt(x['seen'] ?? x['made'])))}', 'Signed in ${kvDay(kbAt(x['made']))} · last seen ${kvAgo(DateTime.now().difference(kbAt(x['seen'] ?? x['made'])))}'), end: [if (!self) KbAct(_x, kdT('إخراج', 'Sign out'), () async { await p.post('/pos/people/end', {'user': m['user'], 'session': x['id']}); await _load(); })]),
        ]));
  }

  Widget _sees(KdColors c, Map<String, dynamic> eff) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final g in d!['groups'])
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 118, child: Text(kdT(g[1], g[2]), style: TextStyle(fontSize: 13, color: c.muted))),
                Expanded(
                    child: Wrap(spacing: 10, runSpacing: 3, children: [
                  for (final x in g[3])
                    () {
                      final from = eff[x[0]], yes = from != null;
                      return Tooltip(
                          message: from == 'added' ? kdT('مضافة لهذا الشخص', 'Added for this person') : from == 'temporary' ? kdT('مؤقتة', 'Temporary') : yes ? kdT('من الدور', 'From the role') : kdT('غير متاحة', 'Not allowed'),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(yes ? Icons.check : Icons.close, size: 14, color: yes ? (from == 'role' ? kvGreen : kdCardGold) : kvGrey),
                            const SizedBox(width: 3),
                            Text(kdT(x[1], x[2]), style: TextStyle(fontSize: 13, color: yes ? c.ink : c.muted)),
                          ]));
                    }(),
                ])),
              ])),
      ]);

  Future<void> _invite(Map m) async {
    final r = await kbSure(context, p, '/pos/people/invite', {'user': m['user']});
    if (!mounted) return;
    await kvDialog(context, kdT('رمز دخول «${m['display']}»', 'Code for "${m['display']}"'), width: 430, (context, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SelectableText('${r['code']}', textAlign: TextAlign.center, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: 1.5, color: KdColors.of(context).ink)),
          const SizedBox(height: 8),
          Text(kdT('رمز المنشأة: ${p.who!['org']['id']}\nيختار الشخص كلمة مروره بنفسه من «لدي رمز دعوة». الرمز يعمل مرة واحدة خلال 48 ساعة، ولا يظهر مرة ثانية.', 'Company code: ${p.who!['org']['id']}\nThe person chooses the password alone under "I have an invitation code". It works once within 48 hours and is not shown again.'), style: const TextStyle(height: 1.7)),
        ]), actions: (context, set) => [KdBtn(icon: KdIcons.copy, main: true, text: kdT('نسخ', 'Copy'), onTap: () { Clipboard.setData(ClipboardData(text: '${r['code']}')); kvSay(kdT('نُسخ الرمز', 'Copied')); })]);
    await _load();
  }

  Future<void> _edit(Map? m, {Map? like}) {
    final from = m ?? like, name = TextEditingController(text: m == null ? '' : '${m['display']}'), login = TextEditingController(text: m == null ? '' : '${m['user']}');
    var r = '${from?['role'] ?? 'cashier'}', all = from == null ? branchNames.length <= 1 : (from['branches'] as List).contains('*');
    final br = <String>{for (final b in from?['branches'] ?? const []) if (b != '*') '$b'}, add = <String>{...(from?['add'] as List? ?? const []).cast<String>()}, deny = <String>{...(from?['deny'] as List? ?? const []).cast<String>()};
    Set<String>? ch = from?['channels'] == null ? null : {...(from!['channels'] as List).cast<String>()};
    var until = from?['until'] == null ? null : kbAt(from!['until']);
    var timed = from?['hours'] != null, a = (from?['hours']?['from'] ?? 480) as int, z = (from?['hours']?['to'] ?? 960) as int;
    final days = <int>{...((from?['hours']?['days'] as List?)?.cast<int>() ?? const [0, 1, 2, 3, 4])};
    final mine = {...(d!['mine'] as List).cast<String>()}, owner = d!['owner'] == true;
    final cams = {for (final s in kvNow?.sources ?? const []) for (final c in s.channels) c.id: '${s.name} · ${c.name}', for (final x in ch ?? const <String>{}) if (!(kvNow?.sources ?? const []).any((s) => s.channels.any((c) => c.id == x))) x: kdT('كاميرا على جهاز آخر', 'Camera on another computer')};
    return kvDialog(context, m == null ? kdT('مستخدم جديد', 'New user') : kdT('تعديل «${m['display']}»', 'Edit "${m['display']}"'), width: 800, height: 760, (context, set) {
      final c = KdColors.of(context), ro = roles.firstWhere((x) => x['id'] == r, orElse: () => roles.last), base = {...(ro['perms'] as List).cast<String>()}, isOwner = ro['base'] == 'owner';
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [
          KvField(name, kdT('الاسم', 'Name'), width: 190),
          if (m == null) KvField(login, kdT('اسم الدخول (إنجليزي)', 'User name'), ltr: true, width: 170),
          KvDrop<String>(label: kdT('الدور', 'Role'), width: 170, value: r, items: {for (final e in roleNames.entries) if (owner || e.key != 'owner') e.key: e.value}, onPick: (v) => set(() { r = v; add.clear(); deny.clear(); })),
          if (!isOwner)
            KvLabel(kdT('ينتهي الوصول', 'Access ends'), Row(mainAxisSize: MainAxisSize.min, children: [
              KdBtn(icon: KdIcons.history, text: until == null ? kdT('دون نهاية', 'No end') : kvDay(until!), onTap: () async { final x = await showDatePicker(context: context, initialDate: until ?? DateTime.now().add(const Duration(days: 30)), firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 1825))); if (x != null) set(() => until = DateTime(x.year, x.month, x.day, 23, 59)); }),
              if (until != null) KdIconButton(icon: _x, label: kdT('دون نهاية', 'No end'), color: c.muted, size: 12, onTap: () => set(() => until = null)),
            ])),
        ]),
        const SizedBox(height: 10),
        if (isOwner)
          Text(kdT('المالك يملك كل الصلاحيات والفروع دون مدة. امنح هذا الدور لشريك تثق به فقط.', 'An owner has every right and branch, without an end. Give this role only to a partner you trust.'), style: const TextStyle(color: kvAmber, height: 1.6))
        else ...[
          KvLabel(kdT('الفروع', 'Branches'), Wrap(spacing: 6, runSpacing: 4, children: [
            FilterChip(visualDensity: VisualDensity.compact, label: Text(kdT('كل الفروع، والجديدة أيضاً', 'All, and new ones too')), selected: all, onSelected: (v) => set(() => all = v)),
            for (final b in branchNames.entries) FilterChip(visualDensity: VisualDensity.compact, label: Text(b.value), selected: all || br.contains(b.key), onSelected: all ? null : (v) => set(() => v ? br.add(b.key) : br.remove(b.key))),
          ])),
          if (cams.isNotEmpty) ...[
            const SizedBox(height: 8),
            KvLabel(kdT('الكاميرات', 'Cameras'), Wrap(spacing: 6, runSpacing: 4, children: [
              FilterChip(visualDensity: VisualDensity.compact, label: Text(kdT('كل كاميرات فروعه', 'All in the branches')), selected: ch == null, onSelected: (v) => set(() => ch = v ? null : {})),
              if (ch != null) for (final x in cams.entries) FilterChip(visualDensity: VisualDensity.compact, label: Text(x.value), selected: ch!.contains(x.key), onSelected: (v) => set(() => v ? ch!.add(x.key) : ch!.remove(x.key))),
            ])),
          ],
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            KvSwitch(kdT('تحديد أوقات الدخول', 'Limit the hours'), timed, (v) => set(() => timed = v)),
            if (timed) ...[
              KvDrop<int>(value: a, width: 88, items: {for (var i = 0; i < 1440; i += 30) i: _clock(i), a: _clock(a)}, onPick: (v) => set(() => a = v)),
              Text(kdT('إلى', 'to')),
              KvDrop<int>(value: z, width: 88, items: {for (var i = 0; i <= 1440; i += 30) i: _clock(i), z: _clock(z)}, onPick: (v) => set(() => z = v)),
              for (var i = 0; i < 7; i++) FilterChip(visualDensity: VisualDensity.compact, showCheckmark: false, label: Text(kdT(_days[i].$1, _days[i].$2)), selected: days.contains(i), onSelected: (v) => set(() => v ? days.add(i) : days.remove(i))),
            ],
          ]),
          if (timed && z < a) Text(kdT('وردية ليلية: تنتهي في اليوم التالي.', 'A night shift: it ends on the next day.'), style: TextStyle(fontSize: 12, color: c.muted)),
          const Divider(height: 20),
          Text(kdT('الصلاحيات: اضغط لإضافة صلاحية فوق الدور أو لمنعها عن هذا الشخص وحده', 'Rights: press to add one on top of the role, or to take it from this person only'), style: TextStyle(fontSize: 12.5, color: c.muted)),
          _pick(c, (x) => add.contains(x) || (base.contains(x) && !deny.contains(x)), (x) => base.contains(x), (x) => owner || mine.contains(x), (x, v) => set(() { if (base.contains(x)) { v ? deny.remove(x) : deny.add(x); } else { v ? add.add(x) : add.remove(x); } })),
        ],
      ]);
    }, actions: (context, set) => [
          KbAct(KdIcons.target, kdT('حفظ', 'Save'), main: true, () async {
            final own = roles.firstWhere((x) => x['id'] == r)['base'] == 'owner';
            if (!own && !all && br.isEmpty) throw const KbError('branches');
            final u = login.text.trim().toLowerCase();
            await kbSure(context, p, '/pos/people/save', {
              if (m == null) 'create': true, if (m != null) 'rev': m['rev'], 'user': u, 'display': name.text.trim(), 'role': r, 'branches': own || all ? ['*'] : br.toList(), //
              'channels': own ? null : ch?.toList(), 'add': own ? [] : add.toList(), 'deny': own ? [] : deny.toList(),
              if (own || until == null) 'until': null else if (until!.millisecondsSinceEpoch != from?['until']) 'until': until!.millisecondsSinceEpoch, 'hours': own || !timed ? null : {'from': a, 'to': z, 'days': days.toList()},
            });
            await _load();
            if (!context.mounted) return;
            Navigator.pop(context);
            if (!mounted) return;
            setState(() => user = u);
            if (m == null) await _invite(people.firstWhere((x) => x['user'] == u));
          })
        ]);
  }

  Widget _pick(KdColors c, bool Function(String) on, bool Function(String) base, bool Function(String) can, void Function(String, bool) set) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final g in d!['groups'])
          Padding(
              padding: const EdgeInsets.only(top: 6),
              child: KvLabel(kdT(g[1], g[2]), Wrap(spacing: 6, runSpacing: 4, children: [
                for (final x in g[3])
                  Tooltip(
                      message: !can(x[0]) ? const KbError('more_than_you').text(kdIsAr()) : x.length > 3 ? kdT('صلاحية حساسة', 'A sensitive right') : '',
                      child: FilterChip(
                          visualDensity: VisualDensity.compact,
                          avatar: x.length > 3 ? KdIcon(KdIcons.shield, size: 14, color: kdCardGold) : null,
                          label: Text(kdT(x[1], x[2])),
                          selected: on(x[0]),
                          side: on(x[0]) != base(x[0]) ? const BorderSide(color: kdCardGold, width: 1.6) : null,
                          onSelected: can(x[0]) ? (v) => set(x[0], v) : null)),
              ]))),
      ]);

  // ---------- roles ----------
  Widget _roles(KdColors c, bool owner) => ListView(padding: const EdgeInsets.all(12), children: [
        LayoutBuilder(
            builder: (context, b) => Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final r in roles)
                    SizedBox(
                        width: b.maxWidth > 800 ? (b.maxWidth - 8) / 2 : b.maxWidth,
                        child: KvCard(
                            title: kdT(r['ar'], r['en']),
                            end: [
                              KvPill(kdT('${r['people']} مستخدم', '${r['people']} people'), kvGrey),
                              if (r['builtin'] == true) Padding(padding: const EdgeInsetsDirectional.only(start: 6), child: KvPill(kdT('أساسي', 'Built in'), kdCardGold)),
                              if (owner && r['id'] != 'owner') TextButton(onPressed: () => _role(r), child: Text(r['builtin'] == true ? kdT('دور مشابه', 'Make one like it') : kdT('تعديل', 'Edit'))),
                            ],
                            child: Text((r['perms'] as List).map((x) => permNames[x] ?? x).join(kdIsAr() ? '، ' : ', '), style: TextStyle(fontSize: 13, height: 1.6, color: c.ink)))),
                ])),
      ]);

  Future<void> _role(Map? r) {
    final fresh = r == null || r['builtin'] == true, on = {...?(r?['perms'] as List?)?.cast<String>()}, name = TextEditingController(text: fresh ? '' : '${r['name']}');
    final ceil = TextEditingController(text: '${((r?['ceiling_minor'] ?? 0) as num) / 100}'.replaceAll(RegExp(r'\.0$'), ''));
    return kvDialog(context, fresh ? kdT('دور جديد', 'New role') : kdT('تعديل الدور', 'Edit the role'), width: 760, (context, set) {
      final c = KdColors.of(context);
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [KvField(name, kdT('اسم الدور', 'Name of the role'), width: 200), if (on.contains('approve')) KvField(ceil, kdT('أعلى مبلغ يعتمده (ريال)', 'Highest approval (SAR)'), ltr: true, width: 170)]),
        _pick(c, on.contains, on.contains, (_) => true, (x, v) => set(() => v ? on.add(x) : on.remove(x))),
        if (!fresh && (r['people'] as int) > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Text(kdT('ينطبق التعديل فوراً على ${r['people']} مستخدم.', 'The change applies at once to ${r['people']} people.'), style: const TextStyle(color: kvAmber))),
        if (!fresh) for (final h in (r['history'] as List).reversed.take(5)) KvRow(kdT('النسخة ${h['rev']}: ${h['name']}', 'Revision ${h['rev']}: ${h['name']}'), sub: '${(h['perms'] as List).length} ${kdT('صلاحية', 'rights')} · ${kvDay(kbAt(h['at']))}', end: [KbAct(KdIcons.history, kdT('استعادة', 'Restore'), () async { await kbSure(context, p, '/pos/people/role', {'id': r['id'], 'rev': r['rev'], 'restore': h['rev']}); await _load(); if (context.mounted) Navigator.pop(context); })]),
      ]);
    }, actions: (context, set) => [
          if (!fresh) KbAct(_x, kdT('حذف الدور', 'Remove the role'), () async { await p.post('/pos/people/role', {'id': r['id'], 'remove': true}); await _load(); if (context.mounted) Navigator.pop(context); }),
          KbAct(KdIcons.target, kdT('حفظ', 'Save'), main: true, () async {
            await kbSure(context, p, '/pos/people/role', {if (!fresh) 'id': r['id'], if (!fresh) 'rev': r['rev'], if (fresh && r != null) 'base': r['base'], 'name': name.text.trim(), 'perms': on.toList(), 'ceiling_minor': ((double.tryParse(ceil.text.trim()) ?? 0) * 100).round()});
            await _load();
            if (context.mounted) Navigator.pop(context);
          })
        ]);
  }

  // ---------- log ----------
  String _act(Map e) => switch ('${e['action']}') {
        'member-new' || 'member' => kdT('أضاف ${e['user']}', 'Added ${e['user']}'), 'member-change' => kdT('عدّل ${e['user']}', 'Changed ${e['user']}'), 'member-invite' => kdT('أنشأ رمز دعوة لـ ${e['user']}', 'Made a code for ${e['user']}'), //
        'member-joined' => kdT('اختار كلمة مروره', 'Chose the password'), 'role-new' => kdT('أنشأ الدور ${e['name']}', 'Made the role ${e['name']}'), 'role-change' => kdT('عدّل الدور ${e['name']}', 'Changed the role ${e['name']}'), 'role-remove' => kdT('حذف الدور ${e['name']}', 'Removed the role ${e['name']}'),
        'session-end' => kdT('أُنهيت جلسة ${e['user']}', 'Ended a session of ${e['user']}'), 'login' => kdT('دخول', 'Signed in'), 'login-failed' => kdT('محاولة دخول فاشلة', 'Failed sign-in'), _ => '${e['action']}'
      };
  String _diff(Map e) {
    final x = e['diff'] as Map?;
    if (x == null) return [if ((e['more'] as List?)?.isNotEmpty ?? false) '+ ${(e['more'] as List).map((k) => permNames[k] ?? k).join('، ')}', if ((e['less'] as List?)?.isNotEmpty ?? false) '- ${(e['less'] as List).map((k) => permNames[k] ?? k).join('، ')}'].join('   ');
    String v(String k, Object? o) => switch (k) {
          'role' => roleNames[o] ?? '${o ?? '-'}', 'disabled' => o == true ? kdT('موقوف', 'stopped') : kdT('فعّال', 'active'), 'until' => o == null ? kdT('دون نهاية', 'no end') : kvDay(kbAt(o)), //
          'branches' => o == null ? '-' : (o as List).contains('*') ? kdT('الكل', 'all') : o.map((b) => branchNames[b] ?? b).join('، '), 'add' || 'deny' => o == null || (o as List).isEmpty ? '-' : o.map((b) => permNames[b] ?? b).join('، '),
          'channels' => o == null ? kdT('الكل', 'all') : '${(o as List).length}', 'hours' => o == null ? kdT('أي وقت', 'any time') : '${_clock((o as Map)['from'])}-${_clock(o['to'])}', _ => '$o'
        };
    const n = {'role': ('الدور', 'Role'), 'branches': ('الفروع', 'Branches'), 'channels': ('الكاميرات', 'Cameras'), 'add': ('إضافات', 'Added'), 'deny': ('ممنوعات', 'Denied'), 'until': ('النهاية', 'End'), 'hours': ('الأوقات', 'Hours'), 'disabled': ('الحالة', 'State')};
    final first = e['action'] == 'member-new';
    return [for (final k in x.keys) if (!first || '${v(k, x[k][1])}' != '-' && k != 'disabled') '${kdT(n[k]?.$1 ?? k, n[k]?.$2 ?? k)}: ${first ? '' : '${v(k, x[k][0])} ← '}${v(k, x[k][1])}'].join('  ·  ');
  }

  Widget _log(KdColors c) => Padding(
      padding: const EdgeInsets.all(12),
      child: KvCard(
          fill: true,
          title: kdT('من غيّر ماذا ومتى', 'Who changed what, and when'),
          child: ListView(children: [
            for (final e in d!['log']) KvRow('${'${e['who']}'.split(':').last}: ${_act(e)}', sub: _diff(e), end: [Text('${kvDay(kbAt(e['at']))} ${kvTime(kbAt(e['at']), sec: false)}', style: TextStyle(fontSize: 12, color: c.muted))]),
          ])));
}
