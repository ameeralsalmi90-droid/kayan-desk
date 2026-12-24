// KAYAN VISION: small local checks on a 160 x 90 grey copy. Classic image arithmetic: no model, no faces, no people,
// nothing leaves the computer and no picture is kept except the reference copy of a zone that a person chose.
import 'dart:math';
import 'dart:typed_data';

import 'kv_stream.dart' show kvLw, kvLh;

class KvRect {
  final double x, y, w, h; // parts of the picture, 0..1
  const KvRect(this.x, this.y, this.w, this.h);
  bool get valid => x >= 0 && y >= 0 && w > 0.02 && h > 0.02 && x + w <= 1.0001 && y + h <= 1.0001;
  List toJson() => [x, y, w, h];
  static KvRect of(List l) => KvRect((l[0] as num).toDouble(), (l[1] as num).toDouble(), (l[2] as num).toDouble(), (l[3] as num).toDouble());
}

(double, double) _stats(Uint8List l, int x0, int y0, int x1, int y1) {
  var n = 0, s = 0, q = 0;
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      final v = l[y * kvLw + x];
      n++;
      s += v;
      q += v * v;
    }
  }
  if (n == 0) return (0, 0);
  final m = s / n;
  return (m, sqrt(max(0, q / n - m * m)));
}

enum KvView { good, dark, covered, moved, changed }

class KvViewCheck {
  final KvView view;
  final double match; // 0..1 against the reference
  const KvViewCheck(this.view, this.match);
}

/// The top strip usually carries the camera's own clock, so it is left out.
const _top = 6;

/// Is this still the view the zones were drawn on? [mask] zones may change (a shelf empties) and are left out.
KvViewCheck kvCheckView(Uint8List now, Uint8List? ref, {List<KvRect> mask = const []}) {
  final (m, d) = _stats(now, 0, _top, kvLw, kvLh);
  if (d < 5) return KvViewCheck(KvView.covered, 0);
  if (m < 28) return KvViewCheck(KvView.dark, 0);
  if (ref == null) return const KvViewCheck(KvView.good, 1);
  const w = kvLw ~/ 2, h = kvLh ~/ 2;
  Uint8List half(Uint8List s) {
    final o = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final i = y * 2 * kvLw + x * 2;
        o[y * w + x] = (s[i] + s[i + 1] + s[i + kvLw] + s[i + kvLw + 1]) >> 2;
      }
    }
    return o;
  }

  final a = half(ref), b = half(now);
  final skip = Uint8List(w * h);
  for (final r in mask) {
    for (var y = (r.y * h).floor(); y < min(h, ((r.y + r.h) * h).ceil()); y++) {
      for (var x = (r.x * w).floor(); x < min(w, ((r.x + r.w) * w).ceil()); x++) {
        skip[y * w + x] = 1;
      }
    }
  }
  double like(int dx, int dy, bool masked) {
    var n = 0, sa = 0, sb = 0, saa = 0, sbb = 0, sab = 0;
    for (var y = max(_top ~/ 2, _top ~/ 2 - dy); y < min(h, h - dy); y++) {
      for (var x = max(0, -dx); x < min(w, w - dx); x++) {
        if (masked && skip[y * w + x] == 1) continue;
        final p = a[y * w + x], q = b[(y + dy) * w + x + dx];
        n++;
        sa += p;
        sb += q;
        saa += p * p;
        sbb += q * q;
        sab += p * q;
      }
    }
    if (n < 200) return 0;
    final va = saa - sa * sa / n, vb = sbb - sb * sb / n;
    return va < 1 || vb < 1 ? 0 : (sab - sa * sb / n) / sqrt(va * vb);
  }

  final still = like(0, 0, true);
  if (still > 0.92) return KvViewCheck(KvView.good, still);
  // the whole picture fits better when shifted: the camera was turned
  var best = like(0, 0, false), bx = 0, by = 0;
  final base = best;
  for (var dy = -10; dy <= 10; dy += 2) {
    for (var dx = -18; dx <= 18; dx += 2) {
      final v = like(dx, dy, false);
      if (v > best) {
        best = v;
        bx = dx;
        by = dy;
      }
    }
  }
  if ((bx != 0 || by != 0) && best > base + 0.08) return KvViewCheck(KvView.moved, still);
  return KvViewCheck(still > 0.75 ? KvView.good : KvView.changed, still);
}

/// Part of a place that differs from its empty reference (something stands in the aisle).
double kvDiffers(Uint8List now, Uint8List ref, KvRect z) {
  var n = 0, d = 0;
  for (var y = (z.y * kvLh).floor(); y < min(kvLh, ((z.y + z.h) * kvLh).ceil()); y++) {
    for (var x = (z.x * kvLw).floor(); x < min(kvLw, ((z.x + z.w) * kvLw).ceil()); x++) {
      n++;
      if ((now[y * kvLw + x] - ref[y * kvLw + x]).abs() > 18) d++;
    }
  }
  return n == 0 ? 0 : d / n;
}

class KvShelf {
  final double filled, order; // parts of the places: with goods / still as in the reference
  const KvShelf(this.filled, this.order);
}

/// Compares each place of a shelf with the reference picture of the full shelf.
/// It knows "goods here / nothing here"; it does not know which product it is or its price.
KvShelf kvShelf(Uint8List now, Uint8List full, KvRect zone, int cols, int rows) {
  var places = 0, filled = 0, order = 0;
  for (var r = 0; r < rows; r++) {
    for (var c = 0; c < cols; c++) {
      final cw = zone.w / cols, ch = zone.h / rows;
      final x0 = ((zone.x + (c + .16) * cw) * kvLw).round(), x1 = ((zone.x + (c + .84) * cw) * kvLw).round();
      final y0 = ((zone.y + (r + .14) * ch) * kvLh).round(), y1 = ((zone.y + (r + .72) * ch) * kvLh).round();
      final (fm, fd) = _stats(full, x0, y0, x1, y1);
      if (fd < 6) continue; // the reference itself has nothing to compare here
      final (nm, nd) = _stats(now, x0, y0, x1, y1);
      places++;
      if (nd < fd * 0.4) continue;
      filled++;
      var diff = 0, n = 0;
      for (var y = y0; y < y1; y++) {
        for (var x = x0; x < x1; x++) {
          diff += (now[y * kvLw + x] - full[y * kvLw + x]).abs();
          n++;
        }
      }
      if (diff / n < 22 && (nm - fm).abs() < 25) order++;
    }
  }
  return places == 0 ? const KvShelf(0, 0) : KvShelf(filled / places, filled == 0 ? 0 : order / filled);
}
