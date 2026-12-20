import 'package:intl/intl.dart';

/// Currency, date/time, elapsed duration, and document code formatters.
abstract final class PgFormatters {
  static final NumberFormat _inrDecimal = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '',
    decimalDigits: 2,
  );

  static final NumberFormat _inrWhole = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '',
    decimalDigits: 0,
  );

  static final DateFormat _date = DateFormat('dd MMM yyyy');
  static final DateFormat _dateShort = DateFormat('dd/MM/yy');
  static final DateFormat _time = DateFormat('hh:mm a');
  static final DateFormat _time24 = DateFormat('HH:mm:ss');
  static final DateFormat _dateTime = DateFormat('dd MMM yyyy, hh:mm a');
  static final DateFormat _isoDateOnly = DateFormat('yyyy-MM-dd');
  static final DateFormat _fileStamp = DateFormat('yyyyMMdd_HHmmss_SSS');

  /// Formats an INR amount such as `₹1,240.00` or `₹1,240`.
  static String inr(
    num amount, {
    String symbol = '₹',
    int decimals = 2,
    bool trimZeroDecimals = false,
  }) {
    final isNegative = amount < 0;
    final absVal = amount.abs();
    final useZero = decimals == 0 ||
        (trimZeroDecimals && (absVal - absVal.truncateToDouble()).abs() < 0.005);
    final formatted = useZero
        ? _inrWhole.format(absVal).trim()
        : _inrDecimal.format(absVal).trim();
    return isNegative ? '-$symbol$formatted' : '$symbol$formatted';
  }

  /// Compact INR display for KPI tiles (`₹1.2K`, `₹2.4L`).
  static String inrCompact(num amount, {String symbol = '₹'}) {
    final isNegative = amount < 0;
    final abs = amount.abs();
    String body;
    if (abs >= 10000000) {
      body = '${(abs / 10000000).toStringAsFixed(2)}Cr';
    } else if (abs >= 100000) {
      body = '${(abs / 100000).toStringAsFixed(2)}L';
    } else if (abs >= 1000) {
      body = '${(abs / 1000).toStringAsFixed(1)}K';
    } else {
      body = abs.toStringAsFixed(0);
    }
    return isNegative ? '-$symbol$body' : '$symbol$body';
  }

  static String date(DateTime dt) => _date.format(dt.toLocal());
  static String dateShort(DateTime dt) => _dateShort.format(dt.toLocal());
  static String time(DateTime dt) => _time.format(dt.toLocal());
  static String time24(DateTime dt) => _time24.format(dt.toLocal());
  static String dateTime(DateTime dt) => _dateTime.format(dt.toLocal());
  static String isoDateOnly(DateTime dt) => _isoDateOnly.format(dt.toLocal());
  static String fileTimestamp(DateTime dt) => _fileStamp.format(dt.toUtc());

  /// Formats a KDS/session elapsed timer as `04:22` or `1:05:12`.
  static String elapsed(Duration d) {
    final safe = d.isNegative ? Duration.zero : d;
    final hours = safe.inHours;
    final minutes = safe.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = safe.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }

  /// Formats uptime such as `2h 14m`, `18m`, or `45s`.
  static String uptime(Duration d) {
    final safe = d.isNegative ? Duration.zero : d;
    if (safe.inHours > 0) {
      final mins = safe.inMinutes.remainder(60);
      return '${safe.inHours}h ${mins}m';
    }
    if (safe.inMinutes > 0) {
      return '${safe.inMinutes}m';
    }
    return '${safe.inSeconds}s';
  }

  /// Formats a KOT sequence number such as `KOT-0042`.
  static String kotNumber(int seq) => 'KOT-${seq.toString().padLeft(4, '0')}';

  /// Formats a sequential bill number such as `PG-20261219-0001`.
  static String billNumber(int seq, {DateTime? date}) {
    final dt = (date ?? DateTime.now()).toLocal();
    final day =
        '${dt.year}${dt.month.toString().padLeft(2, '0')}${dt.day.toString().padLeft(2, '0')}';
    return 'PG-$day-${seq.toString().padLeft(4, '0')}';
  }

  /// Rounds money values cleanly to 2 decimal places.
  static double roundMoney(double value) => (value * 100).roundToDouble() / 100;
}
