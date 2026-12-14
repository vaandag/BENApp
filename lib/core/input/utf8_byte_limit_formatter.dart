import 'dart:convert';

import 'package:flutter/services.dart';

/// Prevents text input from exceeding the byte limit enforced by the API.
///
/// Dart's [String.length] and Flutter's visible character counter do not match
/// PHP's byte-oriented `strlen` validation for Turkish characters and emoji.
class Utf8ByteLimitFormatter extends TextInputFormatter {
  const Utf8ByteLimitFormatter(this.maxBytes) : assert(maxBytes > 0);

  final int maxBytes;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (utf8.encode(newValue.text).length <= maxBytes) {
      return newValue;
    }
    return oldValue;
  }
}
