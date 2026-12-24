// KAYAN VISION: KAYAN EDGE, the part that works. It holds the cameras, opens and shares streams, looks at the pictures
// that may be looked at, feeds the rules and keeps everything in its own folder. The windows only ask it.
// It lives inside KAYAN DESK, starts only when the module is on and its page is opened, and stops completely.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'kv_analysis.dart' hide KvView;
import 'kv_analysis.dart' as look show KvView;
import 'kv_builder.dart';
import 'kv_business.dart';
import 'kv_codec.dart';
import 'kv_core.dart';
import 'kv_engine.dart';
import 'kv_events.dart';
import 'kv_inbox.dart';
import 'kv_incident.dart';
import 'kv_lab.dart';
import 'kv_onvif.dart';
import 'kv_owner.dart';
import 'kv_ready.dart';
import 'kv_rtsp.dart';
import 'kv_stream.dart';

/// Every part has its own switch. Turning one off leaves the others, and all settings, as they are.
const kvFeatures = {
  'live': ('العرض الحي', 'Live view'),
  'playback': ('الاسترجاع', 'Playback'),
  'analysis': ('التحليل المحلي للأماكن', 'Local analysis of places'),
  'rules': ('القواعد الذكية', 'Smart rules'),
  'connectors': ('موصلات أنظمة كيان', 'KAYAN system connectors'),
  'lab': ('المختبر', 'Laboratory'),
};

/// Roles are sets of rights. None of them brings a permit, and only the first two may look at pictures at all.
const kvRoles = {
  'owner': ('المالك', 'Owner', {KvPerm.live, KvPerm.playback, KvPerm.review, KvPerm.rules, KvPerm.devices, KvPerm.privacy, KvPerm.tasks, KvPerm.approve, KvPerm.health, KvPerm.owner, KvPerm.emergency}),
  'branch_manager': ('مدير الفرع', 'Branch manager', {KvPerm.live, KvPerm.review, KvPerm.tasks, KvPerm.rules, KvPerm.health}),
  'zone_lead': ('مسؤول التعبئة', 'Refill lead', {KvPerm.tasks}),
  'technician': ('الفني', 'Technician', {KvPerm.health}),
};

/// One reader's hold on a stream. Two readers of the same picture share one connection to the camera.
class KvView {
  final KvSource source;
  final KvChannel channel;
  final KvStream stream;
  final bool main;
  final KvSession who;
  final String key;
  bool closed = false;

  /// why it was taken away
  KvRefused? taken;
  KvView._(this.source, this.channel, this.stream, this.main, this.who, this.key);
  bool get archive => stream.isArchive;
}

class KvService extends ChangeNotifier {
  final Directory dir;
  final KvSecrets secrets;
  final String tenant;
  late final KvAudit audit;
  late final KvGate gate;
  late final KvEngine engine;
  late final KvInbox inbox;
  late final KvEmergency emergency;
  late final KvBooks books;
  late KvSession me;
  String role = 'owner';

  /// true: the cameras open only for somebody who signed in with a KAYAN user of the company
  bool needSign = false;
  String? member;
  final sources = <KvSource>[];
  final zones = <KvZone>[];
  final layouts = <KvLayout>[];
  final features = <String, bool>{for (final f in kvFeatures.keys) f: f == 'live'};
  final watching = <String>{};
  final _streams = <String, KvStream>{};
  final _views = <KvView>{};
  final _luma = <String, List<Uint8List>>{};
  final _lastLook = <String, DateTime>{};
  final _view = <String, String>{};
  final _said = <String, String>{};
  Timer? _tick, _save;
  bool _open = true, _run = false;
  KvLab? _lab, _lab2;

  /// how many decoders this computer is asked to run at most: a small picture counts 1, a large one 4
  final int budget;

  KvService._(this.dir, this.secrets, this.tenant, this.budget);

  static Future<KvService> open(Directory dir, {KvSecrets? secrets, String tenant = 'local', int? budget}) async {
    if (!dir.existsSync()) dir.createSync(recursive: true);
    final s = KvService._(dir, secrets ?? KvWindowsSecrets(), tenant, budget ?? min(44, max(8, Platform.numberOfProcessors * 2)));
    final r = Random.secure();
    var key = s.secrets.get('$tenant/key');
    if (key == null) s.secrets.put('$tenant/key', key = base64.encode(List.generate(32, (_) => r.nextInt(256))));
    s.audit = KvAudit(File('${dir.path}/audit.log'));
    s.gate = KvGate(tenant, base64.decode(key), s.audit);
    s.engine = KvEngine(s.gate);
    s.inbox = KvInbox(s.engine);
    s.emergency = KvEmergency(s.gate);
    s.books = KvBooks(s.gate);
    s.me = s.gate.open(s.gate.issue('owner', kvRoles['owner']!.$3));
    s._load();
    s.gate.changed.add(s.recheck);
    s._tick = Timer.periodic(const Duration(seconds: 1), (_) => s._second());
    return s;
  }

  File get _file => File('${dir.path}/state.json');

  void _load() {
    if (!_file.existsSync()) return;
    try {
      final j = jsonDecode(_file.readAsStringSync());
      if (j['v'] != 1) return;
      (j['features'] as Map).forEach((k, v) => features.containsKey(k) ? features[k] = v == true : null);
      needSign = j['needSign'] == true;
      if (needSign) me = gate.open(gate.issue('nobody', const {}));
      sources.addAll([for (final x in j['sources']) KvSource.of(x)]);
      zones.addAll([for (final x in j['zones']) KvZone.of(x)]);
      layouts.addAll([for (final x in j['layouts']) KvLayout.of(x)]);
      gate.approvals.addAll([for (final x in j['approvals']) KvApproval.of(x)]);
      for (final b in j['branches']) {
        engine.branches[b[0]] = KvBranch(b[0], b[1], lab: b[2]);
      }
      engine.load(j['engine']);
      if (j['books'] != null) books.load(j['books']);
    } catch (e) {
      // a damaged file is set aside, never overwritten
      _file.renameSync('${dir.path}/state-${DateTime.now().millisecondsSinceEpoch}.bad.json');
      audit.add('system', 'state.damaged', '');
    }
  }

  void save() {
    for (final b in engine.branches.keys) {
      books.roll(b, engine.events(b));
    }
    final t = File('${dir.path}/state.tmp');
    t.writeAsStringSync(
        jsonEncode({
          'v': 1,
          'features': features,
          'needSign': needSign,
          'sources': [for (final s in sources) if (!s.lab) s.toJson()],
          'zones': [for (final z in zones) z.toJson()],
          'layouts': [for (final l in layouts) l.toJson()],
          'approvals': [for (final a in gate.approvals) a.toJson()],
          'branches': [for (final b in engine.branches.values) [b.id, b.name, b.lab]],
          'engine': engine.save(),
          'books': books.toJson()
        }),
        flush: true);
    t.renameSync(_file.path);
  }

  void touch() {
    if (!_open) return;
    _save ??= Timer(const Duration(seconds: 5), () {
      _save = null;
      if (_open) save();
    });
    notifyListeners();
  }

  Future<void> close() async {
    if (!_open) return;
    _tick?.cancel();
    _save?.cancel();
    stopAll();
    await stopLab();
    await inbox.stop();
    save();
    _open = false;
    gate.changed.clear();
    dispose();
  }

  /// Every picture, worker and connection ends; settings and cases stay.
  void stopAll() {
    watching.clear();
    for (final v in List.of(_views)) {
      drop(v);
    }
  }

  int get openStreams => _streams.length;

  // ---- may I

  void _on(String f) {
    if (features[f] != true) throw KvRefused('off', '«${kvFeatures[f]!.$1}» متوقف من إعدادات الكاميرات', '"${kvFeatures[f]!.$2}" is switched off in the camera settings');
  }

  void feature(String f, bool v) {
    gate.need(me, KvPerm.devices);
    features[f] = v;
    audit.add(me.user, 'feature.$f.${v ? 'on' : 'off'}', '');
    if (f == 'rules' && !v) engine.notices.cancel({for (final c in engine.cases) c.id});
    if (f == 'analysis' && !v) unwatchAll();
    if (f == 'connectors') v ? inbox.start().then((_) => touch()) : inbox.stop();
    recheck();
    touch();
  }

  /// Something was taken away somewhere: every open picture asks again and closes by itself if the answer is no.
  void recheck() {
    for (final v in List.of(_views)) {
      try {
        _need(v.who, v.source, v.channel, v.archive);
      } on KvRefused catch (e) {
        v.taken = e;
        drop(v);
      }
    }
    if (_open) notifyListeners();
  }

  void _need(KvSession who, KvSource s, KvChannel c, bool archive) {
    _on(archive ? 'playback' : 'live');
    gate.need(who, archive ? KvPerm.playback : KvPerm.live, branch: s.branch, channel: c.id);
    gate.needSource(who, s);
    gate.needPermit(who, archive ? KvUse.playback : KvUse.live, s.branch, lab: s.lab);
    if (s.kind == KvKind.battery || s.kind == KvKind.vendor) {
      throw const KvRefused('kind', 'هذا النوع لا يعطي بثاً مفتوحاً. يحتاج تكاملاً رسمياً من الشركة المصنّعة', 'This kind gives no open stream. It needs the maker’s official integration');
    }
  }

  /// The rights of a company user, as the server gave them. Null: signed out, and then the switch above decides.
  void useMember(String? user, {Iterable<String> perms = const [], Iterable<String>? branches, Iterable<String>? channels}) {
    final mine = {for (final p in KvPerm.values) if (perms.contains('vision.${p.name}')) p};
    final b = branches == null || branches.contains('*') ? null : branches.toSet(), c = channels?.toSet();
    bool same(Set? x, Set? y) => x == y || x != null && y != null && x.length == y.length && x.containsAll(y);
    if (user == member && user != null && same(me.perms, mine) && same(me.branches, b) && same(me.channels, c) && gate.now().isBefore(me.until.subtract(const Duration(hours: 1)))) return;
    if (user == member && user == null) return;
    final old = me;
    member = user;
    me = user != null
        ? gate.open(gate.issue(user, mine, branches: b, channels: c))
        : gate.open(needSign ? gate.issue('nobody', const {}) : gate.issue('owner', kvRoles['owner']!.$3));
    role = user == null ? 'owner' : 'member';
    gate.revoke(old.user, keep: me);
    if (watching.isNotEmpty && !gate.may(me, KvPerm.devices)) unwatchAll();
    touch();
  }

  void setNeedSign(bool v) {
    gate.need(me, KvPerm.privacy);
    if (!v && needSign && member == null) return;
    needSign = v;
    audit.add(me.user, 'sign-in.${v ? 'on' : 'off'}', '');
    if (v && member == null) {
      final old = me;
      me = gate.open(gate.issue('nobody', const {}));
      gate.revoke(old.user, keep: me);
    }
    save();
    touch();
  }

  void switchRole(String r) {
    // the person at this Windows account is the owner; trying another role is a laboratory exercise
    if (!kvLabAllowed) throw const KvRefused('no-lab', 'تجربة الأدوار في نسخة المختبر فقط', 'Roles can be tried only in the laboratory build');
    final old = me;
    final x = kvRoles[r]!;
    role = r;
    me = gate.open(gate.issue(r, x.$3, branches: r == 'owner' ? null : {'lab-1'}));
    gate.revoke(old.user, keep: me);
    touch();
  }

  // ---- pictures

  KvSource? sourceOf(String channel) => sources.where((s) => s.channels.any((c) => c.id == channel)).firstOrNull;
  KvChannel? channel(String id) => sourceOf(id)?.channels.firstWhere((c) => c.id == id);

  /// The channels this user may know about at all, without names of the others.
  List<(KvSource, KvChannel)> seen({String? branch}) => [
        for (final s in sources)
          if (branch == null || s.branch == branch)
            for (final c in s.channels)
              if (gate.may(me, KvPerm.live, branch: s.branch, channel: c.id)) (s, c)
      ];

  int _cost() => _streams.entries.fold(0, (a, e) => a + (e.key.contains('|main') || e.value.isArchive ? 4 : 1));

  KvView view(KvSource s, KvChannel c, {bool main = false, int width = 640, int fps = 8, DateTime? from, DateTime? to}) {
    final archive = from != null;
    _need(me, s, c, archive);
    if (c.codec.contains('265') && !KvDecoder.available(hevc: true)) {
      throw const KvRefused('codec', 'ترميز H.265 يحتاج إضافة مايكروسوفت على هذا الجهاز. اختر H.264 من المسجل', 'H.265 needs the Microsoft extension on this computer. Choose H.264 at the recorder');
    }
    final uri = archive ? (c.recording == null ? null : Uri.parse(c.recording!)) : (main ? c.main : c.sub ?? c.main);
    if (uri == null) throw KvRefused('none', archive ? 'أرشيف هذه القناة غير متاح' : 'لا يوجد بث لهذه القناة', archive ? 'No archive for this channel' : 'No stream for this channel');
    final big = main || c.sub == null;
    final key = archive ? kvId('a') : '${c.id}|${big ? 'main' : 'sub'}';
    var st = _streams[key];
    if (st == null) {
      if (_cost() + (big || archive ? 4 : 1) > budget) {
        throw KvRefused('limit', 'وصل الجهاز إلى حد البث المتزامن ($budget). قلّل المربعات', 'This computer reached its limit of streams at once ($budget). Use fewer tiles');
      }
      st = KvStream(uri, s.user, secrets.get('$tenant/${s.id}') ?? '', from: from, to: to, width: main || archive ? 1280 : width, fps: main ? 12 : fps, onLuma: archive ? null : (l) => _look(s, c, l));
      _streams[key] = st;
      final x = st;
      if (!archive) x.addListener(() => _state(s, c, x));
      st.start();
      audit.add(me.user, archive ? 'archive.start' : 'live.start', c.id);
    }
    final v = KvView._(s, c, st, main, me, key);
    _views.add(v);
    return v;
  }

  void drop(KvView v) {
    if (v.closed) return;
    v.closed = true;
    _views.remove(v);
    if (_views.any((x) => x.key == v.key)) return;
    final st = _streams.remove(v.key);
    if (st == null) return;
    audit.add(v.who.user, v.archive ? 'archive.stop' : 'live.stop', v.channel.id);
    st.stop(v.taken == null ? KvLive.off : KvLive.blocked);
    // whoever still draws it has to hear the end first
    Timer(const Duration(seconds: 1), st.dispose);
    if (_open) notifyListeners();
  }

  void _emit(KvSource s, KvChannel c, String type, Map<String, Object?> d, {String zone = '', KvSignal signal = KvSignal.record}) {
    final k = '${c.id}|$zone|$type';
    try {
      engine.add(KvEvent(
          id: kvId('e'),
          kind: s.lab ? KvSourceKind.lab : (signal == KvSignal.localAnalysis ? KvSourceKind.vision : KvSourceKind.system),
          branch: s.branch,
          zone: zone,
          device: c.id,
          type: type,
          at: DateTime.now(),
          clockGood: true, // this computer's own clock
          signal: signal,
          data: d));
      _said.remove('!$k');
    } on KvRefused catch (e) {
      if (_said['!$k'] == null) audit.add('system', 'refused.${e.code}', c.id);
      _said['!$k'] = e.code;
    }
    _run = true;
  }

  void _state(KvSource s, KvChannel c, KvStream st) {
    if (!_open) return;
    final w = switch (st.state) { KvLive.live => 'good', KvLive.frozen => 'frozen', KvLive.lost || KvLive.missing => 'lost', _ => '' };
    if (w.isNotEmpty && _said['${c.id}|state'] != w) {
      final first = _said['${c.id}|state'] == null && w == 'good';
      _said['${c.id}|state'] = w;
      if (!first) _emit(s, c, 'source.state', {'state': w});
      for (final z in _zonesOf(c)) {
        if (!first) _emit(s, c, 'source.state', {'state': w}, zone: z.id);
      }
    }
    notifyListeners();
  }

  List<KvZone> _zonesOf(KvChannel c) => [for (final z in zones) if (z.channel == c.id && z.activeAt(DateTime.now().toUtc())) z];

  Uint8List? lastLook(String channel) => _luma[channel]?.lastOrNull;

  void _look(KvSource s, KvChannel c, Uint8List l) {
    final ring = _luma[c.id] ??= [];
    ring.add(l);
    if (ring.length > 4) ring.removeAt(0);
    if (!_open || features['analysis'] != true || !watching.contains(c.id)) return;
    if (!gate.permitted(KvUse.visualObjects, s.branch, lab: s.lab)) return;
    final t = DateTime.now();
    if (t.difference(_lastLook[c.id] ?? DateTime(2000)) < const Duration(seconds: 5)) return;
    _lastLook[c.id] = t;
    final mine = _zonesOf(c), ref = mine.where((z) => z.reference != null).firstOrNull?.reference;
    final v = kvCheckView(l, ref, mask: [for (final z in mine) z.area]);
    final w = v.view.name, before = _view[c.id] ?? 'good';
    if (w != before) {
      _view[c.id] = w;
      _emit(s, c, 'view.state', {'state': w, 'match': v.match}, signal: KvSignal.localAnalysis);
      for (final z in mine) {
        _emit(s, c, 'view.state', {'state': w}, zone: z.id, signal: KvSignal.localAnalysis);
        // another angle: the drawn places mean nothing until a person draws them again
        if (v.view == look.KvView.moved) z.calibrated = false;
      }
      touch();
    }
    if (v.view != look.KvView.good) return;
    for (final z in mine.where((z) => z.calibrated && z.reference != null)) {
      if (z.use == KvZoneUse.shelf) {
        final r = kvShelf(l, z.reference!, z.area, z.cols, z.rows);
        _emit(s, c, 'shelf.state', {'filled': (r.filled * 100).round() / 100, 'order_match': (r.order * 100).round() / 100, 'sku': z.subject}, zone: z.id, signal: KvSignal.localAnalysis);
      } else if (z.use == KvZoneUse.aisle) {
        _emit(s, c, 'aisle.state', {'blocked': kvDiffers(l, z.reference!, z.area) > .08}, zone: z.id, signal: KvSignal.localAnalysis);
      }
    }
  }

  final _held = <String, KvView>{};

  /// Following a channel for the rules is started by a person and seen in the list of running things.
  void watch(String id) {
    _on('analysis');
    final s = sourceOf(id)!, c = channel(id)!;
    gate.need(me, KvPerm.devices, branch: s.branch);
    gate.needPermit(me, KvUse.visualObjects, s.branch, lab: s.lab);
    if (_held.containsKey(id)) return;
    _held[id] = view(s, c);
    watching.add(id);
    audit.add(me.user, 'watch.start', id);
    touch();
  }

  void unwatch(String id) {
    watching.remove(id);
    final v = _held.remove(id);
    if (v != null) drop(v);
    audit.add(me.user, 'watch.stop', id);
    touch();
  }

  void unwatchAll() => [..._held.keys].forEach(unwatch);

  void _second() {
    var ask = _run;
    for (final e in _streams.entries) {
      final id = e.key.split('|').first, k = e.value.skew, c = channel(id);
      if (k == null || c == null) continue;
      c
        ..skew = k
        ..skewAt = e.value.skewAt;
      final w = '${(k.inMilliseconds / 500).round()}';
      if (_said['$id|clock'] == w) continue;
      _said['$id|clock'] = w;
      _emit(sourceOf(id)!, c, 'clock.state', {'state': 'measured', 'skew_ms': k.inMilliseconds});
      ask = true;
    }
    _held.removeWhere((id, v) {
      if (v.closed) watching.remove(id);
      return v.closed;
    });
    if (emergency.until != null && !emergency.on) {
      emergency.until = null;
      recheck();
    }
    if (gate.approvals.any((a) => a.until.isBefore(gate.now()) && a.until.isAfter(gate.now().subtract(const Duration(seconds: 2)))) || !gate.now().isBefore(me.until)) recheck();
    if (features['rules'] == true && (ask || DateTime.now().second % 5 == 0)) {
      _run = false;
      final n = engine.cases.length, st = [for (final c in engine.cases) c.steps.length].fold(0, (a, b) => a + b);
      engine.run();
      if (engine.cases.length != n || [for (final c in engine.cases) c.steps.length].fold(0, (a, b) => a + b) != st) return touch();
    }
  }

  // ---- cameras

  /// Asks a device what it can do, one question after the other and without changing anything on it.
  Future<KvSource> probe(
      {required String branch, required String name, required KvKind kind, required String host, required int port, required String user, required String password, String path = '', bool lab = false, String? id, void Function(String ar, String en)? step}) async {
    gate.need(me, KvPerm.devices, branch: branch);
    if (user.contains('@') || host.contains('@') || path.contains('@')) throw const KvRefused('login', 'اكتب الدخول في خانته، وليس داخل العنوان', 'Write the login in its own field, not in the address');
    final s = KvSource(id: id ?? kvId('s'), branch: branch, name: name, kind: kind, host: host, port: port, user: user, lab: lab);
    if (kind == KvKind.battery || kind == KvKind.vendor) {
      throw const KvRefused('kind', 'كاميرات البطارية والتطبيقات لا تعطي بثاً مفتوحاً. لا يمكن عرضها دون واجهة رسمية مرخصة من الشركة', 'Battery and app cameras give no open stream. They cannot be shown without the maker’s licensed interface');
    }
    gate.needSource(me, s);
    void say(String ar, String en) => step?.call(ar, en);
    final now = DateTime.now().toUtc();
    if (path.isNotEmpty) {
      // a camera that only streams: nothing to ask, so everything else stays "not supported"
      final u = Uri.parse('rtsp://$host:$port${path.startsWith('/') ? path : '/$path'}');
      final c = KvChannel('${s.id}/1', '1', name, main: u);
      say('أختبر البث', 'Testing the stream');
      await _try(s, c, password, main: true);
      for (final a in ['sub', 'archive', 'events']) {
        c.caps[a] = (KvCap.unsupported, 'الجهاز يعطي البث فقط', now);
      }
      s.channels.add(c);
      return s;
    }
    final o = KvOnvif(Uri.parse('http://$host:$port/onvif/device_service'), user, password);
    try {
      say('الساعة والدخول', 'Clock and login');
      Duration? skew;
      try {
        skew = await o.clock();
      } on KvOnvifException catch (e) {
        if (e.fail == KvFail.unreachable) throw const KvRefused('address', 'لا يرد الجهاز على هذا العنوان والمنفذ', 'Nothing answers at this address and port');
      }
      final i = await o.identity();
      s
        ..maker = i['maker']!
        ..model = i['model']!
        ..firmware = i['firmware']!;
      say('القنوات', 'Channels');
      await o.discover();
      final by = <String, KvChannel>{};
      for (final p in await o.profiles()) {
        final c = by[p.source] ??= KvChannel('${s.id}/${p.source}', p.source, p.name.split(' ').first, codec: p.codec);
        final u = await o.stream(p);
        final sub = p.width < 1000;
        sub ? c.sub = u : c.main = u;
        if (!sub || c.codec.isEmpty) c.codec = p.codec;
      }
      s.channels.addAll(by.values);
      var rec = <KvRecording>[];
      String? noRec;
      var recCap = KvCap.partial;
      try {
        rec = await o.recordings();
      } on KvOnvifException catch (e) {
        recCap = e.fail == KvFail.denied ? KvCap.waiting : KvCap.unsupported;
        noRec = e.fail == KvFail.denied ? 'الحساب لا يملك قراءة الأرشيف' : 'الجهاز لا يعرض أرشيفاً';
      }
      String? noEvents;
      try {
        final a = await o.subscribe();
        await o.pull(a, seconds: 1);
      } on KvOnvifException catch (e) {
        noEvents = e.fail == KvFail.denied ? 'الحساب لا يملك الأحداث' : 'الجهاز لا يرسل أحداثاً';
      }
      for (final c in s.channels) {
        say('القناة ${c.name}', 'Channel ${c.name}');
        await _try(s, c, password, main: true);
        await _try(s, c, password, main: false);
        final r = rec.where((r) => r.source == c.token).firstOrNull;
        if (r != null) {
          final u = await o.replayUri(r.token);
          final at = r.to ?? now;
          final ok = await _sample(s, u, password, at.subtract(const Duration(seconds: 40)));
          c.caps['archive'] = ok == 'ok' ? (KvCap.tested, 'قُرئت عينة من الأرشيف ووقتها مطابق', now) : (KvCap.partial, 'يوجد أرشيف ولم تُقرأ العينة: $ok', now);
          c.recording = '$u';
        } else {
          c.caps['archive'] = (noRec == null ? KvCap.unsupported : recCap, noRec ?? 'لا يوجد أرشيف لهذه القناة', now);
        }
        c.caps['events'] = noEvents == null ? (KvCap.partial, 'الاشتراك يعمل، ولم يُختبر كل نوع حدث', now) : (noEvents.contains('الحساب') ? KvCap.waiting : KvCap.unsupported, noEvents, now);
        c
          ..skew = skew ?? c.skew
          ..skewAt = now;
        c.caps['clock'] = c.skew == null
            ? (KvCap.untested, 'لم تُقَس', now)
            : (c.clockGood ? KvCap.tested : KvCap.partial, 'الفرق ${(c.skew!.inMilliseconds / 1000).toStringAsFixed(1)} ثانية', now);
      }
    } on KvOnvifException catch (e) {
      throw switch (e.fail) {
        KvFail.denied => const KvRefused('login', 'اسم المستخدم أو كلمة المرور غير صحيحة. لم تُكرَّر المحاولة', 'Wrong user or password. It was not tried again'),
        KvFail.unreachable => const KvRefused('address', 'لا يرد الجهاز على هذا العنوان والمنفذ', 'Nothing answers at this address and port'),
        _ => KvRefused('device', 'رد الجهاز غير مفهوم. اكتب مسار البث إن كنت تعرفه', 'The device answered in an unknown way. Write its stream path if you know it'),
      };
    } finally {
      o.close();
    }
    if (s.channels.isEmpty) throw const KvRefused('channels', 'لا توجد قنوات متاحة لهذا الحساب', 'No channels for this account');
    return s;
  }

  Future<void> _try(KvSource s, KvChannel c, String pass, {required bool main}) async {
    final k = main ? 'live' : 'sub', u = main ? c.main ?? c.sub : c.sub, now = DateTime.now().toUtc();
    if (u == null) {
      c.caps[k] = (KvCap.unsupported, 'لا يوجد بث فرعي', now);
      return;
    }
    final got = Completer<void>();
    var codec = '';
    final r = KvRtsp(u, s.user, pass, onUnit: (_) => got.isCompleted ? null : got.complete(), onClock: (a, b) => c.skew ??= a.difference(b));
    try {
      await r.open(ready: (t) => codec = t.codec);
      await got.future.timeout(const Duration(seconds: 6));
      c.codec = codec;
      final hevc = codec.contains('265') || codec == 'HEVC';
      c.caps[k] = hevc && !KvDecoder.available(hevc: true) ? (KvCap.partial, 'البث يصل بترميز H.265 وهذا الجهاز لا يفكه', now) : (KvCap.tested, codec, now);
    } on KvRtspException catch (e) {
      c.caps[k] = switch (e.fail) {
        KvFail.denied => (KvCap.waiting, 'الحساب لا يملك هذه القناة', now),
        KvFail.weakLogin => (KvCap.unsupported, 'الجهاز يطلب إرسال كلمة المرور مكشوفة', now),
        KvFail.busy => (KvCap.partial, 'الجهاز مشغول: وصل إلى حد المشاهدين', now),
        _ => (KvCap.unsupported, 'لم يبدأ البث: ${e.fail.name}', now)
      };
    } on TimeoutException {
      c.caps[k] = (KvCap.partial, 'بدأ البث ولم تصل صورة', now);
    } finally {
      await r.close();
    }
  }

  Future<String> _sample(KvSource s, Uri u, String pass, DateTime from) async {
    final got = Completer<DateTime?>();
    final r = KvRtsp(u, s.user, pass, onUnit: (x) => got.isCompleted ? null : got.complete(x.at));
    try {
      await r.open(from: from, to: from.add(const Duration(seconds: 5)));
      final at = await got.future.timeout(const Duration(seconds: 6));
      return at == null ? 'no_time' : (at.difference(from).abs() <= const Duration(seconds: 5) ? 'ok' : 'wrong_time');
    } on KvRtspException catch (e) {
      return e.fail == KvFail.denied ? 'denied' : (e.fail == KvFail.notFound ? 'gap' : 'failed');
    } on TimeoutException {
      return 'gap';
    } finally {
      await r.close();
    }
  }

  /// A short permitted read of one moment of the archive; nothing is stored.
  Future<String> checkArchive(String id, DateTime at) async {
    final s = sourceOf(id)!, c = channel(id)!;
    String w;
    try {
      _need(me, s, c, true);
      w = c.recording == null ? 'unsupported' : await _sample(s, Uri.parse(c.recording!), secrets.get('$tenant/${s.id}') ?? '', at.toUtc());
    } on KvRefused catch (e) {
      if (e.code == 'off') rethrow;
      w = 'denied';
    }
    _emit(s, c, 'archive.sample', {'state': w});
    touch();
    return w;
  }

  void addSource(KvSource s, String password) {
    gate.need(me, KvPerm.devices, branch: s.branch);
    if (!s.lab) secrets.put('$tenant/${s.id}', password);
    if (s.lab) secrets.put('$tenant/${s.id}', password);
    sources.removeWhere((x) => x.id == s.id);
    sources.add(s);
    engine.branches.putIfAbsent(s.branch, () => KvBranch(s.branch, s.branch, lab: s.lab));
    audit.add(me.user, 'source.add', s.id);
    touch();
  }

  void removeSource(KvSource s) {
    gate.need(me, KvPerm.devices, branch: s.branch);
    for (final c in s.channels) {
      unwatch(c.id);
      for (final v in List.of(_views).where((v) => v.channel.id == c.id)) {
        drop(v);
      }
      // the past keeps its places; they only end now
      for (final z in _zonesOf(c)) {
        z.to = DateTime.now().toUtc();
      }
    }
    secrets.drop('$tenant/${s.id}');
    sources.remove(s);
    audit.add(me.user, 'source.remove', s.id);
    touch();
  }

  void addZone(KvZone z) {
    gate.need(me, KvPerm.devices, branch: z.branch);
    if (!z.area.valid) throw const KvRefused('area', 'ارسم المنطقة داخل الصورة', 'Draw the area inside the picture');
    zones.add(z);
    audit.add(me.user, 'zone.add', z.id);
    touch();
  }

  /// The picture of now becomes the reference. A place that was drawn for another angle ends and a new one starts.
  void calibrate(KvZone z, {KvRect? area}) {
    gate.need(me, KvPerm.devices, branch: z.branch);
    final l = lastLook(z.channel);
    if (l == null) throw const KvRefused('picture', 'افتح البث أولاً حتى تُلتقط الصورة المرجعية', 'Open the stream first, so a reference can be taken');
    if (kvCheckView(l, null).view != look.KvView.good) throw const KvRefused('view', 'الصورة محجوبة أو مظلمة', 'The picture is covered or dark');
    final t = DateTime.now().toUtc();
    if (z.reference != null && !z.calibrated || area != null) {
      z.to = t;
      zones.add(KvZone(id: z.id, branch: z.branch, channel: z.channel, name: z.name, use: z.use, area: area ?? z.area, except: z.except, subject: z.subject, cols: z.cols, rows: z.rows, from: t, reference: l, calibrated: true));
    } else {
      z
        ..reference = l
        ..calibrated = true;
    }
    if (_view[z.channel] != null && _view[z.channel] != 'good') {
      _view[z.channel] = 'good';
      final s = sourceOf(z.channel)!, c = channel(z.channel)!;
      _emit(s, c, 'view.state', {'state': 'good'}, signal: KvSignal.localAnalysis);
      _emit(s, c, 'view.state', {'state': 'good'}, zone: z.id, signal: KvSignal.localAnalysis);
    }
    audit.add(me.user, 'zone.calibrate', z.id);
    touch();
  }

  KvSiteCheck site(KvZone z) {
    final c = channel(z.channel), l = _luma[z.channel] ?? const <Uint8List>[];
    final st = _streams['${z.channel}|main'] ?? _streams['${z.channel}|sub'];
    return kvSite(l, z.area,
        width: max(st?.sourceWidth ?? 0, 640), skew: c?.skew, fps: l.length >= 2 ? 5 : 0, needsReference: z.use == KvZoneUse.shelf || z.use == KvZoneUse.aisle, hasReference: z.reference != null && z.calibrated);
  }

  List<KvPlaceName> get places => [
        for (final z in zones)
          if (z.activeAt(DateTime.now().toUtc()) && gate.may(me, KvPerm.rules, branch: z.branch)) KvPlaceName(z.id, z.name, z.branch, z.use)
      ];
  Map<String, String> get myBranches => {for (final b in engine.branches.values) if (me.branches?.contains(b.id) ?? true) b.id: b.name};

  // ---- laboratory

  bool get labOn => _lab != null;

  /// Two tills, a milk shelf, an aisle and a kitchen, drawn on this computer and served by a small recorder of our own.
  /// It goes through the same door as a real camera: address, login, test, stream, decoder.
  Future<void> startLab({bool compact = false}) async {
    if (!kvLabAllowed) throw const KvRefused('no-lab', 'هذه النسخة بلا مختبر. الكاميرات الحقيقية تنتظر الموافقات', 'This build has no laboratory. Real cameras wait for the permits');
    if (_lab != null) return;
    final r = Random.secure(), pass = base64Url.encode(List.generate(9, (_) => r.nextInt(256)));
    final chs = [
      const KvLabChannel('ch1', 'كاشير-01', 'till'),
      const KvLabChannel('ch2', 'كاشير-02', 'till'),
      const KvLabChannel('ch3', 'رف-الحليب', 'shelf'),
      if (!compact) const KvLabChannel('ch4', 'الممر', 'aisle', archive: false),
    ];
    _lab = await KvLab.start(KvLabConfig(user: 'viewer', password: pass, channels: chs));
    if (!compact) _lab2 = await KvLab.start(KvLabConfig(model: 'LAB-CAM', user: 'viewer', password: pass, onvif: false, channels: const [KvLabChannel('cam', 'المطبخ', 'kitchen', codec: 'JPEG', archive: false)]));
    engine.branches['lab-1'] = KvBranch('lab-1', 'فرع تجريبي 1', lab: true);
    engine.branches['lab-2'] = KvBranch('lab-2', 'فرع تجريبي 2', lab: true);
    for (final f in features.keys) {
      if (f != 'connectors') features[f] = true;
    }
    final s = await probe(branch: 'lab-1', name: 'مسجل المختبر', kind: KvKind.recorder, host: '127.0.0.1', port: _lab!.http, user: 'viewer', password: pass, lab: true, id: 'lab-nvr');
    addSource(s, pass);
    if (_lab2 != null) {
      final k = await probe(branch: 'lab-2', name: 'كاميرا المطبخ', kind: KvKind.ip, host: '127.0.0.1', port: _lab2!.rtsp, user: 'viewer', password: pass, path: '/live/cam/main', lab: true, id: 'lab-cam');
      addSource(k, pass);
    }
    final (x, y, w, h) = KvScene.shelf;
    void place(String id, String name, String ch, KvZoneUse use, KvRect a, [String sku = '']) {
      if (!s.channels.any((c) => c.id == ch) || zones.any((z) => z.id == id && z.to == null)) return;
      addZone(KvZone(id: id, branch: 'lab-1', channel: ch, name: name, use: use, area: a, subject: sku, from: DateTime.now().toUtc()));
    }

    place('lab-milk', 'رف الحليب', 'lab-nvr/ch3', KvZoneUse.shelf, KvRect(x, y, w, h), 'MILK-1L');
    place('lab-till1', 'كاشير 01', 'lab-nvr/ch1', KvZoneUse.till, const KvRect(.08, .28, .84, .56), 'till1');
    place('lab-till2', 'كاشير 02', 'lab-nvr/ch2', KvZoneUse.till, const KvRect(.08, .28, .84, .56), 'till2');
    place('lab-aisle', 'ممر الألبان', 'lab-nvr/ch4', KvZoneUse.aisle, const KvRect(.3, .45, .4, .45));
    if (!engine.links.any((l) => l.id == 'lab-switch')) {
      engine.links.add(KvLink('lab-switch', 'lab-1', 'محوّل شبكة المختبر', {for (final c in s.channels) c.id, 'till-1', 'till-2'}));
    }
    if (engine.settings.values.every((r) => !r.on)) {
      for (final c in ['R01', 'R02', 'R04', 'R09', 'R14', 'R21', 'R22', 'R24', 'R34', 'R36']) {
        engine.settings[c] = KvRuleSetting(
            on: true,
            mode: {'R09', 'R14', 'R34'}.contains(c) ? KvMode.task : KvMode.alert,
            priority: c == 'R36' ? KvPriority.critical : {'R21', 'R34'}.contains(c) ? KvPriority.high : KvPriority.normal,
            // shorter times, so a person can see the whole path in minutes; the page says so
            params: c == 'R09' || c == 'R14' ? {'hold': 1} : null,
            escalate: 5);
      }
    }
    lab('stock', 18);
    audit.add(me.user, 'lab.start', '');
    touch();
  }

  Future<void> stopLab() async {
    if (_lab == null) return;
    for (final s in [for (final s in sources) if (s.lab) s]) {
      for (final c in s.channels) {
        unwatch(c.id);
        for (final v in List.of(_views).where((v) => v.channel.id == c.id)) {
          drop(v);
        }
        _said.remove('${c.id}|state');
        _said.remove('${c.id}|clock');
        _view.remove(c.id);
      }
      secrets.drop('$tenant/${s.id}');
      sources.remove(s);
    }
    final a = _lab, b = _lab2;
    _lab = _lab2 = null;
    await Future.delayed(const Duration(milliseconds: 300));
    await a?.stop();
    await b?.stop();
    audit.add(me.user, 'lab.stop', '');
    if (_open) notifyListeners();
  }

  /// Things a person can make happen in the laboratory. Pictures change at the drawn camera and have to be noticed by the
  /// analysis; till and sensor facts are invented events and are marked as such.
  void lab(String what, [Object? v]) {
    final l = _lab;
    if (l == null) return;
    void ev(String type, Map<String, Object?> d, {String zone = '', String device = 'lab-pos', KvSignal signal = KvSignal.simulated}) =>
        engine.add(KvEvent(id: kvId('e'), kind: KvSourceKind.lab, branch: 'lab-1', zone: zone, device: device, type: type, at: DateTime.now(), signal: signal, data: d));
    switch (what) {
      case 'shelf':
        l.set('ch3', 'empty', v as num);
      case 'offline' || 'frozen':
        l.set('ch2', what, v);
      case 'covered' || 'moved':
        l.set('ch3', what, v);
      case 'aisle':
        l.set('ch4', 'blocked', v);
      case 'stock':
        ev('stock.available', {'sku': 'MILK-1L', 'quantity': v}, zone: 'lab-milk');
      case 'drawer.command':
        ev('drawer.command', {}, zone: 'lab-till1');
      case 'drawer.sensor':
        l.set('ch1', 'drawer', v);
        ev(v == true ? 'drawer.opened' : 'drawer.closed', {}, zone: 'lab-till1');
      case 'custody':
        ev('cash.custody', {}, zone: 'lab-till1');
      case 'sale':
        final k = kvId('K');
        ev('sale.done', {'sale': k, 'cart': k, 'quantity': 3, 'total_minor': v ?? 4250}, zone: 'lab-till1');
        ev('cash.sale', {}, zone: 'lab-till1');
      case 'remove':
        final k = kvId('K');
        ev('cart.total', {'cart': k, 'amount': 90}, zone: 'lab-till2');
        ev('cart.remove', {'cart': k, 'line': 3, 'amount': 20}, zone: 'lab-till2');
      case 'leak':
        ev('leak.state', {'wet': v}, zone: 'lab-milk', device: 'lab-leak');
      case 'cold':
        ev('sensor.policy', {'low': 0, 'high': 5, 'clear_low': 0, 'clear_high': 4, 'hold_min': 0, 'settle_min': 0, 'stale_min': 5}, zone: 'lab-milk', device: 'lab-fridge');
        ev('sensor.reading', {'measure': 'temp', 'unit': 'C', 'value': v}, zone: 'lab-milk', device: 'lab-fridge');
      case 'day':
        // one invented shop day up to now, and eight invented weeks before it, for the page "store activity"
        final t = DateTime.now(), r = Random(7);
        void at(DateTime x, String type, Map<String, Object?> d, String zone, String dev) =>
            engine.add(KvEvent(id: kvId('e'), kind: KvSourceKind.lab, branch: 'lab-1', zone: zone, device: dev, type: type, at: x, signal: KvSignal.simulated, data: d));
        for (var q = 47; q >= 0; q--) {
          final x = t.subtract(Duration(minutes: 15 * q + 1)), busy = 6 + (sin(x.hour / 24 * 2 * pi - 2) * 5).round() + r.nextInt(5);
          at(x, 'gate.count', {'in': busy + 3, 'out': busy}, 'door', 'lab-gate');
          at(x, 'gate.count', {'in': busy ~/ 2 + 1, 'out': busy ~/ 2}, 'lab-aisle', 'lab-aisle-count');
          if (q % 8 == 0) at(x, 'gate.count', {'in': 1, 'out': 0}, 'lab-back', 'lab-back-count');
          for (var i = 0; i < busy ~/ 3; i++) {
            final k = kvId('K');
            at(x.add(Duration(seconds: 10 * i)), 'sale.done', {'sale': k, 'cart': k, 'quantity': 1 + r.nextInt(9), 'total_minor': 900 + r.nextInt(9000)}, 'lab-till1', 'lab-pos');
          }
        }
        for (var w = 1; w <= 8; w++) {
          for (var h = 0; h < 24; h++) {
            final x = t.subtract(Duration(days: 7 * w)).add(Duration(hours: h));
            books.hours[KvBooks.hourKey('lab-1', x)] = 24 + 2 * (8 - w) + r.nextInt(3) + (sin(x.hour / 24 * 2 * pi - 2) * 12).round();
          }
        }
      case 'switch':
        final down = v == true;
        ev('link.state', {'state': down ? 'down' : 'up', 'confirmed': true}, device: 'lab-switch');
        for (final m in engine.links.firstWhere((l) => l.id == 'lab-switch').members) {
          ev('source.state', {'state': down ? 'lost' : 'good'}, device: m);
        }
    }
    _run = true;
    notifyListeners();
  }
}
