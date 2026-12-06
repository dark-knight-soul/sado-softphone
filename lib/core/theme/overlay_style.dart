import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Цвет значков в строке состояния телефона под цвет фона экрана.
SystemUiOverlayStyle overlayFor(Color background) => ThemeData.estimateBrightnessForColor(background) == Brightness.dark
    ? SystemUiOverlayStyle.light
    : SystemUiOverlayStyle.dark;
