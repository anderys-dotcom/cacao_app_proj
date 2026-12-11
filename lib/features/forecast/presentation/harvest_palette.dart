import 'package:material_ui/material_ui.dart';

class HarvestPalette extends ThemeExtension<HarvestPalette> {
  const HarvestPalette({
    required this.cacao,
    required this.cacaoLight,
    required this.cream,
    required this.amber,
    required this.leaf,
    required this.muted,
  });
  final Color cacao, cacaoLight, cream, amber, leaf, muted;

  static const light = HarvestPalette(
    cacao: Color(0xFF392315),
    cacaoLight: Color(0xFF68442C),
    cream: Color(0xFFFFF8EC),
    amber: Color(0xFF94620A),
    leaf: Color(0xFF386747),
    muted: Color(0xFF756A61),
  );
  static const dark = HarvestPalette(
    cacao: Color(0xFF231710),
    cacaoLight: Color(0xFF5A3825),
    cream: Color(0xFF30251C),
    amber: Color(0xFFFFCD68),
    leaf: Color(0xFF9BD5A7),
    muted: Color(0xFFBDAFA4),
  );

  @override
  HarvestPalette copyWith({
    Color? cacao,
    Color? cacaoLight,
    Color? cream,
    Color? amber,
    Color? leaf,
    Color? muted,
  }) => HarvestPalette(
    cacao: cacao ?? this.cacao,
    cacaoLight: cacaoLight ?? this.cacaoLight,
    cream: cream ?? this.cream,
    amber: amber ?? this.amber,
    leaf: leaf ?? this.leaf,
    muted: muted ?? this.muted,
  );

  @override
  HarvestPalette lerp(ThemeExtension<HarvestPalette>? other, double t) {
    if (other is! HarvestPalette) return this;
    return HarvestPalette(
      cacao: Color.lerp(cacao, other.cacao, t)!,
      cacaoLight: Color.lerp(cacaoLight, other.cacaoLight, t)!,
      cream: Color.lerp(cream, other.cream, t)!,
      amber: Color.lerp(amber, other.amber, t)!,
      leaf: Color.lerp(leaf, other.leaf, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
    );
  }
}

extension HarvestTheme on BuildContext {
  HarvestPalette get harvestPalette =>
      Theme.of(this).extension<HarvestPalette>() ??
      (Theme.of(this).brightness == Brightness.dark
          ? HarvestPalette.dark
          : HarvestPalette.light);
}
