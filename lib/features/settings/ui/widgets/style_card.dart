import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/sado_icons.dart';
import '../../../../core/theme/sado_style.dart';

/// Карточка стиля с маленьким образцом его цветов и форм.
class StyleCard extends StatelessWidget {
  const StyleCard({super.key, required this.spec, required this.name, required this.selected, required this.onTap});

  final StyleSpec spec;
  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final current = SadoStyle.of(context).palette;
    // Образец рисуем в цветах самого стиля, а не текущего.
    final p = spec.resolve(Theme.of(context).brightness).palette;
    final keyRadius = spec.keyShape == KeyShape.rounded ? 5.0 : 9.0;
    Widget key() => Container(
      width: 18,
      height: 18,
      decoration: BoxDecoration(
        color: spec.keyShape == KeyShape.bare ? p.muted.withValues(alpha: 0.35) : p.surface,
        borderRadius: BorderRadius.circular(keyRadius),
      ),
    );

    // Для озвучки экрана: карточка — кнопка с названием стиля (его даёт подпись под образцом), и какой
    // из стилей выбран (на экране это видно только по рамке и цвету подписи).
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: GestureDetector(
        onTap: onTap,
        child: SizedBox(
          width: 92,
          child: Column(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                height: 96,
                decoration: BoxDecoration(
                  color: p.bg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: selected ? current.accent : current.divider, width: selected ? 2.5 : 1),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [key(), const SizedBox(width: 5), key(), const SizedBox(width: 5), key()],
                    ),
                    const SizedBox(height: 10),
                    Container(
                      width: spec.wideCallButton ? 62 : 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: p.go,
                        borderRadius: BorderRadius.circular(spec.wideCallButton ? spec.callButtonRadius / 2 : 13),
                      ),
                      child: Icon(SadoIcons.of(context).call, size: 14, color: p.onGo),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? current.accent : current.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
