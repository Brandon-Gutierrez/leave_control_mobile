import 'package:flutter/material.dart';

import '../../../core/network/api_exceptions.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/app_logo.dart';
import '../../../core/widgets/app_primary_button.dart';
import '../../leave/presentation/home_page.dart';
import '../data/auth_service.dart';
import 'login_page.dart';

/// Pantalla de arranque: comprueba si ya hay una sesión válida (cookie
/// guardada en disco) y salta directo a [HomePage]; si no, muestra
/// [LoginPage]. Sin esto la app siempre pedía iniciar sesión de nuevo, sin
/// importar si la cookie seguía siendo válida.
class SessionGate extends StatefulWidget {
  final AuthService? authService;

  const SessionGate({super.key, this.authService});

  @override
  State<SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends State<SessionGate> {
  late final AuthService _authService = widget.authService ?? AuthService();
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _check();
  }

  // Usa /auth/me (no depende del sistema externo de salidas): si ese sistema
  // falla, la sesión sigue siendo válida y no se debe mandar al login.
  Future<void> _check() async {
    setState(() => _errorMessage = null);
    try {
      final hasSession = await _authService.hasActiveSession();
      if (!mounted) return;
      _goTo(hasSession ? const HomePage() : const LoginPage());
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _errorMessage = error is ApiRequestException
            ? error.message
            : 'Intenta nuevamente en unos minutos.';
      });
    }
  }

  void _goTo(Widget page) {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (context) => page),
    );
  }

  @override
  Widget build(BuildContext context) {
    final errorMessage = _errorMessage;
    return Scaffold(
      backgroundColor: AppColors.lightBg,
      body: SafeArea(
        child: Center(
          child: errorMessage == null
              ? _buildLoading()
              : _buildError(errorMessage),
        ),
      ),
    );
  }

  Widget _buildLoading() {
    return const Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppLogo(size: 160),
        SizedBox(height: 20),
        CircularProgressIndicator(color: AppColors.primaryRed),
      ],
    );
  }

  Widget _buildError(String message) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.wifi_off_rounded, size: 48, color: Colors.grey.shade400),
          const SizedBox(height: 12),
          Text(
            'No se pudo comprobar tu sesión',
            textAlign: TextAlign.center,
            style: AppText.body.copyWith(color: Colors.grey.shade700),
          ),
          const SizedBox(height: 4),
          Text(message, textAlign: TextAlign.center, style: AppText.caption),
          const SizedBox(height: 20),
          AppPrimaryButton(
            label: 'Reintentar',
            icon: Icons.refresh_rounded,
            onPressed: _check,
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => _goTo(const LoginPage()),
            child: const Text('Iniciar sesión'),
          ),
        ],
      ),
    );
  }
}
