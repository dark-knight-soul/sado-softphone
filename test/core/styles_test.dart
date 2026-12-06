import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sado/core/theme/sado_style.dart';
import 'package:sado/core/theme/style_ids.dart';
import 'package:sado/core/theme/styles.dart';

void main() {
  test('у каждого стиля есть описание, и все пять на месте', () {
    expect(sadoStyles.map((s) => s.id).toSet(), SadoStyleId.values.toSet());
    for (final id in SadoStyleId.values) {
      expect(buildTheme(styleSpecOf(id), Brightness.light).extension<SadoStyle>()!.id, id);
      expect(buildTheme(styleSpecOf(id), Brightness.dark).extension<SadoStyle>()!.id, id);
    }
  });
}
