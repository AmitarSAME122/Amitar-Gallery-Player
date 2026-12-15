import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:amitar_gallery_player/AmitarGalleryPlayer.dart';

void main() {
  group('WorkspaceWindowLayout', () {
    test('one window fills the work area with safe insets', () {
      final rect = WorkspaceWindowLayout.tile(0, 1);
      expect(rect.left, closeTo(0.025, 0.0001));
      expect(rect.top, closeTo(0.025, 0.0001));
      expect(rect.width, closeTo(0.95, 0.0001));
      expect(rect.height, closeTo(0.95, 0.0001));
    });

    test('two windows tile side by side without overlap', () {
      final first = WorkspaceWindowLayout.tile(0, 2);
      final second = WorkspaceWindowLayout.tile(1, 2);
      expect(first.overlaps(second), isFalse);
      expect(first.left, lessThan(second.left));
      expect(first.top, closeTo(second.top, 0.0001));
    });

    test('three and four windows use a balanced two-column layout', () {
      final three = List<ui.Rect>.generate(3, (index) => WorkspaceWindowLayout.tile(index, 3));
      final four = List<ui.Rect>.generate(4, (index) => WorkspaceWindowLayout.tile(index, 4));
      for (var i = 0; i < three.length; i++) {
        for (var j = i + 1; j < three.length; j++) {
          expect(three[i].overlaps(three[j]), isFalse);
        }
      }
      for (var i = 0; i < four.length; i++) {
        for (var j = i + 1; j < four.length; j++) {
          expect(four[i].overlaps(four[j]), isFalse);
        }
      }
      expect(four[0].left, lessThan(four[1].left));
      expect(four[0].top, lessThan(four[2].top));
    });

    test('cascade remains inside normalized work area', () {
      for (var index = 0; index < 4; index++) {
        final rect = WorkspaceWindowLayout.cascade(index);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.top, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(1));
        expect(rect.bottom, lessThanOrEqualTo(1));
      }
    });

    test('clamp enforces minimum size and keeps bounds visible', () {
      final rect = WorkspaceWindowLayout.clamp(const ui.Rect.fromLTWH(-3, 4, 1.4, 0.1));
      expect(rect.left, 0);
      expect(rect.top, closeTo(0.70, 0.0001));
      expect(rect.width, closeTo(0.97, 0.0001));
      expect(rect.height, closeTo(0.30, 0.0001));
      expect(rect.right, lessThanOrEqualTo(1));
      expect(rect.bottom, lessThanOrEqualTo(1));
    });
  });
}
