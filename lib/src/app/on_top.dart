import 'package:material_ui/material_ui.dart';

/// Ob über dieser Seite kein Fenster offen ist. Die Seiten liegen in einem
/// eigenen Navigator, Fenster darüber im äußeren, deshalb zählen beide.
bool isOnTop(BuildContext context) =>
    (ModalRoute.of(context)?.isCurrent ?? true) &&
    (ModalRoute.of(Navigator.of(context).context)?.isCurrent ?? true);
