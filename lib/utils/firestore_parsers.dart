import 'package:cloud_firestore/cloud_firestore.dart';

/// Parses DateTime values that may originate from Firestore [Timestamp],
/// ISO8601 [String], epoch milliseconds [int], or [DateTime].
DateTime? parseFlexibleDateTime(dynamic value) {
  if (value == null) return null;
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String && value.isNotEmpty) return DateTime.tryParse(value);
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  return null;
}

/// Safely parses an integer from [int], [num], or numeric [String].
int parseFlexibleInt(dynamic value, {int fallback = 0}) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value) ?? fallback;
  return fallback;
}

/// Safely parses a double from [double], [num], or numeric [String].
double parseFlexibleDouble(dynamic value, {required double fallback}) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.replaceAll(',', '.')) ?? fallback;
  return fallback;
}
