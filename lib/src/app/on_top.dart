import 'package:material_ui/material_ui.dart';

/// Ob über dieser Seite kein Fenster offen ist. Die Seiten liegen in einem
/// eigenen Navigator, Fenster darüber im äußeren, deshalb zählen beide. Erst beim
/// Ereignis fragen: Der Aufbau einer Seite erfährt vom äußeren nichts.
bool isOnTop(BuildContext context) =>
    (ModalRoute.of(context)?.isCurrent ?? true) &&
    (ModalRoute.of(Navigator.of(context).context)?.isCurrent ?? true);
