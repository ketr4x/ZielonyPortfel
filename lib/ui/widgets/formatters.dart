import 'package:intl/intl.dart';

class AppFormatters {
  AppFormatters._();

  static final DateFormat _date = DateFormat('dd.MM.yyyy');
  static final DateFormat _dateTime = DateFormat('dd.MM.yyyy HH:mm');

  static String grosze(int amountGrosze) {
    final negative = amountGrosze < 0;
    final absVal = amountGrosze.abs();
    final zl = absVal ~/ 100;
    final gr = (absVal % 100).toString().padLeft(2, '0');
    return '${negative ? '-' : ''}$zl,$gr zł';
  }

  static String date(DateTime? value, {String fallback = '—'}) {
    if (value == null) return fallback;
    return _date.format(value);
  }

  static String dateTime(DateTime? value, {String fallback = 'Nigdy'}) {
    if (value == null) return fallback;
    return _dateTime.format(value);
  }
}
