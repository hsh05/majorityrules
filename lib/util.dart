import 'package:flutter/material.dart';

String money(int cents) => (cents / 100).toStringAsFixed(2);

int toCents(String text) =>
    ((double.tryParse(text.trim().replaceAll(',', '.')) ?? 0) * 100).round();

Future<void> guarded(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
    );
  }
}