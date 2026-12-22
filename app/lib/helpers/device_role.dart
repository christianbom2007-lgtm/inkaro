import 'package:flutter/foundation.dart';

/// The tablet is for writing by hand. The computer is for typing and for
/// reading what was written on the tablet.
bool get isWritingDevice =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);
