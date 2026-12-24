// Draws the identity's pictures from the SVG files of kayan/brand-assets.js (the steps are written there).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kd_harness.dart';

void main() {
  void draw(String name, String file, double w, double h, {Color? on}) => testWidgets(name, (t) async {
        t.view.physicalSize = Size(w, h);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        const k = Key('art');
        final art = SvgPicture.string(File('assets/$file').readAsStringSync(), width: w, height: h);
        await t.pumpWidget(Directionality(
            textDirection: TextDirection.ltr,
            child: RepaintBoundary(key: k, child: SizedBox(width: w, height: h, child: on == null ? art : ColoredBox(color: on, child: art)))));
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
        await t.pump();
        await expectLater(find.byKey(k), matchesGoldenFile('brand/$name.png'));
      });
  draw('logo', 'logo.svg', 600, 206);
  draw('icon', 'app-icon.svg', 256, 256);
  for (final n in [256, 128, 96, 64, 48, 32, 16]) {
    final s = n == 16 ? '-16' : (n < 48 ? '-small' : '');
    draw('kayan-$n', n == 48 ? 'app-icon-48.svg' : 'app-icon$s.svg', n.toDouble(), n.toDouble());
    draw('setup-$n', 'setup-icon$s.svg', n.toDouble(), n.toDouble());
  }
  for (final n in [48, 72, 96, 144, 192]) {
    draw('android-$n', n == 48 ? 'app-icon-48.svg' : 'app-icon.svg', n.toDouble(), n.toDouble()); // home screen before Android 8
  }
  draw('show-dark', 'logo-dark.svg', 794, 272, on: const Color(0xFF2B103B));
  draw('show-light', 'logo.svg', 794, 272, on: const Color(0xFFFFFFFF));
  testWidgets('the installer banner shows the installer mark', (t) async {
    await loadFonts();
    platformFFI.setBindingForTesting(Kd().e);
    t.view.physicalSize = const Size(640, 170);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'KayanArabic'),
        home: Directionality(
            textDirection: TextDirection.rtl,
            child: Material(color: Colors.white, child: Padding(padding: const EdgeInsets.all(14), child: kdInstallHeader())))));
    await t.runAsync(() => Future.delayed(const Duration(milliseconds: 80)));
    await t.pump();
    expect(find.byType(SvgPicture), findsOneWidget);
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('brand/show-install.png'));
  });
}
