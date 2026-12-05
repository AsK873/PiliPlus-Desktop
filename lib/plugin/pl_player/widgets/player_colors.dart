import 'package:material_ui/material_ui.dart';

/// Player bottom-bar colors: neutral graphite, no brand accent.
abstract final class PlayerColors {
  static const bottomBar = Color(0xF0202226);

  static const bottomGradient = <Color>[
    Color(0x00202226),
    bottomBar,
  ];

  static const icon = Color(0xFFF2F2F2);
  static const secondaryText = Color(0xFFAEB3BA);

  static const progressPlayed = Color(0xFFD9DDE3);
  static const progressBase = Color(0xFF555A61);
  static const progressBuffered = Color(0x80555A61);
  static const thumb = Color(0xFFE8EBEF);
  static const thumbGlow = Color(0x33D9DDE3);

  static const hover = Color(0x1FFFFFFF);
}
