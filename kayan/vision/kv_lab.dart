// KAYAN VISION laboratory: cameras and a recorder that do not exist, speaking the real protocols on this computer only.
// Drawn scenes, no people, no recorded footage. "LAB" is written into every picture.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as im;
import 'package:xml/xml.dart';

import 'kv_codec.dart';
import 'kv_rtsp.dart' show kvAuthFields, kvDigest;

/// What one laboratory channel shows and can do.
class KvLabChannel {
  final String id, name, scene, codec;
  final bool archive;
  const KvLabChannel(this.id, this.name, this.scene, {this.codec = 'H264', this.archive = true});
}

class KvLabConfig {
  final String maker, model, user, password;

  /// a second login that may see only some channels
  final Map<String, (String, List<String>)> others;
  final List<KvLabChannel> channels;
  final int fps, maxSessions;
  final bool onvif, basicOnly;
  final Duration clockOffset, archiveSpan;
  const KvLabConfig(
      {this.maker = 'KAYAN LAB',
      this.model = 'LAB-NVR',
      required this.user,
      required this.password,
      this.others = const {},
      required this.channels,
      this.fps = 10,
      this.maxSessions = 40,
      this.onvif = true,
      this.basicOnly = false,
      this.clockOffset = Duration.zero,
      this.archiveSpan = const Duration(hours: 2)});
}

/// Handle to a laboratory device running in its own isolate.
class KvLab {
  final int rtsp, http;
  final Isolate _iso;
  final SendPort _to;
  KvLab._(this._iso, this._to, this.rtsp, this.http);

  static Future<KvLab> start(KvLabConfig c) async {
    final p = ReceivePort();
    final i = await Isolate.spawn(_run, (c, p.sendPort), debugName: 'kv-lab');
    final m = await p.first as List;
    return KvLab._(i, m[0], m[1], m[2]);
  }

  /// A fact of the scene from now on: `set('ch2', 'empty', 0.7)`. Known keys: offline, frozen, covered, moved, empty, drawer.
  void set(String channel, String key, Object? value, {DateTime? at}) => _to.send(['set', channel, key, value, at]);

  /// A device event as the maker's own analytics would send it.
  void event(String topic, String channel, Map<String, String> data) => _to.send(['event', topic, channel, data]);

  /// Counters for the tests: sessions, methods seen.
  Future<Map> stats() async {
    final p = ReceivePort();
    _to.send(['stats', p.sendPort]);
    return await p.first as Map;
  }

  Future<void> stop() async {
    _to.send(['stop']);
    await Future.delayed(const Duration(milliseconds: 60));
    _iso.kill(priority: Isolate.immediate);
  }
}

void _run((KvLabConfig, SendPort) a) => _Lab(a.$1).start(a.$2);

class _Fact {
  final DateTime at;
  final String key;
  final Object? value;
  _Fact(this.at, this.key, this.value);
}

class _Lab {
  final KvLabConfig c;
  _Lab(this.c);
  final facts = <String, List<_Fact>>{};
  final methods = <String, int>{};
  final sockets = <Socket, String>{};
  int sessions = 0;
  final nonce = base64Url.encode(List.generate(12, (_) => Random.secure().nextInt(256)));
  final queue = <(DateTime, String, String, Map<String, String>)>[];
  late final int rtspPort, httpPort;
  final born = DateTime.now().toUtc();

  DateTime get now => DateTime.now().toUtc();

  Object? fact(String ch, String key, DateTime at) {
    Object? v;
    for (final f in facts[ch] ?? const <_Fact>[]) {
      if (f.key == key && !f.at.isAfter(at)) v = f.value;
    }
    return v;
  }

  Future<void> start(SendPort up) async {
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final h = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    rtspPort = s.port;
    httpPort = h.port;
    s.listen(_client);
    h.listen(_soap);
    final p = ReceivePort();
    p.listen((m) {
      m as List;
      switch (m[0]) {
        case 'set':
          final l = facts[m[1]] ??= [];
          l
            ..add(_Fact((m[4] as DateTime?)?.toUtc() ?? now, m[2], m[3]))
            ..sort((a, b) => a.at.compareTo(b.at));
          if (m[2] == 'offline' && m[3] == true) {
            for (final e in Map.of(sockets).entries) {
              if (e.value == m[1]) e.key.destroy();
            }
          }
        case 'event':
          queue.add((now, m[1], m[2], Map<String, String>.from(m[3])));
        case 'stats':
          (m[1] as SendPort).send({'sessions': sessions, 'methods': Map.of(methods)});
        case 'stop':
          s.close();
          h.close(force: true);
          for (final k in List.of(sockets.keys)) {
            k.destroy();
          }
      }
    });
    up.send([p.sendPort, rtspPort, httpPort]);
  }

  (String, List<String>?)? _login(String user) =>
      user == c.user ? (c.password, null) : c.others[user] == null ? null : (c.others[user]!.$1, c.others[user]!.$2);

  // ---- RTSP

  void _client(Socket s) {
    s.setOption(SocketOption.tcpNoDelay, true);
    s.done.catchError((_) {});
    final text = StringBuffer();
    _Play? play;
    String? ch;
    var sub = false, open = false, replay = false;
    final sid = Random().nextInt(1 << 30).toString();
    void end() {
      play?.stop();
      if (open) sessions--;
      open = false;
      sockets.remove(s);
    }

    void reply(String n, int code, [Map<String, String> h = const {}, String body = '']) {
      final b = StringBuffer('RTSP/1.0 $code ${code == 200 ? 'OK' : 'Error'}\r\nCSeq: $n\r\n');
      h.forEach((k, v) => b.write('$k: $v\r\n'));
      if (body.isNotEmpty) b.write('Content-Length: ${body.length}\r\n');
      try {
        s.write('$b\r\n$body');
      } catch (_) {}
    }

    void handle(String q) {
      final l = q.split('\r\n');
      final f = l.first.split(' ');
      final h = {for (final x in l.skip(1)) if (x.contains(':')) x.substring(0, x.indexOf(':')).toLowerCase(): x.substring(x.indexOf(':') + 1).trim()};
      final n = h['cseq'] ?? '0', method = f[0], url = Uri.parse(f[1]);
      methods.update(method, (v) => v + 1, ifAbsent: () => 1);
      if (method == 'OPTIONS') return reply(n, 200, {'Public': 'OPTIONS, DESCRIBE, SETUP, PLAY, TEARDOWN'});
      // login
      final au = h['authorization'] ?? '';
      List<String>? only;
      var ok = false;
      if (c.basicOnly && au.startsWith('Basic ')) {
        final p = utf8.decode(base64.decode(au.substring(6))).split(':');
        final g = _login(p.first);
        ok = g != null && g.$1 == p.skip(1).join(':');
        only = g?.$2;
      } else if (au.startsWith('Digest ')) {
        final a = kvAuthFields(au);
        final g = _login(a['username'] ?? '');
        ok = g != null && a['nonce'] == nonce && a['response'] == kvDigest(a, a['username']!, g.$1, method, a['uri'] ?? '', nc: a['nc'] ?? '', cn: a['cnonce'] ?? '');
        only = g?.$2;
      }
      if (!ok) {
        return reply(n, 401, {'WWW-Authenticate': c.basicOnly ? 'Basic realm="lab"' : 'Digest realm="lab", nonce="$nonce", algorithm=SHA-256, qop="auth"'});
      }
      final seg = url.pathSegments;
      final k = c.channels.where((x) => seg.length > 1 && x.id == seg[1]).firstOrNull;
      if (k == null) return reply(n, 404);
      if (only != null && !only.contains(k.id)) return reply(n, 403);
      ch = k.id;
      if (fact(k.id, 'offline', now) == true) return s.destroy();
      replay = seg.first == 'replay';
      if (replay && !k.archive) return reply(n, 404);
      sub = seg.length > 2 && seg[2] == 'sub';
      switch (method) {
        case 'DESCRIBE':
          final jpeg = k.codec == 'JPEG';
          reply(n, 200, {'Content-Type': 'application/sdp', 'Content-Base': '${f[1]}/'},
              'v=0\r\no=- 0 0 IN IP4 127.0.0.1\r\ns=lab\r\nt=0 0\r\nm=audio 0 RTP/AVP 0\r\na=control:track2\r\nm=video 0 RTP/AVP ${jpeg ? 26 : 96}\r\n'
              '${jpeg ? '' : 'a=rtpmap:96 ${k.codec}/90000\r\n'}a=control:track1\r\n');
        case 'SETUP':
          if (sessions >= c.maxSessions) return reply(n, 453);
          sessions++;
          open = true;
          sockets[s] = k.id;
          reply(n, 200, {'Transport': 'RTP/AVP/TCP;unicast;interleaved=0-1', 'Session': '$sid;timeout=60'});
        case 'PLAY':
          DateTime? from, to;
          final r = RegExp(r'clock=(\w+)-(\w*)').firstMatch(h['range'] ?? '');
          if (replay) {
            if (r == null) return reply(n, 457);
            DateTime p(String v) => DateTime.parse(v);
            from = p(r[1]!).subtract(c.clockOffset);
            to = r[2]!.isEmpty ? null : p(r[2]!).subtract(c.clockOffset);
            if (from.isBefore(born.subtract(c.archiveSpan)) || from.isAfter(now)) return reply(n, 457);
          }
          reply(n, 200, {'Session': sid});
          play = _Play(this, k, sub, s, from, to)..start();
        case 'TEARDOWN':
          reply(n, 200);
          s.flush().then((_) => s.destroy(), onError: (_) {});
        default:
          reply(n, 501);
      }
    }

    s.listen((d) {
      text.write(latin1.decode(d));
      while (true) {
        final t = text.toString(), i = t.indexOf('\r\n\r\n');
        if (i < 0) return;
        text
          ..clear()
          ..write(t.substring(i + 4));
        try {
          handle(t.substring(0, i));
        } catch (_) {
          s.destroy();
          return;
        }
      }
    }, onError: (_) => end(), onDone: end, cancelOnError: true);
  }

  // ---- ONVIF

  Future<void> _soap(HttpRequest q) async {
    void send(int code, String body) {
      q.response
        ..statusCode = code
        ..headers.set('Content-Type', 'application/soap+xml; charset=utf-8')
        ..write('<?xml version="1.0" encoding="utf-8"?><s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope" xmlns:tt="http://www.onvif.org/ver10/schema" xmlns:wsnt="http://docs.oasis-open.org/wsn/b-2" xmlns:tns1="http://www.onvif.org/ver10/topics"><s:Body>$body</s:Body></s:Envelope>')
        ..close();
    }

    String fault(String sub, String why) =>
        '<s:Fault><s:Code><s:Value>s:Sender</s:Value><s:Subcode><s:Value>ter:$sub</s:Value></s:Subcode></s:Code><s:Reason><s:Text xml:lang="en">$why</s:Text></s:Reason></s:Fault>';
    if (!c.onvif) {
      q.response.statusCode = 404;
      await q.response.close();
      return;
    }
    final x = XmlDocument.parse(await utf8.decodeStream(q));
    Iterable<XmlElement> all(String n) => x.descendants.whereType<XmlElement>().where((e) => e.name.local == n);
    String? text(String n) => all(n).firstOrNull?.innerText;
    final act = all('Body').first.childElements.first.name.local;
    methods.update(act, (v) => v + 1, ifAbsent: () => 1);
    final t = now.add(c.clockOffset);
    if (act == 'GetSystemDateAndTime') {
      return send(200,
          '<GetSystemDateAndTimeResponse><SystemDateAndTime><tt:UTCDateTime><tt:Time><tt:Hour>${t.hour}</tt:Hour><tt:Minute>${t.minute}</tt:Minute><tt:Second>${t.second}</tt:Second></tt:Time><tt:Date><tt:Year>${t.year}</tt:Year><tt:Month>${t.month}</tt:Month><tt:Day>${t.day}</tt:Day></tt:Date></tt:UTCDateTime></SystemDateAndTime></GetSystemDateAndTimeResponse>');
    }
    final g = _login(text('Username') ?? '');
    final made = DateTime.tryParse(text('Created') ?? '');
    final right = g != null &&
        made != null &&
        made.difference(t).abs() < const Duration(seconds: 30) &&
        text('Password') == base64.encode(sha1.convert([...base64.decode(text('Nonce') ?? ''), ...utf8.encode(text('Created')!), ...utf8.encode(g.$1)]).bytes);
    if (!right) return send(400, fault('NotAuthorized', 'Sender not authorized'));
    final mine = [for (final k in c.channels) if (g.$2 == null || g.$2!.contains(k.id)) k];
    final here = 'http://127.0.0.1:$httpPort';
    const v = 'http://www.onvif.org/';
    switch (act) {
      case 'GetDeviceInformation':
        send(200, '<GetDeviceInformationResponse><Manufacturer>${c.maker}</Manufacturer><Model>${c.model}</Model><FirmwareVersion>lab-1</FirmwareVersion></GetDeviceInformationResponse>');
      case 'GetServices':
        final a = c.channels.any((k) => k.archive);
        send(
            200,
            '<GetServicesResponse>${[
              ('ver10/device/wsdl', 'device'),
              ('ver20/media/wsdl', 'media2'),
              ('ver10/events/wsdl', 'events'),
              if (a) ('ver10/search/wsdl', 'search'),
              if (a) ('ver10/replay/wsdl', 'replay')
            ].map((s) => '<Service><Namespace>$v${s.$1}</Namespace><XAddr>$here/onvif/${s.$2}</XAddr></Service>').join()}</GetServicesResponse>');
      case 'GetProfiles':
        send(
            200,
            '<GetProfilesResponse>${mine.map((k) => [
                  ('main', 1280, 720),
                  ('sub', 640, 360)
                ].map((p) => '<Profiles token="${k.id}_${p.$1}"><Name>${k.name}</Name><Configurations><VideoSource token="v${k.id}"><tt:SourceToken>${k.id}</tt:SourceToken></VideoSource><VideoEncoder token="e"><tt:Encoding>${k.codec}</tt:Encoding><tt:Resolution><tt:Width>${p.$2}</tt:Width><tt:Height>${p.$3}</tt:Height></tt:Resolution></VideoEncoder></Configurations></Profiles>').join()).join()}</GetProfilesResponse>');
      case 'GetStreamUri':
        final p = (text('ProfileToken') ?? '').split('_');
        if (!mine.any((k) => k.id == p.first)) return send(400, fault('NotAuthorized', 'not authorized'));
        send(200, '<GetStreamUriResponse><Uri>rtsp://127.0.0.1:$rtspPort/live/${p.first}/${p.last}</Uri></GetStreamUriResponse>');
      case 'FindRecordings':
        send(200, '<FindRecordingsResponse><SearchToken>1</SearchToken></FindRecordingsResponse>');
      case 'GetRecordingSearchResults':
        String iso(DateTime d) => '${d.toIso8601String().split('.').first}Z';
        send(
            200,
            '<GetRecordingSearchResultsResponse><ResultList><tt:SearchState>Completed</tt:SearchState>${mine.where((k) => k.archive).map((k) => '<tt:RecordingInformation><tt:RecordingToken>r_${k.id}</tt:RecordingToken><tt:Source><tt:SourceId>${k.id}</tt:SourceId></tt:Source><tt:EarliestRecording>${iso(born.subtract(c.archiveSpan).add(c.clockOffset))}</tt:EarliestRecording><tt:LatestRecording>${iso(t)}</tt:LatestRecording><tt:RecordingStatus>Recording</tt:RecordingStatus></tt:RecordingInformation>').join()}</ResultList></GetRecordingSearchResultsResponse>');
      case 'GetReplayUri':
        final k = (text('RecordingToken') ?? '').replaceFirst('r_', '');
        if (!mine.any((m) => m.id == k && m.archive)) return send(400, fault('NotAuthorized', 'not authorized'));
        send(200, '<GetReplayUriResponse><Uri>rtsp://127.0.0.1:$rtspPort/replay/$k/main</Uri></GetReplayUriResponse>');
      case 'CreatePullPointSubscription':
        send(200, '<CreatePullPointSubscriptionResponse><SubscriptionReference><Address>$here/onvif/pull</Address></SubscriptionReference></CreatePullPointSubscriptionResponse>');
      case 'PullMessages':
        for (var i = 0; i < 20 && queue.isEmpty; i++) {
          await Future.delayed(const Duration(milliseconds: 50));
        }
        final l = List.of(queue);
        queue.clear();
        send(
            200,
            '<PullMessagesResponse>${l.where((e) => mine.any((k) => k.id == e.$3)).map((e) => '<wsnt:NotificationMessage><wsnt:Topic>tns1:${e.$2}</wsnt:Topic><wsnt:Message><tt:Message UtcTime="${e.$1.add(c.clockOffset).toIso8601String()}"><tt:Source><tt:SimpleItem Name="Source" Value="${e.$3}"/></tt:Source><tt:Data>${e.$4.entries.map((d) => '<tt:SimpleItem Name="${d.key}" Value="${d.value}"/>').join()}</tt:Data></tt:Message></wsnt:Message></wsnt:NotificationMessage>').join()}</PullMessagesResponse>');
      default:
        send(500, fault('ActionNotSupported', 'NotSupported'));
    }
  }
}

/// One viewer of one channel.
class _Play {
  final _Lab lab;
  final KvLabChannel ch;
  final bool sub;
  final Socket s;
  final DateTime? from, to;
  _Play(this.lab, this.ch, this.sub, this.s, this.from, this.to);
  Timer? _t;
  KvEncoder? _enc;
  int _seq = Random().nextInt(60000), _n = 0;
  Uint8List? _still;
  bool _on = true;

  void start() {
    final w = sub ? 640 : 1280, h = sub ? 360 : 720, fps = lab.c.fps;
    if (ch.codec != 'JPEG') _enc = KvEncoder(w, h, fps, kbps: sub ? 500 : 1500);
    final begin = DateTime.now().toUtc();
    void tick() {
      if (!_on) return;
      final at = from == null ? DateTime.now().toUtc() : from!.add(DateTime.now().toUtc().difference(begin));
      if (to != null && at.isAfter(to!) || at.isAfter(DateTime.now().toUtc())) return stop();
      if (_n % (fps * 2) == 0) _sr(at);
      final stuck = lab.fact(ch.id, 'frozen', at) == true;
      final pic = stuck && _still != null ? _still! : KvScene.draw(w, h, ch.scene, ch.name, at.add(lab.c.clockOffset), (k) => lab.fact(ch.id, k, at), _n);
      _still = pic;
      final rtp = _n++ * 90000 ~/ fps & 0xFFFFFFFF;
      try {
        if (_enc != null) {
          for (final au in _enc!.encode(pic)) {
            _h264(au, rtp, at);
          }
        } else {
          _jpeg(pic, w, h, rtp);
        }
      } catch (_) {
        stop();
      }
    }

    // One late picture is dropped, never queued: queued ones would keep this isolate from ever answering again.
    final sw = Stopwatch()..start(), gap = 1000 ~/ fps;
    void loop() {
      final a = sw.elapsedMilliseconds;
      tick();
      if (_on) _t = Timer(Duration(milliseconds: max(8, gap - (sw.elapsedMilliseconds - a))), loop);
    }

    loop();
  }

  void stop() {
    _on = false;
    _t?.cancel();
    _enc?.close();
    _enc = null;
  }

  void _ntp(ByteData d, int o, DateTime at) {
    final us = at.add(lab.c.clockOffset).microsecondsSinceEpoch;
    d.setUint32(o, us ~/ 1000000 + 2208988800);
    d.setUint32(o + 4, (us % 1000000 << 32) ~/ 1000000);
  }

  void _sr(DateTime at) {
    final b = Uint8List(32);
    final d = ByteData.sublistView(b);
    b.setAll(0, [0x24, 1, 0, 28, 0x80, 200, 0, 6]);
    _ntp(d, 12, at);
    s.add(b);
  }

  void _packet(List<int> head, Uint8List data, int from, int to, int rtp, bool last, int pt, DateTime? at) {
    final ext = at == null ? 0 : 16;
    final n = 12 + ext + head.length + to - from;
    final b = Uint8List(4 + n);
    final d = ByteData.sublistView(b);
    b[0] = 0x24;
    d.setUint16(2, n);
    b[4] = at == null ? 0x80 : 0x90;
    b[5] = pt | (last ? 0x80 : 0);
    d.setUint16(6, _seq = (_seq + 1) & 0xFFFF);
    d.setUint32(8, rtp);
    if (at != null) {
      d.setUint16(16, 0xABAC);
      d.setUint16(18, 3);
      _ntp(d, 20, at);
    }
    b.setAll(16 + ext, head);
    b.setRange(16 + ext + head.length, 4 + n, data, from);
    s.add(b);
  }

  void _h264(Uint8List au, int rtp, DateTime at) {
    final starts = <int>[];
    for (var i = 0; i + 3 < au.length; i++) {
      if (au[i] == 0 && au[i + 1] == 0 && au[i + 2] == 1) starts.add(i + 3);
    }
    for (var k = 0; k < starts.length; k++) {
      final a = starts[k];
      var e = k + 1 < starts.length ? starts[k + 1] - 3 : au.length;
      while (e > a && au[e - 1] == 0) e--;
      final last = k == starts.length - 1, when = from == null ? null : at;
      if (e - a <= 1400) {
        _packet(const [], au, a, e, rtp, last, 96, when);
        continue;
      }
      for (var p = a + 1; p < e; p += 1398) {
        final q = min(p + 1398, e);
        _packet([au[a] & 0xE0 | 28, (p == a + 1 ? 0x80 : 0) | (q == e ? 0x40 : 0) | au[a] & 31], au, p, q, rtp, last && q == e, 96, when);
      }
    }
  }

  void _jpeg(Uint8List nv, int w, int h, int rtp) {
    final pic = im.Image(width: w, height: h);
    final (bgra, _, _) = KvPicture(nv, w, h, w, h, 0, 0).bgra(4096);
    for (final p in pic) {
      final i = (p.y * w + p.x) * 4;
      p.setRgb(bgra[i + 2], bgra[i + 1], bgra[i]);
    }
    final j = im.encodeJpg(pic, quality: 70, chroma: im.JpegChroma.yuv420);
    // take the two tables and the scan out of the file, as a camera does (RFC 2435)
    final q = <int>[];
    var i = 2;
    while (j[i + 1] != 0xDA) {
      final n = j[i + 2] << 8 | j[i + 3];
      if (j[i + 1] == 0xDB) {
        for (var k = i + 4; k < i + 2 + n; k += 65) {
          q.addAll(j.sublist(k + 1, k + 65));
        }
      }
      i += 2 + n;
    }
    i += 2 + (j[i + 2] << 8 | j[i + 3]);
    final scan = Uint8List.sublistView(j, i, j.length - 2);
    for (var p = 0; p < scan.length; p += 1300) {
      final e = min(p + 1300, scan.length);
      _packet([0, p >> 16, p >> 8 & 255, p & 255, 1, 255, w ~/ 8, h ~/ 8, if (p == 0) ...[0, 0, 0, 128, ...q]], scan, p, e, rtp, e == scan.length, 26, null);
    }
  }
}

/// Drawn scenes. The same time and facts always give the same picture, which is what makes the archive possible.
class KvScene {
  static const _font = {
    '0': [14, 17, 19, 21, 25, 17, 14], '1': [4, 12, 4, 4, 4, 4, 14], '2': [14, 17, 1, 2, 4, 8, 31], '3': [31, 2, 4, 2, 1, 17, 14], //
    '4': [2, 6, 10, 18, 31, 2, 2], '5': [31, 16, 30, 1, 1, 17, 14], '6': [6, 8, 16, 30, 17, 17, 14], '7': [31, 1, 2, 4, 8, 8, 8],
    '8': [14, 17, 17, 14, 17, 17, 14], '9': [14, 17, 17, 15, 1, 2, 12], ':': [0, 4, 4, 0, 4, 4, 0], '-': [0, 0, 0, 31, 0, 0, 0],
    'L': [16, 16, 16, 16, 16, 16, 31], 'A': [14, 17, 17, 31, 17, 17, 17], 'B': [30, 17, 17, 30, 17, 17, 30], ' ': [0, 0, 0, 0, 0, 0, 0],
  };

  /// Where the shelf is in the "shelf" scene, as parts of the picture.
  static const shelf = (0.10, 0.18, 0.80, 0.70);

  static Uint8List draw(int w, int h, String scene, String name, DateTime at, Object? Function(String) fact, int n) {
    final o = Uint8List(w * h * 3 ~/ 2);
    final covered = fact('covered') == true;
    final moved = fact('moved') == true;
    final dx = moved ? 0.17 : 0.0, dy = moved ? 0.09 : 0.0;
    void rect(double x, double y, double rw, double rh, int l, [int u = 128, int v = 128, bool fixed = false]) {
      final a = fixed ? 0 : dx, b = fixed ? 0 : dy;
      final x0 = ((x + a) * w).round().clamp(0, w), x1 = ((x + a + rw) * w).round().clamp(0, w);
      final y0 = ((y + b) * h).round().clamp(0, h), y1 = ((y + b + rh) * h).round().clamp(0, h);
      if (x1 <= x0) return;
      for (var j = y0; j < y1; j++) o.fillRange(j * w + x0, j * w + x1, l);
      for (var j = y0 >> 1; j < y1 >> 1; j++) {
        for (var i = x0 >> 1; i < x1 >> 1; i++) {
          o[w * h + j * w + i * 2] = u;
          o[w * h + j * w + i * 2 + 1] = v;
        }
      }
    }

    const tones = [(150, 90, 160), (170, 160, 110), (120, 110, 190), (185, 100, 140), (105, 165, 120), (140, 128, 170)];
    if (covered) {
      rect(0, 0, 1, 1, 22, 128, 128, true);
    } else {
      rect(0, 0, 1, 1, 96, 124, 132, true);
      rect(-0.3, 0.86, 1.6, 0.5, 70, 126, 130);
      if (scene == 'shelf') {
        final (sx, sy, sw, sh) = shelf;
        final empty = (fact('empty') as num?)?.toDouble() ?? 0;
        rect(sx - 0.015, sy - 0.02, sw + 0.03, sh + 0.04, 52, 124, 134);
        const cols = 12, rows = 4;
        for (var r = 0; r < rows; r++) {
          for (var c = 0; c < cols; c++) {
            // a stable order in which the products leave the shelf
            final gone = (r * 7 + c * 5) % (rows * cols) < empty * rows * cols;
            final x = sx + sw * c / cols, y = sy + sh * r / rows;
            if (!gone) {
              final t = tones[(r * 2 + c ~/ 3) % tones.length];
              rect(x + 0.006, y + 0.02, sw / cols - 0.012, sh / rows - 0.05, t.$1, t.$2, t.$3);
              rect(x + 0.014, y + 0.07, sw / cols - 0.028, 0.03, 225);
            }
          }
          rect(sx, sy + sh * (r + 1) / rows - 0.03, sw, 0.022, 205, 122, 134);
        }
      } else if (scene == 'aisle') {
        rect(0.05, 0.2, 0.2, 0.66, 60, 122, 134);
        rect(0.75, 0.2, 0.2, 0.66, 60, 122, 134);
        rect(0.3, 0.55, 0.4, 0.4, 120, 128, 128);
        if (fact('blocked') == true) rect(0.4, 0.5, 0.2, 0.32, 150, 100, 160);
      } else if (scene == 'kitchen') {
        rect(0.05, 0.55, 0.9, 0.3, 165, 126, 128);
        for (var i = 0; i < 4; i++) rect(0.1 + i * 0.22, 0.44, 0.14, 0.11, 130 + i * 12, 110, 150);
      } else {
        // a till: the belt moves, the drawer opens; nobody is drawn
        rect(0.08, 0.5, 0.84, 0.34, 135, 122, 136);
        rect(0.12, 0.56, 0.5, 0.12, 40);
        final m = at.millisecondsSinceEpoch / 6000 % 1;
        for (var i = 0; i < 3; i++) {
          final t = tones[i * 2];
          rect(0.13 + (m + i / 3) % 1 * 0.42, 0.5, 0.06, 0.1, t.$1, t.$2, t.$3);
        }
        rect(0.68, 0.3, 0.14, 0.18, 60, 150, 110);
        rect(0.7, 0.33, 0.1, 0.12, 200, 140, 110);
        if (fact('drawer') == true) {
          rect(0.66, 0.6, 0.2, 0.16, 225);
          rect(0.68, 0.63, 0.16, 0.1, 60, 110, 120);
        }
      }
      // sensor noise: a real picture is never exactly the same twice
      var seed = (at.millisecondsSinceEpoch ~/ 10) & 0x7FFFFFFF | 1;
      for (var i = 0; i < w * h ~/ 60; i++) {
        seed = seed * 1103515245 + 12345 & 0x7FFFFFFF;
        final p = seed % (w * h);
        o[p] = (o[p] + (seed >> 16) % 9 - 4).clamp(16, 235);
      }
    }
    String z(int v) => v.toString().padLeft(2, '0');
    final text = 'LAB ${at.year}-${z(at.month)}-${z(at.day)} ${z(at.hour)}:${z(at.minute)}:${z(at.second)}';
    final k = max(1, w ~/ 320);
    rect(0, 0, (text.length * 6 + 4) * k / w, 11 * k / h, 16, 128, 128, true);
    for (var i = 0; i < text.length; i++) {
      final g = _font[text[i]]!;
      for (var y = 0; y < 7 * k; y++) {
        for (var x = 0; x < 5 * k; x++) {
          if (g[y ~/ k] >> (4 - x ~/ k) & 1 == 1) o[(2 * k + y) * w + (2 + i * 6) * k + x] = 235;
        }
      }
    }
    return o;
  }
}
