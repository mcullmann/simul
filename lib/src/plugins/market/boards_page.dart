import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/boards.dart';
import '../../plugin/kit/ui.dart';
import 'store.dart';

const _words = BoardWords(
  one: 'Markt',
  many: 'Märkte',
  newOne: 'Eigenen Markt eröffnen',
  icon: Icons.storefront_outlined,
  headline: 'Wähle einen Markt',
  intro:
      'Ein Markt sammelt Anzeigen für eine Stadt oder ein Thema. Du kannst in '
      'mehreren sein, Simul zeigt alles zusammen.',
  searchLabel: 'Stadt, Thema oder Adresse',
  nameHint: 'Markt Hameln',
  options: [openBoard, requestBoard, closedBoard],
);

/// Die eigenen Märkte und die Suche nach weiteren. Ein Markt ist eine Tafel.
Widget marketBoards(MarketStore store, {bool isStart = false}) => BoardsView(
  store: store,
  words: _words,
  isStart: isStart,
  beforeJoin: (context, board) async {
    if (board.access != BoardAccess.open || store.knowsOpen) return true;
    final sure = await confirm(
      context,
      title: 'Dieser Markt ist öffentlich',
      text:
          'Jeder kann sehen, dass du dabei bist, auch mit deiner Matrix-ID. '
          'Soll das niemand mit deinem privaten Konto verbinden, richte vorher '
          'in den Einstellungen des Bereichs ein eigenes Konto ein.',
      action: 'Beitreten',
    );
    if (sure) await store.setKnowsOpen();
    return sure;
  },
);
