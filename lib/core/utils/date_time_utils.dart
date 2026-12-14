import 'package:intl/intl.dart';

/// Pure date/time helpers that operate in the configured company timezone
/// rather than the device's local timezone.
class CompanyTimeUtils {
  CompanyTimeUtils._();

  /// Shifts a UTC [DateTime] into a synthetic UTC DateTime whose Y/M/D/H/M/S
  /// fields represent wall-clock time in [offsetMinutes].
  static DateTime toCompanyWallClock(DateTime instant, int offsetMinutes) {
    return instant.toUtc().add(Duration(minutes: offsetMinutes));
  }

  /// Returns `YYYY-MM-DD` for [instant] in the company timezone.
  static String toCompanyIsoDate(DateTime instant, int offsetMinutes) {
    final wall = toCompanyWallClock(instant, offsetMinutes);
    return formatIsoDate(wall);
  }

  /// Returns a UTC midnight [DateTime] representing the company calendar date
  /// of [instant]. Safe for date-only arithmetic without DST issues.
  static DateTime toCompanyDateOnly(DateTime instant, int offsetMinutes) {
    final wall = toCompanyWallClock(instant, offsetMinutes);
    return DateTime.utc(wall.year, wall.month, wall.day);
  }

  /// Parses `YYYY-MM-DD` into a UTC midnight [DateTime].
  static DateTime parseIsoDate(String isoDate) {
    final parts = isoDate.split('-');
    if (parts.length != 3) {
      throw FormatException('Invalid ISO date: $isoDate');
    }
    return DateTime.utc(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
  }

  static String formatIsoDate(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Formats an instant as `hh:mm a` (e.g. `09:15 AM`) in company timezone.
  static String formatCompanyTime(DateTime instant, int offsetMinutes) {
    final wall = toCompanyWallClock(instant, offsetMinutes);
    return DateFormat('hh:mm a').format(wall);
  }

  /// Formats an ISO date (`YYYY-MM-DD`) as `EEE, MMM d` (e.g. `Mon, Dec 14`).
  static String formatReadableDate(String isoDate) {
    final dt = parseIsoDate(isoDate);
    return DateFormat('EEE, MMM d').format(dt);
  }

  /// Formats a duration as `Xh Ym` or `Xh Ym Zs` when live-ticking.
  static String formatDuration(Duration duration, {bool includeSeconds = false}) {
    final safe = duration.isNegative ? Duration.zero : duration;
    final hours = safe.inHours;
    final minutes = safe.inMinutes.remainder(60);
    final seconds = safe.inSeconds.remainder(60);
    if (includeSeconds) {
      return '${hours.toString().padLeft(2, '0')}h '
          '${minutes.toString().padLeft(2, '0')}m '
          '${seconds.toString().padLeft(2, '0')}s';
    }
    return '${hours}h ${minutes.toString().padLeft(2, '0')}m';
  }
}
