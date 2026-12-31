import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_leap/material_leap.dart';

/// A phone, or a window that is as narrow as one.
bool isPhone(BuildContext context) =>
    MediaQuery.sizeOf(context).shortestSide < LeapBreakpoints.compact;

/// The tablet is for writing by hand. The computer is for typing and for
/// reading what was written on the tablet.
bool get isWritingDevice =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);
