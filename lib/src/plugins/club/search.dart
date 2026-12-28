import 'package:material_ui/material_ui.dart';

/// Ob [name] zum Gesuchten passt.
bool matches(String name, String search) =>
    name.toLowerCase().contains(search.trim().toLowerCase());

/// Sucht in einer Liste von Personen. Bei wenigen gibt es nichts zu suchen.
class PersonSearch extends StatelessWidget {
  const PersonSearch({super.key, required this.count, required this.onChanged});

  static const _few = 10;

  final int count;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => count <= _few
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: TextField(
            key: const Key('person-search'),
            onChanged: onChanged,
            decoration: const InputDecoration(
              labelText: 'Name suchen',
              prefixIcon: Icon(Icons.search),
            ),
          ),
        );
}
