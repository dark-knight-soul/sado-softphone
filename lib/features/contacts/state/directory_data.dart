import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../core/diagnostics/diagnostics_log.dart';
import '../../../core/models/account.dart';
import '../../../core/models/pbx_features.dart';

/// Сотрудник из справочника АТС.
@immutable
class DirectoryEntry {
  const DirectoryEntry({required this.number, required this.name, this.department = '', this.video = false});

  final String number;
  final String name;

  /// Отдел; пустая строка — без отдела.
  final String department;

  /// Этому сотруднику разрешены видеозвонки (так сообщила АТС).
  final bool video;

  Map<String, dynamic> toJson() => {'number': number, 'name': name, 'department': department, 'video': video};
}

/// Справочник сотрудников и возможности АТС — то, что она сообщила приложению.
@immutable
class DirectoryData {
  const DirectoryData({required this.entries, this.features = PbxFeatures.none, this.etag});

  /// В порядке сервера: по отделам, внутри — по имени. Своего номера здесь нет.
  final List<DirectoryEntry> entries;
  final PbxFeatures features;

  /// Метка версии ответа: с ней сервер отвечает «не изменилось», и список не качается заново.
  final String? etag;

  Map<String, dynamic> toJson() => {
    'entries': [for (final e in entries) e.toJson()],
    'features': {
      'conference': features.conferencePrefix,
      'conference_digits': features.conferenceDigits,
      'record': features.recordCode,
      'video': features.video ? 'vp8' : null,
    },
    'etag': etag,
  };
}

/// Больше записей и более длинные строки не берём: ответ сервера — чужие данные, и ошибка (или злой умысел)
/// на его стороне не должна раздуть память или сохранённые настройки.
const _maxEntries = 2000;
const _maxText = 80;

/// Служебный код АТС: звёздочка, решётка и цифры, недлинный. Другое — не код, и набирать его мы не станем.
String? _code(Object? raw) => raw is String && RegExp(r'^[0-9*#]{1,8}$').hasMatch(raw) ? raw : null;

String _text(Object? raw) {
  if (raw is! String) return '';
  final t = raw.trim();
  return t.length > _maxText ? t.substring(0, _maxText) : t;
}

/// Возможности АТС из блока `features` её ответа; чего в нём нет или что записано не так — того нет.
PbxFeatures featuresFrom(Object? raw) {
  if (raw is! Map) return PbxFeatures.none;
  final digits = raw['conference_digits'];
  return PbxFeatures(
    conferencePrefix: _code(raw['conference']),
    conferenceDigits: digits is int && digits >= 1 && digits <= 12 ? digits : 6,
    recordCode: _code(raw['record']),
    // АТС называет здесь видеокодек (например «vp8»); «да» без названия тоже принимаем.
    video: raw['video'] == true || _text(raw['video']).isNotEmpty,
  );
}

/// Разбирает ответ справочника (и сохранённую копию). null — это не справочник.
/// [self] — свой номер: себя в списке не показываем.
DirectoryData? parseDirectory(String body, {required String self, String? etag}) {
  final Object? json;
  try {
    json = jsonDecode(body);
  } catch (e, stack) {
    diagnosticsLog.error('parseDirectory', e, stack: stack, text: 'ответ справочника — не JSON');
    return null;
  }
  if (json is! Map) return null;
  final raw = json['entries'];
  if (raw is! List) return null;
  final entries = <DirectoryEntry>[];
  final seen = <String>{};
  for (final item in raw) {
    if (entries.length >= _maxEntries) break;
    if (item is! Map) continue;
    final number = _text(item['number']);
    final name = _text(item['name']);
    // Номер без имени бесполезен, как и имя без номера; повторы и самого себя пропускаем.
    if (number.isEmpty || name.isEmpty || number == self || !seen.add(number)) continue;
    entries.add(
      DirectoryEntry(number: number, name: name, department: _text(item['department']), video: item['video'] == true),
    );
  }
  final savedEtag = json['etag'];
  return DirectoryData(
    entries: entries,
    features: featuresFrom(json['features']),
    etag: etag ?? (savedEtag is String ? savedEtag : null),
  );
}

/// Адрес справочника для учётной записи: тот же сервер, что и для звонков, всегда по HTTPS.
/// null — сервера нет (учебная запись) или его имя не разобрать.
Uri? directoryUrl(Account account) {
  if (account.isDemo) return null;
  final host = Uri.tryParse(account.wsUrl)?.host ?? '';
  if (host.isEmpty) return null;
  return Uri(scheme: 'https', host: host, path: '/api/v1/directory');
}
