import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../chat/rich_text.dart';
import '../core/messenger_core.dart';
import '../emoji/emoji_text.dart';
import '../payment/payment_providers.dart';

/// Titel, Text und Link eines Beitrags.
class PostText extends StatelessWidget {
  const PostText({
    super.key,
    required this.post,
    required this.formatted,
    required this.foreground,
    this.titleSize = 17,
    this.maxLines,
  });

  final PostInfo post;

  /// Der Text als HTML, falls er Formatierung enthält.
  final String? formatted;
  final Color foreground;
  final double titleSize;

  /// So viel vom Text, dann folgt „…“. Ohne Angabe alles.
  final int? maxLines;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: foreground, fontSize: 15, height: 1.4);
    final rich = formatted == null
        ? const <RichBlock>[]
        : parseRich(formatted!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        EmojiText(
          post.title,
          style: TextStyle(
            color: foreground,
            fontSize: titleSize,
            height: 1.25,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (post.textBody.isNotEmpty || post.link != null)
          SpoilerCover(
            hidden: post.spoiler,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (post.textBody.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: switch (maxLines) {
                      // In der Liste genügt der Anfang, ohne Listen und Kästen.
                      final lines? => EmojiText(
                        rich.isEmpty
                            ? post.textBody
                            : rich.map((b) => b.text).join('\n'),
                        maxLines: lines,
                        overflow: TextOverflow.ellipsis,
                        style: style.copyWith(
                          color: foreground.withValues(alpha: 0.8),
                        ),
                      ),
                      null when rich.isEmpty => EmojiText(
                        post.textBody,
                        style: style,
                      ),
                      null => RichBody(blocks: rich, style: style),
                    },
                  ),
                if (post.link case final link?)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: LinkChip(link: link, foreground: foreground),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Verdeckt [child], bis jemand ihn sehen will.
class SpoilerCover extends StatefulWidget {
  const SpoilerCover({super.key, required this.hidden, required this.child});

  final bool hidden;
  final Widget child;

  @override
  State<SpoilerCover> createState() => _SpoilerCoverState();
}

class _SpoilerCoverState extends State<SpoilerCover> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) => !widget.hidden || _shown
      ? widget.child
      : Padding(
          padding: const EdgeInsets.only(top: 8),
          child: OutlinedButton.icon(
            key: const Key('show-spoiler'),
            onPressed: () => setState(() => _shown = true),
            icon: const Icon(Icons.visibility_outlined, size: 18),
            label: const Text('Spoiler anzeigen'),
          ),
        );
}

/// Der Link eines Beitrags. Zu sehen ist, wohin er wirklich führt.
class LinkChip extends ConsumerWidget {
  const LinkChip({super.key, required this.link, required this.foreground});

  final String link;
  final Color foreground;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = Uri.tryParse(link)?.host ?? '';
    return Tooltip(
      message: link,
      child: Material(
        color: foreground.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          key: const Key('post-link'),
          borderRadius: BorderRadius.circular(8),
          onTap: () async {
            final messenger = ScaffoldMessenger.of(context);
            if (await ref.read(linkOpenerProvider)(link)) return;
            messenger.showSnackBar(
              const SnackBar(content: Text('Link kopiert')),
            );
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.link, size: 18, color: foreground),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    host.isEmpty ? link : host,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: foreground,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
