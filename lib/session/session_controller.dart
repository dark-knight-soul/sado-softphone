import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/diagnostics/diagnostics_log.dart';
import '../core/models/account.dart';
import '../core/storage/prefs_provider.dart';
import '../sip/models/link_status.dart';
import 'account_data.dart';
import 'account_phone.dart';
import 'engine_owner.dart';
import 'password_store.dart';
import 'push_registration.dart';

/// Кто вошёл в приложение (null — никто): вход, выход и сохранённая учётная запись.
///
/// Сам движок звонков и связь с АТС ведёт [EngineOwner], сведения о push на АТС — [PushRegistration].
/// Экранам из session/ открыты только этот файл, `linkProvider` (link_controller.dart) — состояние связи —
/// и `pushInfoProvider` (push_info_controller.dart); движок (`engineProvider`) им закрыт: его берут
/// провайдеры состояния в `features/*/state/` (список разрешённого — в test/architecture_test.dart).
class SessionController extends Notifier<Account?> {
  static const _kServer = 'account.server';
  static const _kNumber = 'account.number';

  /// Выход, который идёт прямо сейчас; null — никто не выходит.
  Future<void>? _signingOut;

  /// Вход, который идёт прямо сейчас, и с какими данными; null — никто не входит.
  ({String server, String number, String password, Future<LinkStatus> result})? _signingIn;

  /// Идёт выход из учётной записи: её данные уже стираются с телефона, но сама она ещё сохранена и объявлена
  /// (её стирание и [state] = null — последние шаги). Тот, кто пишет личные данные на телефон (история звонков,
  /// справочник), в это время писать не должен — иначе записанное достанется следующему, кто войдёт.
  bool get signingOut => _signingOut != null;

  @override
  Account? build() {
    final p = ref.watch(prefsProvider);
    final server = p.getString(_kServer);
    final number = p.getString(_kNumber);
    if (server == null || number == null) return null;
    return Account(server: server, number: number);
  }

  /// Вход: сначала проверяем номер и пароль на АТС, и только при успехе запоминаем учётную запись.
  ///
  /// Второй вход поверх идущего не начинаем: иначе каждый подготовил бы свой движок, и лишний остался бы
  /// зарегистрированным на АТС. С теми же данными (нажали дважды) просившему отдаём идущий вход, с другими —
  /// отказ: итог чужого входа ему не подходит.
  Future<LinkStatus> signIn({required String server, required String number, required String password}) {
    final running = _signingIn;
    if (running != null) {
      final same = running.server == server && running.number == number && running.password == password;
      return same ? running.result : Future.value(const LinkStatus(LinkState.failed, LinkError.other));
    }
    final result = _signIn(server: server, number: number, password: password).whenComplete(() => _signingIn = null);
    _signingIn = (server: server, number: number, password: password, result: result);
    return result;
  }

  Future<LinkStatus> _signIn({required String server, required String number, required String password}) async {
    final account = Account(server: server, number: number);
    // Движок для проверки создаёт его владелец; если подключиться не вышло, он же его и закрывает.
    final owner = ref.read(engineOwnerProvider);
    final result = await owner.prepare(account, password);
    if (!result.isOnline) return result;
    // Хранилище — по учётной записи: у демонстрации пароля нет, и на телефон ничего не пишется.
    final passwords = ref.read(passwordStoreForProvider)(account);
    try {
      await passwords.write(password);
      final p = ref.read(prefsProvider);
      await p.setString(_kServer, server);
      await p.setString(_kNumber, number);
    } catch (e, stack) {
      // Не удалось сохранить (например, сбой защищённого хранилища): не оставляем номер подключённым «втихую».
      diagnosticsLog.error('SessionController.signIn', e, stack: stack, text: 'не удалось сохранить учётную запись');
      owner.discardPrepared();
      // Пароль мог успеть записаться, а сервер или номер — нет. Тогда пароль остался бы на телефоне без учётной
      // записи: никто не вошёл, и выход, который его стирает, не случится. Стираем сами.
      try {
        await passwords.clear();
      } catch (e, stack) {
        // Не стёрся и он: вход всё равно не удался, ошибку получает экран входа (он покажет «не удалось»).
        diagnosticsLog.error('SessionController.signIn', e, stack: stack, text: 'не удалось стереть пароль');
        rethrow;
      }
      return const LinkStatus(LinkState.failed, LinkError.other);
    }
    // Движок уже на связи и ждёт у владельца: как только учётная запись объявлена, он становится текущим.
    state = account;
    return result;
  }

  /// Выход из учётной записи. Просить о нём могут двое сразу — кнопка «Выйти» и владелец движка,
  /// у которого пропал пароль, — и кнопку могут нажать дважды: второй выход поверх первого не начинаем,
  /// а отдаём просившему тот, что уже идёт.
  ///
  /// Порядок: сначала АТС просят забыть адрес для push, потом стираются личные данные, потом пароль и только потом
  /// сама учётная запись — с телефона и из памяти. Поэтому выход, сорвавшийся на полпути (например, телефон не дал
  /// стереть историю или пароль), оставляет человека вошедшим и в памяти, и на телефоне: он видит своё, связь
  /// с АТС возвращается такой, какой была, после перезапуска он в той же учётной записи, ошибка уходит тому, кто
  /// просил, а следующий вызов пробует заново. Чужих данных без учётной записи на телефоне так не остаётся. Если
  /// сорвалось последнее — стирание самой учётной записи, — пароль уже стёрт: вернуть связь без него нельзя, и выход
  /// доведёт до конца владелец движка (engine_owner.dart) — сразу или при следующем запуске.
  Future<void> signOut() => _signingOut ??= _signOut().whenComplete(() => _signingOut = null);

  Future<void> _signOut() async {
    final registration = ref.read(pushRegistrationProvider);
    await registration.forget();
    final p = ref.read(prefsProvider);
    try {
      // История звонков и справочник сотрудников — личные данные: с выходом они не должны оставаться на телефоне.
      // Каждая возможность стирает своё сама; этот слой о них не знает и лишь вызывает их по списку.
      for (final erase in ref.read(accountDataErasersProvider)) {
        await erase(p);
      }
      // Стираем пароль с самого телефона, какой бы ни была учётная запись.
      await ref.read(passwordStoreProvider).clear();
      // Учётную запись — последней: пока она на телефоне, человек считается вошедшим (см. выше).
      await p.remove(_kServer);
      await p.remove(_kNumber);
    } catch (_) {
      // Человек остаётся вошедшим — возвращаем связь, которую поменял [PushRegistration.forget]. Не ждём её:
      // ошибка выхода нужна просившему сейчас (в журнал её пишет он), а подключение без сети длится долго.
      unawaited(registration.restore());
      rethrow;
    }
    // Движок закрывает его владелец, когда узнаёт, что никто не вошёл (см. engine_provider.dart).
    state = null;
  }
}

final sessionProvider = NotifierProvider<SessionController, Account?>(SessionController.new);
