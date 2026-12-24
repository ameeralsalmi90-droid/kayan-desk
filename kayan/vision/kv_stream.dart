// KAYAN VISION: one stream = one isolate (network + decoder). The interface only receives finished pictures.
import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as im;

import 'kv_codec.dart';
import 'kv_rtsp.dart';

enum KvLive { off, connecting, live, frozen, lost, denied, weakLogin, unsupported, busy, missing, blocked, ended }

/// Seconds before each new try. Never more than 10: when the internet of a shop is back, its picture is too.
const kvAgain = [2, 4, 8, 10];

/// Size of the small grey copy used by the checks.
const kvLw = 160, kvLh = 90;

class KvFrame {
  final ui.Image image;
  final DateTime at; // when it was shown here
  final DateTime? source; // the recorder's own time (archive)
  KvFrame(this.image, this.at, this.source);
}

class _Job {
  final SendPort up;
  final Uri uri;
  final String user, pass;
  final DateTime? from, to;
  final int width, fps;
  final bool basic, luma, lively;
  _Job(this.up, this.uri, this.user, this.pass, this.from, this.to, this.width, this.fps, this.basic, this.luma, this.lively);
}

class KvStream extends ChangeNotifier {
  final Uri uri;
  final String user, _pass;
  final DateTime? from, to;
  final bool allowBasic;

  /// Grey copies once a second for the local checks. Off unless a rule needs them.
  final void Function(Uint8List luma)? onLuma;
  KvStream(this.uri, this.user, this._pass, {this.from, this.to, this.allowBasic = false, this.onLuma, this.width = 640, this.fps = 8});

  int width, fps;
  KvLive _state = KvLive.off;
  KvLive get state => _state;
  final frame = ValueNotifier<KvFrame?>(null);
  String codec = '', detail = '';
  int sourceWidth = 0, sourceHeight = 0, pictures = 0, bytes = 0, lost = 0, decodeUs = 0;

  /// The camera clock minus this computer's clock.
  Duration? skew;
  DateTime? skewAt, since;
  final _now = Stopwatch()..start();
  int _last = 0, _tries = 0;
  Isolate? _iso;
  ReceivePort? _port;
  SendPort? _to;
  Timer? _watch, _again;
  bool _open = false, _gone = false, _lively = false;

  bool get isArchive => from != null;

  void _set(KvLive s, [String d = '']) {
    if (_gone || _state == s) return;
    _state = s;
    detail = d;
    since = DateTime.now();
    notifyListeners();
  }

  void start() {
    if (_open || _gone) return;
    _open = true;
    _tries = 0;
    _run();
  }

  /// For the tests: the worker dies as if the decoder had crashed.
  void crash() => _iso?.kill(priority: Isolate.immediate);

  void retry() {
    stop();
    start();
  }

  Future<void> _run() async {
    _set(KvLive.connecting);
    final p = _port = ReceivePort();
    p.listen((m) => _got(p, m));
    try {
      final i = await Isolate.spawn(_work, _Job(p.sendPort, uri, user, _pass, from, to, width, fps, allowBasic, onLuma != null, _lively), debugName: 'kv-stream', onExit: p.sendPort);
      if (_port != p) {
        i.kill(priority: Isolate.immediate);
        return;
      }
      _iso = i;
    } catch (e) {
      return _fail(KvLive.lost, '$e');
    }
    _last = _now.elapsedMilliseconds;
    _watch?.cancel();
    // no new picture for 4 seconds: what is on the screen is no longer live
    _watch = Timer.periodic(const Duration(seconds: 1), (_) {
      final quiet = _now.elapsedMilliseconds - _last;
      if (_state == KvLive.live && quiet > 4000 || quiet > 12000) _fail(KvLive.lost, 'no picture');
    });
  }

  void _got(ReceivePort p, dynamic m) {
    if (_port != p) return;
    if (m == null) return _fail(isArchive && pictures > 0 ? KvLive.ended : KvLive.lost);
    m as List;
    switch (m[0]) {
      case 'port':
        _to = m[1];
      case 'track':
        codec = m[1];
      case 'clock':
        skew = Duration(microseconds: m[1]);
        skewAt = DateTime.now();
      case 'luma':
        onLuma?.call((m[1] as TransferableTypedData).materialize().asUint8List());
      case 'lively':
        _lively = true; // kept over a reconnect, so a source that comes back stuck is seen as stuck
      case 'frozen':
        if (_state == KvLive.live || _state == KvLive.frozen) _set(m[1] ? KvLive.frozen : KvLive.live);
      case 'fail':
        _fail(m[1], m[2]);
      case 'bgra' || 'jpeg':
        _picture(p, m);
    }
  }

  Future<void> _picture(ReceivePort p, List m) async {
    final data = (m[1] as TransferableTypedData).materialize().asUint8List();
    final int w = m[2], h = m[3];
    bytes = m[5];
    lost = m[6];
    decodeUs = m[7];
    sourceWidth = m[8];
    sourceHeight = m[9];
    ui.Image? img;
    try {
      if (m[0] == 'jpeg') {
        final c = await ui.instantiateImageCodec(data, targetWidth: width < 1280 ? width : null);
        img = (await c.getNextFrame()).image;
        c.dispose();
        sourceWidth = img.width;
        sourceHeight = img.height;
      } else {
        final c = Completer<ui.Image>();
        ui.decodeImageFromPixels(data, w, h, ui.PixelFormat.bgra8888, c.complete);
        img = await c.future;
      }
    } catch (_) {}
    if (_port != p || _gone || img == null) {
      img?.dispose();
      return;
    }
    _to?.send('next');
    _last = _now.elapsedMilliseconds;
    _tries = 0;
    pictures++;
    final old = frame.value;
    frame.value = KvFrame(img, DateTime.now(), m[4]);
    // the picture still on the screen is let go one frame later
    if (old != null) Timer(const Duration(milliseconds: 200), old.image.dispose);
    if (_state != KvLive.frozen) _set(KvLive.live);
  }

  static const _final = {KvLive.denied, KvLive.weakLogin, KvLive.unsupported, KvLive.missing, KvLive.blocked, KvLive.ended};

  void _fail(KvLive s, [String d = '']) {
    _kill();
    _set(s, d);
    // a refused login is never repeated by itself: recorders lock the account
    if (!_open || _final.contains(s) || isArchive) {
      _open = false;
      return;
    }
    final wait = kvAgain[_tries.clamp(0, kvAgain.length - 1)];
    _tries++;
    _again?.cancel();
    _again = Timer(Duration(seconds: wait), _run);
  }

  void _kill() {
    _watch?.cancel();
    _to?.send('stop');
    final i = _iso;
    // the isolate says goodbye to the recorder first, so its place there is free at once
    if (i != null) Timer(const Duration(milliseconds: 700), () => i.kill(priority: Isolate.immediate));
    _port?.close();
    _port = null;
    _iso = null;
    _to = null;
  }

  void stop([KvLive as = KvLive.off]) {
    _open = false;
    _again?.cancel();
    _kill();
    final f = frame.value;
    frame.value = null;
    if (f != null) Timer(const Duration(milliseconds: 200), f.image.dispose);
    _set(as);
  }

  @override
  void dispose() {
    stop();
    _gone = true;
    super.dispose();
  }
}

KvLive _why(KvFail f) => switch (f) {
      KvFail.denied => KvLive.denied,
      KvFail.weakLogin => KvLive.weakLogin,
      KvFail.unsupported => KvLive.unsupported,
      KvFail.busy => KvLive.busy,
      KvFail.notFound => KvLive.missing,
      KvFail.notAllowed => KvLive.blocked,
      _ => KvLive.lost,
    };

Future<void> _work(_Job j) async {
  final port = ReceivePort();
  j.up.send(['port', port.sendPort]);
  KvDecoder? dec;
  late final KvRtsp r;
  var waiting = 0, decodeUs = 0, pics = 0, closed = false;
  final t = Stopwatch()..start();
  var nextShow = 0, nextLuma = 0, still = 0, frozen = false, lively = j.lively ? 2 : 0;
  Uint8List? before;

  Future<void> bye([List? why]) async {
    if (closed) return;
    closed = true;
    if (why != null) j.up.send(why);
    await r.close();
    dec?.close();
    port.close();
    Isolate.exit();
  }

  // A quiet place and a stuck picture look alike, so this only speaks about a source that used to change every second
  // (movement, or the camera's own clock in the picture) and then stopped while packets still arrive.
  void look(Uint8List l, int now) {
    final b = before;
    if (b != null) {
      var n = 0;
      for (var i = 0; i < l.length && n < 2; i++) {
        if ((l[i] - b[i]).abs() > 10) n++;
      }
      if (n >= 2) {
        still = 0;
        if (lively < 10 && ++lively == 2) j.up.send(['lively']);
      } else {
        still++;
        if (still > 30) lively = 0;
      }
    }
    before = l;
    final f = still >= 6 && lively >= 2;
    if (still == 0 && frozen || f && !frozen) j.up.send(['frozen', frozen = f]);
    if (j.luma) j.up.send(['luma', TransferableTypedData.fromList([l])]);
  }

  void unit(KvUnit u) {
    if (closed) return;
    final now = t.elapsedMilliseconds;
    final show = waiting < 2 && now >= nextShow, check = now >= nextLuma;
    if (r.track!.codec == 'JPEG') {
      if (check) {
        nextLuma = now + 1000;
        final p = im.decodeJpg(u.data);
        if (p != null) {
          final l = Uint8List(kvLw * kvLh);
          for (var y = 0; y < kvLh; y++) {
            for (var x = 0; x < kvLw; x++) {
              final c = p.getPixel(x * p.width ~/ kvLw, y * p.height ~/ kvLh);
              l[y * kvLw + x] = (c.r * 299 + c.g * 587 + c.b * 114) ~/ 1000;
            }
          }
          look(l, now);
        }
      }
      if (!show) return;
      nextShow = now + 1000 ~/ j.fps - 20;
      waiting++;
      j.up.send(['jpeg', TransferableTypedData.fromList([u.data]), 0, 0, u.at, r.bytes, r.lost, 0, 0, 0]);
      return;
    }
    final a = t.elapsedMicroseconds;
    try {
      dec!.decode(u.data, now * 10000, (p) {
        pics++;
        decodeUs += t.elapsedMicroseconds - a;
        if (check) {
          nextLuma = now + 1000;
          look(p.luma(kvLw, kvLh), now);
        }
        if (!show) return;
        nextShow = now + 1000 ~/ j.fps - 20;
        waiting++;
        final (d, w, h) = p.bgra(j.width);
        j.up.send(['bgra', TransferableTypedData.fromList([d]), w, h, u.at, r.bytes, r.lost, decodeUs ~/ pics, p.width, p.height]);
      });
    } on KvCodecException catch (e) {
      bye(['fail', KvLive.lost, '$e']);
    }
  }

  r = KvRtsp(j.uri, j.user, j.pass,
      allowBasic: j.basic, onUnit: unit, onClock: j.from != null ? null : (c, h) => j.up.send(['clock', c.difference(h).inMicroseconds]));
  port.listen((m) {
    if (m == 'next') waiting--;
    if (m == 'stop') bye();
  });
  try {
    await r.open(from: j.from, to: j.to, ready: (k) {
      j.up.send(['track', k.codec]);
      if (k.codec == 'JPEG') return;
      final hevc = k.codec == 'H265' || k.codec == 'HEVC';
      if (!hevc && k.codec != 'H264') throw KvRtspException(KvFail.unsupported, k.codec);
      try {
        dec = KvDecoder(hevc: hevc);
      } on KvCodecException {
        throw KvRtspException(KvFail.unsupported, k.codec);
      }
    });
  } on KvRtspException catch (e) {
    return bye(['fail', _why(e.fail), e.detail]);
  }
  await r.done;
  await bye(['fail', j.from != null ? KvLive.ended : KvLive.lost, '']);
}
