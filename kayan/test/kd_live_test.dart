// Faults first seen when the installed program was clicked through on a real Windows desktop.
import 'dart:ui' as ui;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'kd_harness.dart';

/// Brightness (0..1) of what is really painted at a point.
Future<double> _light(WidgetTester t, Offset at) async {
  late double v;
  final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
  await t.runAsync(() async {
    final dpr = t.view.devicePixelRatio;
    final img = await layer.toImage(Rect.fromLTWH(at.dx * dpr, at.dy * dpr, 1, 1));
    final d = (await img.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    v = Color.fromARGB(255, d.getUint8(0), d.getUint8(1), d.getUint8(2)).computeLuminance();
    img.dispose();
  });
  return v;
}

void main() {
  setUpAll(loadFonts);
  for (final dark in [false, true]) {
    testWidgets('purple buttons stay purple under the mouse, dark $dark', (t) async {
      final k = Kd();
      await k.start(t, dark: dark);
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      final tile = find.descendant(of: find.byType(KdModeBar), matching: find.byType(InkWell)).at(1);
      final box = t.getRect(tile);
      await mouse.moveTo(box.center);
      await t.pump(const Duration(milliseconds: 400));
      await mouse.down(box.center);
      await mouse.up();
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
      final corner = Offset(box.left + 14, box.top + 8);
      expect(await _light(t, corner), lessThan(0.15), reason: 'chosen tile under the mouse');
      final btn = t.getRect(find.byType(KdConnectButton));
      final spot = Offset(btn.left + btn.width * 0.5, btn.top + 6);
      await mouse.moveTo(btn.center);
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
      expect(await _light(t, spot), lessThan(0.15), reason: 'connect button under the mouse');
      await mouse.removePointer();
      await k.stop(t);
    });
  }

  testWidgets('a pasted ID can be selected and deleted', (t) async {
    final k = Kd();
    await k.start(t);
    k.clipboard = '495350713';
    await t.tap(find.byTooltip('لصق المعرّف'));
    await k.settle(t);
    final field = find.descendant(of: find.byType(RawAutocomplete<dynamic>, skipOffstage: false), matching: find.byType(TextField));
    final f = field.evaluate().isEmpty ? find.byType(TextField).first : field;
    expect(t.widget<TextField>(f).controller!.text.replaceAll('\u00A0', ''), '495350713');
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.keyA);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.delete);
    await k.settle(t);
    expect(t.widget<TextField>(f).controller!.text, '');
    await k.stop(t);
  });
}
