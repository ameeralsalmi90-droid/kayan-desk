// KAYAN VISION: the door for events from KAYAN systems. This computer only, off until someone switches it on,
// one key per connected system. It reads messages; it cannot change an invoice, a payment or a stock figure.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'kv_core.dart';
import 'kv_engine.dart';
import 'kv_events.dart';

class KvLinkKey {
  final String id;
  final List<int> key;
  final Set<KvSourceKind> kinds;
  final Set<String> branches;
  bool on;
  KvLinkKey(this.id, this.key, this.kinds, this.branches, {this.on = true});
}

class KvInbox {
  final KvEngine engine;
  final DateTime Function() now;
  final keys = <String, KvLinkKey>{};
  final _nonces = <String, DateTime>{};
  HttpServer? _s;
  int accepted = 0, repeated = 0, refused = 0;
  KvInbox(this.engine, {DateTime Function()? now}) : now = now ?? DateTime.now;

  int? get port => _s?.port;

  Future<void> start([int port = 0]) async {
    _s = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    _s!.listen(_one);
  }

  Future<void> stop() async {
    await _s?.close(force: true);
    _s = null;
  }

  Future<void> _one(HttpRequest q) async {
    var code = 200, out = <String, Object?>{};
    try {
      if (q.method != 'POST' || q.uri.path != '/v1/events' || q.headers.value('origin') != null) throw (404, 'not found');
      final b = <int>[];
      await for (final p in q.timeout(const Duration(seconds: 5))) {
        b.addAll(p);
        if (b.length > 256 * 1024) throw (413, 'too large');
      }
      out = take(q.headers.value('x-kayan-key') ?? '', q.headers.value('x-kayan-time') ?? '', q.headers.value('x-kayan-nonce') ?? '', q.headers.value('x-kayan-signature') ?? '',
          utf8.decode(b));
    } on (int, String) catch (e) {
      code = e.$1;
      out = {'error': e.$2};
    } catch (_) {
      code = 400;
      out = {'error': 'bad request'};
    }
    if (code != 200) refused++;
    q.response
      ..statusCode = code
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(out));
    await q.response.close().catchError((_) {});
  }

  /// The company is never read from the message: it is the one this key belongs to.
  Map<String, Object?> take(String key, String time, String nonce, String sign, String body) {
    final k = keys[key];
    final want = kvSign(k?.key ?? const [0], time, nonce, body);
    var same = want.length == sign.length;
    for (var i = 0; i < want.length && i < sign.length; i++) {
      if (want.codeUnitAt(i) != sign.codeUnitAt(i)) same = false;
    }
    if (k == null || !k.on || !same) throw (401, 'signature');
    final t = DateTime.tryParse(time);
    if (t == null || now().difference(t).abs() > const Duration(minutes: 5)) throw (401, 'time');
    _nonces.removeWhere((_, a) => now().difference(a) > const Duration(minutes: 11));
    if (nonce.length < 8 || _nonces.containsKey('$key|$nonce')) throw (409, 'repeated message');
    _nonces['$key|$nonce'] = now();
    final l = (jsonDecode(body) as Map)['events'] as List;
    final res = [];
    for (final j in l.take(500)) {
      final id = '${(j as Map)['event_id']}';
      try {
        final e = KvEvent.parse(j, now());
        if (!k.kinds.contains(e.kind) || !k.branches.contains(e.branch)) throw const FormatException('scope');
        // a sales system reports sales; it cannot claim that it saw something
        if (e.visual && !{KvSourceKind.camera, KvSourceKind.vision, KvSourceKind.lab}.contains(e.kind)) throw const FormatException('scope');
        if (engine.add(e)) {
          accepted++;
          res.add({'event_id': id, 'result': 'accepted'});
        } else {
          repeated++;
          res.add({'event_id': id, 'result': 'repeated'});
        }
      } on FormatException catch (e) {
        refused++;
        res.add({'event_id': id, 'result': 'refused', 'why': e.message});
      } on KvRefused catch (e) {
        refused++;
        res.add({'event_id': id, 'result': 'refused', 'why': e.code});
      }
    }
    engine.run();
    return {'results': res};
  }
}
