import 'dart:async';

import 'package:flutter/services.dart';

/// Small, low-cost tap feedback shared by every interactive control.
class Haptics {
  const Haptics._();

  static void tap() {
    unawaited(HapticFeedback.selectionClick().catchError((Object _) {}));
  }
}
