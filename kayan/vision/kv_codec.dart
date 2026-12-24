// KAYAN VISION: H.264 / H.265 through the decoder that is already part of Windows (Media Foundation).
// Plain FFI: nothing is downloaded, no licence is added and the engine of KAYAN DESK is not touched.
// Runs inside the isolate of one stream, never on the interface thread.
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

const _again = 0xC00D6D72; // MF_E_TRANSFORM_NEED_MORE_INPUT
const _changed = 0xC00D6D61; // MF_E_TRANSFORM_STREAM_CHANGE
const _full = 0xC00D36B5; // MF_E_NOTACCEPTING

typedef _P = Pointer<Void>;

class KvCodecException implements Exception {
  final String what;
  final int code;
  KvCodecException(this.what, this.code);
  @override
  String toString() => '$what (0x${code.toRadixString(16)})';
}

final _ole = DynamicLibrary.open('ole32.dll');
final _mf = DynamicLibrary.open('mfplat.dll');
final _createInstance = _ole.lookupFunction<Int32 Function(_P, _P, Uint32, _P, Pointer<_P>), int Function(_P, _P, int, _P, Pointer<_P>)>('CoCreateInstance');
final _keepMta = _ole.lookupFunction<Int32 Function(Pointer<_P>), int Function(Pointer<_P>)>('CoIncrementMTAUsage');
final _startup = _mf.lookupFunction<Int32 Function(Uint32, Uint32), int Function(int, int)>('MFStartup');
final _newType = _mf.lookupFunction<Int32 Function(Pointer<_P>), int Function(Pointer<_P>)>('MFCreateMediaType');
final _newSample = _mf.lookupFunction<Int32 Function(Pointer<_P>), int Function(Pointer<_P>)>('MFCreateSample');
final _newBuffer = _mf.lookupFunction<Int32 Function(Uint32, Pointer<_P>), int Function(int, Pointer<_P>)>('MFCreateMemoryBuffer');

bool _ready = false;

/// One call per isolate. Isolates move between threads, so the whole process keeps a multithreaded apartment.
void _boot() {
  if (_ready) return;
  using((a) => _ok(_keepMta(a<_P>()), 'CoIncrementMTAUsage'));
  _ok(_startup(0x00020070, 1), 'MFStartup');
  _ready = true;
}

int _ok(int hr, String what) {
  if (hr < 0) throw KvCodecException(what, hr & 0xFFFFFFFF);
  return hr;
}

_P _guid(Allocator a, String s) {
  final h = s.replaceAll('-', '');
  final p = a<Uint8>(16);
  int b(int i) => int.parse(h.substring(i * 2, i * 2 + 2), radix: 16);
  const order = [3, 2, 1, 0, 5, 4, 7, 6, 8, 9, 10, 11, 12, 13, 14, 15];
  for (var i = 0; i < 16; i++) p[i] = b(order[i]);
  return p.cast();
}

String _fourcc(String c) =>
    '${c.codeUnits.reversed.map((v) => v.toRadixString(16).padLeft(2, '0')).join()}-0000-0010-8000-00AA00389B71';

const _major = '48eba18e-f8c9-4687-bf11-0a74c9f96a8f';
const _sub = 'f7e34c9a-42e8-4714-b74b-cb29d72c35e5';
const _video = '73646976-0000-0010-8000-00AA00389B71';
const _size = '1652c33d-d6b2-4012-b834-72030849a37d';
const _rate = 'c459a2e8-3d2c-4e44-b132-fee5156c7bb0';
const _lace = 'e2724bb8-e676-4806-b4b2-a8d6efb44ccd';
const _bits = '20332624-fb0d-4d9e-bd0d-cbf6786c102e';
const _stride = '644b4e48-1e02-4516-b0eb-c01ca9d49ac6';
const _aperture = 'd7388766-18fe-48c6-a177-ee894867c8c4';
const _low = '9c27891a-ed7a-40e1-88e8-b22727a024ee';
const _transform = 'bf94c121-5b05-4e6f-8000-ba598961414d';
const _h264Dec = '62CE7E72-4C71-4d20-B15D-452831A87D9D';
const _h265Dec = '420A51A3-D605-430C-B4FC-45274FA6C562';
const _h264Enc = '6ca50344-051a-4ded-9779-a43305165e35';

Pointer<NativeFunction<T>> _fn<T extends Function>(_P o, int i) => (o.cast<Pointer<_P>>().value + i).value.cast<NativeFunction<T>>();

void _release(_P o) {
  if (o != nullptr) _fn<Uint32 Function(_P)>(o, 2).asFunction<int Function(_P)>()(o);
}

void _set32(_P o, String k, int v) => using((a) => _ok(
    _fn<Int32 Function(_P, _P, Uint32)>(o, 21).asFunction<int Function(_P, _P, int)>()(o, _guid(a, k), v), 'SetUINT32'));
void _set64(_P o, String k, int hi, int lo) => using((a) => _ok(
    _fn<Int32 Function(_P, _P, Uint64)>(o, 22).asFunction<int Function(_P, _P, int)>()(o, _guid(a, k), hi << 32 | lo), 'SetUINT64'));
void _setGuid(_P o, String k, String v) => using((a) => _ok(
    _fn<Int32 Function(_P, _P, _P)>(o, 24).asFunction<int Function(_P, _P, _P)>()(o, _guid(a, k), _guid(a, v)), 'SetGUID'));
int? _get32(_P o, String k) => using((a) {
      final v = a<Uint32>();
      return _fn<Int32 Function(_P, _P, Pointer<Uint32>)>(o, 7).asFunction<int Function(_P, _P, Pointer<Uint32>)>()(o, _guid(a, k), v) < 0 ? null : v.value;
    });
int? _get64(_P o, String k) => using((a) {
      final v = a<Uint64>();
      return _fn<Int32 Function(_P, _P, Pointer<Uint64>)>(o, 8).asFunction<int Function(_P, _P, Pointer<Uint64>)>()(o, _guid(a, k), v) < 0 ? null : v.value;
    });
bool _isSub(_P o, String v) => using((a) {
      final g = a<Uint8>(16);
      if (_fn<Int32 Function(_P, _P, _P)>(o, 10).asFunction<int Function(_P, _P, _P)>()(o, _guid(a, _sub), g.cast()) < 0) return false;
      final w = _guid(a, v).cast<Uint8>();
      for (var i = 0; i < 16; i++) if (g[i] != w[i]) return false;
      return true;
    });

_P _make(int Function(Pointer<_P>) f, String what) => using((a) {
      final p = a<_P>();
      _ok(f(p), what);
      return p.value;
    });

final class _OutData extends Struct {
  @Uint32()
  external int id;
  external _P sample;
  @Uint32()
  external int status;
  external _P events;
}

final class _OutInfo extends Struct {
  @Uint32()
  external int flags;
  @Uint32()
  external int size;
  @Uint32()
  external int align;
}

/// One raw picture as the decoder gives it: planes stay native until [KvDecoder.decode]'s callback returns.
class KvPicture {
  final Uint8List nv12;
  final int width, height, stride, rows, x, y;
  KvPicture(this.nv12, this.width, this.height, this.stride, this.rows, this.x, this.y);

  /// BGRA no wider than [max]; whole-step sampling keeps small tiles cheap.
  (Uint8List, int, int) bgra([int max = 1920]) {
    final step = width <= max ? 1 : (width / max).ceil();
    final w = width ~/ step, h = height ~/ step;
    final out = Uint32List(w * h);
    // BT.709 for HD, BT.601 below it, limited range, 8-bit fixed point
    final hd = height >= 720;
    final rv = hd ? 459 : 409, gu = hd ? 55 : 100, gv = hd ? 136 : 208, bu = hd ? 541 : 516;
    final uv = stride * rows;
    var o = 0;
    for (var j = 0; j < h; j++) {
      final sy = y + j * step;
      var p = sy * stride + x;
      final c = uv + (sy >> 1) * stride + (x & ~1);
      for (var i = 0; i < w; i++) {
        final q = c + ((i * step) & ~1);
        final l = 298 * (nv12[p] - 16) + 128, u = nv12[q] - 128, v = nv12[q + 1] - 128;
        p += step;
        var r = (l + rv * v) >> 8, g = (l - gu * u - gv * v) >> 8, b = (l + bu * u) >> 8;
        if (r < 0) r = 0;
        if (r > 255) r = 255;
        if (g < 0) g = 0;
        if (g > 255) g = 255;
        if (b < 0) b = 0;
        if (b > 255) b = 255;
        out[o++] = 0xFF000000 | r << 16 | g << 8 | b;
      }
    }
    return (out.buffer.asUint8List(), w, h);
  }

  /// Small grey copy for the health checks and the local analysis (never kept).
  Uint8List luma(int w, int h) {
    final out = Uint8List(w * h);
    for (var j = 0; j < h; j++) {
      final row = (y + j * height ~/ h) * stride + x;
      for (var i = 0; i < w; i++) out[j * w + i] = nv12[row + i * width ~/ w];
    }
    return out;
  }
}

abstract class _Mft {
  _P mft = nullptr;
  int _outSize = 0, _outFlags = 0;

  void _open(String clsid) => mft = using((a) {
        final p = a<_P>();
        _ok(_createInstance(_guid(a, clsid), nullptr, 1, _guid(a, _transform), p), 'CoCreateInstance');
        return p.value;
      });

  void _lowLatency() {
    try {
      final at = _make((p) => _fn<Int32 Function(_P, Pointer<_P>)>(mft, 8).asFunction<int Function(_P, Pointer<_P>)>()(mft, p), 'GetAttributes');
      _set32(at, _low, 1);
      _release(at);
    } on KvCodecException catch (_) {}
  }

  int _type(int slot, _P t) => _fn<Int32 Function(_P, Uint32, _P, Uint32)>(mft, slot).asFunction<int Function(_P, int, _P, int)>()(mft, 0, t, 0);
  void _message(int m) => _fn<Int32 Function(_P, Uint32, IntPtr)>(mft, 23).asFunction<int Function(_P, int, int)>()(mft, m, 0);

  void _info() => using((a) {
        final i = a<_OutInfo>();
        _ok(_fn<Int32 Function(_P, Uint32, Pointer<_OutInfo>)>(mft, 7).asFunction<int Function(_P, int, Pointer<_OutInfo>)>()(mft, 0, i), 'GetOutputStreamInfo');
        _outSize = i.ref.size;
        _outFlags = i.ref.flags;
      });

  _P _sample(Uint8List d, int time) {
    final b = _make((p) => _newBuffer(d.length, p), 'MFCreateMemoryBuffer');
    using((a) {
      final p = a<Pointer<Uint8>>();
      _ok(_fn<Int32 Function(_P, Pointer<Pointer<Uint8>>, _P, _P)>(b, 3).asFunction<int Function(_P, Pointer<Pointer<Uint8>>, _P, _P)>()(b, p, nullptr, nullptr), 'Lock');
      p.value.asTypedList(d.length).setAll(0, d);
      _fn<Int32 Function(_P)>(b, 4).asFunction<int Function(_P)>()(b);
    });
    _fn<Int32 Function(_P, Uint32)>(b, 6).asFunction<int Function(_P, int)>()(b, d.length);
    final s = _make(_newSample, 'MFCreateSample');
    _fn<Int32 Function(_P, _P)>(s, 42).asFunction<int Function(_P, _P)>()(s, b);
    _release(b);
    _fn<Int32 Function(_P, Int64)>(s, 36).asFunction<int Function(_P, int)>()(s, time);
    _fn<Int32 Function(_P, Int64)>(s, 38).asFunction<int Function(_P, int)>()(s, 400000);
    return s;
  }

  int _feed(_P s) => _fn<Int32 Function(_P, Uint32, _P, Uint32)>(mft, 24).asFunction<int Function(_P, int, _P, int)>()(mft, 0, s, 0) & 0xFFFFFFFF;

  void _formatChanged() {}

  /// Hands over everything the transform has ready.
  void _drain(void Function(Uint8List data) got) {
    while (true) {
      _P s = nullptr;
      if (_outFlags & 0x100 == 0) {
        final b = _make((p) => _newBuffer(_outSize == 0 ? 1 << 20 : _outSize, p), 'MFCreateMemoryBuffer');
        s = _make(_newSample, 'MFCreateSample');
        _fn<Int32 Function(_P, _P)>(s, 42).asFunction<int Function(_P, _P)>()(s, b);
        _release(b);
      }
      final (hr, out) = using((a) {
        final d = a<_OutData>()..ref.sample = s;
        final st = a<Uint32>();
        final hr = _fn<Int32 Function(_P, Uint32, Uint32, Pointer<_OutData>, Pointer<Uint32>)>(mft, 25)
            .asFunction<int Function(_P, int, int, Pointer<_OutData>, Pointer<Uint32>)>()(mft, 0, 1, d, st);
        _release(d.ref.events);
        return (hr & 0xFFFFFFFF, d.ref.sample);
      });
      if (hr == _changed) {
        _release(out);
        _formatChanged();
        continue;
      }
      if (hr != 0) {
        _release(out);
        if (hr == _again) return;
        throw KvCodecException('ProcessOutput', hr);
      }
      final b = _make((p) => _fn<Int32 Function(_P, Pointer<_P>)>(out, 41).asFunction<int Function(_P, Pointer<_P>)>()(out, p), 'ConvertToContiguousBuffer');
      try {
        using((a) {
          final p = a<Pointer<Uint8>>();
          final n = a<Uint32>();
          _ok(_fn<Int32 Function(_P, Pointer<Pointer<Uint8>>, _P, Pointer<Uint32>)>(b, 3).asFunction<int Function(_P, Pointer<Pointer<Uint8>>, _P, Pointer<Uint32>)>()(b, p, nullptr, n), 'Lock');
          try {
            got(p.value.asTypedList(n.value));
          } finally {
            _fn<Int32 Function(_P)>(b, 4).asFunction<int Function(_P)>()(b);
          }
        });
      } finally {
        _release(b);
        _release(out);
      }
    }
  }

  void close() {
    _release(mft);
    mft = nullptr;
  }
}

/// Annex-B access units in, pictures out.
class KvDecoder extends _Mft {
  final bool hevc;
  int _w = 0, _h = 0, _st = 0, _rows = 0, _x = 0, _y = 0;

  KvDecoder({this.hevc = false}) {
    _boot();
    _open(hevc ? _h265Dec : _h264Dec);
    _lowLatency();
    final t = _make(_newType, 'MFCreateMediaType');
    _setGuid(t, _major, _video);
    _setGuid(t, _sub, _fourcc(hevc ? 'HEVC' : 'H264'));
    _set64(t, _size, 1280, 720);
    _set64(t, _rate, 25, 1);
    _set32(t, _lace, 7);
    _ok(_type(15, t), 'SetInputType');
    _release(t);
    _formatChanged();
    _message(0x10000000);
    _message(0x10000003);
  }

  /// Is a decoder for this format installed on this computer?
  static bool available({bool hevc = false}) {
    try {
      KvDecoder(hevc: hevc).close();
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  void _formatChanged() {
    for (var i = 0;; i++) {
      final t = _make((p) => _fn<Int32 Function(_P, Uint32, Uint32, Pointer<_P>)>(mft, 14).asFunction<int Function(_P, int, int, Pointer<_P>)>()(mft, 0, i, p), 'GetOutputAvailableType');
      if (!_isSub(t, _fourcc('NV12'))) {
        _release(t);
        continue;
      }
      _ok(_type(16, t), 'SetOutputType');
      final s = _get64(t, _size) ?? 0;
      _w = s >> 32;
      _rows = _h = s & 0xFFFFFFFF;
      _st = _get32(t, _stride) ?? _w;
      _x = _y = 0;
      // coded size is a multiple of 16: the visible part is the display aperture
      using((a) {
        final b = a<Uint8>(16);
        if (_fn<Int32 Function(_P, _P, _P, Uint32, _P)>(t, 15).asFunction<int Function(_P, _P, _P, int, _P)>()(t, _guid(a, _aperture), b.cast(), 16, nullptr) < 0) return;
        final d = ByteData.sublistView(b.asTypedList(16));
        _x = d.getInt16(2, Endian.little);
        _y = d.getInt16(6, Endian.little);
        _w = d.getInt32(8, Endian.little);
        _h = d.getInt32(12, Endian.little);
      });
      _release(t);
      _info();
      return;
    }
  }

  void decode(Uint8List au, int time100ns, void Function(KvPicture p) got) {
    void out(Uint8List d) => got(KvPicture(d, _w, _h, _st, _rows, _x, _y));
    final s = _sample(au, time100ns);
    try {
      var hr = _feed(s);
      if (hr == _full) {
        _drain(out);
        hr = _feed(s);
      }
      if (hr >= 0x80000000) throw KvCodecException('ProcessInput', hr);
    } finally {
      _release(s);
    }
    _drain(out);
  }
}

/// Only the laboratory camera uses it: synthetic NV12 pictures to a true H.264 stream.
class KvEncoder extends _Mft {
  final int width, height, fps;
  int _n = 0;
  KvEncoder(this.width, this.height, this.fps, {int kbps = 700}) {
    _boot();
    _open(_h264Enc);
    _lowLatency();
    final o = _make(_newType, 'MFCreateMediaType');
    _setGuid(o, _major, _video);
    _setGuid(o, _sub, _fourcc('H264'));
    _set32(o, _bits, kbps * 1000);
    _set64(o, _size, width, height);
    _set64(o, _rate, fps, 1);
    _set32(o, _lace, 2);
    _ok(_type(16, o), 'SetOutputType');
    _release(o);
    final i = _make(_newType, 'MFCreateMediaType');
    _setGuid(i, _major, _video);
    _setGuid(i, _sub, _fourcc('NV12'));
    _set64(i, _size, width, height);
    _set64(i, _rate, fps, 1);
    _set32(i, _lace, 2);
    _ok(_type(15, i), 'SetInputType');
    _release(i);
    _info();
    _message(0x10000000);
    _message(0x10000003);
  }

  List<Uint8List> encode(Uint8List nv12) {
    final out = <Uint8List>[];
    void take(Uint8List d) => out.add(Uint8List.fromList(d));
    final s = _sample(nv12, _n++ * 10000000 ~/ fps);
    try {
      if (_feed(s) == _full) {
        _drain(take);
        _ok(_feed(s).toSigned(32), 'ProcessInput');
      }
    } finally {
      _release(s);
    }
    _drain(take);
    return out;
  }
}
