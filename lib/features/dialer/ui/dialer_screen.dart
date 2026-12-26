import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/theme/sado_icons.dart';
import '../../../core/theme/sado_style.dart';
import '../../../core/utils/phone_number.dart';
import '../../../core/widgets/call_button.dart';
import '../../../core/widgets/dial_key_grid.dart';
import '../../../platform/phone_window_provider.dart';
import '../../calls/state/call_controller.dart';
import '../../calls/state/pbx_features_controller.dart';
import '../../contacts/state/contact_names.dart';
import '../../contacts/ui/contact_form.dart';
import '../state/dial_request_controller.dart';
import '../state/dialed_from_link_controller.dart';
import 'widgets/dialer_layouts.dart';
import 'widgets/dialer_parts.dart';
import 'widgets/link_status_line.dart';

/// Экран набора номера.
///
/// Экран хранит набранный номер и собирает части (клавиши, кнопка вызова, строка связи) в `DialerParts`;
/// расставляет их раскладка стиля из `widgets/dialer_layouts.dart`.
class DialerScreen extends ConsumerStatefulWidget {
  const DialerScreen({super.key});

  @override
  ConsumerState<DialerScreen> createState() => _DialerScreenState();
}

class _DialerScreenState extends ConsumerState<DialerScreen> {
  String _number = '';
  late final VoidCallback _stopListening;

  @override
  void initState() {
    super.initState();
    // Касание не принято из-за чужого окна, а в поле номер из ссылки — убираем его. Иначе на старом Android
    // с «ночным фильтром» после такой ссылки не нажималось бы ничего, даже «Стереть».
    _stopListening = ref.read(phoneWindowProvider).onCoveredTouch.listen((_) {
      if (ref.read(dialedFromLinkProvider)) _setNumber('');
    });
    // Номер из ссылки tel:/sip: заменяет то, что набрано. Звонок не начинаем — человек нажмёт сам.
    // fireImmediately: запрос мог прийти раньше, чем экран построился.
    ref.listenManual(dialRequestProvider, (_, next) {
      if (next == null) return;
      setState(() => _number = next.length > maxNumberLength ? next.substring(0, maxNumberLength) : next);
      // Забываем запрос после кадра: оболочка с вкладками тоже его читает, и стирать его посреди рассылки нельзя.
      unawaited(
        Future.microtask(() {
          if (!mounted) return;
          ref.read(dialedFromLinkProvider.notifier).set(true);
          ref.read(dialRequestProvider.notifier).clear();
        }),
      );
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _stopListening();
    super.dispose();
  }

  /// Номер поменял или набрал сам человек — он больше не «из ссылки».
  void _setNumber(String number) {
    setState(() => _number = number);
    ref.read(dialedFromLinkProvider.notifier).set(false);
  }

  void _press(String key) {
    if (_number.length >= maxNumberLength) return;
    _setNumber(_number + key);
  }

  void _backspace() {
    if (_number.isEmpty) return;
    unawaited(HapticFeedback.selectionClick());
    _setNumber(_number.substring(0, _number.length - 1));
  }

  void _clear() {
    if (_number.isEmpty) return;
    unawaited(HapticFeedback.mediumImpact());
    _setNumber('');
  }

  void _videoCall() {
    if (_number.isEmpty) return;
    ref.read(callProvider.notifier).dial(_number, video: true);
    _setNumber('');
  }

  void _call() {
    if (_number.isEmpty) {
      // Поле пустое — как в обычном телефоне, подставляем последний набранный номер.
      // Звонок начнётся со второго нажатия, чтобы человек видел, куда звонит.
      final last = ref.read(callProvider.notifier).lastDialed;
      if (last == null) return;
      unawaited(HapticFeedback.selectionClick());
      _setNumber(last);
      return;
    }
    ref.read(callProvider.notifier).dial(_number);
    // Как в обычном телефоне: после вызова поле пустое. Вернуть номер можно кнопкой вызова (повтор).
    _setNumber('');
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final style = SadoStyle.of(context);
    final p = style.palette;
    final ic = SadoIcons.of(context);
    // Русские буквы на клавишах — только когда приложение на русском.
    final russian = Localizations.localeOf(context).languageCode == 'ru';
    final empty = _number.isEmpty;
    // Поле пустое, а последний номер есть — первое нажатие «Позвонить» его подставит, и озвучка скажет это
    // заранее. Номер для повтора появляется со звонком (в том числе из истории) — поэтому следим, идёт ли звонок.
    ref.watch(callProvider.select((c) => c != null));
    final fillsLast = empty && ref.read(callProvider.notifier).lastDialed != null;
    // Кнопка «видеозвонок»: есть, только если АТС разрешила видео и нам, и набранному сотруднику.
    final canVideo = ref.watch(videoAllowedProvider(_number));
    // «Новый контакт» (только в стиле «Материал») предлагаем для номера, которого никто не знает. «Знаком» — как
    // в истории: есть имя в своих контактах, в справочнике АТС или в контактах телефона, а номера сравниваются
    // без пробелов и дефисов (`contactNamesProvider`).
    final known =
        !style.numberInSheet ||
        empty ||
        ref.watch(contactNamesProvider.select((names) => names.nameOf(_number, dialed: true) != null));

    // Размер клавиш зависит от места, которое досталось экрану, — поэтому LayoutBuilder.
    return LayoutBuilder(
      builder: (context, box) {
        final keys = DialerKeys.fit(style, box);
        final parts = DialerParts(
          number: _number,
          keys: keys,
          canVideo: canVideo,
          status: const LinkStatusLine(),
          numberText: DialerNumber(_number),
          grid: DialKeyGrid(
            keySize: keys.keySize,
            rowGap: keys.rowGap,
            cyrillic: style.numberInSheet && russian,
            // Долгое нажатие на «0» ставит «+» для международных номеров.
            longZeroIsPlus: true,
            onKey: _press,
          ),
          callButton: CallButton(
            key: const Key('dialer.call'),
            icon: ic.call,
            label: s.call,
            color: p.go,
            onColor: p.onGo,
            tapHint: fillsLast ? s.fillLastNumber : null,
            onTap: _call,
            size: keys.keySize.clamp(56.0, 72.0),
          ),
          onVideo: _videoCall,
          onBackspace: _backspace,
          onClear: _clear,
        );
        if (!style.numberInSheet) return DialerClassicLayout(parts: parts);
        return DialerSheetLayout(
          parts: parts,
          onSaveContact: known ? null : () => showContactForm(context, ref, number: _number),
        );
      },
    );
  }
}
