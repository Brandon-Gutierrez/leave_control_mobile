import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../core/theme/app_theme.dart';
import '../features/auth/presentation/session_gate.dart';
import 'location_gate.dart';

/// Aplicación móvil de registro de salidas temporales.
class ControlLeavesApp extends StatelessWidget {
  const ControlLeavesApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Salidas Temporales',
      theme: buildAppTheme(),
      locale: const Locale('es'),
      supportedLocales: const [Locale('es')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => LocationGate(child: child!),
      home: const SessionGate(),
    );
  }
}
