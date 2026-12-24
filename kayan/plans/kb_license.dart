// KAYAN plans in the program: the signed statement of what this branch has, and what still counts without a network.
// It answers "is it in the plan", never "may this person look" — that stays with roles, permits and acceptance.
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// The key of the real service will stand here when there is one. Empty = no licence is accepted outside the laboratory.
const String kKbPublicKey = '';

BigInt _big(Uint8List b) => b.fold(BigInt.zero, (a, x) => (a << 8) | BigInt.from(x));

/// RSA PKCS#1 v1.5 with SHA-256, the same scheme the update check uses. The whole block is compared, not only the end.
bool kbVerify(String text, String signature, String modulusHex) {
  try {
    final sig = base64.decode(signature), n = BigInt.parse(modulusHex, radix: 16), k = (n.bitLength + 7) ~/ 8;
    if (k < 256 || sig.length != k || _big(sig) >= n) return false;
    const head = [0x30, 0x31, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x01, 0x05, 0x00, 0x04, 0x20];
    final want = [0, 1, ...List.filled(k - 3 - head.length - 32, 255), 0, ...head, ...sha256.convert(utf8.encode(text)).bytes];
    return _big(sig).modPow(BigInt.from(65537), n) == _big(Uint8List.fromList(want));
  } catch (_) {
    return false;
  }
}

class KbRights {
  final int desk, cameras, analytics;
  final Set<String> features;
  const KbRights(this.desk, this.cameras, this.analytics, this.features);

  /// What every KAYAN customer keeps, with or without a plan, a network or a licence service.
  static const free = KbRights(0, 1, 0, {'remote', 'view', 'file_transfer', 'address_book', 'favorites', 'recent', 'support', 'compat_check', 'live_local'});
  int of(String kind) => kind == 'desk' ? desk : (kind == 'cameras' ? cameras : analytics);
  KbRights or(KbRights o) => KbRights(max(desk, o.desk), max(cameras, o.cameras), max(analytics, o.analytics), {...features, ...o.features});
}

class KbGrant {
  final String kind;
  final DateTime? from, until;
  final KbRights rights;
  final List<String> items;
  KbGrant(Map j)
      : kind = j['kind'],
        from = _t(j['from']),
        until = _t(j['until']),
        items = [...j['items'] ?? const []],
        rights = KbRights(j['desk'], j['cameras'], j['analytics'], {...j['features']});
}

DateTime? _t(Object? v) => v is int ? DateTime.fromMillisecondsSinceEpoch(v, isUtc: true) : null;

class KbLicense {
  final String payload, sig;
  final Map j;
  final List<KbGrant> grants;
  KbLicense._(this.payload, this.sig, this.j) : grants = [for (final g in j['grants']) KbGrant(g)];

  /// Null when anything is not as it should be: signature, environment, company, computer or an older statement.
  static KbLicense? read(String payload, String sig, {required String key, required bool lab, required String org, required String device, KbLicense? last}) {
    if (key.isEmpty || !kbVerify(payload, sig, key)) return null;
    try {
      final j = jsonDecode(payload) as Map;
      if (j['v'] != 1 || j['org'] != org || j['device'] != device || (j['env'] == 'lab') != lab) return null;
      if (last != null && (j['seq'] < last.j['seq'] || j['issued'] < last.j['issued'])) return null;
      return KbLicense._(payload, sig, j);
    } catch (_) {
      return null;
    }
  }

  DateTime get issued => _t(j['issued'])!;
  DateTime get offline => _t(j['offline'])!;
  DateTime? get holdUntil => _t(j['holdUntil']);
  bool get enforce => j['enforce'] == true;
  String get branch => j['branch'];
  String get branchName => j['branchName'];
  String get orgName => j['orgName'] ?? j['org'];

  List<KbGrant> live(DateTime t) => t.isBefore(offline) ? [for (final g in grants) if ((g.from == null || !t.isBefore(g.from!)) && (g.until == null || t.isBefore(g.until!))) g] : [];
  KbRights rights(DateTime t) => live(t).fold(KbRights.free, (a, g) => a.or(g.rights));

  /// When the first right ends without a new answer from the service.
  DateTime? endOf(DateTime t) => live(t).isEmpty ? null : ([offline, for (final g in live(t)) if (g.until != null) g.until!]..sort()).first;

  /// The owner's choice when more is set up than the plan holds. Null = nobody chose, so nothing starts by itself.
  List<String>? chosen(String kind) => (j['select'] as Map?)?[kind] == null ? null : [...(j['select'] as Map)[kind]];
  bool inside(String kind, String source, int configured, DateTime t) {
    final m = rights(t).of(kind), c = chosen(kind);
    return configured <= m || (c != null && c.take(m).contains(source));
  }
}

/// Time that does not go back: turning the clock back or starting again never adds a day.
class KbClock {
  final DateTime Function() _wall;
  final _run = Stopwatch()..start();
  late DateTime _start;
  Duration _ahead = Duration.zero;
  DateTime seen;
  KbClock(this.seen, [DateTime Function()? wall]) : _wall = wall ?? DateTime.now {
    _start = _max(_wall().toUtc(), seen);
  }
  static DateTime _max(DateTime a, DateTime b) => a.isAfter(b) ? a : b;
  DateTime now() => seen = _max(_max(_wall().toUtc().subtract(_ahead), _start.add(_run.elapsed)), seen);

  /// The signed time of the service is the only thing that may correct a clock that ran ahead.
  void correct(DateTime service) {
    seen = service.toUtc();
    _start = seen;
    _ahead = _wall().toUtc().difference(seen);
    _run.reset();
  }
}
