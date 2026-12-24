// KAYAN plans in the program: talks to the plans service, keeps the licence of this computer and answers three
// questions for the rest of the program: is a feature in the plan, how many at once, and is there a free place.
// When the service cannot be reached everything free goes on, and paid parts go on as long as the licence says.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../vision/kv_core.dart' show KvSecrets, KvWindowsSecrets, kvLabAllowed;
import 'kb_license.dart';

class KbError implements Exception {
  final String code;
  final Object? detail;
  final int status;
  const KbError(this.code, [this.detail, this.status = 0]);
  static const _t = {
    'offline': ('لا يوجد اتصال بخدمة الاشتراكات. الوظائف الأساسية تعمل كالمعتاد', 'The plans service cannot be reached. Basic functions work as usual'),
    'off': ('خدمة الاشتراكات غير مفعّلة في هذه النسخة', 'The plans service is not part of this build'),
    'sign_in': ('سجّل دخول حساب المالك من جديد', 'Sign in to the owner account again'),
    'bad login': ('المنشأة أو المستخدم أو كلمة المرور غير صحيحة', 'Wrong company, user or password'),
    'owner_only': ('هذه الخطوة لمالك الحساب فقط', 'Only the account owner can do this'),
    'not_found': ('غير موجود أو ليس ضمن حسابك', 'Not found, or not in your account'),
    'invalid': ('تحقق من الأعداد: قنوات التحليل لا تزيد على الكاميرات، والاسترجاع يحتاج كاميرا', 'Check the numbers: analysis channels cannot exceed cameras, and playback needs a camera'),
    'custom': ('أكبر من حدود الباقات. اطلب عرضاً خاصاً من كيان', 'Larger than the plans. Ask KAYAN for a special offer'),
    'does_not_cover': ('هذه الباقة لا تغطي كل ما اخترته', 'This plan does not cover all you chose'),
    'price_changed': ('تغيّر السعر. راجع العرض الجديد قبل الموافقة', 'The price changed. Look at the new offer before you agree'),
    'quote_expired': ('انتهت صلاحية العرض. اطلب عرضاً جديداً', 'The offer ended. Ask for a new one'),
    'changed': ('تغيّر الاشتراك بعد هذا العرض. راجع العرض الجديد', 'Your plan changed after this offer. Look at the new one'),
    'not_ready': ('جزء من المطلوب غير جاهز تقنياً في الفرع، فلا يُباع الآن', 'Part of this is not technically ready in the branch, so it is not sold now'),
    'mixed': ('هذا التغيير يزيد شيئاً وينقص آخر. يُطبَّق عند التجديد، أو نفّذه على خطوتين', 'This adds one thing and removes another. It applies at the renewal, or do it in two steps'),
    'coupon': ('رمز الخصم غير صالح لهذا الطلب', 'This discount code is not valid here'),
    'coupon_used': ('استُخدم رمز الخصم كاملاً', 'This discount code is used up'),
    'code': ('كود التفعيل غير صحيح', 'Wrong activation code'),
    'code_used': ('استُخدم كود التفعيل من قبل', 'This activation code was used before'),
    'code_expired': ('انتهت صلاحية كود التفعيل', 'This activation code ended'),
    'already_covered': ('الفرع يملك هذه المزايا، فلم يُستهلك الكود', 'The branch already has this, so the code was not used'),
    'once_overlap': ('التجهيز الكامل يشمل الخدمات الثلاث الأخرى', 'The full set-up already contains the other three'),
    'once_repeated': ('هذه الخدمة مدفوعة سابقاً لهذا الفرع', 'This service was already paid for this branch'),
    'once_later': ('خدمات التجهيز تُطلب مع ترقية فورية', 'Set-up services go with an immediate upgrade'),
    'trial_used': ('استُخدمت تجربة هذا المنتج من قبل', 'The trial of this product was already used'),
    'trial_included': ('غرفة المتابعة مشمولة في تجربة فيجن الجارية', 'The monitoring room is part of the running Vision trial'),
    'not_eligible': ('التجربة لعملاء أنظمة كيان. اطلب عرضاً', 'Trials are for KAYAN customers. Ask for an offer'),
    'full': ('كل الأماكن مستخدمة الآن. أغلق شاشة أو كاميرا، أو غيّر الباقة', 'All places are in use. Close one, or change the plan'),
    'not_selected': ('هذا الجهاز خارج اختيار المالك ضمن الباقة', 'This device is not in the owner’s choice for the plan'),
    'hold': ('حصة الفرع ما زالت على الجهاز السابق', 'The share of this branch is still with the former computer'),
    'link': ('رمز الربط غير صحيح أو انتهى', 'Wrong or ended link code'),
    'device_elsewhere': ('الجهاز مرتبط بمنشأة أخرى', 'This computer is linked to another company'),
    'revoked': ('أُلغي ربط هذا الجهاز', 'This computer is no longer linked'),
    'renewed_already': ('جُدّد الاشتراك للفترة القادمة. غيّره بعد بدايتها', 'The next period is already paid. Change it after it begins'),
    'too_early': ('التجديد متاح خلال آخر 30 يوماً من الاشتراك', 'Renewal opens in the last 30 days'),
    'slow_down': ('محاولات كثيرة. انتظر قليلاً', 'Too many tries. Wait a little'),
    'limit': ('العدد أكبر من حد الباقة', 'More than the plan allows'),
    'switched_off': ('هذا الجزء متوقف من إدارة كيان', 'KAYAN switched this part off'),
    'outside_time': ('هذا المستخدم خارج أوقات الدخول المسموحة', 'This user may not sign in at this time'),
    'exists': ('الاسم مستخدم من قبل', 'This name is already used'),
    'more_than_you': ('لا يمكنك منح صلاحية لا تملكها', 'You cannot give a right you do not have'),
    'not_yours': ('لا يمكنك تعديل المالك أو صلاحياتك بنفسك', 'You cannot change an owner, or your own rights'),
    'branch': ('هذا خارج فروعك', 'This is outside your branches'),
    'last_owner': ('يجب أن يبقى للمنشأة مالك واحد فعّال على الأقل', 'The company needs at least one active owner'),
    'owner_full': ('المالك يملك كل الصلاحيات والفروع دون مدة. اختر دوراً آخر لتحديدها', 'An owner has every right and branch, without an end. Choose another role to limit them'),
    'password_again': ('أكّد كلمة مرورك أولاً', 'Confirm your password first'),
    'in_use': ('الدور مستخدم. انقل المستخدمين إلى دور آخر أولاً', 'This role is in use. Move its people first'),
    'empty_role': ('اختر صلاحية واحدة على الأقل', 'Choose at least one right'),
    'name': ('اكتب اسماً من حرفين على الأقل', 'Write a name of two letters or more'),
    'user': ('اسم الدخول 3 أحرف إنجليزية أو أرقام على الأقل', 'The sign-in name needs 3 English letters or digits'),
    'branches': ('اختر فرعاً واحداً على الأقل', 'Choose at least one branch'),
    'hours': ('تحقق من ساعات الدخول وأيامه', 'Check the hours and days'),
    'until': ('تاريخ الانتهاء يجب أن يكون في المستقبل', 'The end date must be in the future'),
    'stopped': ('المستخدم موقوف. فعّله أولاً', 'This user is stopped. Switch it on first'),
    'short': ('كلمة المرور 10 أحرف على الأقل', 'The password needs 10 characters or more'),
    'easy': ('كلمة المرور تحتوي اسم المستخدم. اختر غيرها', 'The password contains the user name. Choose another'),
    'wrong password': ('كلمة المرور غير صحيحة', 'Wrong password'),
    'accept': ('وافق على التفاصيل أولاً', 'Agree to the details first'),
  };
  String text(bool ar) => _t[code] == null ? (ar ? 'تعذّر التنفيذ ($code)' : 'Not possible ($code)') : (ar ? _t[code]!.$1 : _t[code]!.$2);
  @override
  String toString() => 'KbError($code)';
}

/// Why a place was not given: the plan, or a missing service. The two are never mixed up.
enum KbWhy { plan, full, offline, hold, choice }

class KbPlans extends ChangeNotifier {
  static const labUrl = 'http://127.0.0.1:21150';
  final KvSecrets secrets;
  final String device;
  final File? file;
  final DateTime Function()? wall;
  Uri base;
  KbLicense? license;
  late KbClock clock;
  Map? me, catalog, config, who;
  String? _token, _org, _key;
  bool reachable = false, revoked = false;
  DateTime? checked;
  Timer? _beat;
  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  final _held = <String, int>{};
  final shadow = <String>{};

  KbPlans({required this.secrets, required this.device, this.file, this.wall, String? url}) : base = Uri.parse(url ?? labUrl) {
    // the service is not public: only this computer, and only in a laboratory build
    if (!base.isScheme('http') || base.host != '127.0.0.1') throw ArgumentError('local only');
    clock = KbClock(DateTime.fromMillisecondsSinceEpoch(0, isUtc: true), wall);
    _load();
  }
  static bool get available => kvLabAllowed || kKbPublicKey.isNotEmpty;
  bool get signedIn => _token != null;
  bool get linked => _org != null && secrets.get('plans/device') != null;
  String? get org => _org;
  DateTime now() => clock.now();

  void _load() {
    try {
      if (file == null || !file!.existsSync()) return;
      final j = jsonDecode(file!.readAsStringSync());
      _org = j['org'];
      _key = j['key'];
      clock = KbClock(DateTime.fromMillisecondsSinceEpoch(j['seen'], isUtc: true), wall);
      // the time itself is sealed, so a changed file only costs the licence
      final mac = secrets.get('plans/device');
      if (mac == null || j['seal'] != _seal(j, mac)) return;
      if (_org != null && _key != null && j['payload'] != null) {
        license = KbLicense.read(j['payload'], j['sig'], key: kvLabAllowed ? _key! : kKbPublicKey, lab: kvLabAllowed, org: _org!, device: device);
      }
    } catch (_) {
      license = null;
    }
  }

  String _seal(Map j, String k) => _mac(k, '${j['org']}|${j['key']}|${j['seen']}|${j['payload']}|${j['sig']}');

  void _save() {
    if (file == null) return;
    final j = {'org': _org, 'key': _key, 'seen': clock.now().millisecondsSinceEpoch, 'payload': license?.payload, 'sig': license?.sig};
    j['seal'] = _seal(j, secrets.get('plans/device') ?? '');
    file!.parent.createSync(recursive: true);
    final t = File('${file!.path}.tmp')..writeAsStringSync(jsonEncode(j), flush: true);
    t.renameSync(file!.path);
  }

  Future<dynamic> _ask(String method, String path, {Object? body, Map<String, String> head = const {}, bool text = false}) async {
    if (!available) throw const KbError('off');
    try {
      final r = await _http.openUrl(method, base.resolve(path));
      r.followRedirects = false;
      r.persistentConnection = false; // a kept connection is dead after the computer slept, and an order must not be sent twice to find out
      head.forEach(r.headers.set);
      if (body != null) {
        r.headers.contentType = ContentType.json;
        r.add(utf8.encode(jsonEncode(body)));
      }
      final a = await r.close().timeout(const Duration(seconds: 8));
      final s = await utf8.decodeStream(a);
      reachable = true;
      if (text && a.statusCode == 200) return s;
      final j = s.isEmpty ? {} : jsonDecode(s);
      if (a.statusCode != 200) throw KbError('${j['error'] ?? a.statusCode}', j['detail'], a.statusCode);
      return j;
    } on KbError {
      rethrow;
    } catch (_) {
      reachable = false;
      throw const KbError('offline');
    }
  }

  // ---- the owner (or another member)
  Future<void> signIn(String org, String user, String password) async {
    final j = await _ask('POST', '/pos/login', body: {'org': org, 'user': user, 'password': password, 'device': 'KAYAN DESK $device'}).catchError((e) => throw e is KbError && e.status == 401 ? const KbError('bad login') : e);
    _token = j['token'];
    await refresh();
  }

  /// First sign-in: the person chooses the password alone, with the code the manager passed on. Answers the user name.
  Future<String> join(String org, String code, String password) async => (await _ask('POST', '/pos/join', body: {'org': org, 'code': code, 'password': password}))['user'];

  /// Prices for branches that are only described by their needs; nobody has to sign in for it.
  Future<Map> estimate(List groups, String term) async => await _ask('POST', '/bill/estimate', body: {'groups': groups, 'term': term});

  void signOut() {
    _token = null;
    me = who = null;
    notifyListeners();
  }

  Map<String, String> get _bearer => {'Authorization': 'Bearer $_token'};
  Future<dynamic> get(String p, {bool text = false}) => _ask('GET', p, head: _bearer, text: text).catchError(_out);
  Future<dynamic> post(String p, Object b) => _ask('POST', p, body: b, head: _bearer).catchError(_out);
  Never _out(Object e) {
    if (e is KbError && (e.code == 'sign_in' || e.code == 'sign in' || e.status == 401)) {
      signOut();
      throw const KbError('sign_in');
    }
    throw e;
  }

  Future<void> refresh() async {
    try {
      config = await _ask('GET', '/bill/config');
      catalog = await _ask('GET', '/bill/catalog');
      if (signedIn) who = await get('/pos/me');
      if (signedIn && who!['member']['role'] == 'owner') me = await get('/bill/me');
      if (linked) await renew();
    } finally {
      checked = DateTime.now();
      notifyListeners();
    }
  }

  // ---- this computer
  Map<String, String> get _dev => {'x-kb-org': _org ?? '', 'x-kb-device': device, 'Authorization': 'Bearer ${secrets.get('plans/device') ?? ''}'};

  /// Types the code that the owner's account shows. The owner still has to say yes there.
  Future<String> claim(String org, String code, String name) async {
    final j = await _ask('POST', '/bill/link/claim', body: {'device': device, 'code': code.replaceAll(RegExp(r'\s'), ''), 'name': name});
    final c = await _ask('GET', '/bill/config');
    secrets.put('plans/device', j['secret']);
    _org = org;
    _key = c['key']['n'];
    license = null;
    revoked = false;
    _save();
    notifyListeners();
    return j['link'];
  }

  Future<void> renew() async {
    if (!linked) return;
    try {
      final j = await _ask('GET', '/bill/device/license', head: _dev);
      final l = KbLicense.read(j['payload'], j['sig'], key: kvLabAllowed ? _key ?? '' : kKbPublicKey, lab: kvLabAllowed, org: _org!, device: device, last: license);
      if (l != null) {
        license = l;
        l.enforce ? secrets.put('plans/enforce', '1') : secrets.drop('plans/enforce');
        clock.correct(l.issued);
      }
      _save();
    } on KbError catch (e) {
      if (e.code == 'revoked' || e.code == 'device') {
        // taken back by the owner: the paid part ends here, settings stay
        license = null;
        revoked = e.code == 'revoked';
        if (revoked) {
          secrets.drop('plans/device');
          _held.clear();
        }
        _save();
      } else if (e.code == 'offline') {
        _save(); // the time already seen is kept, so a clock turned back later adds nothing
      } else {
        rethrow;
      }
    }
    notifyListeners();
  }

  void start({Duration every = const Duration(seconds: 60)}) {
    _beat ??= Timer.periodic(every, (_) async {
      if (signedIn) {
        try {
          who = await get('/pos/me');
          notifyListeners();
        } on KbError {/* a refusal signs out by itself; no network changes nothing until the session ends */}
      }
      if (!linked) return;
      try {
        await renew();
        for (final k in _held.keys.toList()) {
          final i = k.indexOf('|');
          await _ask('POST', '/bill/device/seat', body: {'kind': k.substring(0, i), 'source': k.substring(i + 1)}, head: _dev);
        }
      } on KbError {
        notifyListeners();
      }
    });
  }

  Future<void> caps(Map<String, String> found) async => linked ? await _ask('POST', '/bill/device/caps', body: {'caps': found}, head: _dev) : null;

  /// Called after a paid part really worked with permission. The first time starts the days of a chosen trial.
  Future<void> used(String family, String feature) async {
    if (!linked || !reachable) return;
    try {
      await _ask('POST', '/bill/device/trial', body: {'family': family, 'feature': feature, 'ok': true, 'permitted': true}, head: _dev);
      await renew();
    } on KbError {/* no trial was chosen */}
  }

  // ---- the three questions
  KbRights get rights => license?.rights(now()) ?? KbRights.free;

  /// Until KAYAN switches it on, the plan is only compared and written down; nobody loses anything.
  /// Once on, it stays on when the licence is removed or damaged: losing a licence must never open more.
  bool get enforce => license?.enforce ?? secrets.get('plans/enforce') == '1';
  bool has(String feature) {
    if (rights.features.contains(feature)) return true;
    if (!enforce) shadow.add(feature);
    return !enforce;
  }

  int limit(String kind) => enforce ? rights.of(kind) : 1 << 20;

  /// A place for one source. The same source in a second window, or on a second computer of the branch, is no second place.
  Future<KbWhy?> take(String kind, String source) async {
    if (!enforce) return null;
    final k = '$kind|$source';
    if (_held.containsKey(k)) {
      _held[k] = _held[k]! + 1;
      return null;
    }
    if (rights.of(kind) == 0) return license?.holdUntil?.isAfter(now()) == true ? KbWhy.hold : KbWhy.plan;
    final pick = license?.chosen(kind);
    try {
      await _ask('POST', '/bill/device/seat', body: {'kind': kind, 'source': source}, head: _dev);
    } on KbError catch (e) {
      if (e.code == 'full') return KbWhy.full;
      if (e.code == 'hold') return KbWhy.hold;
      if (e.code == 'not_selected') return KbWhy.choice;
      // without a network, without a linked computer, or with a service in trouble: this computer's own count, inside the last signed limit, and nothing new is added to the choice
      if (_held.keys.where((x) => x.startsWith('$kind|')).length >= rights.of(kind)) return KbWhy.full;
      if (pick != null && !pick.contains(source)) return KbWhy.choice;
    }
    _held[k] = 1;
    return null;
  }

  void leave(String kind, String source) {
    final k = '$kind|$source', n = _held[k];
    if (n == null) return;
    if (n > 1) {
      _held[k] = n - 1;
      return;
    }
    _held.remove(k);
    if (linked) unawaited(_ask('POST', '/bill/device/leave', body: {'kind': kind, 'source': source}, head: _dev).then<void>((_) {}, onError: (_) {}));
  }

  static String newKey() => List.generate(20, (_) => 'abcdefghijkmnpqrstuvwxyz23456789'[Random.secure().nextInt(32)]).join();
  @override
  void dispose() {
    _beat?.cancel();
    _http.close(force: true);
    super.dispose();
  }
}

KbPlans? kbPlans;
KbPlans kbOpen(String device, Directory dir) => kbPlans ??= KbPlans(secrets: KvWindowsSecrets(), device: device, file: File('${dir.path}/plans.json'))..start();

String _mac(String k, String s) => Hmac(sha256, utf8.encode(k)).convert(utf8.encode(s)).toString();
