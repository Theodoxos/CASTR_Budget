import 'package:flutter_test/flutter_test.dart';

import 'package:budget_app/models.dart';

TransactionRecord _tx({required String kind, String? categoryId}) {
  return TransactionRecord(
    id: '1',
    accountId: 'a',
    postedOn: '2026-12-01',
    payee: 'Payee',
    amountCents: 100,
    kind: kind,
    categoryId: categoryId,
    counterpartyAccountId: null,
    note: '',
  );
}

void main() {
  test('only expenses with no category need a category', () {
    expect(_tx(kind: 'expense').needsCategory, isTrue);
    expect(_tx(kind: 'income').needsCategory, isFalse);
    expect(_tx(kind: 'expense', categoryId: 'mortgage').needsCategory, isFalse);
    expect(_tx(kind: 'ignore').needsCategory, isFalse);
    expect(_tx(kind: 'transfer').needsCategory, isFalse);
  });
}
