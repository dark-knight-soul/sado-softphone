import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Подписки провайдера на то, что живёт вне Riverpod. Отписка — сама, когда провайдер закрывается
/// или пересобирается: забыть её нельзя.
extension RefListen on Ref {
  /// Вызывает [listener] при каждом изменении [source] (например, поля движка звонков) — пока жив провайдер.
  void listenTo(Listenable source, VoidCallback listener) {
    source.addListener(listener);
    onDispose(() => source.removeListener(listener));
  }

  /// Сообщает [onChange], что окно приложения показали, свернули или закрыли, — пока жив провайдер.
  void listenAppLifecycle(ValueChanged<AppLifecycleState> onChange) {
    final observer = _LifecycleObserver(onChange);
    WidgetsBinding.instance.addObserver(observer);
    onDispose(() => WidgetsBinding.instance.removeObserver(observer));
  }

  /// Сообщает [onChange], что в телефоне сменили язык, — пока жив провайдер. Нужно тем, кто пишет надписи
  /// без экрана (`currentStrings`): экраны перестраиваются на новый язык сами, а уведомление — нет.
  void listenLocales(VoidCallback onChange) {
    final observer = _LocalesObserver(onChange);
    WidgetsBinding.instance.addObserver(observer);
    onDispose(() => WidgetsBinding.instance.removeObserver(observer));
  }
}

class _LifecycleObserver with WidgetsBindingObserver {
  _LifecycleObserver(this._onChange);

  final ValueChanged<AppLifecycleState> _onChange;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _onChange(state);
}

class _LocalesObserver with WidgetsBindingObserver {
  _LocalesObserver(this._onChange);

  final VoidCallback _onChange;

  @override
  void didChangeLocales(List<Locale>? locales) => _onChange();
}
