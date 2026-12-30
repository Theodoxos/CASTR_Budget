import 'package:flutter/services.dart';

String formatCents(int cents) {
  final negative = cents < 0;
  final absolute = cents.abs();
  final whole = _commaSeparate((absolute ~/ 100).toString());
  final fraction = (absolute % 100).toString().padLeft(2, '0');
  final body = '$whole.$fraction';
  return negative ? '-$body' : body;
}

String formatDollars(int cents) {
  final amount = formatCents(cents.abs());
  return cents < 0 ? '-\$$amount' : '\$$amount';
}

int? parseDollars(String value) {
  final text = value.trim().replaceAll(',', '');
  if (text.isEmpty) {
    return null;
  }
  var negative = false;
  var digits = text;
  if (digits.startsWith('-')) {
    negative = true;
    digits = digits.substring(1);
  } else if (digits.startsWith('+')) {
    digits = digits.substring(1);
  }
  final parts = digits.split('.');
  if (parts.length > 2) {
    return null;
  }
  final whole = parts.first.isEmpty ? '0' : parts.first;
  if (!RegExp(r'^\d+$').hasMatch(whole)) {
    return null;
  }
  if (parts.length == 2 && (parts[1].isEmpty || parts[1].length > 2 || !RegExp(r'^\d+$').hasMatch(parts[1]))) {
    return null;
  }
  final fraction = (parts.length == 2 ? parts[1] : '').padRight(2, '0');
  final cents = int.tryParse('$whole$fraction');
  if (cents == null || cents > 9007199254740991) {
    return null;
  }
  return negative ? -cents : cents;
}

/// Empty, a minus while typing, or dollars with at most two decimal digits.
bool isMoneyCentsInput(String text) {
  final stripped = text.replaceAll(',', '');
  return stripped.isEmpty || RegExp(r'^-?\d*\.?\d{0,2}$').hasMatch(stripped);
}

String _commaSeparate(String digits) {
  if (digits.isEmpty) {
    return digits;
  }
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) {
      buffer.write(',');
    }
    buffer.write(digits[i]);
  }
  return buffer.toString();
}

String _formatMoneyTyping(String stripped) {
  if (stripped.isEmpty || stripped == '-' || stripped == '.' || stripped == '-.') {
    return stripped;
  }
  final negative = stripped.startsWith('-');
  final rest = negative ? stripped.substring(1) : stripped;
  final sign = negative ? '-' : '';
  final dot = rest.indexOf('.');
  if (dot < 0) {
    return '$sign${_commaSeparate(rest)}';
  }
  return '$sign${_commaSeparate(rest.substring(0, dot))}.${rest.substring(dot + 1)}';
}

int _significantCount(String text, int offset) {
  var count = 0;
  final end = offset.clamp(0, text.length);
  for (var i = 0; i < end; i++) {
    if (text[i] != ',') {
      count++;
    }
  }
  return count;
}

int _offsetForSignificant(String text, int count) {
  if (count <= 0) {
    return 0;
  }
  var seen = 0;
  for (var i = 0; i < text.length; i++) {
    if (text[i] != ',') {
      seen++;
    }
    if (seen >= count) {
      return i + 1;
    }
  }
  return text.length;
}

class MoneyCentsFormatter extends TextInputFormatter {
  const MoneyCentsFormatter();

  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final stripped = newValue.text.replaceAll(',', '');
    if (!isMoneyCentsInput(stripped)) {
      return oldValue;
    }
    final formatted = _formatMoneyTyping(stripped);
    final count = _significantCount(newValue.text, newValue.selection.baseOffset);
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: _offsetForSignificant(formatted, count)),
    );
  }
}

int? parseMoneyField(String value, {bool emptyIsZero = false}) {
  final text = value.trim();
  if (text.isEmpty) {
    return emptyIsZero ? 0 : null;
  }
  return parseDollars(text);
}

/// Coin quantity. At most 18 decimal places, not negative.
String? parseCryptoAmount(String value) {
  final text = value.trim().replaceAll(',', '');
  if (text.isEmpty || text.startsWith('-')) {
    return null;
  }
  final digits = text.startsWith('+') ? text.substring(1) : text;
  final parts = digits.split('.');
  if (parts.isEmpty || parts.length > 2) {
    return null;
  }
  final wholeRaw = parts.first;
  if (wholeRaw.isNotEmpty && !RegExp(r'^\d+$').hasMatch(wholeRaw)) {
    return null;
  }
  if (parts.length == 2) {
    if (parts[1].isEmpty || parts[1].length > 18 || !RegExp(r'^\d+$').hasMatch(parts[1])) {
      return null;
    }
  } else if (wholeRaw.isEmpty) {
    return null;
  }
  final whole = wholeRaw.isEmpty || RegExp(r'^0+$').hasMatch(wholeRaw)
      ? '0'
      : wholeRaw.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  return parts.length == 2 ? '$whole.${parts[1]}' : whole;
}

const _monthNames = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const _monthLongNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const _weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

String formatPeriod(String period) {
  final parts = period.split('-');
  if (parts.length < 2) {
    return period;
  }
  final month = int.tryParse(parts[1]);
  if (month == null || month < 1 || month > 12) {
    return period;
  }
  return '${_monthNames[month - 1]}. ${parts[0]}';
}

String formatMonthAbbrev(String period) {
  final formatted = formatPeriod(period);
  final dot = formatted.indexOf('.');
  if (dot == -1) {
    return formatted;
  }
  return formatted.substring(0, dot + 1);
}

int? _periodMonth(String period) {
  final parts = period.split('-');
  if (parts.length < 2) {
    return null;
  }
  final month = int.tryParse(parts[1]);
  if (month == null || month < 1 || month > 12) {
    return null;
  }
  return month;
}

String formatPeriodLong(String period) {
  final month = _periodMonth(period);
  if (month == null) {
    return period;
  }
  return '${_monthLongNames[month - 1]} ${period.split('-').first}';
}

String formatMonthName(String period) {
  final month = _periodMonth(period);
  if (month == null) {
    return period;
  }
  return _monthLongNames[month - 1];
}

String formatMonthShortName(String period) {
  final month = _periodMonth(period);
  if (month == null) {
    return period;
  }
  return _monthNames[month - 1];
}

String formatWeekdayDate(String period, int day) {
  final parts = period.split('-');
  final year = int.tryParse(parts.first);
  final month = _periodMonth(period);
  if (year == null || month == null || day < 1) {
    return period;
  }
  final date = DateTime(year, month, day);
  return '${_weekdayNames[date.weekday - 1]}, ${formatMonthName(period)} $day';
}

String currentPeriod() {
  final now = DateTime.now();
  final month = now.month.toString().padLeft(2, '0');
  return '${now.year}-$month';
}

String shiftPeriod(String period, int delta) {
  final parts = period.split('-');
  var year = int.parse(parts[0]);
  var month = int.parse(parts[1]) + delta;
  while (month < 1) {
    month += 12;
    year -= 1;
  }
  while (month > 12) {
    month -= 12;
    year += 1;
  }
  return '$year-${month.toString().padLeft(2, '0')}';
}

int daysInPeriod(String period) {
  final parts = period.split('-');
  final year = int.parse(parts[0]);
  final month = int.parse(parts[1]);
  return DateTime(year, month + 1, 0).day;
}

String todayIso() {
  final now = DateTime.now();
  final month = now.month.toString().padLeft(2, '0');
  final day = now.day.toString().padLeft(2, '0');
  return '${now.year}-$month-$day';
}
