import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/session_controller.dart';
import '../core/file_service.dart';
import '../core/messenger_core.dart';
import '../payment/payment_providers.dart' show linkOpenerProvider;
import '../payment/qr_view.dart';
import '../plugin/kit/kit.dart';
import '../settings/settings.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import '../together/together.dart' show tryCore;
import 'bluetooth.dart';
import 'emergency.dart';
import 'urgent_sheet.dart';

Future<void> showEmergencyPage(BuildContext context) =>
    openPage<void>(context, const EmergencyPage());

/// Alles für den Fall, dass Internet oder Server ausfallen.
class EmergencyPage extends ConsumerWidget {
  const EmergencyPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(settingsProvider.select((s) => s.emergency));
    final status = ref.watch(emergencyStatusProvider).value;
    final phone = ref.watch(fileServiceProvider).hasGallery;
    final skin = context.skin;
    return Scaffold(
      backgroundColor: skin.background,
      appBar: AppBar(title: const Text('Notfall')),
      body: PageList(
        children: [
          Row(
            spacing: 12,
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  key: const Key('emergency-alive'),
                  onPressed: () => showUrgentSheet(context, Urgency.alive),
                  icon: const Icon(Icons.check_circle_outline, size: 20),
                  label: const Text('Mir geht es gut'),
                ),
              ),
              Expanded(
                child: FilledButton.icon(
                  key: const Key('emergency-help'),
                  style: FilledButton.styleFrom(backgroundColor: skin.danger),
                  onPressed: () => showUrgentSheet(context, Urgency.help),
                  icon: const Icon(Icons.sos_outlined, size: 20),
                  label: const Text('Ich brauche Hilfe'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Notice(
            strong: true,
            icon: Icons.local_phone_outlined,
            text:
                'Beides geht nur an deine Chats. Es ersetzt nicht den Notruf '
                '112, der auch ohne Guthaben und über fremde Netze geht.',
            actions: [
              if (phone)
                TextButton(
                  key: const Key('emergency-112'),
                  onPressed: () => ref.read(linkOpenerProvider)('tel:112'),
                  child: const Text('112 wählen'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Panel(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: _Switch(
              id: 'enabled',
              title: 'Notfall-Betrieb',
              text: _summary(chosen, status),
              value: chosen.enabled,
              onChanged: (on) => _setEnabled(ref, on),
            ),
          ),
          if (chosen.enabled) ...[
            const _Contacts(),
            _Ways(status: status),
            const _ByHand(),
            const Heading('Weiteres'),
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  _Switch(
                    id: 'relay',
                    title: 'Für andere weitertragen',
                    text:
                        'Verschlüsselte Nachrichten fremder Geräte wandern mit '
                        'dir weiter, bis sie ihr Ziel finden. Lesen kannst du '
                        'sie nicht.'
                        '${switch (status?.foreignPackets ?? 0) {
                          0 => '',
                          1 => ' Zurzeit trägst du eine.',
                          final n => ' Zurzeit trägst du $n.',
                        }}',
                    value: chosen.relay,
                    onChanged: (on) =>
                        _change(ref, (e) => e.copyWith(relay: on)),
                  ),
                  _Switch(
                    id: 'always',
                    title: 'Immer mitlaufen',
                    text:
                        'Benutzt die Wege auch, wenn der Server erreichbar ist. '
                        'Gut zum Ausprobieren, kostet aber Akku.',
                    value: chosen.always,
                    onChanged: (on) =>
                        _change(ref, (e) => e.copyWith(always: on)),
                  ),
                ],
              ),
            ),
          ] else
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Notice(
                text:
                    'Schalte ihn ein, solange alles funktioniert. Deine Kontakte '
                    'brauchen ihn auch: Die Geräte tauschen dafür vorher '
                    'Schlüssel über den Server aus.',
              ),
            ),
        ],
      ),
    );
  }

  static String _summary(
    EmergencySettings chosen,
    EmergencyStatusInfo? status,
  ) {
    if (!chosen.enabled) {
      return 'Bringt Nachrichten ohne Internet ans Ziel, etwa bei Stromausfall '
          'oder wenn der Server steht.';
    }
    return switch (status) {
      EmergencyStatusInfo(running: true, online: false) =>
        'Der Server ist nicht erreichbar. Nachrichten gehen über die Wege '
            'unten.',
      EmergencyStatusInfo(running: true) =>
        'Läuft neben dem Server her. Nachrichten gehen über beides.',
      EmergencyStatusInfo(online: true) =>
        'Bereit. Fällt der Server aus, übernehmen die Wege unten von selbst.',
      _ => 'Sieht nach, ob der Server erreichbar ist.',
    };
  }
}

Future<void> _change(
  WidgetRef ref,
  EmergencySettings Function(EmergencySettings current) edit,
) {
  final settings = ref.read(settingsProvider);
  return ref
      .read(settingsProvider.notifier)
      .change(settings.copyWith(emergency: edit(settings.emergency)));
}

Future<void> _setEnabled(WidgetRef ref, bool on) async {
  final radio = ref.read(bluetoothRadioProvider);
  // Ohne Erlaubnis bleibt Bluetooth aus, statt still nicht zu gehen.
  final allowed =
      !on ||
      !ref.read(settingsProvider).emergency.bluetooth ||
      await radio.allow();
  await _change(
    ref,
    (e) => e.copyWith(enabled: on, bluetooth: e.bluetooth && allowed),
  );
}

class _Switch extends StatelessWidget {
  const _Switch({
    required this.id,
    required this.title,
    required this.text,
    required this.value,
    required this.onChanged,
  });

  final String id;
  final String title;
  final String text;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    key: Key('emergency-$id'),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
    subtitle: Text(text, style: TextStyle(color: context.skin.textMuted)),
    value: value,
    onChanged: onChanged,
  );
}

/// Wer ohne Server erreichbar wäre.
class _Contacts extends ConsumerWidget {
  const _Contacts();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    final chats = ref.watch(readyChatsProvider);
    final ready = [
      for (final chat in chats)
        if (chat.ready.isNotEmpty) chat,
    ];
    final missing = chats.length - ready.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Heading('Wer erreichbar ist'),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              for (final chat in ready)
                Row(
                  key: Key('emergency-chat-${chat.room.id}'),
                  spacing: 12,
                  children: [
                    NameAvatar(
                      name: chat.room.name,
                      picture: chat.room.picture,
                      size: 32,
                    ),
                    Expanded(
                      child: Text(
                        chat.room.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: skin.text,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      chat.people == 1
                          ? 'bereit'
                          : '${chat.ready.length} von ${chat.people} bereit',
                      style: TextStyle(color: skin.textMuted, fontSize: 13),
                    ),
                  ],
                ),
              Text(key: const Key('emergency-missing'), switch ((
                ready.isEmpty,
                missing,
              )) {
                (true, _) =>
                  'Noch niemand. Sobald jemand aus deinen verschlüsselten '
                      'Chats den Notfall-Betrieb auch einschaltet, steht er '
                      'hier.',
                (_, 0) => 'Alle Chats sind vorbereitet.',
                (_, 1) =>
                  'In einem weiteren Chat hat noch niemand den '
                      'Notfall-Betrieb eingeschaltet.',
                (_, final n) =>
                  'In $n weiteren Chats hat noch niemand den '
                      'Notfall-Betrieb eingeschaltet.',
              }, style: TextStyle(color: skin.textMuted, height: 1.35)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Die Wege, die von selbst laufen.
class _Ways extends ConsumerWidget {
  const _Ways({required this.status});

  final EmergencyStatusInfo? status;

  EmergencyWayInfo? _info(EmergencyWay way) =>
      status?.ways.where((w) => w.way == way).firstOrNull;

  static String _near(int devices) => switch (devices) {
    0 => 'Sucht Geräte in der Nähe.',
    1 => 'Mit einem Gerät verbunden.',
    _ => 'Mit $devices Geräten verbunden.',
  };

  String _lan(EmergencySettings chosen) {
    const purpose =
        'Findet Geräte im selben Netz, auch ohne Internet. Ein Handy kann das '
        'Netz als Hotspot aufspannen.';
    final info = _info(EmergencyWay.lan);
    if (!chosen.lan || !(status?.running ?? false)) return purpose;
    return info?.state == EmergencyWayState.unavailable
        ? 'Dieses Gerät ist gerade in keinem Netz.'
        : _near(info?.devices ?? 0);
  }

  String _bluetooth(EmergencySettings chosen, BluetoothState? state) =>
      switch (state) {
        BluetoothState.off => 'Schalte Bluetooth am Gerät ein.',
        BluetoothState.missing => 'Dieses Gerät hat kein passendes Bluetooth.',
        BluetoothState.forbidden =>
          'Simul darf Bluetooth nicht benutzen. Das lässt sich in den '
              'Einstellungen des Geräts ändern.',
        BluetoothState.searching => _near(
          _info(EmergencyWay.bluetooth)?.devices ?? 0,
        ),
        null =>
          'Reicht je nach Umgebung einige zehn Meter und braucht kein Netz.',
      };

  String _radio(EmergencyWay way, String address, String purpose) {
    if (address.isEmpty) return purpose;
    final state = switch (_info(way)?.state) {
      _ when !(status?.running ?? false) => 'Eingerichtet',
      EmergencyWayState.ready => 'Verbunden',
      EmergencyWayState.unavailable => 'Nicht erreichbar',
      _ => 'Verbindet sich',
    };
    return '$state, $address';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(settingsProvider.select((s) => s.emergency));
    final bluetooth = ref.watch(bluetoothStateProvider);
    final addresses = status?.addresses ?? const <String>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Heading(
          'Wege, die von selbst laufen',
          hint: 'Je mehr davon an sind, desto eher kommt etwas an.',
        ),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              _Switch(
                id: 'lan',
                title: 'WLAN',
                text: _lan(chosen),
                value: chosen.lan,
                onChanged: (on) => _change(ref, (e) => e.copyWith(lan: on)),
              ),
              _Switch(
                id: 'bluetooth',
                title: 'Bluetooth',
                text: _bluetooth(chosen, bluetooth),
                value: chosen.bluetooth,
                onChanged: (on) async {
                  if (on && !await ref.read(bluetoothRadioProvider).allow()) {
                    if (context.mounted) {
                      showNote(context, 'Simul darf Bluetooth nicht benutzen');
                    }
                    return;
                  }
                  await _change(ref, (e) => e.copyWith(bluetooth: on));
                },
              ),
              _Entry(
                id: 'lora',
                icon: Icons.cell_tower_outlined,
                title: 'LoRa-Funk',
                text: _radio(
                  EmergencyWay.lora,
                  chosen.lora,
                  'Mehrere Kilometer weit über ein Meshtastic-Gerät im WLAN.',
                ),
                onTap: () => _editLora(context, ref, chosen.lora),
              ),
              _Entry(
                id: 'modem',
                icon: Icons.settings_input_antenna_outlined,
                title: 'Funkmodem',
                text: _radio(
                  EmergencyWay.modem,
                  chosen.modem,
                  'Über ein Funkgerät und ein Programm wie Dire Wolf.',
                ),
                onTap: () => _editModem(context, ref, chosen.modem),
              ),
              _Entry(
                id: 'peers',
                icon: Icons.hub_outlined,
                title: 'Feste Adressen',
                text: switch (chosen.peers.length) {
                  0 =>
                    'Ein Ortsknoten oder ein Gerät, das sich nicht von selbst '
                        'findet.',
                  _ => chosen.peers.join(', '),
                },
                onTap: () => _editPeers(context, ref, chosen.peers),
              ),
            ],
          ),
        ),
        if (addresses.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SelectableText(
              'Adresse dieses Geräts: ${addresses.join(', ')}',
              style: TextStyle(color: context.skin.textMuted, fontSize: 13),
            ),
          ),
      ],
    );
  }

  Future<void> _editLora(
    BuildContext context,
    WidgetRef ref,
    String current,
  ) async {
    final address = await askText(
      context,
      title: 'LoRa-Funk',
      label: 'Adresse im WLAN',
      hint: '192.168.1.50',
      note:
          'Ein Gerät mit Meshtastic, das im WLAN angemeldet ist. Alle Geräte '
          'brauchen denselben Kanal und dieselbe Region. Leer lassen schaltet '
          'den Weg aus.',
      action: 'Übernehmen',
      initial: current,
      maxLength: 100,
      lines: 1,
      required: false,
      valid: _isAddress,
    );
    if (address != null) await _change(ref, (e) => e.copyWith(lora: address));
  }

  Future<void> _editModem(
    BuildContext context,
    WidgetRef ref,
    String current,
  ) async {
    final address = await askText(
      context,
      title: 'Funkmodem',
      label: 'Adresse',
      hint: '127.0.0.1:8001',
      note:
          'Ein Programm wie Dire Wolf, das KISS über das Netz spricht. Was '
          'Simul sendet, ist verschlüsselt. Im Amateurfunk ist das verboten, im '
          'CB-Funk ist die Rechtslage ungeklärt. Du bist dafür verantwortlich, '
          'was dein Funkgerät sendet. Leer lassen schaltet den Weg aus.',
      action: 'Übernehmen',
      initial: current,
      maxLength: 100,
      lines: 1,
      required: false,
      valid: _isAddress,
    );
    if (address != null) await _change(ref, (e) => e.copyWith(modem: address));
  }

  Future<void> _editPeers(
    BuildContext context,
    WidgetRef ref,
    List<String> current,
  ) async {
    final text = await askText(
      context,
      title: 'Feste Adressen',
      label: 'Eine Adresse je Zeile',
      hint: '192.168.1.20',
      note:
          'Andere Geräte zeigen ihre Adresse auf dieser Seite. Ein Ortsknoten '
          'ist ein kleiner Rechner, der ohne Konto Nachrichten für alle '
          'aufhebt.',
      action: 'Übernehmen',
      initial: current.join('\n'),
      maxLength: 1000,
      lines: 6,
      required: false,
      valid: (text) => _lines(text).every(_isAddress),
    );
    if (text != null) {
      await _change(ref, (e) => e.copyWith(peers: _lines(text)));
    }
  }

  static List<String> _lines(String text) => [
    for (final line in text.split('\n'))
      if (line.trim().isNotEmpty) line.trim(),
  ];

  static bool _isAddress(String text) => !text.contains(RegExp(r'[\s/]'));
}

class _Entry extends StatelessWidget {
  const _Entry({
    required this.id,
    required this.icon,
    required this.title,
    required this.text,
    required this.onTap,
  });

  final String id;
  final IconData icon;
  final String title;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    key: Key('emergency-$id'),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
    subtitle: Text(text, style: TextStyle(color: context.skin.textMuted)),
    trailing: Icon(icon, size: 22, color: context.skin.accent),
    onTap: onTap,
  );
}

String _arrived(int count) => switch (count) {
  0 => 'Nichts Neues darin',
  1 => 'Eine neue Nachricht übernommen',
  _ => '$count neue Nachrichten übernommen',
};

/// Wege ohne jede Verbindung.
class _ByHand extends ConsumerWidget {
  const _ByHand();

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final path = await ref
        .read(fileServiceProvider)
        .pickSaveTarget('Notfall.simul');
    if (path == null || !context.mounted) return;
    await tryCore(context, () async {
      final count = await ref.read(coreProvider).exportPackets(path);
      if (!context.mounted) return;
      showNote(context, switch (count) {
        0 => 'Zurzeit ist nichts zu übergeben',
        1 => 'Eine Nachricht gespeichert: $path',
        _ => '$count Nachrichten gespeichert: $path',
      });
    });
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final files = await ref.read(fileServiceProvider).pickFiles();
    if (files.isEmpty || !context.mounted) return;
    await tryCore(context, () async {
      var count = 0;
      for (final file in files) {
        count += await ref.read(coreProvider).importPackets(file.path);
      }
      if (context.mounted) showNote(context, _arrived(count));
    });
  }

  Future<void> _show(BuildContext context, WidgetRef ref) =>
      tryCore(context, () async {
        final packets = await ref.read(coreProvider).waitingPackets();
        if (!context.mounted) return;
        if (packets.isEmpty) {
          return showNote(context, 'Zurzeit wartet keine eigene Nachricht');
        }
        await openSheet<void>(context, PacketSheet(packets: packets));
      });

  Future<void> _photo(
    BuildContext context,
    WidgetRef ref, {
    required bool camera,
  }) async {
    final files = ref.read(fileServiceProvider);
    final picked = camera
        ? [?await files.takePhoto()]
        : await (files.hasGallery ? files.pickMedia() : files.pickFiles());
    if (picked.isEmpty || !context.mounted) return;
    await tryCore(context, () async {
      final core = ref.read(coreProvider);
      final codes = <String>[];
      for (final file in picked) {
        try {
          codes.addAll(await qrCodesIn(core, file.path));
        } on CoreException {
          rethrow;
        } catch (_) {
          // Kein Bild: Darin ist auch kein Code.
        }
      }
      if (codes.isEmpty) {
        if (context.mounted) {
          showNote(context, 'Kein QR-Code zu erkennen. Geh näher heran.');
        }
        return;
      }
      final count = await core.importPacketText(codes.join('\n'));
      if (context.mounted) showNote(context, _arrived(count));
    });
  }

  Future<void> _paste(BuildContext context, WidgetRef ref) async {
    final text = await askText(
      context,
      title: 'Text einlesen',
      label: 'Text',
      note:
          'Füge ein, was du per SMS oder auf anderem Weg bekommen hast. Der '
          'Text beginnt mit „simul:n:“.',
      action: 'Einlesen',
      maxLength: 20000,
      lines: 6,
    );
    if (text == null || !context.mounted) return;
    await tryCore(context, () async {
      final count = await ref.read(coreProvider).importPacketText(text);
      if (context.mounted) showNote(context, _arrived(count));
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phone = ref.watch(fileServiceProvider).hasGallery;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Heading(
          'Von Hand weitergeben',
          hint: 'Geht auch ganz ohne Verbindung. Der Inhalt bleibt verschlüsselt.',
        ),
        Panel(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              _Entry(
                id: 'show',
                icon: Icons.qr_code_2_outlined,
                title: 'Als QR-Code oder SMS',
                text: 'Eigene Nachrichten, die noch nicht angekommen sind.',
                onTap: () => _show(context, ref),
              ),
              if (phone)
                _Entry(
                  id: 'camera',
                  icon: Icons.photo_camera_outlined,
                  title: 'QR-Code fotografieren',
                  text: 'Übernimmt, was ein anderes Gerät zeigt.',
                  onTap: () => _photo(context, ref, camera: true),
                ),
              _Entry(
                id: 'picture',
                icon: Icons.image_search_outlined,
                title: 'QR-Code aus einem Bild',
                text: 'Ein Foto oder Bildschirmfoto mit einem Code.',
                onTap: () => _photo(context, ref, camera: false),
              ),
              _Entry(
                id: 'paste',
                icon: Icons.content_paste_outlined,
                title: 'Text einlesen',
                text: 'Aus einer SMS oder von anderswo.',
                onTap: () => _paste(context, ref),
              ),
              _Entry(
                id: 'export',
                icon: Icons.save_alt_outlined,
                title: 'In eine Datei schreiben',
                text:
                    'Für USB-Stick oder Speicherkarte, samt allem, was du für '
                    'andere trägst.',
                onTap: () => _export(context, ref),
              ),
              _Entry(
                id: 'import',
                icon: Icons.file_open_outlined,
                title: 'Aus einer Datei lesen',
                text: 'Übernimmt eine solche Datei.',
                onTap: () => _import(context, ref),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Zeigt die eigenen wartenden Pakete einzeln als QR-Code.
class PacketSheet extends ConsumerStatefulWidget {
  const PacketSheet({super.key, required this.packets});

  final List<String> packets;

  @override
  ConsumerState<PacketSheet> createState() => _PacketSheetState();
}

class _PacketSheetState extends ConsumerState<PacketSheet> {
  int _index = 0;

  String get _packet => widget.packets[_index];

  /// So viele Zeichen trägt eine SMS, wenn sie aus mehreren Teilen besteht.
  int get _messages =>
      _packet.length <= 160 ? 1 : (_packet.length / 153).ceil();

  Future<void> _sms() async {
    final sure = await confirm(
      context,
      title: 'Als SMS senden?',
      text:
          'Der Text ist so lang wie $_messages SMS. Je nach Tarif kostet jede '
          'davon Geld. Simul öffnet nur deine SMS-App, abgeschickt wird dort.',
      action: 'SMS-App öffnen',
    );
    if (!sure || !mounted) return;
    final body = Uri.encodeComponent(_packet);
    final apple = Theme.of(context).platform == TargetPlatform.iOS;
    final opened = await ref.read(linkOpenerProvider)(
      apple ? 'sms:&body=$body' : 'sms:?body=$body',
    );
    if (!opened && mounted) {
      showNote(context, 'Keine SMS-App gefunden');
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final count = widget.packets.length;
    final phone = ref.watch(fileServiceProvider).hasGallery;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          count == 1 ? 'Eine Nachricht wartet' : '$count Nachrichten warten',
          style: TextStyle(
            color: skin.text,
            fontSize: 22,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Lass den Code fotografieren. Auch wer nicht gemeint ist, kann die '
          'Nachricht so weitertragen, aber nicht lesen.',
          textAlign: TextAlign.center,
          style: TextStyle(color: skin.textMuted, height: 1.35),
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, box) => QrView(
            key: const Key('emergency-qr'),
            data: _packet,
            size: box.maxWidth.clamp(200, 420),
          ),
        ),
        if (count > 1)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: 'Vorige',
                onPressed: _index == 0 ? null : () => setState(() => _index--),
                icon: const Icon(Icons.chevron_left),
              ),
              Text(
                '${_index + 1} von $count',
                style: TextStyle(color: skin.textMuted),
              ),
              IconButton(
                key: const Key('emergency-next'),
                tooltip: 'Nächste',
                onPressed: _index == count - 1
                    ? null
                    : () => setState(() => _index++),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        const SizedBox(height: 16),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              key: const Key('emergency-copy'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _packet));
                if (context.mounted) showNote(context, 'Text kopiert');
              },
              icon: const Icon(Icons.copy_outlined, size: 18),
              label: const Text('Text kopieren'),
            ),
            if (phone)
              OutlinedButton.icon(
                key: const Key('emergency-sms'),
                onPressed: _sms,
                icon: const Icon(Icons.sms_outlined, size: 18),
                label: const Text('Als SMS'),
              ),
          ],
        ),
      ],
    );
  }
}
