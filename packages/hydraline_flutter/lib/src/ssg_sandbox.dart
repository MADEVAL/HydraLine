/// Build-time extraction sandbox: provides stub ancestors so `Seo.*` widgets
/// don't fail when `dart:ui`-dependent ancestors are absent.
library;

import 'package:flutter/material.dart';
import 'package:hydraline/hydraline.dart' show SsgCollector;

import 'hydra_app.dart' show HydraScope;

/// Wraps the widget tree in stub [MediaQuery], [Directionality],
/// [Localizations] and [DefaultTextStyle] so build-time SSG extraction does
/// not fail on missing ancestors. Widgets that need a full `MaterialApp`
/// (themes, overlays, navigators) still need explicit stubs.
class SsgSandbox extends StatelessWidget {
  const SsgSandbox({required this.collector, required this.child, super.key});

  final SsgCollector collector;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return HydraScope(
      collector: collector,
      isSsgMode: true,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(1024, 768)),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Localizations(
            locale: const Locale('en'),
            delegates: const [
              DefaultMaterialLocalizations.delegate,
              DefaultWidgetsLocalizations.delegate,
            ],
            child: DefaultTextStyle(style: const TextStyle(), child: child),
          ),
        ),
      ),
    );
  }
}
