import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugin/api.dart';
import 'catalog.dart';
import 'controller.dart';
import 'look.dart';
import 'model.dart';
import 'person_view.dart';

/// Der Abend: große Bilder, wischen, Tasten für den Rechner.
class TonightView extends StatefulWidget {
  const TonightView({super.key, required this.dating});

  final DatingController dating;

  @override
  State<TonightView> createState() => _TonightViewState();
}

class _TonightViewState extends State<TonightView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flight = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  )..addListener(() => setState(() => _offset = _path?.evaluate(_flight)));
  Animatable<Offset>? _path;
  Offset? _offset;
  bool _busy = false;

  /// Ab hier gilt ein Wisch.
  static const _threshold = 110.0;

  DatingController get _dating => widget.dating;

  @override
  void dispose() {
    _flight.dispose();
    super.dispose();
  }

  Future<void> _fly(Offset target) async {
    _path = Tween(
      begin: _offset ?? Offset.zero,
      end: target,
    ).chain(CurveTween(curve: Curves.easeOut));
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(() => _offset = target);
    } else {
      await _flight.forward(from: 0);
    }
  }

  Future<void> _decide(Person person, {required bool yes}) async {
    if (_busy) return;
    _busy = true;
    final width = MediaQuery.sizeOf(context).width;
    await _fly(Offset(yes ? width : -width, 40));
    if (!mounted) return;
    if (yes) {
      unawaited(sendYes(Navigator.of(context), _dating, person));
    } else {
      await _dating.pass(Mode.tonight, person);
    }
    if (mounted) setState(() => _offset = null);
    _busy = false;
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final people = _dating.fresh(Mode.tonight);
    final person = people.firstOrNull;
    final next = people.elementAtOrNull(1);
    final offset = _offset ?? Offset.zero;
    return CallbackShortcuts(
      bindings: person == null
          ? {}
          : {
              const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
                  _decide(person, yes: false),
              const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
                  _decide(person, yes: true),
              const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                  _details(person),
              const SingleActivator(LogicalKeyboardKey.backspace): () =>
                  _dating.undo(Mode.tonight),
            },
      child: Focus(
        autofocus: true,
        child: Column(
          children: [
            _Availability(dating: _dating),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
                child: person == null
                    ? const EmptyHint(
                        icon: Icons.nights_stay_outlined,
                        text: 'Für heute hast du alle gesehen',
                      )
                    : Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 480),
                          child: Stack(
                            clipBehavior: Clip.none,
                            fit: StackFit.expand,
                            children: [
                              if (next != null)
                                Transform.scale(
                                  scale:
                                      0.95 +
                                      0.05 *
                                          min(1, offset.dx.abs() / _threshold),
                                  child: _Card(
                                    key: ValueKey(next.id),
                                    dating: _dating,
                                    person: next,
                                  ),
                                ),
                              GestureDetector(
                                onPanUpdate: _busy
                                    ? null
                                    : (d) => setState(
                                        () => _offset =
                                            (_offset ?? Offset.zero) + d.delta,
                                      ),
                                onPanEnd: _busy
                                    ? null
                                    : (d) {
                                        final speed =
                                            d.velocity.pixelsPerSecond.dx;
                                        final reach =
                                            (_offset?.dx ?? 0) + speed * 0.12;
                                        reach.abs() > _threshold
                                            ? _decide(person, yes: reach > 0)
                                            : _fly(Offset.zero);
                                      },
                                child: Transform.translate(
                                  offset: offset,
                                  child: Transform.rotate(
                                    angle: offset.dx / 1800,
                                    child: _Card(
                                      key: ValueKey(person.id),
                                      dating: _dating,
                                      person: person,
                                      lean: offset.dx / _threshold,
                                      onDetails: () => _details(person),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
              ),
            ),
            if (_dating.held case final held?)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: EmojiText(
                  'Ja an ${held.profile.name}, noch nicht gesendet',
                  key: const Key('dating-held'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: skin.textMuted, fontSize: 13),
                ),
              )
            else
              const SizedBox(height: 22),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
              child: SafeArea(
                top: false,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _RoundButton(
                      key: const Key('dating-undo'),
                      icon: Icons.undo,
                      label: 'Letzten zurückholen',
                      size: 48,
                      color: skin.textMuted,
                      onTap: !_dating.canUndo(Mode.tonight)
                          ? null
                          : () => _dating.undo(Mode.tonight),
                    ),
                    const SizedBox(width: 18),
                    _RoundButton(
                      key: const Key('dating-pass'),
                      icon: Icons.close,
                      label: 'Nein',
                      size: 64,
                      color: skin.text,
                      onTap: person == null
                          ? null
                          : () => _decide(person, yes: false),
                    ),
                    const SizedBox(width: 18),
                    _RoundButton(
                      key: const Key('dating-like'),
                      icon: Icons.favorite,
                      label: 'Ja',
                      size: 64,
                      color: skin.onAccent,
                      fill: skin.accent,
                      onTap: person == null
                          ? null
                          : () => _decide(person, yes: true),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _details(Person person) => openPage<void>(
    context,
    Mode.tonight,
    PersonPage(dating: _dating, person: person),
  );
}

/// „Heute Abend habe ich Zeit“: gilt bis sechs Uhr früh.
class _Availability extends StatelessWidget {
  const _Availability({required this.dating});

  final DatingController dating;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final me = dating.profile(Mode.tonight);
    final on = me.isAvailableNow(dating.now);
    final others = dating
        .fresh(Mode.tonight)
        .where((p) => p.fit.availableNow)
        .length;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SwitchListTile(
            key: const Key('dating-available'),
            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
            value: on,
            onChanged: (value) =>
                attempt(context, () => dating.setAvailable(value)),
            title: const Text(
              'Heute Abend habe ich Zeit',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(switch (others) {
              0 => 'Du stehst dann bei anderen vorn',
              1 => '1 Person hat heute auch Zeit',
              _ => '$others Personen haben heute auch Zeit',
            }, style: TextStyle(color: skin.textMuted)),
          ),
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.size,
    required this.color,
    required this.onTap,
    this.fill,
  });

  final IconData icon;
  final String label;
  final double size;
  final Color color;
  final Color? fill;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: onTap == null ? 0.35 : 1,
    child: Tooltip(
      message: label,
      child: Material(
        color: fill ?? context.skin.surfaceRaised,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox.square(
            dimension: size,
            child: Icon(
              icon,
              size: size * 0.46,
              color: color,
              semanticLabel: label,
            ),
          ),
        ),
      ),
    ),
  );
}

class _Card extends StatefulWidget {
  const _Card({
    super.key,
    required this.dating,
    required this.person,
    this.lean = 0,
    this.onDetails,
  });

  final DatingController dating;
  final Person person;

  /// Wie weit gewischt ist: ab 1 heißt es ja, ab -1 nein.
  final double lean;
  final VoidCallback? onDetails;

  @override
  State<_Card> createState() => _CardState();
}

class _CardState extends State<_Card> {
  int _photo = 0;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final p = widget.person.profile;
    final fit = widget.person.fit;
    final count = widget.person.photos.length;
    final shared = {for (final i in fit.sharedIntents) i.toLowerCase()};
    const white = Color(0xFFFFFFFF);
    return LayoutBuilder(
      builder: (context, box) => GestureDetector(
        onTapUp: (d) {
          final forward = d.localPosition.dx > box.maxWidth / 3;
          setState(
            () => _photo = (_photo + (forward ? 1 : -1)).clamp(0, count - 1),
          );
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(skin.cardRadius + 6),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: skin.surface),
              ProfilePhoto(
                host: widget.dating.host,
                person: widget.person,
                index: _photo,
              ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0, 0.16, 0.48, 1],
                    colors: [
                      Color(0x73000000),
                      Color(0x00000000),
                      Color(0x00000000),
                      Color(0xE6000000),
                    ],
                  ),
                ),
              ),
              if (count > 1)
                Positioned(
                  left: 14,
                  right: 14,
                  top: 12,
                  child: Row(
                    children: [
                      for (var i = 0; i < count; i++)
                        Expanded(
                          child: Container(
                            height: 4,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              color: white.withValues(
                                alpha: i == _photo ? 1 : 0.4,
                              ),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              Positioned(
                left: 20,
                right: 20,
                bottom: 20,
                child: DefaultTextStyle.merge(
                  style: const TextStyle(color: white),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (fit.availableNow)
                        Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFC44D),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Text(
                            'Hat heute Zeit',
                            style: TextStyle(
                              color: Color(0xFF2A1700),
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      Row(
                        children: [
                          Expanded(
                            child: EmojiText(
                              '${p.name}, ${p.age}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 32,
                                height: 1.1,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.5,
                                color: white,
                              ),
                            ),
                          ),
                          if (widget.onDetails != null)
                            IconButton(
                              key: const Key('dating-details'),
                              tooltip: 'Profil ansehen',
                              onPressed: widget.onDetails,
                              icon: const Icon(Icons.info_outline),
                              color: white,
                            ),
                        ],
                      ),
                      Text(distanceLabel(fit.km)),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final i in p.intents.take(5))
                            _NightTag(i, on: shared.contains(i.toLowerCase())),
                          for (final l in p.limits.take(2))
                            _NightTag(l, icon: Icons.block),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (widget.lean.abs() > 0.15)
                Align(
                  alignment: widget.lean > 0
                      ? const Alignment(-0.75, -0.7)
                      : const Alignment(0.75, -0.7),
                  child: Opacity(
                    opacity: widget.lean.abs().clamp(0, 1),
                    child: Icon(
                      widget.lean > 0 ? Icons.favorite : Icons.close,
                      size: 96,
                      color: widget.lean > 0 ? skin.accent : white,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NightTag extends StatelessWidget {
  const _NightTag(this.label, {this.icon, this.on = false});

  final String label;
  final IconData? icon;

  /// Beide suchen das.
  final bool on;

  @override
  Widget build(BuildContext context) {
    final color = on ? context.skin.onAccent : const Color(0xFFFFFFFF);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: on ? context.skin.accent : const Color(0x3DFFFFFF),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: EmojiText(
              label,
              style: TextStyle(
                color: color,
                fontSize: 14,
                fontWeight: on ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
