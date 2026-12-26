import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'edit_page.dart';
import 'home.dart';
import 'home_page.dart';
import 'info_sheet.dart';
import 'parts.dart';
import 'store.dart';

/// Eigene Einträge und wer sich darauf gemeldet hat.
class MinePage extends StatelessWidget {
  MinePage({super.key, required PluginHost host})
    : store = LivingStore.of(host);

  final LivingStore store;

  Widget _footer(BuildContext context, Entry<Home> entry) {
    final asked = store.askersOf(entry);
    final unread = asked.fold(0, (sum, chat) => sum + chat.unread);
    final fitting = store.matches(entry).length;
    final parts = [
      if (asked.isNotEmpty)
        asked.length == 1 ? '1 Gespräch' : '${asked.length} Gespräche',
      if (unread > 0) '$unread ungelesen',
      if (fitting > 0) '$fitting passend',
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        parts.join(' · '),
        style: TextStyle(
          color: context.skin.accent,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => StoreBuilder(
    store: store,
    start: livingStart(store),
    builder: (context) {
      final (mine, requests) = (store.mine, store.requests);
      final leftovers = store.leftovers;
      return WithAction(
        label: 'Eintrag erstellen',
        icon: Icons.add,
        onPressed: () => openPage<bool>(context, EditHome(store: store)),
        child: LayoutBuilder(
          builder: (context, box) => PageList(
            width: homesWidth,
            children: [
              if (requests.isNotEmpty) ...[
                const Heading(
                  'Neue Anfragen',
                  hint: 'Worum es geht, steht da, sobald du annimmst.',
                ),
                for (final chat in requests)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.mail_outline),
                    title: Text(chat.name),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => store.host.openChat(chat.id),
                  ),
                const Heading('Deine Einträge'),
              ],
              ...homeRows(box.maxWidth - 32, [
                for (final entry in mine)
                  HomeTile(
                    store: store,
                    entry: entry,
                    onOpen: () => openHome(context, store, entry.id),
                    footer: _footer(context, entry),
                  ),
              ]),
              if (mine.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: EmptyHint(
                    icon: Icons.edit_note,
                    text: 'Du hast noch nichts eingetragen',
                  ),
                ),
              if (leftovers.isNotEmpty)
                LeaveDeclined(store: store, chats: leftovers),
            ],
          ),
        ),
      );
    },
  );
}
