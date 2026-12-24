// LABORATORY ONLY (a test helper, never part of the program): the camera gate of a branch, tried on one computer.
// The office listens on a loopback address of its own for every branch device (127.0.0.2, 127.0.0.3, …) with the ports
// of the device itself. Everything travels in one connection to the branch, which opens only what its owner listed.
// That one connection stands in for the encrypted KAYAN DESK link; its delay and its speed are set by the test.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

const _hello = 0, _open = 1, _data = 2, _credit = 3, _close = 4, _no = 5;

/// what one camera may have on the way, as in the tunnel of the engine (CHANNEL_WINDOW)
const _window = 256 * 1024;

/// The sending side of a slow line: a frame leaves when the line is free and arrives after the delay.
class _Line {
  final Socket s;
  final int delay;
  int kbps;
  final _w = Stopwatch()..start();
  int _free = 0, bytes = 0, late = 0;
  _Line(this.s, this.delay, this.kbps);
  void send(int type, int ch, [List<int> d = const []]) {
    final b = Uint8List(9 + d.length), v = ByteData.sublistView(b);
    v
      ..setUint8(0, type)
      ..setUint32(1, ch)
      ..setUint32(5, d.length);
    b.setAll(9, d);
    bytes += b.length;
    final now = _w.elapsedMicroseconds;
    _free = max(now, _free) + (kbps == 0 ? 0 : b.length * 8000 ~/ kbps);
    late = max(late, (_free - now) ~/ 1000);
    Timer(Duration(microseconds: _free - now + delay * 1000), () {
      try {
        s.add(b);
      } catch (_) {}
    });
  }
}

void _frames(Socket s, void Function(int type, int ch, Uint8List d) on, void Function() end) {
  var buf = Uint8List(0);
  s.done.catchError((_) {});
  s.listen((d) {
    final b = buf.isEmpty ? d : (BytesBuilder(copy: false)..add(buf)..add(d)).takeBytes(), v = ByteData.sublistView(b);
    var i = 0;
    while (b.length - i >= 9) {
      final n = v.getUint32(i + 5);
      if (n > 65536) return s.destroy();
      if (b.length - i - 9 < n) break;
      on(b[i], v.getUint32(i + 1), Uint8List.sublistView(b, i + 9, i + 9 + n));
      i += 9 + n;
    }
    buf = Uint8List.fromList(Uint8List.sublistView(b, i));
  }, onError: (_) => end(), onDone: end, cancelOnError: true);
}

class _Pipe {
  final Socket s;
  late final StreamSubscription<Uint8List> sub;
  int credit = _window;
  _Pipe(this.s);
}

/// One end of the link; both ends move data the same way.
class _End {
  final _Line line;
  final pipes = <int, _Pipe>{};
  _End(this.line);
  void join(int ch, Socket s) {
    final p = pipes[ch] = _Pipe(s);
    s.setOption(SocketOption.tcpNoDelay, true);
    s.done.catchError((_) {});
    p.sub = s.listen((d) {
      for (var i = 0; i < d.length; i += 16384) {
        line.send(_data, ch, Uint8List.sublistView(d, i, min(d.length, i + 16384)));
      }
      if ((p.credit -= d.length) <= 0) p.sub.pause();
    }, onError: (_) => drop(ch), onDone: () => drop(ch), cancelOnError: true);
  }

  void drop(int ch, {bool tell = true}) {
    final p = pipes.remove(ch);
    if (p == null) return;
    p.s.destroy();
    if (tell) line.send(_close, ch);
  }

  void got(int type, int ch, Uint8List d) {
    final p = pipes[ch];
    if (p == null) return;
    if (type == _data) {
      p.s.add(d);
      line.send(_credit, ch, (ByteData(4)..setUint32(0, d.length)).buffer.asUint8List());
    } else if (type == _credit) {
      p.credit += ByteData.sublistView(d).getUint32(0);
      if (p.credit > 0 && p.sub.isPaused) p.sub.resume();
    } else if (type == _close || type == _no) {
      drop(ch, tell: false);
    }
  }

  void end() {
    for (final c in [...pipes.keys]) {
      drop(c, tell: false);
    }
  }
}

/// The computer of the branch.
class KvGateBranch {
  final int port;
  final SendPort _to;
  final Isolate _iso;
  KvGateBranch._(this._iso, this._to, this.port);

  /// [allow]: what the owner listed, as 'address:port' inside the branch, and where the laboratory device really listens.
  static Future<KvGateBranch> start({required String token, required Map<String, int> allow, int delay = 0, int kbps = 0}) async {
    final p = ReceivePort(), i = await Isolate.spawn(_run, (p.sendPort, token, allow, delay, kbps), debugName: 'gate-branch');
    final m = await p.first as List;
    return KvGateBranch._(i, m[0], m[1]);
  }

  static Future<void> _run((SendPort, String, Map<String, int>, int, int) a) async {
    final (up, token, allow, delay, kbps) = a;
    final srv = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0), ends = <_End>{}, refused = <String>[];
    var on = true, opened = 0, bytes = 0;
    srv.listen((s) {
      if (!on) return s.destroy();
      s.setOption(SocketOption.tcpNoDelay, true);
      final e = _End(_Line(s, delay, kbps));
      var known = false;
      ends.add(e);
      _frames(s, (type, ch, d) {
        if (!known) {
          known = type == _hello && utf8.decode(d, allowMalformed: true) == token;
          if (!known) {
            refused.add('login');
            s.destroy();
          }
          return;
        }
        if (type != _open) return e.got(type, ch, d);
        final want = utf8.decode(d, allowMalformed: true), real = allow[want];
        if (real == null) {
          refused.add(want);
          return e.line.send(_no, ch);
        }
        Socket.connect('127.0.0.1', real, timeout: const Duration(seconds: 3)).then((t) {
          opened++;
          e.join(ch, t);
          e.line.send(_open, ch);
        }, onError: (_) => e.line.send(_no, ch));
      }, () {
        e.end();
        bytes += e.line.bytes;
        ends.remove(e);
      });
    });
    final p = ReceivePort();
    p.listen((m) {
      m as List;
      if (m[0] == 'on') {
        on = m[1];
        if (!on) {
          for (final e in [...ends]) {
            e.line.s.destroy();
          }
        }
      }
      if (m[0] == 'stats') {
        (m[1] as SendPort).send({'cameras': ends.fold<int>(0, (n, e) => n + e.pipes.length), 'opened': opened, 'refused': [...refused], 'bytes': bytes + ends.fold<int>(0, (n, e) => n + e.line.bytes), 'late': ends.fold<int>(0, (n, e) => max(n, e.line.late))});
        for (final e in ends) {
          e.line.late = 0;
        }
      }
    });
    up.send([p.sendPort, srv.port]);
  }

  /// Off = the internet of the branch is gone, or the owner pressed "stop": everything open ends at once.
  void on(bool v) => _to.send(['on', v]);
  Future<Map> stats() async {
    final p = ReceivePort();
    _to.send(['stats', p.sendPort]);
    return await p.first as Map;
  }

  void stop() => _iso.kill(priority: Isolate.immediate);
}

/// The office: local doors to the devices of one branch.
class KvGateOffice {
  final Isolate _iso;
  final ReceivePort _up;

  /// true when the link to the branch stands
  final link = StreamController<bool>.broadcast();
  bool up = false;
  KvGateOffice._(this._iso, this._up);

  /// [doors]: the local 'address:port' and the device behind it, as the branch knows it.
  static Future<KvGateOffice> start({required int branch, required String token, required Map<String, String> doors, int delay = 0}) async {
    final p = ReceivePort(), ready = Completer<void>();
    final o = KvGateOffice._(await Isolate.spawn(_run, (p.sendPort, branch, token, doors, delay), debugName: 'gate-office'), p);
    p.listen((m) {
      if (m == 'ready') return ready.complete();
      o.link.add(o.up = m as bool);
    });
    await ready.future;
    return o;
  }

  static Future<void> _run((SendPort, int, String, Map<String, String>, int) a) async {
    final (up, branch, token, doors, delay) = a;
    _End? e;
    var next = 1;
    final waiting = <int, Socket>{};
    Future<void> dial() async {
      try {
        final s = await Socket.connect('127.0.0.1', branch, timeout: const Duration(seconds: 3));
        s.setOption(SocketOption.tcpNoDelay, true);
        final me = e = _End(_Line(s, delay, 0));
        me.line.send(_hello, 0, utf8.encode(token));
        var told = false;
        // a branch that is closed takes the call and drops it: the link counts only once it has lasted a moment
        final t = Timer(const Duration(milliseconds: 300), () => up.send(told = true));
        _frames(s, (type, ch, d) {
          if (type == _open) {
            final w = waiting.remove(ch);
            if (w != null) me.join(ch, w);
          } else {
            waiting.remove(ch)?.destroy();
            me.got(type, ch, d);
          }
        }, () {
          t.cancel();
          me.end();
          for (final w in waiting.values) {
            w.destroy();
          }
          waiting.clear();
          if (e == me) e = null;
          if (told) up.send(false);
          Timer(const Duration(seconds: 2), dial);
        });
      } catch (_) {
        Timer(const Duration(seconds: 2), dial);
      }
    }

    for (final d in doors.entries) {
      final at = d.key.split(':');
      (await ServerSocket.bind(at[0], int.parse(at[1]))).listen((s) {
        final me = e;
        if (me == null) return s.destroy();
        s.done.catchError((_) {});
        waiting[next] = s;
        me.line.send(_open, next++, utf8.encode(d.value));
      });
    }
    await dial();
    await Future.delayed(Duration(milliseconds: 350 + delay));
    up.send('ready');
  }

  void stop() {
    _iso.kill(priority: Isolate.immediate);
    _up.close();
  }
}
