import 'package:flutter/material.dart';
import '../theme/theme.dart';

enum ZwananeLogoStyle {
  navy,
  white,
  mint,
  appIcon,
  square,
}

class ZwananeLogo extends StatelessWidget {
  final double size;
  final ZwananeLogoStyle style;
  final bool withGlow;
  final double glowRadius;

  const ZwananeLogo({
    super.key,
    this.size = 32,
    this.style = ZwananeLogoStyle.navy,
    this.withGlow = false,
    this.glowRadius = 16,
  });

  String get _assetPath {
    switch (style) {
      case ZwananeLogoStyle.navy:
        return 'assets/icons/zwanane_logo_navy.png';
      case ZwananeLogoStyle.white:
        return 'assets/icons/zwanane_logo_white.png';
      case ZwananeLogoStyle.mint:
        return 'assets/icons/zwanane_logo_mint.png';
      case ZwananeLogoStyle.appIcon:
        return 'assets/icons/zwanane_app_icon.png';
      case ZwananeLogoStyle.square:
        return 'assets/icons/zwanane_logo_square.png';
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget imageWidget = Image.asset(
      _assetPath,
      width: size,
      height: size,
      fit: BoxFit.contain,
    );

    if (withGlow) {
      return Container(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: AppColors.mint.withValues(alpha: 0.28),
              blurRadius: glowRadius,
              spreadRadius: 2,
            ),
          ],
        ),
        child: imageWidget,
      );
    }

    return imageWidget;
  }
}
