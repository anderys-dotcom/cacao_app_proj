import 'package:material_ui/material_ui.dart';

abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double screenHorizontal = 18;
  static const small = 8.0;
  static const medium = 16.0;
  static const page = EdgeInsets.symmetric(horizontal: 18, vertical: medium);
  static const inset = EdgeInsets.all(medium);
  static const gap = SizedBox(height: medium);
  static const smallGap = SizedBox(height: small);
}
