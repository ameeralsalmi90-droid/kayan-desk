// KAYAN VISION: sources, channels, zones, who may do what, approvals, secrets and the audit log.
// Every service asks [KvGate] itself: hiding a button is never the protection.
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart' as w32;

import 'kv_analysis.dart';

/// This version is for the laboratory: a source that is not a laboratory device of this computer is saved but never opened.
/// Changing it is a release decision that needs the owner's approval and the permits listed in the guide.
const bool kKvRealSources = false;

/// The laboratory (drawn cameras, invented events) exists only in builds made for trials. A customer build has none of it:
/// there the module says what is missing instead of showing something that looks alive.
const bool kKvLabBuild = bool.fromEnvironment('KAYAN_VISION_LAB');
bool kvLabAllowed = kKvLabBuild; // changed only by the tests

final _rnd = Random.secure();
String kvId(String p) => '$p-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_rnd.nextInt(1 << 32).toRadixString(36)}';

// ---------- sources ----------

enum KvKind { ip, recorder, encoder, vendor, battery }

/// What was found out about one ability of one channel.
enum KvCap { tested, partial, unsupported, untested, waiting }

const kvAbilities = ['live', 'sub', 'archive', 'events', 'clock'];

class KvChannel {
  final String id; // stable: source id + the recorder's own channel token, never the position in a list
  final String token;
  String name, codec;
  Uri? main, sub;
  String? recording;
  final caps = <String, (KvCap, String, DateTime?)>{};
  Duration? skew;
  DateTime? skewAt;
  KvChannel(this.id, this.token, this.name, {this.codec = '', this.main, this.sub, this.recording});

  /// A clock that is off by more than this cannot place a short event (a drawer) in time.
  static const maxSkew = Duration(seconds: 2);
  bool get clockGood => skew != null && skew!.abs() <= maxSkew;

  Map toJson() => {
        'id': id,
        'token': token,
        'name': name,
        'codec': codec,
        'main': main?.toString(),
        'sub': sub?.toString(),
        'recording': recording,
        'skew': skew?.inMilliseconds,
        'skewAt': skewAt?.toIso8601String(),
        'caps': {for (final e in caps.entries) e.key: [e.value.$1.name, e.value.$2, e.value.$3?.toIso8601String()]},
      };
  static KvChannel of(Map j) {
    final c = KvChannel(j['id'], j['token'], j['name'],
        codec: j['codec'] ?? '',
        main: j['main'] == null ? null : Uri.parse(j['main']),
        sub: j['sub'] == null ? null : Uri.parse(j['sub']),
        recording: j['recording']);
    if (j['skew'] != null) c.skew = Duration(milliseconds: j['skew']);
    c.skewAt = DateTime.tryParse(j['skewAt'] ?? '');
    (j['caps'] as Map? ?? {}).forEach((k, v) => c.caps[k] = (KvCap.values.byName(v[0]), v[1], DateTime.tryParse(v[2] ?? '')));
    return c;
  }
}

class KvSource {
  final String id, branch;
  String name;
  final KvKind kind;
  final String host;
  final int port;
  final String user;
  final bool lab;
  String maker, model, firmware;
  final List<KvChannel> channels;
  KvSource(
      {required this.id,
      required this.branch,
      required this.name,
      required this.kind,
      required this.host,
      required this.port,
      required this.user,
      this.lab = false,
      this.maker = '',
      this.model = '',
      this.firmware = '',
      List<KvChannel>? channels})
      : channels = channels ?? [];

  Map toJson() => {
        'id': id,
        'branch': branch,
        'name': name,
        'kind': kind.name,
        'host': host,
        'port': port,
        'user': user,
        'lab': lab,
        'maker': maker,
        'model': model,
        'firmware': firmware,
        'channels': [for (final c in channels) c.toJson()],
      };
  static KvSource of(Map j) => KvSource(
      id: j['id'],
      branch: j['branch'],
      name: j['name'],
      kind: KvKind.values.byName(j['kind']),
      host: j['host'],
      port: j['port'],
      user: j['user'],
      lab: j['lab'] == true,
      maker: j['maker'] ?? '',
      model: j['model'] ?? '',
      firmware: j['firmware'] ?? '',
      channels: [for (final c in j['channels'] as List) KvChannel.of(c)]);

  /// Cameras live inside the shop's own network; an address on the internet is never opened.
  static bool insideNetwork(String host) {
    final a = InternetAddress.tryParse(host);
    if (a == null || a.type != InternetAddressType.IPv4) return host == 'localhost';
    final b = a.rawAddress;
    return b[0] == 127 || b[0] == 10 || b[0] == 192 && b[1] == 168 || b[0] == 172 && b[1] >= 16 && b[1] < 32 || b[0] == 169 && b[1] == 254;
  }
}

enum KvZoneUse { till, shelf, queue, service, aisle, kitchen, receiving, restricted }

/// A place in a branch seen by one channel during one period. Moving the camera ends the period and starts another.
class KvZone {
  final String id, branch, channel;
  String name;
  final KvZoneUse use;
  final KvRect area;
  final List<KvRect> except;

  /// the till or the product this place belongs to
  final String subject;
  final int cols, rows;
  final DateTime from;
  DateTime? to;
  Uint8List? reference;
  bool calibrated;
  KvZone(
      {required this.id,
      required this.branch,
      required this.channel,
      required this.name,
      required this.use,
      required this.area,
      this.except = const [],
      this.subject = '',
      this.cols = 12,
      this.rows = 4,
      required this.from,
      this.to,
      this.reference,
      this.calibrated = false});

  bool activeAt(DateTime t) => !t.isBefore(from) && (to == null || t.isBefore(to!));

  Map toJson() => {
        'id': id,
        'branch': branch,
        'channel': channel,
        'name': name,
        'use': use.name,
        'area': area.toJson(),
        'except': [for (final e in except) e.toJson()],
        'subject': subject,
        'cols': cols,
        'rows': rows,
        'from': from.toIso8601String(),
        'to': to?.toIso8601String(),
        'ref': reference == null ? null : base64.encode(gzip.encode(reference!)),
        'ok': calibrated,
      };
  static KvZone of(Map j) => KvZone(
      id: j['id'],
      branch: j['branch'],
      channel: j['channel'],
      name: j['name'],
      use: KvZoneUse.values.byName(j['use']),
      area: KvRect.of(j['area']),
      except: [for (final e in j['except'] ?? []) KvRect.of(e)],
      subject: j['subject'] ?? '',
      cols: j['cols'] ?? 12,
      rows: j['rows'] ?? 4,
      from: DateTime.parse(j['from']),
      to: DateTime.tryParse(j['to'] ?? ''),
      reference: j['ref'] == null ? null : Uint8List.fromList(gzip.decode(base64.decode(j['ref']))),
      calibrated: j['ok'] == true);
}

// ---------- who and what ----------

enum KvPerm { live, playback, review, rules, devices, privacy, tasks, approve, health, owner, emergency }

/// Things that need an official permit besides a user's permission.
enum KvUse { live, playback, visualObjects, visualPeople, posLink, notify, export }

class KvRefused implements Exception {
  final String code, ar, en;
  const KvRefused(this.code, this.ar, this.en);
  @override
  String toString() => 'KvRefused($code) $en';
}

/// A written permit: who gave it, for what, where and until when. A tick in the program is not a permit.
class KvApproval {
  final String id, issuer, reference;
  final Set<KvUse> uses;
  final Set<String> branches;
  final DateTime from, until;
  final String by;
  DateTime? withdrawn;
  KvApproval(this.id, this.issuer, this.reference, this.uses, this.branches, this.from, this.until, this.by, [this.withdrawn]);
  bool covers(KvUse u, String branch, DateTime t) => withdrawn == null && uses.contains(u) && branches.contains(branch) && !t.isBefore(from) && t.isBefore(until);
  Map toJson() => {
        'id': id,
        'issuer': issuer,
        'reference': reference,
        'uses': [for (final u in uses) u.name],
        'branches': [...branches],
        'from': from.toIso8601String(),
        'until': until.toIso8601String(),
        'by': by,
        'withdrawn': withdrawn?.toIso8601String()
      };
  static KvApproval of(Map j) => KvApproval(j['id'], j['issuer'], j['reference'], {for (final u in j['uses']) KvUse.values.byName(u)}, {...(j['branches'] as List).cast<String>()},
      DateTime.parse(j['from']), DateTime.parse(j['until']), j['by'], DateTime.tryParse(j['withdrawn'] ?? ''));
}

/// Made only by [KvGate.open] from a signed grant; the company comes from the grant, never from what a caller says.
class KvSession {
  final String tenant, user, grant;
  final Set<KvPerm> perms;

  /// null: every branch of the company
  final Set<String>? branches;

  /// null: every channel of those branches
  final Set<String>? channels;
  final DateTime until;
  bool _open = true;
  KvSession._(this.tenant, this.user, this.grant, this.perms, this.branches, this.channels, this.until);
}

/// Issues and checks grants, answers "may this user do this here now" and tells open views when the answer changes.
class KvGate {
  final String tenant;
  final List<int> _key;
  final KvAudit audit;
  final DateTime Function() now;
  final approvals = <KvApproval>[];
  final _sessions = <KvSession>[];
  final _revoked = <String>{};

  /// Called when something may have been taken away; every open view asks again.
  final changed = <void Function()>[];
  KvGate(this.tenant, this._key, this.audit, {DateTime Function()? now}) : now = now ?? DateTime.now;

  String issue(String user, Set<KvPerm> perms, {Set<String>? branches, Set<String>? channels, Duration life = const Duration(hours: 12)}) {
    final b = base64Url.encode(utf8.encode(jsonEncode({
      'id': kvId('g'),
      'tenant': tenant,
      'user': user,
      'perms': [for (final p in perms) p.name],
      'branches': branches?.toList(),
      'channels': channels?.toList(),
      'until': now().add(life).toIso8601String()
    })));
    return '$b.${Hmac(sha256, _key).convert(utf8.encode(b))}';
  }

  KvSession open(String grant) {
    final p = grant.split('.');
    if (p.length != 2 || Hmac(sha256, _key).convert(utf8.encode(p[0])).toString() != p[1]) throw _no;
    final j = jsonDecode(utf8.decode(base64Url.decode(p[0])));
    final s = KvSession._(j['tenant'], j['user'], j['id'], {for (final x in j['perms']) KvPerm.values.byName(x)}, (j['branches'] as List?)?.cast<String>().toSet(),
        (j['channels'] as List?)?.cast<String>().toSet(), DateTime.parse(j['until']));
    if (s.tenant != tenant || _revoked.contains(s.grant) || !now().isBefore(s.until)) throw _no;
    _sessions.add(s);
    audit.add(s.user, 'session.open', '');
    return s;
  }

  static const _no = KvRefused('permission', 'لا تملك صلاحية لهذا الإجراء', 'You are not allowed to do this');

  void revoke(String user, {KvSession? keep}) {
    for (final s in _sessions.where((s) => s.user == user && s != keep)) {
      s._open = false;
      _revoked.add(s.grant);
    }
    _sessions.removeWhere((s) => !s._open);
    audit.add(user, 'session.revoked', '');
    poke();
  }

  void poke() {
    for (final f in List.of(changed)) {
      f();
    }
  }

  bool may(KvSession s, KvPerm p, {String? branch, String? channel}) =>
      s._open &&
      s.tenant == tenant &&
      now().isBefore(s.until) &&
      s.perms.contains(p) &&
      (branch == null || s.branches == null || s.branches!.contains(branch)) &&
      (channel == null || s.channels == null || s.channels!.contains(channel));

  void need(KvSession s, KvPerm p, {String? branch, String? channel}) {
    if (may(s, p, branch: branch, channel: channel)) return;
    audit.add(s.user, 'refused.${p.name}', branch ?? '');
    throw _no;
  }

  bool permitted(KvUse u, String branch, {required bool lab, DateTime? at}) => lab || approvals.any((a) => a.covers(u, branch, at ?? now()));

  /// The permit side: laboratory material is free, everything else needs a written permit that covers it today.
  void needPermit(KvSession s, KvUse u, String branch, {required bool lab}) {
    if (u == KvUse.export) {
      audit.add(s.user, 'refused.export', branch);
      throw const KvRefused('export', 'هذا الإصدار لا ينسخ التسجيلات ولا يرسلها. يتم ذلك من جهاز التسجيل وبإجراءاته النظامية',
          'This version never copies or sends recordings; that is done at the recorder, by its legal procedure');
    }
    if (permitted(u, branch, lab: lab)) return;
    audit.add(s.user, 'refused.permit.${u.name}', branch);
    throw const KvRefused('permit', 'يحتاج موافقة نظامية موثقة وسارية لهذا الفرع', 'Needs a documented permit that is valid for this branch');
  }

  void needSource(KvSession s, KvSource src) {
    if (!KvSource.insideNetwork(src.host)) {
      throw const KvRefused('address', 'العنوان خارج شبكة الفرع، ولا يُفتح من هنا', 'The address is outside the shop network');
    }
    // the word "lab" in a file opens nothing by itself: it counts only in a trial build, and only for this computer
    final lab = src.lab && kvLabAllowed && src.host == '127.0.0.1';
    if (!lab && (src.lab || !kKvRealSources)) {
      audit.add(s.user, 'refused.real', src.branch);
      throw const KvRefused('lab-only', 'هذا الإصدار تجريبي: يعمل مع كاميرات المختبر فقط، والكاميرات الحقيقية تنتظر الموافقات',
          'This is a trial version: laboratory cameras only, real cameras wait for the permits');
    }
  }
}

/// Who did what and when; each line carries the hash of the line before it. Never pictures, addresses or passwords.
class KvAudit {
  final File? file;
  final lines = <Map>[];
  String _last = '';
  KvAudit(this.file) {
    if (file == null || !file!.existsSync()) return;
    for (final l in file!.readAsLinesSync()) {
      try {
        lines.add(jsonDecode(l));
      } catch (_) {
        lines.add({'bad': true});
      }
    }
    _last = lines.isEmpty ? '' : '${lines.last['h']}';
  }

  static String _hash(String before, Map m) => sha256.convert(utf8.encode('$before|${m['at']}|${m['who']}|${m['what']}|${m['on']}')).toString();

  void add(String who, String what, String on) {
    final m = {'at': DateTime.now().toUtc().toIso8601String(), 'who': who, 'what': what, 'on': on};
    m['h'] = _last = _hash(_last, m);
    lines.add(m);
    file?.writeAsStringSync('${jsonEncode(m)}\n', mode: FileMode.append);
  }

  bool get intact {
    var b = '';
    for (final m in lines) {
      if (m['bad'] == true || _hash(b, m) != m['h']) return false;
      b = m['h'];
    }
    return true;
  }
}

// ---------- secrets ----------

abstract class KvSecrets {
  void put(String key, String value);
  String? get(String key);
  void drop(String key);
}

class KvMemorySecrets implements KvSecrets {
  final _m = <String, String>{};
  @override
  void put(String key, String value) => _m[key] = value;
  @override
  String? get(String key) => _m[key];
  @override
  void drop(String key) => _m.remove(key);
}

/// Windows Credential Manager of this Windows user. Camera logins are never written in the settings files or the log.
class KvWindowsSecrets implements KvSecrets {
  static const _pre = 'KAYAN DESK/vision/';
  @override
  void put(String key, String value) => using((a) {
        final b = utf8.encode(value);
        final p = a<Uint8>(b.length + 1)..asTypedList(b.length).setAll(0, b);
        final c = a<w32.CREDENTIAL>();
        c.ref
          ..Type = 1
          ..TargetName = '$_pre$key'.toNativeUtf16(allocator: a)
          ..CredentialBlobSize = b.length
          ..CredentialBlob = p
          ..Persist = 2
          ..UserName = 'KAYAN DESK'.toNativeUtf16(allocator: a);
        if (w32.CredWrite(c, 0) == 0) throw const KvRefused('secret', 'تعذر حفظ كلمة المرور في مخزن ويندوز', 'Windows could not store the password');
      });
  @override
  String? get(String key) => using((a) {
        final o = a<Pointer<w32.CREDENTIAL>>();
        if (w32.CredRead('$_pre$key'.toNativeUtf16(allocator: a), 1, 0, o) == 0) return null;
        final c = o.value.ref;
        final s = utf8.decode(c.CredentialBlob.asTypedList(c.CredentialBlobSize).toList());
        w32.CredFree(o.value);
        return s;
      });
  @override
  void drop(String key) => using((a) => w32.CredDelete('$_pre$key'.toNativeUtf16(allocator: a), 1, 0));
}
