import 'package:flutter/material.dart';

/// Le contrôleur suit la durée de vie de la route, sans minuterie différée.
class AnnotationDialog extends StatefulWidget {
  final String initial;
  const AnnotationDialog({super.key, this.initial = ''});
  @override
  State<AnnotationDialog> createState() => _AnnotationDialogState();
}

class _AnnotationDialogState extends State<AnnotationDialog> {
  late final input = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Annotation'),
    content: TextField(
      controller: input,
      autofocus: true,
      maxLength: 160,
      maxLines: 3,
      decoration: const InputDecoration(labelText: 'Texte du tracé'),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
      FilledButton(
        onPressed: () {
          if (input.text.trim().isNotEmpty) {
            Navigator.pop(context, input.text.trim());
          }
        },
        child: const Text('Enregistrer'),
      ),
    ],
  );
}
