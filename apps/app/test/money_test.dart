import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:budget_app/money.dart';

void main() {
  test('formats and parses minor units', () {
    expect(formatCents(1234), '12.34');
    expect(formatCents(-50), '-0.50');
    expect(formatCents(200000), '2,000.00');
    expect(formatCents(-123456), '-1,234.56');
    expect(formatDollars(1234), '\$12.34');
    expect(formatDollars(-50), '-\$0.50');
    expect(parseDollars('12.34'), 1234);
    expect(parseDollars('.23'), 23);
    expect(parseDollars('-0.1'), -10);
    expect(parseDollars('2,000'), 200000);
    expect(parseDollars('2,000.68'), 200068);
    expect(parseDollars('294000.687'), isNull);
    expect(parseDollars('12.345'), isNull);
    expect(parseDollars('12.'), isNull);
    expect(parseMoneyField('', emptyIsZero: true), 0);
    expect(isMoneyCentsInput('294000.68'), isTrue);
    expect(isMoneyCentsInput('2,000.68'), isTrue);
    expect(isMoneyCentsInput('294000.687'), isFalse);
    final typed = const MoneyCentsFormatter().formatEditUpdate(
      const TextEditingValue(text: '200'),
      TextEditingValue(text: '2000', selection: const TextSelection.collapsed(offset: 4)),
    );
    expect(typed.text, '2,000');
    expect(shiftPeriod('2026-12', 1), '2027-01');
    expect(formatPeriod('2026-12'), 'Dec. 2026');
    expect(formatPeriod('2027-11'), 'Nov. 2027');
    expect(formatMonthAbbrev('2026-12'), 'Dec.');
    expect(formatMonthAbbrev('2026-11'), 'Nov.');
    expect(formatPeriodLong('2026-12'), 'December 2026');
    expect(formatMonthShortName('2026-12'), 'Dec');
    expect(formatWeekdayDate('2026-12', 1), 'Tuesday, December 1');
    expect(parseCryptoAmount('0.2'), '0.2');
    expect(parseCryptoAmount('.23'), '0.23');
    expect(parseCryptoAmount('10'), '10');
    expect(parseCryptoAmount('-1'), isNull);
    expect(parseCryptoAmount(''), isNull);
    expect(parseCryptoAmount('.'), isNull);
  });
}
