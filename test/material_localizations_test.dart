// ignore_for_file: deprecated_member_use
// The legacy Material import is intentional: this test verifies the compatibility bridge for plugins not yet migrated to material_ui.
import 'dart:ui' as ui;

import 'package:flutter/material.dart' as legacy_material;
import 'package:flutter/widgets.dart' as widgets;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' as modern_material;

const _supportedLocales = <ui.Locale>[
  ui.Locale('fa', 'IR'),
  ui.Locale('en', 'US'),
];

widgets.Widget _modernAppWithLegacyBridge({
  required ui.Locale locale,
  required widgets.Widget home,
}) {
  return modern_material.MaterialApp(
    locale: locale,
    supportedLocales: _supportedLocales,
    localizationsDelegates: modern_material.GlobalMaterialLocalizations.delegates,
    builder: (context, child) {
      // This is the documented bridge for dependencies that still use the
      // deprecated SDK Material library. It must wrap the Navigator subtree.
      return modern_material.MaterialUiCompatibilityBridge(
        child: child ?? const widgets.SizedBox.shrink(),
      );
    },
    home: home,
  );
}

void main() {
  group('standalone Material localizations', () {
    for (final locale in _supportedLocales) {
      final isPersian = locale.languageCode == 'fa';

      testWidgets(
        'modern Material menus resolve ${locale.languageCode}_${locale.countryCode} localizations',
        (tester) async {
          await tester.pumpWidget(
            _modernAppWithLegacyBridge(
              locale: locale,
              home: modern_material.Scaffold(
                body: widgets.Center(
                  child: modern_material.PopupMenuButton<int>(
                    itemBuilder: (_) => const [
                      modern_material.PopupMenuItem<int>(
                        value: 1,
                        child: widgets.Text('Open modern item'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

          final menuContext = tester.element(
            find.byType(modern_material.PopupMenuButton<int>),
          );
          expect(
            modern_material.MaterialLocalizations.of(menuContext).popupMenuLabel,
            isNotEmpty,
          );
          expect(
            widgets.Directionality.of(menuContext),
            isPersian ? ui.TextDirection.rtl : ui.TextDirection.ltr,
          );

          await tester.tap(find.byType(modern_material.PopupMenuButton<int>));
          await tester.pumpAndSettle();
          expect(find.text('Open modern item'), findsOneWidget);
        },
      );

      testWidgets(
        'compatibility bridge resolves legacy plugin menus for ${locale.languageCode}_${locale.countryCode}',
        (tester) async {
          await tester.pumpWidget(
            _modernAppWithLegacyBridge(
              locale: locale,
              home: legacy_material.Scaffold(
                body: widgets.Center(
                  child: legacy_material.PopupMenuButton<int>(
                    itemBuilder: (_) => const [
                      legacy_material.PopupMenuItem<int>(
                        value: 2,
                        child: legacy_material.Text('Open legacy plugin item'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

          final menuContext = tester.element(
            find.byType(legacy_material.PopupMenuButton<int>),
          );
          expect(
            legacy_material.MaterialLocalizations.of(menuContext).popupMenuLabel,
            isNotEmpty,
          );
          expect(
            widgets.Directionality.of(menuContext),
            isPersian ? ui.TextDirection.rtl : ui.TextDirection.ltr,
          );

          await tester.tap(find.byType(legacy_material.PopupMenuButton<int>));
          await tester.pumpAndSettle();
          expect(find.text('Open legacy plugin item'), findsOneWidget);
        },
      );
    }
  });
}
