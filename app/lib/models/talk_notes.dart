import 'package:butterfly_api/butterfly_api.dart';

/// Where a page keeps what the speaker wants to say about it.
const talkNotesKey = 'vortragsnotizen';

String talkNotesOf(DocumentPage? page) => switch (page?.extra[talkNotesKey]) {
  final String text => text,
  _ => '',
};
