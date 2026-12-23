import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// The letter of a key, or null when the key is a command.
String? typedLetter(KeyEvent event) {
  if (event is KeyUpEvent) return null;
  final keyboard = HardwareKeyboard.instance;
  // Both together are AltGr, which types letters.
  if (keyboard.isMetaPressed ||
      keyboard.isControlPressed != keyboard.isAltPressed) {
    return null;
  }
  final letter = event.character;
  if (letter == null || letter.isEmpty) return null;
  final code = letter.codeUnitAt(0);
  return code < 0x20 || code == 0x7f ? null : letter;
}

/// Types into a field that has not opened yet.
void typeInto(TextEditingController text, String letter) {
  final typed = text.selection.textBefore(text.text) + letter;
  text.value = TextEditingValue(
    text: typed,
    selection: TextSelection.collapsed(offset: typed.length),
  );
}

void deleteFrom(TextEditingController text) {
  final selection = text.selection;
  final kept = selection.isValid && !selection.isCollapsed
      ? selection.textBefore(text.text)
      : text.text.characters.skipLast(1).toString();
  text.value = TextEditingValue(
    text: kept,
    selection: TextSelection.collapsed(offset: kept.length),
  );
}
