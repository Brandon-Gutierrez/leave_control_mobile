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
  Timer? _gpsRecheck;
  LocationException? _problem;
  bool _checking = false;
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
    _gpsRecheck?.cancel();
    if (_foreground) unawaited(_check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _gpsRecheck?.cancel();
    unawaited(_changes?.cancel());
    super.dispose();
  }

  Future<void> _check() async {
    if (_checking || !mounted || !_foreground) return;
    _gpsRecheck?.cancel();
    _checking = true;
    LocationException? problem;
    try {
      await _location.ensureAccess();
    } on LocationException catch (e) {
      problem = e;
    } catch (_) {
      problem = LocationException(
        'No se pudo comprobar el permiso de ubicación.',
      );
    } finally {
      _checking = false;
    }
    if (!mounted) return;
    // Algunos equipos no notifican la activación antes del primer permiso.
    if (problem?.gpsDisabled == true && _foreground) {
      _gpsRecheck = Timer(const Duration(seconds: 2), _check);
    }
    setState(() {
      _problem = problem;
      if (problem == null) _started = true;
    });
  }

  Future<void> _openSettings() async {
    try {
      if (_problem?.gpsDisabled == true) {
        await Geolocator.openLocationSettings();
      } else {
        await Geolocator.openAppSettings();
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _problem = LocationException(
          'Abre Ajustes del teléfono y activa la ubicación precisa para Salidas Temporales.',
          gpsDisabled: _problem?.gpsDisabled ?? false,
        );
      });
    }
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
                                style: Theme.of(context).textTheme.titleLarge,
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                problem.message,
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 24),
                              AppPrimaryButton(
                                label: problem.gpsDisabled
                                    ? 'Activar ubicación'
                                    : 'Abrir ajustes de la app',
                                onPressed: _openSettings,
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
