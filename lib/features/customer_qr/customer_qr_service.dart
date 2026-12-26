import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../../core/models/models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/utils/utils.dart';

/// Error raised during customer QR payload parsing, verification, or closure.
class CustomerQrException implements Exception {
  const CustomerQrException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

/// Structured result extracted from a scanned customer cart QR code or raw ID.
class ParsedCartQr {
  const ParsedCartQr({
    required this.sessionId,
    this.tableId,
    this.tableCode,
    this.token,
    this.type,
    this.isStructured = false,
  });

  final String sessionId;
  final String? tableId;
  final String? tableCode;
  final String? token;
  final String? type;
  final bool isStructured;
}

/// Output returned after waiter verification succeeds and KOT #1 is fired.
class VerificationResult {
  const VerificationResult({
    required this.session,
    required this.kot,
    this.table,
  });

  final TableSession session;
  final KotOrder kot;
  final TableModel? table;
}

/// Output returned after closing or rejecting a customer QR session.
class CloseSessionResult {
  const CloseSessionResult({required this.session, this.table});

  final TableSession session;
  final TableModel? table;
}

/// Maximum accepted raw QR payload length (defends against scanner/paste DoS).
const int kMaxCartQrPayloadLength = 4096;

/// Accepted QR payload `type` tags emitted by the guest web app.
const Set<String> kAcceptedCartQrTypes = <String>{
  'PLATEGRID_CART',
  'PLATEGRID_SESSION',
};

final RegExp _rawSessionIdPattern = RegExp(r'^[A-Za-z0-9][A-Za-z0-9_-]{2,63}$');
final RegExp _safeFieldPattern = RegExp(r'^[^\x00-\x1F\x7F]{1,128}$');

/// Validates that [baseUrl] targets an HTTPS cloud endpoint (or loopback HTTP in dev).
bool isAllowedCloudBaseUrl(String baseUrl) =>
    PgValidators.isValidCloudBaseUrl(baseUrl);

/// Parses a scanned QR string into a [ParsedCartQr].
///
/// Accepts:
/// - `{"type":"PLATEGRID_CART","sessionId":"...","tableId":"...","token":"..."}`
/// - `{"type":"PLATEGRID_SESSION","sessionId":"...","tableId":"...","token":"..."}`
/// - Raw session ID strings such as `SES-A1B2C3D4`
///
/// Returns `null` for empty, oversized (`> 4096` chars), unrelated QR types
/// (e.g., `PLATEGRID_LAN`), malformed JSON, or invalid tokens.
ParsedCartQr? parseCartQrPayload(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty || trimmed.length > kMaxCartQrPayloadLength) return null;

  if (trimmed.startsWith('{')) {
    final map = CsvJsonUtils.tryDecodeMap(trimmed);
    if (map == null) return null;

    final type = map['type']?.toString().trim();
    if (type != null &&
        type.isNotEmpty &&
        !kAcceptedCartQrTypes.contains(type)) {
      return null;
    }

    final sessionId = (map['sessionId'] ?? '').toString().trim();
    if (sessionId.isEmpty || !_rawSessionIdPattern.hasMatch(sessionId)) {
      return null;
    }

    String? optionalField(String key) {
      final v = map[key]?.toString().trim();
      if (v == null || v.isEmpty) return null;
      if (!_safeFieldPattern.hasMatch(v)) return null;
      return v;
    }

    return ParsedCartQr(
      sessionId: sessionId,
      tableId: optionalField('tableId'),
      tableCode: optionalField('tableCode'),
      token: optionalField('token'),
      type: type?.isNotEmpty == true ? type : null,
      isStructured: true,
    );
  }

  if (_rawSessionIdPattern.hasMatch(trimmed)) {
    return ParsedCartQr(sessionId: trimmed, isStructured: false);
  }

  return null;
}

/// Returns `true` if [actor] is authenticated, active, and allowed to verify customer QR carts.
bool canVerifyCustomerSession(UserAccount? actor) {
  if (actor == null || !actor.isActive) return false;
  return actor.role == UserRole.admin ||
      actor.permissions.canVerifyCustomerSession;
}

/// Returns `true` if [actor] is authenticated, active, and allowed to close/cancel a session.
bool canCloseCustomerSession(UserAccount? actor, {bool isDraft = false}) {
  if (actor == null || !actor.isActive) return false;
  if (actor.role == UserRole.admin) return true;
  if (isDraft) {
    return actor.permissions.canVerifyCustomerSession ||
        actor.permissions.canCloseSession;
  }
  return actor.permissions.canCloseSession;
}

/// Verifies a customer draft session and fires KOT #1.
///
/// - In Standalone mode: atomically updates SQLite collections via [repository].
/// - In Cloud Mode: sends `POST /api/v1/sessions/<sessionId>/waiter-verify`
///   to the Cloud API and applies the returned snapshot to [repository].
Future<VerificationResult> verifySessionAndCreateKot({
  required AppDataRepository repository,
  required String sessionId,
  required List<OrderLineItem> items,
  PlateGridState? currentState,
  String? customerNote,
  String? suppliedToken,
  String? expectedTableId,
  UserAccount? actor,
  CloudSyncStatus? cloudStatus,
  http.Client? httpClient,
  String? cloudBaseUrl,
  String? authToken,
}) {
  return CustomerQrService.verifySessionAndCreateKot(
    repository: repository,
    sessionId: sessionId,
    items: items,
    currentState: currentState,
    customerNote: customerNote,
    suppliedToken: suppliedToken,
    expectedTableId: expectedTableId,
    actor: actor,
    cloudStatus: cloudStatus,
    httpClient: httpClient,
    cloudBaseUrl: cloudBaseUrl,
    authToken: authToken,
  );
}

/// Closes or rejects a customer session, revoking its token and freeing the table.
Future<CloseSessionResult> closeCustomerSession({
  required AppDataRepository repository,
  required String sessionId,
  PlateGridState? currentState,
  String reason = 'Session closed by staff',
  UserAccount? actor,
  CloudSyncStatus? cloudStatus,
  http.Client? httpClient,
  String? cloudBaseUrl,
  String? authToken,
}) {
  return CustomerQrService.closeCustomerSession(
    repository: repository,
    sessionId: sessionId,
    currentState: currentState,
    reason: reason,
    actor: actor,
    cloudStatus: cloudStatus,
    httpClient: httpClient,
    cloudBaseUrl: cloudBaseUrl,
    authToken: authToken,
  );
}

/// Service encapsulating waiter QR verification and session lifecycle helpers.
abstract final class CustomerQrService {
  static const Uuid _uuid = Uuid();

  /// Convenience wrapper delegating to top-level [parseCartQrPayload].
  static ParsedCartQr? parse(String raw) => parseCartQrPayload(raw);

  /// Executes waiter verification either locally (Standalone) or over HTTPS
  /// (`POST /api/v1/sessions/<sessionId>/waiter-verify` when paired).
  static Future<VerificationResult> verifySessionAndCreateKot({
    required AppDataRepository repository,
    required String sessionId,
    required List<OrderLineItem> items,
    PlateGridState? currentState,
    String? customerNote,
    String? suppliedToken,
    String? expectedTableId,
    UserAccount? actor,
    CloudSyncStatus? cloudStatus,
    http.Client? httpClient,
    String? cloudBaseUrl,
    String? authToken,
  }) async {
    final effectiveActor = actor ?? currentState?.currentUser;
    if (!canVerifyCustomerSession(effectiveActor)) {
      throw const CustomerQrException(
        'Your role does not have permission to verify customer QR sessions.',
        statusCode: 403,
      );
    }

    final cleanSessionId = sessionId.trim();
    if (cleanSessionId.isEmpty || !_rawSessionIdPattern.hasMatch(cleanSessionId)) {
      throw const CustomerQrException(
        'A valid Session ID is required.',
        statusCode: 400,
      );
    }

    final cleanItems = items
        .where(
          (i) =>
              !i.isVoided &&
              i.qty > 0 &&
              i.unitPrice.isFinite &&
              i.unitPrice >= 0,
        )
        .toList();
    if (cleanItems.isEmpty) {
      throw const CustomerQrException(
        'Cannot verify an empty order. Add at least one dish.',
        statusCode: 400,
      );
    }

    final waiterId = effectiveActor!.id;
    final waiterName = effectiveActor.displayName;
    final resolvedNote = customerNote?.trim();

    final effectiveCloud = cloudStatus ?? currentState?.cloudStatus;
    final hasExplicitBase =
        cloudBaseUrl != null && cloudBaseUrl.trim().isNotEmpty;
    final useCloud = hasExplicitBase || (effectiveCloud?.isPaired == true);

    if (useCloud) {
      if (!hasExplicitBase && effectiveCloud?.isOnline != true) {
        throw const CustomerQrException(
          'Offline Counter Mode: connect to cloud before verifying customer QR carts.',
          statusCode: 503,
        );
      }
      final base = hasExplicitBase
          ? cloudBaseUrl.trim().replaceFirst(RegExp(r'/+$'), '')
          : (effectiveCloud?.cloudApiBaseUrl.trim().replaceFirst(
                  RegExp(r'/+$'),
                  '',
                ) ??
                '');
      if (base.isEmpty) {
        throw const CustomerQrException(
          'Cloud API URL is unavailable.',
          statusCode: 503,
        );
      }
      if (!isAllowedCloudBaseUrl(base)) {
        throw const CustomerQrException(
          'Blocked Cloud URL: only HTTPS (or loopback HTTP in dev) endpoints are allowed.',
          statusCode: 400,
        );
      }

      final effectiveToken =
          (authToken != null && authToken.trim().isNotEmpty)
              ? authToken.trim()
              : (currentState?.authToken?.trim() ?? '');
      final headers = <String, String>{
        'Content-Type': 'application/json',
        if (effectiveToken.isNotEmpty)
          'Authorization': 'Bearer $effectiveToken',
      };

      final encodedId = Uri.encodeComponent(cleanSessionId);
      final client = httpClient ?? http.Client();
      final ownsClient = httpClient == null;
      try {
        final response = await client
            .post(
              Uri.parse('$base/api/v1/sessions/$encodedId/waiter-verify'),
              headers: headers,
              body: jsonEncode({
                'waiterId': waiterId,
                'waiterName': waiterName,
                'items': cleanItems.map((i) => i.toJson()).toList(),
                'customerNote': ?resolvedNote,
                if (suppliedToken != null && suppliedToken.trim().isNotEmpty)
                  'token': suppliedToken.trim(),
                if (expectedTableId != null &&
                    expectedTableId.trim().isNotEmpty)
                  'expectedTableId': expectedTableId.trim(),
              }),
            )
            .timeout(const Duration(seconds: 10));

        final body = CsvJsonUtils.tryDecodeMap(response.body);
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw CustomerQrException(
            _friendlyHostError(
              response: response,
              body: body,
              fallback:
                  'Host verification failed (HTTP ${response.statusCode}).',
            ),
            statusCode: response.statusCode,
          );
        }

        final sessionRaw = body?['session'];
        final kotRaw = body?['kot'];
        if (sessionRaw is! Map || kotRaw is! Map) {
          throw const CustomerQrException(
            'Host returned an unexpected verification payload.',
          );
        }

        final session = TableSession.fromJson(
          Map<String, dynamic>.from(sessionRaw),
        );
        final kot = KotOrder.fromJson(Map<String, dynamic>.from(kotRaw));
        final tableRaw = body?['table'];
        final table = tableRaw is Map
            ? TableModel.fromJson(Map<String, dynamic>.from(tableRaw))
            : null;

        final now = DateTime.now().toUtc();
        await repository.applyRemoteWsEvent(
          WsEvent(
            type: WsEventType.sessionVerified,
            payload: session.toJson(),
            timestamp: now,
            originDeviceId: 'cloud',
          ),
        );
        await repository.applyRemoteWsEvent(
          WsEvent(
            type: WsEventType.kotCreated,
            payload: kot.toJson(),
            timestamp: now,
            originDeviceId: 'cloud',
          ),
        );
        if (table != null) {
          await repository.applyRemoteWsEvent(
            WsEvent(
              type: WsEventType.tableUpdated,
              payload: table.toJson(),
              timestamp: now,
              originDeviceId: 'cloud',
            ),
          );
        }

        return VerificationResult(session: session, kot: kot, table: table);
      } finally {
        if (ownsClient) client.close();
      }
    }

    // Host / Offline atomic verification flow
    late final VerificationResult result;
    await repository.database.runExclusive(() async {
      final session = repository.database.sessions
              .where((s) => s.sessionId == cleanSessionId)
              .firstOrNull ??
          currentState?.sessions
              .where((s) => s.sessionId == cleanSessionId)
              .firstOrNull;
      if (session == null) {
        throw CustomerQrException(
          'Session "$cleanSessionId" was not found.',
          statusCode: 404,
        );
      }
      if (session.status == SessionStatus.closed) {
        throw const CustomerQrException(
          'This session is already closed.',
          statusCode: 409,
        );
      }
      if (session.status != SessionStatus.draftQr) {
        throw CustomerQrException(
          'Session "${session.sessionId}" is already verified and active.',
          statusCode: 409,
        );
      }

      final expTable = expectedTableId?.trim().toLowerCase();
      if (expTable != null &&
          expTable.isNotEmpty &&
          session.tableId.toLowerCase() != expTable &&
          session.tableCode.toLowerCase() != expTable) {
        throw CustomerQrException(
          'QR session belongs to table ${session.tableCode}, not "$expectedTableId".',
          statusCode: 409,
        );
      }

      final tokenCheck = suppliedToken?.trim();
      if (tokenCheck != null && tokenCheck.isNotEmpty) {
        if (session.token.isEmpty ||
            session.token.startsWith('REVOKED_') ||
            !SecurityUtils.constantTimeEquals(session.token, tokenCheck)) {
          throw const CustomerQrException(
            'QR session token does not match the active record.',
            statusCode: 403,
          );
        }
      }

      final now = DateTime.now().toUtc();
      final finalNote = resolvedNote ?? session.customerNote;

      final kot = await repository.createKot(
        KotOrder(
          id: 'kot-${_uuid.v4().substring(0, 8)}',
          kotNumber: '',
          sessionId: session.sessionId,
          tableId: session.tableId,
          tableCode: session.tableCode,
          source: KotSource.table,
          status: KotStatus.newOrder,
          items: cleanItems,
          createdByUserId: waiterId,
          createdByName: waiterName,
          createdAt: now,
          updatedAt: now,
          notes: finalNote,
        ),
      );

      final rotatedToken = SecurityUtils.generateToken(byteLength: 32);
      final updatedSession = session.copyWith(
        status: SessionStatus.waiterVerified,
        token: rotatedToken,
        previousToken: session.token,
        draftItems: cleanItems,
        kotIds: [...session.kotIds, kot.id],
        verifiedByWaiterId: waiterId,
        verifiedByWaiterName: waiterName,
        verifiedAt: now,
        customerNote: finalNote,
      );
      await repository.upsertSession(
        updatedSession,
        wsEventType: WsEventType.sessionVerified,
      );

      TableModel? updatedTable;
      final table = repository.database.tables
              .where((t) => t.id == session.tableId)
              .firstOrNull ??
          currentState?.tables
              .where((t) => t.id == session.tableId)
              .firstOrNull;
      if (table != null) {
        updatedTable = table.copyWith(
          status: TableStatus.activeSession,
          currentSessionId: session.sessionId,
          updatedAt: now,
        );
        await repository.upsertTable(updatedTable);
      }

      await repository.logEvent(
        category: AuditCategory.sessions,
        action: 'SESSION_VERIFIED',
        message:
            '$waiterName verified session ${session.sessionId} for table ${session.tableCode} and sent ${kot.kotNumber}.',
        user: effectiveActor,
        metadata: {
          'sessionId': session.sessionId,
          'tableId': session.tableId,
          'kotId': kot.id,
          'kotNumber': kot.kotNumber,
          'itemCount': cleanItems.length,
        },
      );

      result = VerificationResult(
        session: updatedSession,
        kot: kot,
        table: updatedTable,
      );
    });

    return result;
  }

  /// Closes or rejects a session, revoking its customer token and freeing the table.
  static Future<CloseSessionResult> closeCustomerSession({
    required AppDataRepository repository,
    required String sessionId,
    PlateGridState? currentState,
    String reason = 'Session closed by staff',
    UserAccount? actor,
    CloudSyncStatus? cloudStatus,
    http.Client? httpClient,
    String? cloudBaseUrl,
    String? authToken,
  }) async {
    final effectiveActor = actor ?? currentState?.currentUser;
    final cleanSessionId = sessionId.trim();
    if (cleanSessionId.isEmpty || !_rawSessionIdPattern.hasMatch(cleanSessionId)) {
      throw const CustomerQrException(
        'A valid Session ID is required.',
        statusCode: 400,
      );
    }

    final existing = repository.database.sessions
            .where((s) => s.sessionId == cleanSessionId)
            .firstOrNull ??
        currentState?.sessions
            .where((s) => s.sessionId == cleanSessionId)
            .firstOrNull;

    final isDraft = existing?.status == SessionStatus.draftQr;
    if (!canCloseCustomerSession(effectiveActor, isDraft: isDraft)) {
      throw const CustomerQrException(
        'Your role does not have permission to close this session.',
        statusCode: 403,
      );
    }

    final cleanReason = reason.trim().isEmpty
        ? 'Session closed by staff'
        : reason.trim();

    final effectiveCloud = cloudStatus ?? currentState?.cloudStatus;
    final hasExplicitBase =
        cloudBaseUrl != null && cloudBaseUrl.trim().isNotEmpty;
    final useCloud = hasExplicitBase || (effectiveCloud?.isPaired == true);

    if (useCloud) {
      if (!hasExplicitBase && effectiveCloud?.isOnline != true) {
        throw const CustomerQrException(
          'Offline Counter Mode: connect to cloud before closing sessions.',
          statusCode: 503,
        );
      }
      final base = hasExplicitBase
          ? cloudBaseUrl.trim().replaceFirst(RegExp(r'/+$'), '')
          : (effectiveCloud?.cloudApiBaseUrl.trim().replaceFirst(
                  RegExp(r'/+$'),
                  '',
                ) ??
                '');
      if (base.isEmpty) {
        throw const CustomerQrException(
          'Cloud API URL is unavailable.',
          statusCode: 503,
        );
      }
      if (!isAllowedCloudBaseUrl(base)) {
        throw const CustomerQrException(
          'Blocked Cloud URL: only HTTPS (or loopback HTTP in dev) endpoints are allowed.',
          statusCode: 400,
        );
      }
      final effectiveToken =
          (authToken != null && authToken.trim().isNotEmpty)
              ? authToken.trim()
              : (currentState?.authToken?.trim() ?? '');
      final headers = <String, String>{
        'Content-Type': 'application/json',
        if (effectiveToken.isNotEmpty)
          'Authorization': 'Bearer $effectiveToken',
      };
      final encodedId = Uri.encodeComponent(cleanSessionId);
      final client = httpClient ?? http.Client();
      final ownsClient = httpClient == null;
      try {
        final response = await client
            .post(
              Uri.parse('$base/api/v1/sessions/$encodedId/close'),
              headers: headers,
              body: jsonEncode({
                'closedByUserId': effectiveActor!.id,
                'reason': cleanReason,
              }),
            )
            .timeout(const Duration(seconds: 10));

        final body = CsvJsonUtils.tryDecodeMap(response.body);
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw CustomerQrException(
            _friendlyHostError(
              response: response,
              body: body,
              fallback:
                  'Failed to close session (HTTP ${response.statusCode}).',
            ),
            statusCode: response.statusCode,
          );
        }

        final sessionRaw = body?['session'];
        if (sessionRaw is! Map) {
          throw const CustomerQrException(
            'Host returned an unexpected close-session payload.',
          );
        }
        final session = TableSession.fromJson(
          Map<String, dynamic>.from(sessionRaw),
        );
        final tableRaw = body?['table'];
        final table = tableRaw is Map
            ? TableModel.fromJson(Map<String, dynamic>.from(tableRaw))
            : null;
        final now = DateTime.now().toUtc();
        await repository.applyRemoteWsEvent(
          WsEvent(
            type: WsEventType.sessionClosed,
            payload: session.toJson(),
            timestamp: now,
            originDeviceId: 'cloud',
          ),
        );
        if (table != null) {
          await repository.applyRemoteWsEvent(
            WsEvent(
              type: WsEventType.tableUpdated,
              payload: table.toJson(),
              timestamp: now,
              originDeviceId: 'cloud',
            ),
          );
        }
        return CloseSessionResult(session: session, table: table);
      } finally {
        if (ownsClient) client.close();
      }
    }

    late final CloseSessionResult result;
    await repository.database.runExclusive(() async {
      final session = repository.database.sessions
              .where((s) => s.sessionId == cleanSessionId)
              .firstOrNull ??
          currentState?.sessions
              .where((s) => s.sessionId == cleanSessionId)
              .firstOrNull;
      if (session == null) {
        throw CustomerQrException(
          'Session "$cleanSessionId" was not found.',
          statusCode: 404,
        );
      }

      final now = DateTime.now().toUtc();
      final closed = session.copyWith(
        status: SessionStatus.closed,
        token: 'REVOKED_${SecurityUtils.generateToken(byteLength: 8)}',
        clearPreviousToken: true,
        clearTablePin: true,
        tokenVersion: session.tokenVersion + 1,
        closedAt: now,
      );
      await repository.upsertSession(
        closed,
        wsEventType: WsEventType.sessionClosed,
      );

      TableModel? freedTable;
      final table = repository.database.tables
              .where((t) => t.id == session.tableId)
              .firstOrNull ??
          currentState?.tables
              .where((t) => t.id == session.tableId)
              .firstOrNull;
      if (table != null &&
          (table.currentSessionId == null ||
              table.currentSessionId == cleanSessionId)) {
        freedTable = table.copyWith(
          status: TableStatus.free,
          clearSessionId: true,
          updatedAt: now,
        );
        await repository.upsertTable(freedTable);
      }

      await repository.logEvent(
        category: AuditCategory.sessions,
        severity: session.status == SessionStatus.draftQr
            ? AuditSeverity.warning
            : AuditSeverity.info,
        action: 'SESSION_CLOSED',
        message:
            'Closed session ${session.sessionId} for table ${session.tableCode}: $cleanReason',
        user: effectiveActor,
        metadata: {
          'sessionId': session.sessionId,
          'tableId': session.tableId,
          'reason': cleanReason,
        },
      );

      result = CloseSessionResult(session: closed, table: freedTable);
    });

    return result;
  }

  static String _friendlyHostError({
    required http.Response response,
    required Map<String, dynamic>? body,
    required String fallback,
  }) {
    final serverMessage = body?['error']?.toString().trim();
    switch (response.statusCode) {
      case 401:
        return serverMessage?.isNotEmpty == true
            ? serverMessage!
            : 'Session expired or unauthorized. Please sign in again.';
      case 403:
        return serverMessage?.isNotEmpty == true
            ? serverMessage!
            : 'Access denied by Host server for this action.';
      case 409:
        return serverMessage?.isNotEmpty == true
            ? serverMessage!
            : 'Session state changed on Host (already verified or closed).';
      case 429:
        final retryAfter = response.headers['retry-after']?.trim();
        if (retryAfter != null && retryAfter.isNotEmpty) {
          return 'Too many requests to Host. Retry in ${retryAfter}s.';
        }
        return serverMessage?.isNotEmpty == true
            ? serverMessage!
            : 'Too many requests to Host. Please wait a moment and retry.';
      default:
        return serverMessage?.isNotEmpty == true ? serverMessage! : fallback;
    }
  }
}
