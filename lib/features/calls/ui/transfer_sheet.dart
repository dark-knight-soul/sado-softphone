import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/l10n/strings.dart';
import '../../../core/theme/sado_icons.dart';
import '../../../core/theme/sado_style.dart';
import '../../../core/utils/formatting.dart';
import '../../../core/utils/phone_number.dart';
import '../../../core/widgets/dial_key.dart';
import '../../../core/widgets/dial_key_grid.dart';
import '../../../core/widgets/fading_icon_button.dart';
import '../../../core/widgets/sheet_title.dart';

/// Что выбрали в окне перевода: номер и как переводить — сразу или сначала поговорив ([consult]).
typedef TransferChoice = ({String number, bool consult});

/// Нижнее окно для перевода звонка: номер набирается клавишами приложения — такими же, как на экране набора.
class TransferSheet extends StatefulWidget {
  const TransferSheet({super.key, required this.title, required this.hint, required this.action, this.consultAction});

  final String title;
  final String hint;
  final String action;

  /// Подпись второй кнопки — «Сначала поговорить» (перевод с консультацией); null — кнопки нет.
  final String? consultAction;

  @override
  State<TransferSheet> createState() => _TransferSheetState();
}

class _TransferSheetState extends State<TransferSheet> {
  String _number = '';

  void _press(String key) {
    if (_number.length >= maxNumberLength) return;
    setState(() => _number += key);
  }

  void _backspace() {
    if (_number.isEmpty) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() => _number = _number.substring(0, _number.length - 1));
  }

  void _submit({bool consult = false}) =>
      Navigator.of(context).pop<TransferChoice>((number: _number, consult: consult));

  @override
  Widget build(BuildContext context) {
    final style = SadoStyle.of(context);
    final p = style.palette;
    final ic = SadoIcons.of(context);
    final screen = MediaQuery.sizeOf(context);
    // Клавиши подгоняем и под ширину окна, и под высоту экрана (окно не должно закрывать весь экран).
    final byWidth = (screen.width - 40) / (3 * DialKey.widthFor(style, 1) + 2 * style.keyGap);
    // Высоту считаем без строки состояния и нижней полосы: на маленьком телефоне с тремя кнопками внизу
    // окно иначе на долю пикселя не помещалось.
    final usable = screen.height - MediaQuery.paddingOf(context).vertical;
    final byHeight = (usable * 0.42) / (4 * DialKey.heightFor(style, 1) + 0.6);
    final keySize = math.min(byWidth, byHeight).clamp(40.0, 68.0);
    final empty = _number.isEmpty;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitle(widget.title),
            SizedBox(
              height: 56,
              child: Row(
                children: [
                  const SizedBox(width: 48),
                  Expanded(
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          // Набранный номер — в читаемом виде, как на экране набора; уходит он как есть.
                          empty ? widget.hint : formatNumber(_number),
                          key: const Key('transfer.number'),
                          maxLines: 1,
                          style: empty
                              ? TextStyle(fontSize: 15, color: p.muted)
                              : TextStyle(fontSize: 28, color: p.text, letterSpacing: 0.5),
                        ),
                      ),
                    ),
                  ),
                  FadingIconButton(
                    key: const Key('transfer.backspace'),
                    icon: ic.backspace,
                    iconSize: 26,
                    color: p.muted,
                    semanticLabel: S.of(context).backspace,
                    width: 48,
                    height: 48,
                    hidden: empty,
                    onTap: _backspace,
                    onLongPress: () => setState(() => _number = ''),
                    longPressHint: S.of(context).eraseAll,
                  ),
                ],
              ),
            ),
            // Долгое нажатие на «0» ставит «+», как на экране набора.
            DialKeyGrid(keyPrefix: 'transfer.key.', keySize: keySize, rowGap: 8, longZeroIsPlus: true, onKey: _press),
            const SizedBox(height: 6),
            _TransferActions(
              action: widget.action,
              consultAction: widget.consultAction,
              onTransfer: empty ? null : _submit,
              onConsult: empty ? null : () => _submit(consult: true),
            ),
          ],
        ),
      ),
    );
  }
}

/// Кнопки окна перевода: «Сначала поговорить» (с консультацией) и «Перевести» (сразу).
/// В одну строку, чтобы окно не стало выше; длинная подпись на узком экране уменьшается.
class _TransferActions extends StatelessWidget {
  const _TransferActions({
    required this.action,
    required this.consultAction,
    required this.onTransfer,
    required this.onConsult,
  });

  final String action;

  /// null — кнопки «Сначала поговорить» нет.
  final String? consultAction;

  /// null — номер ещё не набран, кнопки не нажимаются.
  final VoidCallback? onTransfer;
  final VoidCallback? onConsult;

  @override
  Widget build(BuildContext context) {
    final consult = consultAction;
    return Row(
      children: [
        if (consult != null) ...[
          Expanded(
            child: OutlinedButton(
              key: const Key('transfer.consult'),
              onPressed: onConsult,
              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
              child: FittedBox(fit: BoxFit.scaleDown, child: Text(consult, maxLines: 1)),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: FilledButton(
            key: const Key('transfer.submit'),
            onPressed: onTransfer,
            child: FittedBox(fit: BoxFit.scaleDown, child: Text(action, maxLines: 1)),
          ),
        ),
      ],
    );
  }
}
