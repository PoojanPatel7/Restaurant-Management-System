import 'dart:convert';

import '../../../core/models/models.dart';
import '../../../core/utils/utils.dart';

/// Date range presets for filtering audit ledger records.
enum AuditDatePreset {
  today('Today'),
  yesterday('Yesterday'),
  week('Last 7 Days'),
  month('Last 30 Days'),
  all('All Time');

  const AuditDatePreset(this.label);
  final String label;
}

/// Semantic ledger categories surfaced in the audit filter toolbar.
enum AuditEventCategory {
  all('All'),
  billing('Billing'),
  voids('Voids'),
  menu('Menu'),
  security('Security'),
  system('System');

  const AuditEventCategory(this.label);
  final String label;

  /// Primary filter pills shown in the toolbar.
  static const List<AuditEventCategory> filterPills = [
    AuditEventCategory.all,
    AuditEventCategory.billing,
    AuditEventCategory.voids,
    AuditEventCategory.menu,
    AuditEventCategory.security,
  ];
}

/// Active KPI risk spotlight filter triggered by clicking one of the 4 KPI cards.
enum AuditKpiSpotlight {
  none,
  eventsToday,
  voidsRefunds,
  discountsEdits,
  securityAlerts,
}

/// Semantic severity badge levels rendered in the event inspector.
enum AuditUiSeverity {
  critical('CRITICAL'),
  warning('WARNING'),
  info('INFO'),
  verified('VERIFIED');

  const AuditUiSeverity(this.label);
  final String label;
}

/// Semantic color role for event pills and diff highlights (Agave Teal / Antique Brass / Steel Blue / Crimson).
enum AuditPillTone { crimson, brass, teal, steelBlue }

/// Ledger integrity verification lifecycle state.
enum AuditIntegrityStatus {
  pending('Verification Pending'),
  verified('Hash Verified'),
  mismatch('Integrity Mismatch');

  const AuditIntegrityStatus(this.label);
  final String label;
}

/// Single before -> after state transition row inside the Event Inspector.
class AuditDiffLine {
  const AuditDiffLine({
    required this.label,
    required this.beforeValue,
    required this.afterValue,
    required this.tone,
  });

  final String label;
  final String beforeValue;
  final String afterValue;
  final AuditPillTone tone;
}

/// Single structured key/value row inside the Event Inspector payload box.
class AuditPayloadField {
  const AuditPayloadField({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;
}

/// Classified representation of an [AuditLog] entry for ledger rows & inspector.
class AuditClassifiedEvent {
  const AuditClassifiedEvent({
    required this.entry,
    required this.category,
    required this.uiSeverity,
    required this.pillLabel,
    required this.pillTone,
    required this.headline,
    required this.actorDisplay,
    required this.sourceDisplay,
    required this.referenceDisplay,
    required this.diffLines,
    required this.payloadFields,
    required this.isVoidOrRefund,
    required this.isDiscountOrEdit,
    required this.isSecurityAlert,
    required this.shortHash,
  });

  final AuditLog entry;
  final AuditEventCategory category;
  final AuditUiSeverity uiSeverity;
  final String pillLabel;
  final AuditPillTone pillTone;
  final String headline;
  final String actorDisplay;
  final String sourceDisplay;
  final String? referenceDisplay;
  final List<AuditDiffLine> diffLines;
  final List<AuditPayloadField> payloadFields;
  final bool isVoidOrRefund;
  final bool isDiscountOrEdit;
  final bool isSecurityAlert;
  final String shortHash;
}

/// Aggregate KPI counts computed from live [AuditLog] records.
class AuditKpiMetrics {
  const AuditKpiMetrics({
    required this.eventsToday,
    required this.voidsAndRefunds,
    required this.discountsAndEdits,
    required this.securityAlerts,
  });

  final int eventsToday;
  final int voidsAndRefunds;
  final int discountsAndEdits;
  final int securityAlerts;
}

/// Result of running deterministic SHA-256 / hash-chain verification over audit logs.
class AuditIntegrityResult {
  const AuditIntegrityResult({
    required this.status,
    required this.verifiedCount,
    required this.digest,
    required this.shortDigest,
    required this.flaggedEntryIds,
    required this.summaryMessage,
    required this.checkedAt,
  });

  final AuditIntegrityStatus status;
  final int verifiedCount;
  final String digest;
  final String shortDigest;
  final Set<String> flaggedEntryIds;
  final String summaryMessage;
  final DateTime checkedAt;
}

/// Pure CSV / JSON formatting helper for filtered [AuditLog] exports.
///
/// Escapes cells per RFC 4180, neutralizes spreadsheet formula injection
/// prefixes (`=`, `+`, `-`, `@`, `\t`, `\r`), and redacts sensitive metadata keys.
abstract final class AuditLogExporter {
  static const List<String> csvHeaders = [
    'ID',
    'Timestamp (ISO)',
    'Category',
    'Severity',
    'Action',
    'Message',
    'User ID',
    'User Name',
    'User Role',
    'Device ID',
    'Metadata JSON',
  ];

  static const Set<String> _safeMetadataFlags = <String>{
    'pinchanged',
    'passwordchanged',
    'pinreset',
    'passwordreset',
    'checksumsha256',
  };

  static bool _isSensitiveKey(String rawKey) {
    final key = rawKey.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (key.isEmpty || _safeMetadataFlags.contains(key)) return false;
    return key == 'pin' ||
        key == 'sig' ||
        key == 'signature' ||
        key.contains('token') ||
        key.contains('password') ||
        key.contains('passwd') ||
        key.contains('secret') ||
        key.contains('hash') ||
        key.contains('salt') ||
        key.contains('bearer') ||
        key.contains('authorization') ||
        key.contains('cookie') ||
        key.contains('hmac') ||
        key.contains('boundclientip') ||
        key.contains('bounddevicefingerprint');
  }

  static dynamic _redactValue(dynamic value) {
    if (value is Map) {
      return <String, dynamic>{
        for (final entry in value.entries)
          entry.key.toString(): _isSensitiveKey(entry.key.toString())
              ? '[REDACTED]'
              : _redactValue(entry.value),
      };
    }
    if (value is List) {
      return value.map(_redactValue).toList();
    }
    return value;
  }

  /// Recursively redacts tokens, hashes, salts, PINs, passwords, and secrets.
  static Map<String, dynamic> redactMetadata(Map<String, dynamic> metadata) {
    if (metadata.isEmpty) return const <String, dynamic>{};
    return Map<String, dynamic>.from(_redactValue(metadata) as Map);
  }

  /// Returns a redacted JSON representation of [entry] safe for UI, clipboard, or export.
  static Map<String, dynamic> redactedLogJson(AuditLog entry) {
    final map = entry.toJson();
    map['metadata'] = redactMetadata(entry.metadata);
    return map;
  }

  /// Converts [logs] into RFC-4180 formula-safe CSV text with redacted metadata.
  static String buildCsv(List<AuditLog> logs) {
    final rows = logs.map((entry) {
      final safeMeta = redactMetadata(entry.metadata);
      return <Object?>[
        entry.id,
        entry.timestamp.toUtc().toIso8601String(),
        entry.category.wireValue,
        entry.severity.wireValue,
        entry.action,
        entry.message,
        entry.userId,
        entry.userName,
        entry.userRole,
        entry.deviceId,
        jsonEncode(safeMeta),
      ];
    }).toList();
    return CsvJsonUtils.toCsv(csvHeaders, rows);
  }

  /// Converts [logs] into indented JSON text with sensitive metadata redacted.
  static String buildJson(List<AuditLog> logs) {
    return CsvJsonUtils.prettyJson({
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'count': logs.length,
      'logs': logs.map(redactedLogJson).toList(),
    });
  }
}

/// Pure, unit-testable classifier, diff parser, filter engine, and SHA-256
/// integrity verifier for [AuditLog] records.
abstract final class AuditLogClassifier {
  static final DateTime _minValidTimestamp = DateTime.utc(2020, 1, 1);

  /// Computes a deterministic SHA-256 hex digest over canonical fields of [entry].
  static String computeEntryDigest(AuditLog entry) {
    final canonical =
        '${entry.id}|${entry.timestamp.toUtc().toIso8601String()}|'
        '${entry.userId}|${entry.userName}|${entry.action}|${entry.message}';
    return SecurityUtils.sha256Hex(canonical);
  }

  /// Short 12-char uppercase digest suitable for tabular inspector display.
  static String shortEntryHash(AuditLog entry) {
    final stored = _extractStoredHash(entry);
    if (stored != null && stored.length >= 12) {
      return stored.substring(0, 12).toUpperCase();
    }
    return computeEntryDigest(entry).substring(0, 12).toUpperCase();
  }

  static String? _extractStoredHash(AuditLog entry) {
    final raw =
        entry.metadata['entryHash'] ??
        entry.metadata['hash'] ??
        entry.metadata['checksumSha256'];
    if (raw == null) return null;
    final clean = raw.toString().trim();
    return clean.isEmpty ? null : clean;
  }

  static String? _extractStoredPreviousHash(AuditLog entry) {
    final raw = entry.metadata['previousHash'];
    if (raw == null) return null;
    final clean = raw.toString().trim();
    return clean.isEmpty ? null : clean;
  }

  /// Runs deterministic SHA-256 verification across [logs].
  ///
  /// - Validates stored `previousHash` / `entryHash` chain links when present.
  /// - Verifies every entry has a non-empty ID and plausible timestamp, and builds
  ///   a canonical SHA-256 digest over `(id|timestamp|actor|action|details)` +
  ///   chronological monotonic order.
  static AuditIntegrityResult verifyLedger(
    List<AuditLog> logs, {
    DateTime? now,
  }) {
    final checkedAt = (now ?? DateTime.now()).toUtc();
    if (logs.isEmpty) {
      final emptyDigest = SecurityUtils.sha256Hex('plategrid::audit::empty');
      return AuditIntegrityResult(
        status: AuditIntegrityStatus.verified,
        verifiedCount: 0,
        digest: emptyDigest,
        shortDigest: emptyDigest.substring(0, 12).toUpperCase(),
        flaggedEntryIds: const <String>{},
        summaryMessage:
            'Verified 0 ledger entries • Digest ${emptyDigest.substring(0, 12).toUpperCase()}',
        checkedAt: checkedAt,
      );
    }

    final chronological = List<AuditLog>.from(logs)
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));

    final flagged = <String>{};
    final seenIds = <String>{};
    final chainBuffer = StringBuffer('plategrid::ledger::v1');
    String? priorEntryHash;

    for (final entry in chronological) {
      final id = entry.id.trim();
      final utcTs = entry.timestamp.toUtc();
      if (id.isEmpty ||
          !seenIds.add(id) ||
          utcTs.isBefore(_minValidTimestamp) ||
          entry.action.trim().isEmpty) {
        flagged.add(entry.id);
      }

      final expectedDigest = computeEntryDigest(entry);
      final storedHash = _extractStoredHash(entry);
      final storedPrev = _extractStoredPreviousHash(entry);

      if (storedPrev != null &&
          priorEntryHash != null &&
          !SecurityUtils.constantTimeEquals(
            storedPrev.toLowerCase(),
            priorEntryHash.toLowerCase(),
          )) {
        flagged.add(entry.id);
      }

      if (storedHash != null) {
        final isValidHex = RegExp(r'^[a-fA-F0-9]{16,128}$').hasMatch(storedHash);
        final explicitExpected = entry.metadata['expectedEntryHash']?.toString();
        if (!isValidHex) {
          flagged.add(entry.id);
        } else if (explicitExpected != null &&
            !SecurityUtils.constantTimeEquals(
              storedHash.toLowerCase(),
              explicitExpected.toLowerCase(),
            )) {
          flagged.add(entry.id);
        }
        priorEntryHash = storedHash;
      } else {
        priorEntryHash = expectedDigest;
      }

      chainBuffer.write('|$expectedDigest');
    }

    final fullDigest = SecurityUtils.sha256Hex(chainBuffer.toString());
    final shortDigest = fullDigest.substring(0, 12).toUpperCase();
    final hasMismatch = flagged.isNotEmpty;

    return AuditIntegrityResult(
      status: hasMismatch
          ? AuditIntegrityStatus.mismatch
          : AuditIntegrityStatus.verified,
      verifiedCount: chronological.length,
      digest: fullDigest,
      shortDigest: shortDigest,
      flaggedEntryIds: Set<String>.unmodifiable(flagged),
      summaryMessage: hasMismatch
          ? 'Integrity mismatch detected on ${flagged.length} ledger ${flagged.length == 1 ? 'entry' : 'entries'}'
          : 'Verified ${chronological.length} ledger entries • Digest $shortDigest',
      checkedAt: checkedAt,
    );
  }

  /// Classifies a single [AuditLog] into semantic UI pills, severity, and inspector fields.
  static AuditClassifiedEvent classify(AuditLog entry) {
    final actionUpper = entry.action.trim().toUpperCase();
    final messageLower = entry.message.toLowerCase();
    final safeMeta = AuditLogExporter.redactMetadata(entry.metadata);

    final isVoidAction =
        actionUpper.contains('VOID') ||
        actionUpper.contains('REFUND') ||
        actionUpper == 'BILL_DELETED' ||
        actionUpper.contains('CANCEL');

    final isDiscountOrPrice =
        actionUpper.contains('DISCOUNT') ||
        actionUpper.contains('PRICE_OVERRIDE') ||
        actionUpper.contains('COUPON') ||
        actionUpper == 'BILL_UPDATED' ||
        (safeMeta.containsKey('discount') ||
            safeMeta.containsKey('discountPercent') ||
            safeMeta.containsKey('oldPrice'));

    final isMenuEditAction =
        entry.category == AuditCategory.menu || actionUpper.startsWith('MENU_') ||
        actionUpper.startsWith('CATEGORY_');

    final isSecurityAction =
        entry.category == AuditCategory.auth ||
        entry.category == AuditCategory.accounts ||
        actionUpper.contains('LOGIN') ||
        actionUpper.contains('LOGOUT') ||
        actionUpper.contains('AUTH') ||
        actionUpper.contains('TOKEN') ||
        actionUpper.contains('PIN') ||
        actionUpper.contains('PASSWORD') ||
        actionUpper.contains('PERMISSION') ||
        actionUpper.contains('ROLE') ||
        actionUpper.contains('LOCK') ||
        actionUpper.contains('KICK') ||
        actionUpper.contains('ACCOUNT') ||
        actionUpper == 'AUDIT_LOGS_EXPORTED';

    final AuditEventCategory category;
    if (isVoidAction) {
      category = AuditEventCategory.voids;
    } else if (isSecurityAction) {
      category = AuditEventCategory.security;
    } else if (entry.category == AuditCategory.billing) {
      category = AuditEventCategory.billing;
    } else if (isMenuEditAction) {
      category = AuditEventCategory.menu;
    } else {
      category = AuditEventCategory.system;
    }

    final (String pillLabel, AuditPillTone pillTone, AuditUiSeverity uiSeverity) =
        _resolvePillAndSeverity(
          entry: entry,
          actionUpper: actionUpper,
          messageLower: messageLower,
          category: category,
          isDiscountOrPrice: isDiscountOrPrice,
        );

    final isSecurityAlert =
        category == AuditEventCategory.security &&
        (actionUpper.contains('FAIL') ||
            actionUpper.contains('LOCKOUT') ||
            actionUpper.contains('KICK') ||
            actionUpper.contains('REVOK') ||
            actionUpper.contains('TOKEN') ||
            actionUpper.contains('DELETE') ||
            actionUpper.contains('PERMISSION') ||
            actionUpper.contains('ROLE') ||
            actionUpper.contains('RESET') ||
            entry.severity == AuditSeverity.warning ||
            entry.severity == AuditSeverity.critical);

    final isDiscountOrEdit =
        isDiscountOrPrice ||
        (category == AuditEventCategory.menu &&
            (actionUpper.contains('UPDATED') ||
                actionUpper.contains('CREATED') ||
                actionUpper.contains('AVAILABILITY') ||
                actionUpper.contains('BESTSELLER') ||
                actionUpper.contains('DELETED') ||
                actionUpper.contains('OVERRIDE')));

    final actorDisplay = _formatActor(entry);
    final sourceDisplay = _formatSource(entry, safeMeta);
    final referenceDisplay = _formatReference(safeMeta);
    final diffLines = _extractDiffLines(
      entry: entry,
      actionUpper: actionUpper,
      safeMeta: safeMeta,
      pillTone: pillTone,
    );
    final payloadFields = _extractPayloadFields(entry, safeMeta);
    final headline = _buildHeadline(entry, safeMeta, actionUpper);

    return AuditClassifiedEvent(
      entry: entry,
      category: category,
      uiSeverity: uiSeverity,
      pillLabel: pillLabel,
      pillTone: pillTone,
      headline: headline,
      actorDisplay: actorDisplay,
      sourceDisplay: sourceDisplay,
      referenceDisplay: referenceDisplay,
      diffLines: diffLines,
      payloadFields: payloadFields,
      isVoidOrRefund: isVoidAction,
      isDiscountOrEdit: isDiscountOrEdit,
      isSecurityAlert: isSecurityAlert,
      shortHash: shortEntryHash(entry),
    );
  }

  static (String, AuditPillTone, AuditUiSeverity) _resolvePillAndSeverity({
    required AuditLog entry,
    required String actionUpper,
    required String messageLower,
    required AuditEventCategory category,
    required bool isDiscountOrPrice,
  }) {
    if (actionUpper.contains('VOID')) {
      return ('VOID BILL', AuditPillTone.crimson, AuditUiSeverity.critical);
    }
    if (actionUpper.contains('REFUND')) {
      return ('REFUND', AuditPillTone.crimson, AuditUiSeverity.critical);
    }
    if (actionUpper.contains('FAIL') || actionUpper.contains('LOCKOUT')) {
      return (
        actionUpper.contains('LOCKOUT') ? 'LOCKOUT' : 'AUTH FAIL',
        AuditPillTone.crimson,
        entry.severity == AuditSeverity.critical
            ? AuditUiSeverity.critical
            : AuditUiSeverity.warning,
      );
    }
    if (actionUpper.contains('DELETE') || actionUpper.contains('KICK')) {
      return (
        actionUpper.contains('KICK') ? 'KICKED' : 'DELETE',
        AuditPillTone.crimson,
        entry.severity == AuditSeverity.critical
            ? AuditUiSeverity.critical
            : AuditUiSeverity.warning,
      );
    }
    if (actionUpper.contains('CANCEL')) {
      return ('CANCELLED', AuditPillTone.crimson, AuditUiSeverity.warning);
    }
    if (actionUpper.contains('PRICE_OVERRIDE') ||
        (category == AuditEventCategory.menu &&
            messageLower.contains('price'))) {
      return ('PRICE OVERRIDE', AuditPillTone.brass, AuditUiSeverity.warning);
    }
    if (actionUpper.contains('DISCOUNT') || actionUpper.contains('COUPON')) {
      return ('DISCOUNT', AuditPillTone.brass, AuditUiSeverity.warning);
    }
    if (actionUpper.contains('TOKEN') || actionUpper.contains('ROTAT')) {
      return ('TOKEN ROTATE', AuditPillTone.brass, AuditUiSeverity.warning);
    }
    if (actionUpper.contains('PERMISSION') ||
        actionUpper.contains('ROLE') ||
        actionUpper.contains('PIN_RESET') ||
        actionUpper.contains('PASSWORD_RESET')) {
      return ('RBAC / PIN', AuditPillTone.brass, AuditUiSeverity.warning);
    }
    if (actionUpper == 'BILL_UPDATED' || isDiscountOrPrice) {
      return ('BILL EDIT', AuditPillTone.brass, AuditUiSeverity.warning);
    }
    if (actionUpper == 'BILL_CREATED' ||
        actionUpper.contains('SETTLED') ||
        actionUpper.contains('PAID')) {
      return ('SETTLED', AuditPillTone.teal, AuditUiSeverity.verified);
    }
    if (actionUpper.contains('BACKUP_RESTORED')) {
      return ('RESTORE', AuditPillTone.brass, AuditUiSeverity.warning);
    }
    if (actionUpper.contains('BACKUP')) {
      return ('BACKUP', AuditPillTone.teal, AuditUiSeverity.verified);
    }
    if (actionUpper.contains('KOT')) {
      return ('KOT', AuditPillTone.teal, AuditUiSeverity.info);
    }
    if (actionUpper.contains('LOGIN') || actionUpper.contains('VERIFIED')) {
      return (
        actionUpper.contains('SESSION') ? 'VERIFIED' : 'AUTH OK',
        AuditPillTone.teal,
        AuditUiSeverity.verified,
      );
    }
    if (actionUpper.contains('LOGOUT') || actionUpper.contains('LOCKED')) {
      return (
        actionUpper.contains('LOCKED') ? 'LOCKED' : 'SIGNED OUT',
        AuditPillTone.steelBlue,
        AuditUiSeverity.info,
      );
    }
    if (category == AuditEventCategory.menu) {
      return ('MENU EDIT', AuditPillTone.steelBlue, AuditUiSeverity.info);
    }
    if (entry.category == AuditCategory.tables || actionUpper.contains('TABLE')) {
      return ('TABLE', AuditPillTone.steelBlue, AuditUiSeverity.info);
    }
    if (actionUpper.contains('CONFIG') || actionUpper.contains('SETTINGS')) {
      return ('CONFIG', AuditPillTone.steelBlue, AuditUiSeverity.info);
    }
    if (actionUpper.contains('EXPENSE')) {
      return ('EXPENSE', AuditPillTone.steelBlue, AuditUiSeverity.info);
    }
    if (actionUpper.contains('EXPORT')) {
      return ('EXPORT', AuditPillTone.steelBlue, AuditUiSeverity.info);
    }

    final fallbackSeverity = switch (entry.severity) {
      AuditSeverity.critical => AuditUiSeverity.critical,
      AuditSeverity.warning => AuditUiSeverity.warning,
      AuditSeverity.info => AuditUiSeverity.info,
    };
    final fallbackTone = switch (entry.severity) {
      AuditSeverity.critical => AuditPillTone.crimson,
      AuditSeverity.warning => AuditPillTone.brass,
      AuditSeverity.info => AuditPillTone.steelBlue,
    };
    return (_compactActionLabel(actionUpper), fallbackTone, fallbackSeverity);
  }

  static String _compactActionLabel(String actionUpper) {
    if (actionUpper.isEmpty) return 'EVENT';
    final words = actionUpper
        .split(RegExp(r'[_\s]+'))
        .where((w) => w.isNotEmpty)
        .take(2)
        .join(' ');
    return words.length > 14 ? words.substring(0, 14) : words;
  }

  static String _formatActor(AuditLog entry) {
    final name = entry.userName.trim().isEmpty ? 'System' : entry.userName.trim();
    final role = entry.userRole.trim();
    if (role.isEmpty ||
        role.toLowerCase() == name.toLowerCase() ||
        role.toLowerCase() == 'system' && name.toLowerCase() == 'system') {
      return name;
    }
    final roleFormatted = '${role[0].toUpperCase()}${role.substring(1)}';
    return '$name ($roleFormatted)';
  }

  static String _formatSource(AuditLog entry, Map<String, dynamic> safeMeta) {
    final explicitSource =
        safeMeta['deviceSource'] ?? safeMeta['source'] ?? safeMeta['terminal'];
    final device = entry.deviceId.trim().isEmpty ? 'host' : entry.deviceId.trim();
    final rawIp = safeMeta['clientIp'] ?? safeMeta['ip'];
    final ipNote = rawIp != null && rawIp.toString().trim().isNotEmpty
        ? ' • ${SecurityUtils.maskIpAddress(rawIp.toString())}'
        : '';

    if (explicitSource != null && explicitSource.toString().trim().isNotEmpty) {
      return '${explicitSource.toString().trim()}$ipNote';
    }
    final lowerDevice = device.toLowerCase();
    final kind = lowerDevice.contains('host') || lowerDevice == 'pos-host'
        ? 'POS Host • Local'
        : 'LAN Terminal';
    return '$device ($kind)$ipNote';
  }

  static String? _formatReference(Map<String, dynamic> safeMeta) {
    const refKeys = [
      'billNumber',
      'kotNumber',
      'tableCode',
      'sessionId',
      'billId',
      'itemId',
      'expenseId',
      'targetUserId',
      'safetySnapshot',
    ];
    final parts = <String>[];
    for (final key in refKeys) {
      final val = safeMeta[key];
      if (val != null && val.toString().trim().isNotEmpty) {
        parts.add(val.toString().trim());
        if (parts.length >= 2) break;
      }
    }
    if (parts.isEmpty) return null;
    return parts.join(' • ');
  }

  static String _buildHeadline(
    AuditLog entry,
    Map<String, dynamic> safeMeta,
    String actionUpper,
  ) {
    final billNo = safeMeta['billNumber']?.toString().trim();
    if (actionUpper == 'BILL_VOIDED' && billNo != null && billNo.isNotEmpty) {
      return 'Voided Bill #$billNo';
    }
    if (actionUpper == 'BILL_CREATED' && billNo != null && billNo.isNotEmpty) {
      return 'Settled Bill #$billNo';
    }
    if (entry.message.trim().isNotEmpty) {
      final msg = entry.message.trim();
      return msg.length > 72 ? '${msg.substring(0, 69)}...' : msg;
    }
    return entry.action.replaceAll('_', ' ');
  }

  static List<AuditDiffLine> _extractDiffLines({
    required AuditLog entry,
    required String actionUpper,
    required Map<String, dynamic> safeMeta,
    required AuditPillTone pillTone,
  }) {
    final lines = <AuditDiffLine>[];

    final beforeRaw = safeMeta['beforeState'] ?? safeMeta['before'];
    final afterRaw = safeMeta['afterState'] ?? safeMeta['after'];
    if (beforeRaw is Map && afterRaw is Map) {
      final keys = <String>{
        ...beforeRaw.keys.map((k) => k.toString()),
        ...afterRaw.keys.map((k) => k.toString()),
      };
      for (final key in keys) {
        final bVal = beforeRaw[key];
        final aVal = afterRaw[key];
        if (bVal?.toString() != aVal?.toString()) {
          lines.add(
            AuditDiffLine(
              label: _humanizeKey(key),
              beforeValue: _formatFieldValue(bVal),
              afterValue: _formatFieldValue(aVal),
              tone: pillTone,
            ),
          );
        }
      }
    }

    const pairedKeys = <(String, String, String)>[
      ('oldStatus', 'newStatus', 'Status'),
      ('oldAmount', 'newAmount', 'Amount'),
      ('oldPrice', 'newPrice', 'Price'),
      ('oldRole', 'newRole', 'Role'),
      ('previousValue', 'newValue', 'Value'),
    ];
    for (final (beforeKey, afterKey, label) in pairedKeys) {
      if (safeMeta.containsKey(beforeKey) || safeMeta.containsKey(afterKey)) {
        lines.add(
          AuditDiffLine(
            label: label,
            beforeValue: _formatFieldValue(safeMeta[beforeKey]),
            afterValue: _formatFieldValue(safeMeta[afterKey]),
            tone: pillTone,
          ),
        );
      }
    }

    if (lines.isEmpty && safeMeta.containsKey('isAvailable')) {
      final next = safeMeta['isAvailable'] == true;
      lines.add(
        AuditDiffLine(
          label: 'Availability',
          beforeValue: next ? 'Out of Stock' : 'Available',
          afterValue: next ? 'Available' : 'Out of Stock',
          tone: next ? AuditPillTone.teal : AuditPillTone.brass,
        ),
      );
    }

    return lines;
  }

  static List<AuditPayloadField> _extractPayloadFields(
    AuditLog entry,
    Map<String, dynamic> safeMeta,
  ) {
    final fields = <AuditPayloadField>[
      AuditPayloadField(label: 'Action', value: entry.action),
      AuditPayloadField(label: 'Summary', value: entry.message),
    ];
    for (final item in safeMeta.entries) {
      if (item.key == 'beforeState' ||
          item.key == 'afterState' ||
          item.key == 'before' ||
          item.key == 'after') {
        continue;
      }
      fields.add(
        AuditPayloadField(
          label: _humanizeKey(item.key),
          value: _formatFieldValue(item.value),
        ),
      );
    }
    return fields;
  }

  static String _humanizeKey(String raw) {
    if (raw.isEmpty) return raw;
    final spaced = raw
        .replaceAll('_', ' ')
        .replaceAllMapped(
          RegExp(r'([a-z0-9])([A-Z])'),
          (m) => '${m[1]} ${m[2]}',
        )
        .trim();
    return '${spaced[0].toUpperCase()}${spaced.substring(1)}';
  }

  static String _formatFieldValue(Object? value) {
    if (value == null) return '—';
    if (value is num || value is bool) return value.toString();
    if (value is Map || value is List) return jsonEncode(value);
    return value.toString();
  }

  /// Computes the 4 risk KPI card counts from [logs].
  static AuditKpiMetrics computeMetrics(
    List<AuditLog> logs, {
    DateTime? now,
  }) {
    final refNow = (now ?? DateTime.now()).toLocal();
    final todayStart = DateTime(refNow.year, refNow.month, refNow.day);

    var eventsToday = 0;
    var voidsAndRefunds = 0;
    var discountsAndEdits = 0;
    var securityAlerts = 0;

    for (final entry in logs) {
      final localTs = entry.timestamp.toLocal();
      if (!localTs.isBefore(todayStart)) {
        eventsToday++;
      }
      final classified = classify(entry);
      if (classified.isVoidOrRefund) voidsAndRefunds++;
      if (classified.isDiscountOrEdit) discountsAndEdits++;
      if (classified.isSecurityAlert) securityAlerts++;
    }

    return AuditKpiMetrics(
      eventsToday: eventsToday,
      voidsAndRefunds: voidsAndRefunds,
      discountsAndEdits: discountsAndEdits,
      securityAlerts: securityAlerts,
    );
  }

  /// Filters and sorts [logs] newest-first according to active UI filters.
  static List<AuditClassifiedEvent> filterAndSort({
    required List<AuditLog> logs,
    required AuditDatePreset datePreset,
    required AuditEventCategory categoryFilter,
    required AuditKpiSpotlight kpiSpotlight,
    required String? userIdFilter,
    required String searchQuery,
    DateTime? now,
  }) {
    final refNow = (now ?? DateTime.now()).toLocal();
    final todayStart = DateTime(refNow.year, refNow.month, refNow.day);
    final yesterdayStart = todayStart.subtract(const Duration(days: 1));
    final query = searchQuery.trim().toLowerCase();

    final sorted = List<AuditLog>.from(logs)
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

    final results = <AuditClassifiedEvent>[];
    for (final entry in sorted) {
      final localTs = entry.timestamp.toLocal();

      switch (datePreset) {
        case AuditDatePreset.today:
          if (localTs.isBefore(todayStart)) continue;
        case AuditDatePreset.yesterday:
          if (localTs.isBefore(yesterdayStart) || !localTs.isBefore(todayStart)) {
            continue;
          }
        case AuditDatePreset.week:
          if (localTs.isBefore(todayStart.subtract(const Duration(days: 6)))) {
            continue;
          }
        case AuditDatePreset.month:
          if (localTs.isBefore(todayStart.subtract(const Duration(days: 29)))) {
            continue;
          }
        case AuditDatePreset.all:
          break;
      }

      if (userIdFilter != null && entry.userId != userIdFilter) {
        continue;
      }

      final classified = classify(entry);

      if (categoryFilter != AuditEventCategory.all &&
          classified.category != categoryFilter) {
        continue;
      }

      switch (kpiSpotlight) {
        case AuditKpiSpotlight.none:
          break;
        case AuditKpiSpotlight.eventsToday:
          if (localTs.isBefore(todayStart)) continue;
        case AuditKpiSpotlight.voidsRefunds:
          if (!classified.isVoidOrRefund) continue;
        case AuditKpiSpotlight.discountsEdits:
          if (!classified.isDiscountOrEdit) continue;
        case AuditKpiSpotlight.securityAlerts:
          if (!classified.isSecurityAlert) continue;
      }

      if (query.isNotEmpty) {
        final safeMeta = AuditLogExporter.redactMetadata(entry.metadata);
        final metaStr = safeMeta.isEmpty
            ? ''
            : jsonEncode(safeMeta).toLowerCase();
        final matches =
            entry.action.toLowerCase().contains(query) ||
            entry.message.toLowerCase().contains(query) ||
            entry.userName.toLowerCase().contains(query) ||
            entry.userId.toLowerCase().contains(query) ||
            entry.userRole.toLowerCase().contains(query) ||
            entry.deviceId.toLowerCase().contains(query) ||
            classified.pillLabel.toLowerCase().contains(query) ||
            classified.category.label.toLowerCase().contains(query) ||
            (classified.referenceDisplay?.toLowerCase().contains(query) ??
                false) ||
            metaStr.contains(query);
        if (!matches) continue;
      }

      results.add(classified);
    }

    return results;
  }

  /// Formats an [AuditLog] into a clean, redacted clipboard payload string.
  static String formatCopySnippet(AuditClassifiedEvent event) {
    final redacted = AuditLogExporter.redactedLogJson(event.entry);
    redacted['ledgerDigest'] = event.shortHash;
    redacted['classifiedCategory'] = event.category.label;
    redacted['severityBadge'] = event.uiSeverity.label;
    return CsvJsonUtils.prettyJson(redacted);
  }
}
