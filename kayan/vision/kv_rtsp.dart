// KAYAN VISION: RTSP client (RTP inside the same TCP connection), H.264 / H.265 / MJPEG, live and archive.
// Reads only: the client never sends a command that changes a camera or a recorder.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

enum KvFail { unreachable, denied, notFound, unsupported, busy, weakLogin, protocol, silent, notAllowed }

class KvRtspException implements Exception {
  final KvFail fail;
  final String detail;
  KvRtspException(this.fail, [this.detail = '']);
  @override
  String toString() => '${fail.name} $detail';
}

String _md5(String s) => md5.convert(utf8.encode(s)).toString();
String _sha(String s) => sha256.convert(utf8.encode(s)).toString();

/// `Digest realm="a", nonce="b"` as a map; also used by the laboratory server.
Map<String, String> kvAuthFields(String h) => {
      for (final m in RegExp(r'(\w+)=(?:"([^"]*)"|([^,\s]+))').allMatches(h)) m[1]!.toLowerCase(): m[2] ?? m[3]!,
    };

String kvDigest(Map<String, String> c, String user, String pass, String method, String uri, {String nc = '00000001', String cn = ''}) {
  final h = (c['algorithm'] ?? 'MD5').toUpperCase().startsWith('SHA-256') ? _sha : _md5;
  final a = h('$user:${c['realm']}:$pass'), b = h('$method:$uri');
  return c.containsKey('qop') ? h('$a:${c['nonce']}:$nc:$cn:auth:$b') : h('$a:${c['nonce']}:$b');
}

class KvTrack {
  final String control, codec;
  final int payload, clock;
  final List<Uint8List> sets;
  KvTrack(this.control, this.codec, this.payload, this.clock, this.sets);
}

/// One complete picture still compressed: Annex-B for H.26x, a whole file for JPEG.
class KvUnit {
  final Uint8List data;
  final int rtp;
  final bool key;

  /// The recorder's own time of this picture (archive only).
  final DateTime? at;
  KvUnit(this.data, this.rtp, this.key, this.at);
}

class _Reply {
  final int code;
  final Map<String, String> head;
  final String body;
  _Reply(this.code, this.head, this.body);
}

class KvRtsp {
  final Uri uri;
  final String user, _pass;
  final bool allowBasic;
  final Duration wait;
  final void Function(KvUnit u) onUnit;

  /// The camera's clock against ours, measured from its own sender reports.
  final void Function(DateTime camera, DateTime here)? onClock;
  KvRtsp(this.uri, this.user, this._pass, {required this.onUnit, this.onClock, this.allowBasic = false, this.wait = const Duration(seconds: 6)});

  Socket? _s;
  Uint8List _buf = Uint8List(1 << 16);
  int _from = 0, _to = 0, _seq = 0;
  final _waiting = <int, Completer<_Reply>>{};
  Map<String, String>? _challenge;
  bool _basic = false;
  int _nc = 0;
  String? _session;
  Timer? _alive;
  KvTrack? track;
  late KvDepacketizer _rtp;
  int bytes = 0, lost = 0;
  final _done = Completer<void>();

  /// Ends when the connection does.
  Future<void> get done => _done.future;

  /// [ready] runs before anything is played: it may refuse the format.
  Future<void> open({DateTime? from, DateTime? to, void Function(KvTrack t)? ready}) async {
    if (uri.userInfo.isNotEmpty) throw KvRtspException(KvFail.protocol, 'no login inside an address');
    try {
      _s = await Socket.connect(uri.host, uri.hasPort ? uri.port : 554, timeout: wait);
    } catch (e) {
      throw KvRtspException(KvFail.unreachable);
    }
    _s!.setOption(SocketOption.tcpNoDelay, true);
    _s!.listen(_data, onError: (_) => _end(), onDone: _end, cancelOnError: true);
    _s!.done.catchError((_) {});
    final target = uri.toString();
    final d = await _ask('DESCRIBE', target, {'Accept': 'application/sdp'});
    final t = track = parse(d.body);
    if (t == null) throw KvRtspException(KvFail.unsupported, 'no video track');
    ready?.call(t);
    _rtp = KvDepacketizer(t, onUnit, () => lost++);
    final base = d.head['content-base'] ?? target;
    final ctl = t.control.startsWith('rtsp://') ? t.control : t.control.isEmpty || t.control == '*' ? target : '${base.endsWith('/') ? base : '$base/'}${t.control}';
    // an address given by a device may only lead back to the same device
    if (Uri.parse(ctl).host != uri.host) throw KvRtspException(KvFail.notAllowed, 'other host');
    final replay = from != null;
    final su = await _ask('SETUP', ctl, {'Transport': 'RTP/AVP/TCP;unicast;interleaved=0-1', if (replay) 'Require': 'onvif-replay'});
    final ses = (su.head['session'] ?? '').split(';');
    _session = ses.first.trim();
    final life = int.tryParse(RegExp(r'timeout=(\d+)').firstMatch(su.head['session'] ?? '')?[1] ?? '') ?? 60;
    await _ask('PLAY', target, {
      if (replay) 'Require': 'onvif-replay',
      if (replay) 'Rate-Control': 'yes',
      'Range': replay ? 'clock=${_clock(from)}-${to == null ? '' : _clock(to)}' : 'npt=0.000-',
    });
    _alive = Timer.periodic(Duration(seconds: (life ~/ 2).clamp(5, 30)), (_) => _ask('OPTIONS', target).then((_) {}, onError: (_) {}));
  }

  static String _clock(DateTime t) => '${t.toUtc().toIso8601String().replaceAll(RegExp(r'[-:]'), '').split('.').first}Z';

  static KvTrack? parse(String sdp) {
    String? kind, control;
    var codec = '', pt = -1, clock = 90000;
    var sets = <Uint8List>[];
    KvTrack? got;
    void flush() {
      if (kind == 'video' && got == null) {
        if (pt == 26 && codec.isEmpty) codec = 'JPEG';
        if (codec.isNotEmpty) got = KvTrack(control ?? '', codec, pt, clock, sets);
      }
    }

    for (final l in const LineSplitter().convert(sdp).map((l) => l.trim())) {
      if (l.startsWith('m=')) {
        flush();
        final p = l.substring(2).split(' ');
        kind = p.first;
        pt = int.tryParse(p.last) ?? -1;
        if (p.length > 3) pt = int.tryParse(p[3]) ?? pt;
        codec = '';
        control = null;
        sets = [];
      } else if (kind == null) {
        continue;
      } else if (l.startsWith('a=control:')) {
        control = l.substring(10).trim();
      } else if (l.startsWith('a=rtpmap:$pt ')) {
        final p = l.substring(l.indexOf(' ') + 1).split('/');
        codec = p.first.toUpperCase();
        clock = int.tryParse(p.length > 1 ? p[1] : '') ?? 90000;
      } else if (l.startsWith('a=fmtp:$pt ')) {
        for (final m in RegExp(r'(?:sprop-parameter-sets|sprop-vps|sprop-sps|sprop-pps)=([^;\s]+)').allMatches(l)) {
          for (final s in m[1]!.split(',')) {
            try {
              sets.add(base64.decode(base64.normalize(s)));
            } catch (_) {}
          }
        }
      }
    }
    flush();
    return got;
  }

  Future<_Reply> _ask(String method, String target, [Map<String, String> more = const {}]) async {
    for (var turn = 0;; turn++) {
      final n = ++_seq;
      final c = _waiting[n] = Completer<_Reply>();
      final h = StringBuffer('$method $target RTSP/1.0\r\nCSeq: $n\r\nUser-Agent: KAYAN VISION\r\n');
      if (_session != null) h.write('Session: $_session\r\n');
      final ch = _challenge;
      if (_basic) {
        h.write('Authorization: Basic ${base64.encode(utf8.encode('$user:$_pass'))}\r\n');
      } else if (ch != null) {
        final nc = (++_nc).toRadixString(16).padLeft(8, '0'), cn = _md5('$n${ch['nonce']}').substring(0, 16);
        final r = kvDigest(ch, user, _pass, method, target, nc: nc, cn: cn);
        h.write('Authorization: Digest username="$user", realm="${ch['realm']}", nonce="${ch['nonce']}", uri="$target", response="$r"'
            '${ch.containsKey('algorithm') ? ', algorithm=${ch['algorithm']}' : ''}${ch.containsKey('qop') ? ', qop=auth, nc=$nc, cnonce="$cn"' : ''}'
            '${ch.containsKey('opaque') ? ', opaque="${ch['opaque']}"' : ''}\r\n');
      }
      more.forEach((k, v) => h.write('$k: $v\r\n'));
      try {
        _s!.write('$h\r\n');
      } catch (_) {
        throw KvRtspException(KvFail.unreachable);
      }
      final r = await c.future.timeout(wait, onTimeout: () => throw KvRtspException(KvFail.silent, method));
      if (r.code == 401 && turn == 0) {
        final w = r.head['www-authenticate'] ?? '';
        final digest = w.split('\n').where((l) => l.toLowerCase().startsWith('digest')).toList();
        // SHA-256 when it is offered, MD5 otherwise
        digest.sort((a, b) => (b.contains('SHA-256') ? 1 : 0) - (a.contains('SHA-256') ? 1 : 0));
        if (digest.isNotEmpty) {
          _challenge = kvAuthFields(digest.first);
        } else if (w.toLowerCase().contains('basic')) {
          if (!allowBasic) throw KvRtspException(KvFail.weakLogin, 'the source only offers a login that is readable on the network');
          _basic = true;
        } else {
          throw KvRtspException(KvFail.denied);
        }
        continue;
      }
      if (r.code == 200) return r;
      throw KvRtspException(
          switch (r.code) {
            401 || 403 => KvFail.denied,
            404 || 454 || 457 => KvFail.notFound,
            453 || 503 => KvFail.busy,
            415 || 461 || 551 || 501 => KvFail.unsupported,
            _ => KvFail.protocol,
          },
          '$method ${r.code}');
    }
  }

  void _data(Uint8List d) {
    bytes += d.length;
    if (_to + d.length > _buf.length) {
      final n = _to - _from;
      final b = n + d.length > _buf.length ? Uint8List((n + d.length) * 2) : _buf;
      b.setRange(0, n, _buf, _from);
      _buf = b;
      _from = 0;
      _to = n;
    }
    _buf.setAll(_to, d);
    _to += d.length;
    while (_from < _to) {
      if (_buf[_from] == 0x24) {
        if (_to - _from < 4) return;
        final n = _buf[_from + 2] << 8 | _buf[_from + 3];
        if (_to - _from < 4 + n) return;
        final p = Uint8List.sublistView(_buf, _from + 4, _from + 4 + n);
        _from += 4 + n;
        if (_buf[_from - 4 - n + 1] == 0) {
          _rtp.add(p);
        } else {
          _report(p);
        }
        continue;
      }
      final e = _headEnd();
      if (e < 0) {
        if (_to - _from > 65536) _end();
        return;
      }
      final lines = const LineSplitter().convert(utf8.decode(Uint8List.sublistView(_buf, _from, e), allowMalformed: true));
      final head = <String, String>{};
      for (final l in lines.skip(1)) {
        final i = l.indexOf(':');
        if (i < 0) continue;
        final k = l.substring(0, i).toLowerCase(), v = l.substring(i + 1).trim();
        head[k] = head.containsKey(k) ? '${head[k]}\n$v' : v;
      }
      final n = (int.tryParse(head['content-length'] ?? '') ?? 0).clamp(0, 1 << 20);
      if (_to < e + 4 + n) return;
      final body = utf8.decode(Uint8List.sublistView(_buf, e + 4, e + 4 + n), allowMalformed: true);
      _from = e + 4 + n;
      if (lines.isEmpty || !lines.first.startsWith('RTSP/')) continue;
      final code = int.tryParse(lines.first.split(' ').elementAtOrNull(1) ?? '') ?? 0;
      _waiting.remove(int.tryParse(head['cseq'] ?? ''))?.complete(_Reply(code, head, body));
    }
    _from = _to = 0;
  }

  int _headEnd() {
    for (var i = _from; i + 3 < _to; i++) {
      if (_buf[i] == 13 && _buf[i + 1] == 10 && _buf[i + 2] == 13 && _buf[i + 3] == 10) return i;
    }
    return -1;
  }

  void _report(Uint8List p) {
    if (p.length < 20 || p[1] != 200) return;
    onClock?.call(kvNtp(ByteData.sublistView(p), 8), DateTime.now().toUtc());
  }

  void _end() {
    _alive?.cancel();
    for (final c in _waiting.values) {
      if (!c.isCompleted) c.completeError(KvRtspException(KvFail.unreachable, 'closed'));
    }
    _waiting.clear();
    if (!_done.isCompleted) _done.complete();
  }

  Future<void> close() async {
    _alive?.cancel();
    if (_s != null && _session != null && !_done.isCompleted) {
      try {
        await _ask('TEARDOWN', uri.toString()).timeout(const Duration(milliseconds: 400));
      } catch (_) {}
    }
    _s?.destroy();
    _end();
  }
}

DateTime kvNtp(ByteData d, int at) =>
    DateTime.fromMicrosecondsSinceEpoch((d.getUint32(at) - 2208988800) * 1000000 + (d.getUint32(at + 4) * 1000000 >> 32), isUtc: true);

/// RTP packets to whole pictures. After a lost packet nothing is shown until the next complete picture.
class KvDepacketizer {
  final KvTrack t;
  final void Function(KvUnit) got;
  final void Function() lost;
  KvDepacketizer(this.t, this.got, this.lost);
  final _nals = <Uint8List>[];
  BytesBuilder? _fu;
  int _seq = -1, _ts = -1;
  bool _bad = true, _key = false;
  DateTime? _at;
  final _jpeg = BytesBuilder();
  Uint8List? _jhead;

  void add(Uint8List p) {
    if (p.length < 12 || p[0] >> 6 != 2 || (p[1] & 0x7F) != t.payload) return;
    final d = ByteData.sublistView(p);
    final seq = d.getUint16(2), ts = d.getUint32(4);
    var o = 12 + (p[0] & 15) * 4, end = p.length;
    DateTime? at;
    if (p[0] & 0x10 != 0) {
      if (o + 4 > end) return;
      final n = d.getUint16(o + 2) * 4;
      if (o + 4 + n > end) return;
      if (d.getUint16(o) == 0xABAC && n >= 8) at = kvNtp(d, o + 4);
      o += 4 + n;
    }
    if (p[0] & 0x20 != 0 && end > o) end -= p[end - 1];
    if (end <= o) return;
    if (_seq >= 0 && seq != (_seq + 1) & 0xFFFF) {
      lost();
      _bad = true;
      _drop();
    }
    _seq = seq;
    if (ts != _ts) {
      _flush();
      _ts = ts;
      _at = null;
    }
    _at = at ?? _at;
    final b = Uint8List.sublistView(p, o, end);
    if (t.codec == 'JPEG') {
      _addJpeg(b);
    } else if (t.codec == 'H265' || t.codec == 'HEVC') {
      _add265(b);
    } else {
      _add264(b);
    }
    if (p[1] & 0x80 != 0) _flush();
  }

  void _drop() {
    _nals.clear();
    _fu = null;
    _key = false;
    _jpeg.clear();
    _jhead = null;
  }

  void _nal(Uint8List n) {
    if (n.isEmpty) return;
    if (t.codec == 'H264') {
      if (n[0] & 31 == 5) _key = true;
    } else {
      final k = n[0] >> 1 & 63;
      if (k >= 16 && k <= 21) _key = true;
    }
    _nals.add(n);
  }

  void _add264(Uint8List b) {
    final k = b[0] & 31;
    if (k == 24) {
      for (var i = 1; i + 2 <= b.length;) {
        final n = b[i] << 8 | b[i + 1];
        i += 2;
        if (i + n > b.length) break;
        _nal(Uint8List.fromList(Uint8List.sublistView(b, i, i + n)));
        i += n;
      }
    } else if (k == 28) {
      if (b.length < 2) return;
      if (b[1] & 0x80 != 0) _fu = BytesBuilder()..addByte(b[0] & 0xE0 | b[1] & 31);
      _fu?.add(Uint8List.sublistView(b, 2));
      if (b[1] & 0x40 != 0 && _fu != null) {
        _nal(_fu!.takeBytes());
        _fu = null;
      }
    } else if (k > 0 && k < 24) {
      _nal(Uint8List.fromList(b));
    }
  }

  void _add265(Uint8List b) {
    if (b.length < 3) return;
    final k = b[0] >> 1 & 63;
    if (k == 48) {
      for (var i = 2; i + 2 <= b.length;) {
        final n = b[i] << 8 | b[i + 1];
        i += 2;
        if (i + n > b.length) break;
        _nal(Uint8List.fromList(Uint8List.sublistView(b, i, i + n)));
        i += n;
      }
    } else if (k == 49) {
      if (b[2] & 0x80 != 0) _fu = BytesBuilder()..add([b[0] & 0x81 | (b[2] & 63) << 1, b[1]]);
      _fu?.add(Uint8List.sublistView(b, 3));
      if (b[2] & 0x40 != 0 && _fu != null) {
        _nal(_fu!.takeBytes());
        _fu = null;
      }
    } else {
      _nal(Uint8List.fromList(b));
    }
  }

  void _addJpeg(Uint8List b) {
    if (b.length < 8) return;
    final off = b[1] << 16 | b[2] << 8 | b[3];
    final type = b[4], q = b[5];
    var i = 8;
    if (type & 0x40 != 0) i += 4;
    if (off == 0) {
      _jpeg.clear();
      Uint8List tables;
      if (q >= 128) {
        if (b.length < i + 4) return;
        final n = b[i + 2] << 8 | b[i + 3];
        i += 4;
        if (n < 128 || i + n > b.length) return;
        tables = Uint8List.fromList(Uint8List.sublistView(b, i, i + 128));
        i += n;
      } else {
        tables = kvJpegTables(q);
      }
      _jhead = kvJpegHead(b[6] * 8, b[7] * 8, type & 1, tables);
    }
    if (_jhead == null) return;
    if (off != _jpeg.length) {
      _drop();
      return;
    }
    _jpeg.add(Uint8List.sublistView(b, i));
  }

  void _flush() {
    if (t.codec == 'JPEG') {
      if (_jhead != null && _jpeg.isNotEmpty) {
        final o = BytesBuilder()
          ..add(_jhead!)
          ..add(_jpeg.takeBytes())
          ..add(const [0xFF, 0xD9]);
        _bad = false;
        got(KvUnit(o.takeBytes(), _ts, true, _at));
      }
      _drop();
      return;
    }
    if (_nals.isEmpty) return;
    if (_key) _bad = false;
    if (!_bad) {
      final o = BytesBuilder();
      if (_key) {
        for (final s in t.sets) {
          o
            ..add(const [0, 0, 0, 1])
            ..add(s);
        }
      }
      for (final n in _nals) {
        o
          ..add(const [0, 0, 0, 1])
          ..add(n);
      }
      got(KvUnit(o.takeBytes(), _ts, _key, _at));
    }
    _drop();
  }
}

const _zig = [
  0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5, 12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6, 7, 14, 21, 28, //
  35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51, 58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63
];
const _lq = [
  16, 11, 10, 16, 24, 40, 51, 61, 12, 12, 14, 19, 26, 58, 60, 55, 14, 13, 16, 24, 40, 57, 69, 56, 14, 17, 22, 29, 51, 87, 80, 62, //
  18, 22, 37, 56, 68, 109, 103, 77, 24, 35, 55, 64, 81, 104, 113, 92, 49, 64, 78, 87, 103, 121, 120, 101, 72, 92, 95, 98, 112, 100, 103, 99
];
const _cq = [
  17, 18, 24, 47, 99, 99, 99, 99, 18, 21, 26, 66, 99, 99, 99, 99, 24, 26, 56, 99, 99, 99, 99, 99, 47, 66, 99, 99, 99, 99, 99, 99, //
  99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99, 99
];

/// RFC 2435: the two quantiser tables of a quality factor, in zigzag order.
Uint8List kvJpegTables(int q) {
  q = q.clamp(1, 99);
  final s = q < 50 ? 5000 ~/ q : 200 - q * 2;
  final o = Uint8List(128);
  for (var i = 0; i < 64; i++) {
    o[i] = ((_lq[_zig[i]] * s + 50) ~/ 100).clamp(1, 255);
    o[64 + i] = ((_cq[_zig[i]] * s + 50) ~/ 100).clamp(1, 255);
  }
  return o;
}

const _dcL = [0, 1, 5, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0], _dcC = [0, 3, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0];
const _acL = [0, 2, 1, 3, 3, 2, 4, 3, 5, 5, 4, 4, 0, 0, 1, 0x7d], _acC = [0, 2, 1, 2, 4, 4, 3, 4, 7, 5, 4, 4, 0, 1, 2, 0x77];
const _acLv = '01020300041105122131410613516107227114328191a1082342b1c11552d1f02433627282090a161718191a25262728292a3435363738393a434445464748494a535455565758595a636465666768696a737475767778797a838485868788898a92939495969798999aa2a3a4a5a6a7a8a9aab2b3b4b5b6b7b8b9bac2c3c4c5c6c7c8c9cad2d3d4d5d6d7d8d9dae1e2e3e4e5e6e7e8e9eaf1f2f3f4f5f6f7f8f9fa';
const _acCv = '00010203110405213106124151076171132232810814 4291a1b1c109233352f0156272d10a162434e125f11718191a262728292a35363738393a434445464748494a535455565758595a636465666768696a737475767778797a82838485868788898a92939495969798999aa2a3a4a5a6a7a8a9aab2b3b4b5b6b7b8b9bac2c3c4c5c6c7c8c9cad2d3d4d5d6d7d8d9dae2e3e4e5e6e7e8e9eaf2f3f4f5f6f7f8f9fa';
List<int> _hex(String s) {
  s = s.replaceAll(' ', '');
  return [for (var i = 0; i < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16)];
}

Uint8List kvJpegHead(int w, int h, int type, Uint8List q) {
  final o = BytesBuilder();
  void seg(int m, List<int> d) => o
    ..add([0xFF, m, (d.length + 2) >> 8, (d.length + 2) & 255])
    ..add(d);
  o.add(const [0xFF, 0xD8]);
  seg(0xDB, [0, ...q.sublist(0, 64)]);
  seg(0xDB, [1, ...q.sublist(64, 128)]);
  seg(0xC0, [8, h >> 8, h & 255, w >> 8, w & 255, 3, 1, type == 0 ? 0x21 : 0x22, 0, 2, 0x11, 1, 3, 0x11, 1]);
  final dc = [for (var i = 0; i < 12; i++) i];
  seg(0xC4, [0x00, ..._dcL, ...dc]);
  seg(0xC4, [0x10, ..._acL, ..._hex(_acLv)]);
  seg(0xC4, [0x01, ..._dcC, ...dc]);
  seg(0xC4, [0x11, ..._acC, ..._hex(_acCv)]);
  seg(0xDA, [3, 1, 0, 2, 0x11, 3, 0x11, 0, 63, 0]);
  return o.takeBytes();
}
