import 'dart:ui';

import 'package:flutter/material.dart';

/// Network image shown with [BoxFit.contain] so the **full photo** is visible.
/// The unused area is filled with a **blurred** [BoxFit.cover] copy of the same
/// image (e.g. letterboxing for landscape photos in a short or square slot).
class NetworkImageBlurredFrame extends StatelessWidget {
  const NetworkImageBlurredFrame({
    super.key,
    required this.imageUrl,
    required this.height,
    this.width,
    this.borderRadius = BorderRadius.zero,
    this.blurSigma = 22,
    this.backgroundScale = 1.12,
    this.colorScheme,
  });

  final String imageUrl;
  final double height;
  final double? width;
  final BorderRadius borderRadius;
  final double blurSigma;
  final double backgroundScale;
  final ColorScheme? colorScheme;

  @override
  Widget build(BuildContext context) {
    final cs = colorScheme ?? Theme.of(context).colorScheme;
    final trimmed = imageUrl.trim();
    if (trimmed.isEmpty) {
      return _placeholder(cs, height);
    }

    return ClipRRect(
      borderRadius: borderRadius,
      child: SizedBox(
        width: width,
        height: height,
        child: Image.network(
          trimmed,
          fit: BoxFit.contain,
          alignment: Alignment.center,
          loadingBuilder: (context, child, progress) {
            if (progress != null) {
              return ColoredBox(
                color: cs.surfaceContainerHighest,
                child: Center(
                  child: SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: cs.primary,
                    ),
                  ),
                ),
              );
            }
            return _BlurredBackdropStack(
              imageUrl: trimmed,
              foreground: child,
              blurSigma: blurSigma,
              backgroundScale: backgroundScale,
              colorScheme: cs,
            );
          },
          errorBuilder: (context, error, stackTrace) => _placeholder(cs, height),
        ),
      ),
    );
  }

  Widget _placeholder(ColorScheme cs, double h) {
    return ClipRRect(
      borderRadius: borderRadius,
      child: SizedBox(
        width: width,
        height: h,
        child: ColoredBox(
          color: cs.surfaceContainerHighest,
          child: Center(
            child: Icon(
              Icons.image_not_supported_outlined,
              color: cs.outline,
              size: 32,
            ),
          ),
        ),
      ),
    );
  }
}

class _BlurredBackdropStack extends StatelessWidget {
  const _BlurredBackdropStack({
    required this.imageUrl,
    required this.foreground,
    required this.blurSigma,
    required this.backgroundScale,
    required this.colorScheme,
  });

  final String imageUrl;
  final Widget foreground;
  final double blurSigma;
  final double backgroundScale;
  final ColorScheme colorScheme;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned.fill(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(
              sigmaX: blurSigma,
              sigmaY: blurSigma,
              tileMode: TileMode.decal,
            ),
            child: Transform.scale(
              scale: backgroundScale,
              alignment: Alignment.center,
              child: Image.network(
                imageUrl,
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
                gaplessPlayback: true,
                errorBuilder: (context, error, stackTrace) =>
                    ColoredBox(color: colorScheme.surfaceContainerHighest),
              ),
            ),
          ),
        ),
        Center(child: foreground),
      ],
    );
  }
}
