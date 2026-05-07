import 'package:Cephal/components/expendable_fab.dart';

import 'package:flutter/material.dart';

class CephalFab extends StatelessWidget {
  final bool isVisible;
  final VoidCallback onAddNote;
  final VoidCallback onPickImage;
  final VoidCallback onPickPdf;

  const CephalFab({
    super.key,
    required this.isVisible,
    required this.onAddNote,
    required this.onPickImage,
    required this.onPickPdf,
  });

  @override
  Widget build(BuildContext context) {
    if (!isVisible) return const SizedBox.shrink();

    return CephalExpandableFab(
      distance: 100,
      children: [
        ActionButton(
          icon: const Icon(Icons.note_add_outlined),
          onPressed: onAddNote,
        ),
        ActionButton(
          icon: const Icon(Icons.image_outlined),
          onPressed: onPickImage,
        ),
        ActionButton(
          icon: const Icon(Icons.picture_as_pdf_outlined),
          onPressed: onPickPdf,
        ),
      ],
    );
  }
}
