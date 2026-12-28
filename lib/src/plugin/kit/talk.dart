import 'package:material_ui/material_ui.dart';

import '../api.dart';
import 'data.dart';
import 'store.dart';
import 'ui.dart';

/// Worum es in einem Gespräch geht. Der Server kann es lesen, deshalb stehen
/// darin nur die zufällige Kennung und wem der Eintrag gehört.
Map<String, dynamic> aboutEntry(Entry<Object> entry) => {
  'about': entry.key,
  'owner': entry.sender.id,
};

/// Die Kennung des Eintrags, zu dem [chat] gehört. Der Eintrag muss einem der
/// beiden gehören, sonst könnte jemand auf Fremdes verweisen.
String? entryOf(PluginChat chat, String me) {
  final key = chat.about.text('about', 40);
  final owner = chat.about.text('owner', 255);
  if (key.isEmpty || owner != me && owner != chat.peer) return null;
  return entryId(owner, key);
}

/// Gespräche zu [entry].
List<PluginChat> chatsAbout(AreaStore store, Entry<Object> entry) => [
  for (final chat in store.chats)
    if (entryOf(chat, store.host.me.id) == entry.id) chat,
];

/// Die Karten eines Gesprächs, bei jeder Änderung neu.
class ChatCards extends StatefulWidget {
  const ChatCards({
    super.key,
    required this.host,
    required this.chatId,
    required this.builder,
  });

  final PluginHost host;
  final String chatId;
  final Widget Function(BuildContext context, List<PluginCard> cards) builder;

  @override
  State<ChatCards> createState() => _ChatCardsState();
}

class _ChatCardsState extends State<ChatCards> {
  late Stream<List<PluginCard>> _cards = widget.host.cards(widget.chatId);

  @override
  void didUpdateWidget(ChatCards old) {
    super.didUpdateWidget(old);
    if (old.chatId != widget.chatId || old.host != widget.host) {
      _cards = widget.host.cards(widget.chatId);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
    stream: _cards,
    builder: (context, cards) =>
        widget.builder(context, cards.data ?? const []),
  );
}

/// Eine Seite zum Ausfüllen, mit dem Speichern oben rechts.
class FormPage extends StatefulWidget {
  const FormPage({
    super.key,
    required this.title,
    required this.children,
    required this.onSave,
    this.action = 'Veröffentlichen',
    this.missing,
    this.actions = const [],
  });

  final String title;

  /// Oben rechts neben dem Titel.
  final List<Widget> actions;
  final List<Widget> children;
  final String action;

  /// Was noch fehlt. Solange etwas dasteht, lässt sich nicht speichern.
  final String? missing;

  /// `true`: gespeichert, die Seite schließt sich.
  final Future<bool> Function(BuildContext context) onSave;

  @override
  State<FormPage> createState() => _FormPageState();
}

class _FormPageState extends State<FormPage> {
  bool _busy = false;

  @override
  void didUpdateWidget(FormPage old) {
    super.didUpdateWidget(old);
    // Was nicht mehr stimmt, soll nicht stehen bleiben.
    if (old.missing != null && old.missing != widget.missing) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
    }
  }

  Future<void> _save() async {
    if (widget.missing case final missing?) {
      showNote(context, missing);
      return;
    }
    setState(() => _busy = true);
    final done = await widget.onSave(context);
    if (!mounted) return;
    setState(() => _busy = false);
    if (done) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title), actions: widget.actions),
    body: PageList(width: 620, children: [...widget.children]),
    bottomNavigationBar: BottomActions(
      width: 620,
      note: widget.missing,
      primary: FilledButton(
        key: const Key('form-save'),
        onPressed: _busy ? null : _save,
        child: Text(widget.action),
      ),
    ),
  );
}

/// Ein Textfeld für [FormPage].
class FormText extends StatelessWidget {
  const FormText({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.helper,
    this.lines = 1,
    this.maxLength = 80,
    this.onChanged,
    this.number = false,
    this.suffix,
    this.direction,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final String? helper;
  final int lines;
  final int maxLength;
  final ValueChanged<String>? onChanged;
  final bool number;
  final String? suffix;

  /// Laufrichtung des Geschriebenen, etwa für Arabisch.
  final TextDirection? direction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: TextField(
      controller: controller,
      textDirection: direction,
      minLines: lines.clamp(1, 3),
      maxLines: lines,
      maxLength: maxLength,
      keyboardType: number ? TextInputType.number : null,
      onChanged: onChanged,
      buildCounter:
          (_, {required currentLength, required isFocused, maxLength}) =>
              maxLength != null && currentLength > maxLength * .8
              ? Text('$currentLength von $maxLength')
              : null,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: helper,
        helperMaxLines: 3,
        suffixText: suffix,
        alignLabelWithHint: lines > 1,
      ),
    ),
  );
}
