import 'package:amitar_gallery_player/AmitarGalleryPlayer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SurfaceMaterial', () {
    test('exposes the four supported surface choices', () {
      expect(
        SurfaceMaterial.values.map((value) => value.name).toList(),
        containsAll(<String>['auto', 'micaAlt', 'acrylic', 'aeroGlass']),
      );
    });

    test('Auto adapts to compact and wide layouts', () {
      expect(
        SurfaceMaterialScope.resolveMaterial(SurfaceMaterial.auto, 390),
        SurfaceMaterial.acrylic,
      );
      expect(
        SurfaceMaterialScope.resolveMaterial(SurfaceMaterial.auto, 1024),
        SurfaceMaterial.micaAlt,
      );
    });

    test('explicit material selection is not overridden by width', () {
      for (final material in <SurfaceMaterial>[
        SurfaceMaterial.micaAlt,
        SurfaceMaterial.acrylic,
        SurfaceMaterial.aeroGlass,
      ]) {
        expect(
          SurfaceMaterialScope.resolveMaterial(material, 390),
          material,
        );
        expect(
          SurfaceMaterialScope.resolveMaterial(material, 1440),
          material,
        );
      }
    });
  });
}
