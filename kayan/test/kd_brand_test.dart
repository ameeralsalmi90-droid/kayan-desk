// Draws the logo picture from the SVG mark and Tajawal. flutter test --update-goldens test/kd_brand_test.dart, then node kayan/brand-assets.js
import 'package:flutter/material.dart';
import 'package:flutter_hbb/desktop/pages/kd_home_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'kd_harness.dart';

void main() {
  setUpAll(loadFonts);
  void draw(String name, Size size, Widget child) => testWidgets(name, (t) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        const k = Key('art');
        await t.pumpWidget(Directionality(
            textDirection: TextDirection.ltr, child: RepaintBoundary(key: k, child: SizedBox.fromSize(size: size, child: child))));
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 60)));
        await t.pump();
        await expectLater(find.byKey(k), matchesGoldenFile('brand/$name.png'));
      });
  draw('logo', const Size(600, 154), const FittedBox(child: Padding(padding: EdgeInsets.all(4), child: KdLogoArt(dark: false, line: true))));
}
