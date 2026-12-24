// KAYAN VISION: is this camera good enough for this job? Each job is judged by itself, and "connected" is never enough.
import 'dart:math';
import 'dart:typed_data';

import 'kv_analysis.dart';
import 'kv_stream.dart' show kvLw, kvLh;

enum KvReady { ready, calibrate, unavailable }

class KvSiteCheck {
  final KvReady state;
  final List<(bool ok, String ar, String en)> points;
  final String fixAr, fixEn;
  final DateTime at;
  const KvSiteCheck(this.state, this.points, this.fixAr, this.fixEn, this.at);
}

/// [frames]: a few grey copies about a second apart. They are measured and dropped.
KvSiteCheck kvSite(List<Uint8List> frames, KvRect zone, {required int width, required Duration? skew, required double fps, bool needsReference = false, bool hasReference = false, bool? archive, DateTime? now}) {
  final x0 = (zone.x * kvLw).floor(), x1 = min(kvLw, ((zone.x + zone.w) * kvLw).ceil()), y0 = (zone.y * kvLh).floor(), y1 = min(kvLh, ((zone.y + zone.h) * kvLh).ceil());
  double light = 0, sharp = 0, glare = 0, spread = 0;
  for (final f in frames) {
    var n = 0, s = 0, q = 0, e = 0, g = 0;
    for (var y = max(1, y0); y < min(kvLh - 1, y1); y++) {
      for (var x = max(1, x0); x < min(kvLw - 1, x1); x++) {
        final v = f[y * kvLw + x];
        n++;
        s += v;
        q += v * v;
        e += (4 * v - f[y * kvLw + x - 1] - f[y * kvLw + x + 1] - f[(y - 1) * kvLw + x] - f[(y + 1) * kvLw + x]).abs();
        if (v > 246) g++;
      }
    }
    if (n == 0) continue;
    light += s / n / frames.length;
    sharp += e / n / frames.length;
    glare += g / n / frames.length;
    spread += sqrt(max(0, q / n - s / n * s / n)) / frames.length;
  }
  final px = (zone.w * width).round();
  final lit = light >= 40 && light <= 235, clear = spread >= 6, crisp = sharp >= 2, calm = glare < .15, wide = px >= 96, smooth = fps >= 2, clock = skew != null && skew.abs() <= const Duration(seconds: 2);
  final p = [
    (lit, 'الإضاءة', 'Light'),
    (clear, 'المنطقة غير محجوبة', 'Area not hidden'),
    (crisp, 'الحدة', 'Sharpness'),
    (calm, 'الوهج', 'Glare'),
    (wide, 'دقة المنطقة ($px بكسل)', 'Detail of the area ($px px)'),
    (smooth, 'ثبات الصور', 'Steady pictures'),
    (clock, 'ساعة المصدر', 'Source clock'),
    if (archive != null) (archive, 'الاسترجاع', 'Playback'),
    if (needsReference) (hasReference, 'صورة مرجعية', 'Reference picture'),
  ];
  final (st, ar, en) = frames.isEmpty || !smooth
      ? (KvReady.unavailable, 'لا تصل صور كافية: افحص الاتصال', 'Not enough pictures: check the connection')
      : !clear
          ? (KvReady.unavailable, 'المنطقة محجوبة: غيّر الزاوية', 'The area is hidden: change the angle')
          : !lit
              ? (KvReady.unavailable, light < 40 ? 'أضف إضاءة فوق المنطقة' : 'خفف الإضاءة المباشرة', light < 40 ? 'Add light above the area' : 'Reduce direct light')
              : !calm
                  ? (KvReady.calibrate, 'خفف الانعكاس أو غيّر الزاوية', 'Reduce the reflection or turn the camera')
                  : !wide
                      ? (KvReady.calibrate, 'قرّب الكاميرا من المنطقة أو كبّرها', 'Bring the camera closer or draw a larger area')
                      : !crisp
                          ? (KvReady.calibrate, 'نظّف العدسة أو اضبط التركيز', 'Clean the lens or set the focus')
                          : !clock
                              ? (KvReady.calibrate, 'اضبط ساعة المصدر', 'Set the clock of the source')
                              : needsReference && !hasReference
                                  ? (KvReady.calibrate, 'احفظ صورة مرجعية والرف ممتلئ', 'Save a reference while the shelf is full')
                                  : (KvReady.ready, '', '');
  return KvSiteCheck(st, p, ar, en, now ?? DateTime.now());
}
