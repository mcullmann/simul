import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import '../../plugin/kit/kit.dart';
import 'store.dart';
import 'things.dart';

/// Alben, das neueste zuerst.
class PhotosPage extends StatelessWidget {
  const PhotosPage({super.key, required this.store});

  final FamilyStore store;

  Future<void> _add(BuildContext context) async {
    var images = const <NewImage>[];
    await attempt(context, () async {
      images = await store.host.pickImages();
    });
    if (images.isEmpty || !context.mounted) return;
    if (images.length > 20) {
      showNote(context, 'Höchstens 20 Bilder auf einmal');
      return;
    }
    final title = await askText(
      context,
      title: images.length == 1 ? '1 Foto' : '${images.length} Fotos',
      action: 'Einstellen',
      label: 'Anlass (freiwillig)',
      hint: 'Wochenende am Steinhuder Meer',
      note: 'Aufnahmeort und andere Angaben im Foto entfernt Simul.',
      maxLength: 80,
      lines: 1,
      required: false,
    );
    if (title == null || !context.mounted) return;
    await attempt(
      context,
      () => store.addPhotos(title, images),
      done: 'Eingestellt',
    );
  }

  @override
  Widget build(BuildContext context) {
    final albums = store.albums;
    return WithAction(
      actionKey: const Key('photo-new'),
      label: 'Fotos einstellen',
      icon: Icons.add_photo_alternate_outlined,
      onPressed: () => _add(context),
      child: PageList(
        width: 1100,
        children: [
          for (final album in albums) _album(context, album),
          if (albums.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: EmptyHint(
                icon: Icons.photo_library_outlined,
                text: 'Hier stehen eure Fotos',
              ),
            ),
        ],
      ),
    );
  }

  Widget _album(BuildContext context, Shared<Album> album) {
    final images = album.value.images;
    final title = album.value.title;
    return Column(
      key: Key('album-${album.key}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Heading(
          title.isEmpty ? showDay(album.stamp) : title,
          hint: [
            album.card.isOwn ? 'Von dir' : 'Von ${shortName(album.by)}',
            if (title.isNotEmpty) showDay(album.stamp),
          ].join(' · '),
          trailing: PopupMenuButton<VoidCallback>(
            key: Key('album-menu-${album.key}'),
            tooltip: 'Mehr',
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              PopupMenuItem(
                key: const Key('album-immich'),
                value: () => _keep(context, album),
                child: const MenuLine(
                  Icons.cloud_upload_outlined,
                  'In meiner Immich ablegen',
                ),
              ),
              if (album.card.isOwn || store.leads)
                PopupMenuItem(
                  key: const Key('album-drop'),
                  value: () => _drop(context, album),
                  child: const MenuLine(Icons.delete_outline, 'Entfernen'),
                ),
            ],
          ),
        ),
        LayoutBuilder(
          builder: (context, box) {
            final columns = (box.maxWidth / 130).floor().clamp(3, 8);
            final size = (box.maxWidth - 6 * (columns - 1)) / columns;
            return Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (i, image) in images.indexed)
                  Semantics(
                    button: true,
                    label: 'Foto ${i + 1} von ${images.length}',
                    child: GestureDetector(
                      key: Key('photo-${album.key}-$i'),
                      onTap: () => openPage<void>(
                        context,
                        PhotoView(
                          host: store.host,
                          title: title,
                          images: images,
                          start: i,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(
                          context.skin.controlRadius,
                        ),
                        child: SizedBox.square(
                          dimension: size,
                          child: store.host.picture(image),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
      ],
    );
  }

  Future<void> _keep(BuildContext context, Shared<Album> album) async {
    final service = await writableService(
      context,
      store.host,
      ServiceKind.immich,
    );
    if (service == null || !context.mounted) return;
    final Album(:title, :images) = album.value;
    final name = title.isEmpty ? showDay(album.stamp) : title;
    final sure = await confirm(
      context,
      title: 'In ${service.name} ablegen?',
      text:
          '${images.length == 1 ? 'Das Bild kommt' : '${images.length} Bilder kommen'} '
          'dort in ein neues Album „$name“. Es gilt dann, wer diese Immich '
          'sieht, nicht mehr nur der Kreis.',
      action: 'Ablegen',
    );
    if (!sure || !context.mounted) return;
    showNote(context, 'Die Bilder werden übertragen');
    await attempt(context, () async {
      final immich = Immich(store.host, service.id);
      final assets = <String>[];
      for (final image in images) {
        assets.add(
          await immich.upload(
            await store.host.image(image, preview: false),
            taken: album.stamp,
          ),
        );
      }
      await immich.createAlbum(name, assets);
    }, done: 'Liegt jetzt in ${service.name}');
  }

  Future<void> _drop(BuildContext context, Shared<Album> album) async {
    final sure = await confirm(
      context,
      title: 'Fotos entfernen?',
      text:
          '${album.value.images.length} Bilder verschwinden für alle. Das '
          'lässt sich nicht zurücknehmen.',
      action: 'Entfernen',
    );
    if (sure && context.mounted) {
      await attempt(context, () => store.drop(album));
    }
  }
}

/// Ein Foto groß, mit Wischen zum nächsten.
class PhotoView extends StatefulWidget {
  const PhotoView({
    super.key,
    required this.host,
    required this.title,
    required this.images,
    required this.start,
  });

  final PluginHost host;
  final String title;
  final List<PluginImage> images;
  final int start;

  @override
  State<PhotoView> createState() => _PhotoViewState();
}

class _PhotoViewState extends State<PhotoView> {
  late final _pages = PageController(initialPage: widget.start);
  late int _index = widget.start;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int step) => _pages.animateToPage(
    _index + step,
    duration: MediaQuery.disableAnimationsOf(context)
        ? const Duration(milliseconds: 1)
        : const Duration(milliseconds: 200),
    curve: Curves.easeOut,
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        [
          if (widget.title.isNotEmpty) widget.title,
          '${_index + 1} von ${widget.images.length}',
        ].join(' · '),
      ),
      actions: [
        IconButton(
          tooltip: 'Zurück',
          onPressed: _index > 0 ? () => _go(-1) : null,
          icon: const Icon(Icons.chevron_left),
        ),
        IconButton(
          key: const Key('photo-next'),
          tooltip: 'Weiter',
          onPressed: _index < widget.images.length - 1 ? () => _go(1) : null,
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    ),
    body: PageView(
      controller: _pages,
      onPageChanged: (index) => setState(() => _index = index),
      children: [
        for (final image in widget.images)
          InteractiveViewer(
            maxScale: 5,
            child: Center(
              child: widget.host.picture(image, fit: BoxFit.contain),
            ),
          ),
      ],
    ),
  );
}
