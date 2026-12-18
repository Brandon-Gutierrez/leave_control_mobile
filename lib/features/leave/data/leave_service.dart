import 'package:dio/dio.dart';

import '../../../core/config/api_routes.dart';
import '../../../core/location/location_service.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exceptions.dart';
import '../../../core/network/api_responses.dart';
import '../../../core/notifications/leave_reminders.dart';
import '../models/leave_reason.dart';
import '../models/leave_status.dart';
import '../models/qr_scan_result.dart';

/// Estado de salida de la persona, escaneo de QR, motivos y confirmación de
/// la salida.
class LeaveService {
  final LocationService _locationService;
  final ApiClient _apiClient = ApiClient();

  LeaveService({LocationService? locationService})
    : _locationService = locationService ?? LocationService();

  Dio get _dio => _apiClient.dio;

  //Obtiene los datos y el estado de salida del usuario autenticado
  //(el item se identifica por la sesión, no hace falta enviarlo)
  Future<LeaveStatus?> fetchLeaveStatus() async {
    final revision = LeaveReminders.beginStatusCheck();
    final Response response;
    try {
      response = await _dio.get(
        ApiRoutes.leaveStatus,
        options: ApiResponses.acceptAnyStatus,
      );
    } catch (e) {
      return null;
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      await LeaveReminders.syncStatus(
        revision: revision,
        isOutside: false,
        leftAt: null,
        serverNow: _apiClient.serverNow(),
      );
    }
    ApiResponses.throwIfUnauthorized(response);
    if (response.statusCode != 200) return null;

    final Map<String, dynamic> responseData = response.data;

    final status = LeaveStatus.fromJson(responseData);
    await LeaveReminders.syncStatus(
      revision: revision,
      isOutside: status.isLeave,
      leftAt: DateTime.tryParse(status.dateLeave ?? ''),
      serverNow: _apiClient.serverNow(),
    );
    return status;
  }

  //Salidas y minutos fuera entre dos fechas (ambas incluidas); null si falla.
  Future<LeaveStat?> fetchRangeStats(DateTime from, DateTime to) async {
    String ymd(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    final Response response;
    try {
      response = await _dio.get(
        ApiRoutes.leaveStats,
        queryParameters: {'from': ymd(from), 'to': ymd(to)},
        options: ApiResponses.acceptAnyStatus,
      );
    } catch (e) {
      return null;
    }
    ApiResponses.throwIfUnauthorized(response);
    if (response.statusCode != 200) return null;

    final range = response.data['data']?['range'];
    if (range is! Map) return null;
    return LeaveStat(
      (range['exits'] as num?)?.toInt(),
      (range['minutes'] as num?)?.toInt(),
      UnreturnedLeave.listFromJson(range['unreturned_leaves']),
    );
  }

  //Detalle de las salidas entre dos fechas (predio, motivo, horas y duración);
  //null si falla.
  Future<List<LeaveDetail>?> fetchLeaveDetails(
    DateTime from,
    DateTime to,
  ) async {
    String ymd(DateTime d) =>
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    final Response response;
    try {
      response = await _dio.get(
        ApiRoutes.myLeaves,
        queryParameters: {'from': ymd(from), 'to': ymd(to)},
        options: ApiResponses.acceptAnyStatus,
      );
    } catch (e) {
      return null;
    }
    ApiResponses.throwIfUnauthorized(response);
    if (response.statusCode != 200) return null;

    final data = response.data;
    if (data is! Map) return null;
    return LeaveDetail.listFromJson(data['data']);
  }

  //Envia el QR escaneado y devuelve la accion a realizar (mostrar motivos o retorno)
  //Lanza ApiRequestException con un mensaje claro si el servidor rechaza la
  //solicitud (QR vencido, sin cupo, etc.) o si falla la red.
  Future<QrScanResult> scanQr(String qrData) async {
    // Lanza LocationException si no hay una ubicación confiable.
    final location = await _locationService.capture();
    final Response response;
    try {
      response = await _dio.post(
        ApiRoutes.qrScan,
        data: {
          'qrData': qrData,
          ...location.toJson(clockOffset: _apiClient.clockOffset),
        },
        options: ApiResponses.acceptAnyStatus,
      );
    } on DioException catch (e) {
      throw ApiResponses.networkError(e);
    }
    ApiResponses.throwIfUnauthorized(response);
    if (response.data is! Map<String, dynamic>) {
      throw ApiRequestException(
        'El servidor respondió de forma inesperada. Intenta nuevamente.',
      );
    }
    final data = response.data as Map<String, dynamic>;
    if (response.statusCode != 200 || data['status'] == 1) {
      throw ApiResponses.responseError(
        response,
        'No se pudo procesar el código QR.',
      );
    }
    final result = QrScanResult.fromJson(data);
    if (result.action == 'showHome') await LeaveReminders.clear();
    return result;
  }

  //Obtiene las razones de salida de un predio especifico
  Future<List<LeaveReasonOption>?> getReasons(String namePremise) async {
    final Response response;
    try {
      response = await _dio.get(
        ApiRoutes.premiseReasons(namePremise),
        options: ApiResponses.acceptAnyStatus,
      );
    } catch (e) {
      return null;
    }
    ApiResponses.throwIfUnauthorized(response);
    if (response.statusCode != 200) return null;
    final data = response.data;
    return data is Map<String, dynamic>
        ? LeaveReasonOption.listFromJson(data)
        : <LeaveReasonOption>[];
  }

  //Realiza la solicitud de salida del usuario. [leaveTicket] es el
  //comprobante que devuelve scanQr() al escanear (no el texto del QR).
  //Lanza ApiRequestException con el motivo exacto si falla (comprobante
  //vencido, límite de salidas alcanzado, error de red, etc.).
  Future<void> confirmLeave(
    String namePremise,
    String nameReason,
    String leaveTicket,
  ) async {
    final location = await _locationService.capture();
    final Response response;
    try {
      response = await _dio.post(
        ApiRoutes.leaves,
        data: {
          'leaveTicket': leaveTicket,
          'namePremise': namePremise,
          'nameReason': nameReason,
          ...location.toJson(clockOffset: _apiClient.clockOffset),
        },
        options: ApiResponses.acceptAnyStatus,
      );
    } on DioException catch (e) {
      throw ApiResponses.networkError(e);
    }
    ApiResponses.throwIfUnauthorized(response);
    if (response.statusCode != 200) {
      throw ApiResponses.responseError(
        response,
        'No se pudo registrar la salida. Intenta nuevamente.',
      );
    }
    await LeaveReminders.confirmed();
  }
}
