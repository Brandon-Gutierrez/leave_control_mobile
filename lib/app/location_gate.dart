import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../core/location/location_service.dart';
import '../core/theme/app_colors.dart';
import '../core/widgets/app_primary_button.dart';

/// Mantiene la navegación al volver de Ajustes y exige acceso preciso antes
/// de mostrar la aplicación por primera vez.
class LocationGate extends StatefulWidget {
  const LocationGate({super.key, required this.child});

  final Widget child;

  @override
  State<LocationGate> createState() => _LocationGateState();
}

class _LocationGateState extends State<LocationGate>
    with WidgetsBindingObserver {
  final _location = LocationService();
  StreamSubscription<ServiceStatus>? _changes;
  Timer? _recheck;
  LocationException? _problem;
  bool _checking = false;
  bool _checkAgain = false;
  bool _requestAgain = false;
  bool _started = false;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _changes = Geolocator.getServiceStatusStream().listen(
      (_) => _check(),
      onError: (_) => _check(),
    );
    unawaited(_check());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _recheck?.cancel();
    if (_foreground) unawaited(_check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _recheck?.cancel();
    unawaited(_changes?.cancel());
    super.dispose();
  }

  Future<void> _check({bool requestPermission = false}) async {
    if (!mounted || !_foreground) return;
    if (_checking) {
      _checkAgain = true;
      _requestAgain = _requestAgain || requestPermission;
      return;
    }
    _recheck?.cancel();
    _checking = true;
    LocationException? problem;
    do {
      _checkAgain = false;
      problem = null;
      final shouldRequest = requestPermission || _requestAgain;
      requestPermission = false;
      _requestAgain = false;
      try {
        if (shouldRequest) {
          await _location.requestLocationPermission();
        }
        await _location.ensureAccess();
      } on LocationException catch (e) {
        problem = e;
      } catch (_) {
        problem = LocationException(
          'No se pudo comprobar la ubicación. Intenta de nuevo.',
        );
      }
    } while (_checkAgain && mounted && _foreground);
    _checking = false;
    if (!mounted || !_foreground) return;
    // Algunos equipos no notifican todos los cambios de ubicación.
    if (problem != null && problem.issue != LocationIssue.unavailable) {
      _recheck = Timer(const Duration(seconds: 2), _check);
    }
    setState(() {
      _problem = problem;
      if (problem == null) _started = true;
    });
  }

  Future<void> _openSettings() async {
    try {
      final opened = _problem?.gpsDisabled == true
          ? await Geolocator.openLocationSettings()
          : await Geolocator.openAppSettings();
      if (!opened) _settingsUnavailable();
    } catch (_) {
      _settingsUnavailable();
    }
  }

  void _settingsUnavailable() {
    if (!mounted) return;
    setState(() {
      _problem = LocationException(
        'No se pudieron abrir los ajustes. Abre Ajustes del teléfono y revisa la ubicación de Salidas Temporales.',
        issue: _problem?.issue ?? LocationIssue.unavailable,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_started)
          Visibility(
            visible: problem == null,
            maintainState: true,
            child: widget.child,
          ),
        if (!_started || problem != null)
          Material(
            color: AppColors.lightBg,
            child: SafeArea(
              child: Center(
                child: problem == null
                    ? const CircularProgressIndicator()
                    : SingleChildScrollView(
                        padding: const EdgeInsets.all(28),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 360),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.location_on_outlined,
                                color: AppColors.primaryRed,
                                size: 56,
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Se requiere tu ubicación',
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(
                                      color: AppColors.darkText,
                                      fontWeight: FontWeight.w700,
                                    ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                problem.message,
                                style: const TextStyle(
                                  color: AppColors.info,
                                  fontSize: 16,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 24),
                              AppPrimaryButton(
                                label: problem.gpsDisabled
                                    ? 'Activar ubicación'
                                    : 'Abrir ajustes de la app',
                                onPressed: _openSettings,
                              ),
                              if (problem.issue ==
                                  LocationIssue.permissionDenied)
                                TextButton(
                                  onPressed: () =>
                                      _check(requestPermission: true),
                                  child: const Text(
                                    'Solicitar permiso de ubicación',
                                  ),
                                ),
                              TextButton(
                                onPressed: _check,
                                child: const Text('Volver a comprobar'),
                              ),
                            ],
                          ),
                        ),
                      ),
              ),
            ),
          ),
      ],
    );
  }
}
