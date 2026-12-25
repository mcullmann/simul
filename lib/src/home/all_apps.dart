import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../settings/settings.dart';
import '../skin/skin.dart';
import '../skin/widgets.dart';
import 'phone_apps.dart';

/// Alle Apps des Telefons, mit Suche.
Future<void> showAllApps(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  constraints: const BoxConstraints(maxWidth: 720),
  builder: (_) =>
      const FractionallySizedBox(heightFactor: 1, child: _AllApps()),
);

/// Öffnet eine App des Telefons oder sagt, dass es nicht geht.
Future<void> openPhoneApp(
  BuildContext context,
  WidgetRef ref,
  PhoneApp app,
) async {
  final messenger = ScaffoldMessenger.of(context);
  if (await ref.read(phoneHomeProvider).open(app.id)) return;
  messenger.showSnackBar(
    SnackBar(content: Text('${app.name} lässt sich nicht öffnen')),
  );
}

class _AllApps extends ConsumerStatefulWidget {
  const _AllApps();

  @override
  ConsumerState<_AllApps> createState() => _AllAppsState();
}

class _AllAppsState extends ConsumerState<_AllApps> {
  String _query = '';

  Future<void> _open(PhoneApp app) async {
    Navigator.pop(context);
    await openPhoneApp(context, ref, app);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final apps = ref.watch(phoneAppsProvider);
    final found = [
      for (final app in apps.value ?? const <PhoneApp>[])
        if (app.name.toLowerCase().contains(_query)) app,
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: TextField(
            key: const Key('apps-search'),
            textInputAction: TextInputAction.go,
            onChanged: (value) =>
                setState(() => _query = value.trim().toLowerCase()),
            onSubmitted: (_) {
              if (_query.isNotEmpty && found.isNotEmpty) _open(found.first);
            },
            decoration: const InputDecoration(
              hintText: 'Apps auf diesem Telefon',
              prefixIcon: Icon(Icons.search),
            ),
          ),
        ),
        if (apps.isLoading && !apps.hasValue)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else if (found.isEmpty)
          Expanded(
            child: Center(
              child: Text(
                'Nichts gefunden',
                style: TextStyle(color: skin.textMuted),
              ),
            ),
          )
        else
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 96,
                mainAxisExtent: 96,
              ),
              itemCount: found.length,
              itemBuilder: (context, index) =>
                  PhoneAppButton(app: found[index], onTap: _open),
            ),
          ),
      ],
    );
  }
}

/// Symbol und Name einer App. Langes Drücken öffnet ihr Menü, außer hinter der
/// App-Sperre.
class PhoneAppButton extends ConsumerWidget {
  const PhoneAppButton({
    super.key,
    required this.app,
    required this.onTap,
    this.menu = true,
  });

  final PhoneApp app;
  final bool menu;
  final void Function(PhoneApp app) onTap;

  Future<void> _menu(BuildContext context, WidgetRef ref, Offset at) async {
    final chosen = ref.read(settingsProvider).homeApps;
    final onStart = chosen.contains(app.id);
    final action = await showMenu<VoidCallback>(
      context: context,
      position: menuPosition(context, at),
      items: [
        PopupMenuItem(
          key: const Key('app-on-start'),
          value: () {
            final settings = ref.read(settingsProvider);
            ref
                .read(settingsProvider.notifier)
                .change(
                  settings.copyWith(
                    homeApps: onStart
                        ? [
                            for (final id in settings.homeApps)
                              if (id != app.id) id,
                          ]
                        : [...settings.homeApps, app.id],
                  ),
                );
          },
          child: MenuLine(
            onStart ? Icons.remove_circle_outline : Icons.push_pin_outlined,
            onStart ? 'Von der Startseite nehmen' : 'Auf die Startseite',
          ),
        ),
        PopupMenuItem(
          key: const Key('app-info'),
          value: () => ref.read(phoneHomeProvider).info(app.id),
          child: const MenuLine(Icons.info_outline, 'App-Info und Entfernen'),
        ),
      ],
    );
    action?.call();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final skin = context.skin;
    return MenuArea(
      onMenu: menu ? (at) => _menu(context, ref, at) : null,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: Key('app-${app.id}'),
          borderRadius: BorderRadius.circular(skin.cardRadius),
          onTap: () => onTap(app),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            child: Column(
              children: [
                Image.memory(
                  app.icon,
                  width: 48,
                  height: 48,
                  cacheWidth: 144,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) =>
                      Icon(Icons.android, size: 48, color: skin.textMuted),
                ),
                const SizedBox(height: 6),
                Text(
                  app.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: skin.text, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
