import 'package:flutter/material.dart';

import '../models/menu_models.dart';
import '../theme/plategrid_theme.dart';

/// Standard Indian FSSAI-style dietary square+dot mark.
class PgVegIndicator extends StatelessWidget {
  const PgVegIndicator({
    super.key,
    required this.dietaryType,
    this.size = 16,
  });

  final DietaryType dietaryType;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pgTokens;
    final color = switch (dietaryType) {
      DietaryType.veg => tokens.neonCyan,
      DietaryType.nonVeg => tokens.dangerRed,
      DietaryType.egg => tokens.amberWarn,
    };

    return Semantics(
      label: dietaryType.label,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border.all(color: color, width: 1.5),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Container(
          width: size * 0.5,
          height: size * 0.5,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
      ),
    );
  }
}
