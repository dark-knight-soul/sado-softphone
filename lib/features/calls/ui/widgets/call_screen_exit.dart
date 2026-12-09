import 'package:material_ui/material_ui.dart';

/// Обёртка экрана звонка в переключателе экранов `RootView`: говорит экрану, что переключатель уже начал его
/// гасить ([leavingOf]).
///
/// Свой звонок гаснущий экран может увидеть снова (сразу за ушедшим входящим пришёл новый), но нажатия и
/// название для озвучки достаются только новому экрану, а гаснущий дорисовывает прежний звонок.
class CallScreenExit extends StatefulWidget {
  const CallScreenExit({super.key, required this.animation, required this.child});

  /// Анимация появления экрана от переключателя. Назад она идёт, когда экран уходит.
  final Animation<double> animation;
  final Widget child;

  /// Гасит ли переключатель экран, внутри которого [context]. Вне переключателя — нет.
  static bool leavingOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ExitScope>()?.leaving ?? false;

  @override
  State<CallScreenExit> createState() => _CallScreenExitState();
}

class _CallScreenExitState extends State<CallScreenExit> {
  @override
  void initState() {
    super.initState();
    widget.animation.addStatusListener(_changed);
  }

  @override
  void didUpdateWidget(CallScreenExit oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      oldWidget.animation.removeStatusListener(_changed);
      widget.animation.addStatusListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_changed);
    super.dispose();
  }

  // Следим только за направлением, а не за каждым кадром: экран перестраивается раз, когда начал уходить.
  void _changed(AnimationStatus _) => setState(() {});

  @override
  Widget build(BuildContext context) =>
      _ExitScope(leaving: !widget.animation.isForwardOrCompleted, child: widget.child);
}

class _ExitScope extends InheritedWidget {
  const _ExitScope({required this.leaving, required super.child});

  final bool leaving;

  @override
  bool updateShouldNotify(_ExitScope oldWidget) => leaving != oldWidget.leaving;
}
