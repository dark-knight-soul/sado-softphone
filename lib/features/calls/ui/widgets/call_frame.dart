import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/l10n/strings.dart';
import '../../../../core/theme/overlay_style.dart';
import '../../../../core/theme/sado_style.dart';
import '../../../../core/utils/formatting.dart';
import '../../../../core/widgets/avatar.dart';
import '../../../../sip/models/call_info.dart';

/// То, что обязано быть у любого экрана звонка, как бы он ни выглядел: системная кнопка «Назад» с него
/// не уводит, пока звонок идёт, а значки строки состояния телефона подобраны под цвет фона [background]
/// (на тёмном — светлые). Обычные экраны получают это через [CallFrame], экран видеозвонка — напрямую:
/// ему рамка с отступами не нужна, картинка идёт во весь экран.
class CallGuard extends StatelessWidget {
  const CallGuard({super.key, required this.background, required this.child, this.leaving = false});

  /// Цвет под строкой состояния: по нему выбираются светлые или тёмные значки.
  final Color background;
  final Widget child;

  /// Экран уходит: его звонка уже нет, он только плавно гаснет. Он ещё виден, но нажатий не принимает
  /// (и не пропускает на экран под собой — второе касание «Завершить» не должно попасть по клавишам набора),
  /// озвучке экрана не читается, а «Назад» больше не держит.
  final bool leaving;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: leaving,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayFor(background),
        child: AbsorbPointer(
          absorbing: leaving,
          child: ExcludeSemantics(excluding: leaving, child: child),
        ),
      ),
    );
  }
}

/// Для озвучки экрана (TalkBack, VoiceOver) экран звонка — отдельный «экран» со своим названием, как окно
/// поверх приложения. Экраны звонка появляются поверх главного без смены маршрута, и без этого озвучка
/// молчала бы, когда зазвонил входящий или начался вызов. Название читается, только когда экран появился:
/// вызов и голосовой разговор — один экран, и ответ собеседника озвучивает строка под именем (`CallStatusLine`),
/// а не смена [label]. Ответ на видеовызов открывает экран видео — у него своё название («Видеозвонок: Анна»).
/// Кнопки и надписи внутри остаются отдельными элементами.
///
/// Кладут внутрь [CallGuard]: у уходящего экрана название пропадает вместе со всем остальным.
class CallScreenSemantics extends StatelessWidget {
  const CallScreenSemantics({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(scopesRoute: true, namesRoute: true, explicitChildNodes: true, label: label, child: child);
  }
}

/// Общая рамка экранов звонка: свой фон, свои значки строки состояния,
/// и запрет уйти с экрана системной кнопкой «Назад», пока звонок идёт.
class CallFrame extends StatelessWidget {
  const CallFrame({
    super.key,
    required this.palette,
    required this.semanticsLabel,
    required this.child,
    this.gradient,
    this.bottomSafe = true,
    this.leaving = false,
  });

  final CallPalette palette;

  /// Название экрана для озвучки — см. [CallScreenSemantics].
  final String semanticsLabel;
  final Widget child;

  /// Фон переходом цвета сверху вниз (в духе iOS); null — сплошной.
  final List<Color>? gradient;

  /// Оставлять ли отступ под полоску жестов. У раскладки с нижним «листом» лист сам доходит до края экрана.
  final bool bottomSafe;

  /// Экран уходит — см. [CallGuard.leaving].
  final bool leaving;

  @override
  Widget build(BuildContext context) {
    final colors = gradient;
    return CallGuard(
      background: palette.bg,
      leaving: leaving,
      child: CallScreenSemantics(
        label: semanticsLabel,
        child: Scaffold(
          backgroundColor: palette.bg,
          body: DecoratedBox(
            decoration: BoxDecoration(
              gradient: colors == null
                  ? null
                  : LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors),
            ),
            child: SafeArea(
              bottom: bottomSafe,
              child: SizedBox(width: double.infinity, child: child),
            ),
          ),
        ),
      ),
    );
  }
}

/// Имя собеседника и подпись — по центру. Используется на входящем и в разговоре.
class CallerView extends StatelessWidget {
  const CallerView({
    super.key,
    required this.call,
    required this.palette,
    required this.status,
    this.avatar = 96,
    this.large = false,
    this.bold = false,
    this.statusAbove = false,
    this.titleSize,
    this.statusGap = 6,
    this.showNumber = true,
  });

  /// Показывать ли номер под именем (если есть и имя). На экране разговора его прячут, когда мало места клавишам.
  final bool showNumber;

  /// Просвет между подписью и именем.
  final double statusGap;

  /// Свой размер имени; null — 34 у крупного и 27 у обычного.
  final double? titleSize;

  final CallInfo call;
  final CallPalette palette;
  final Widget status;

  /// Размер аватара; 0 — без аватара.
  final double avatar;

  /// Крупное имя, как в стилях «Купертино» и «Материал».
  final bool large;

  /// Жирное крупное имя (входящий в стиле «Купертино»).
  final bool bold;

  /// Подпись стоит над именем, а не под ним (так стоит таймер в стиле «Материал»).
  final bool statusAbove;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (avatar > 0) ...[
          Avatar(name: call.name, size: avatar, background: palette.surface, foreground: palette.text),
          const SizedBox(height: 16),
        ],
        if (statusAbove) ...[status, SizedBox(height: statusGap)],
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              s.caller(call.name, call.number),
              key: const Key('call.title'),
              maxLines: 1,
              style: TextStyle(
                fontSize: titleSize ?? (large ? 34 : 27),
                fontWeight: large ? (bold ? FontWeight.w700 : FontWeight.w400) : FontWeight.w600,
                color: palette.text,
              ),
            ),
          ),
        ),
        if (showNumber && call.name != null && call.number.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(formatNumber(call.number), style: TextStyle(fontSize: 16, color: palette.muted)),
        ],
        if (!statusAbove) ...[const SizedBox(height: 6), status],
      ],
    );
  }
}
