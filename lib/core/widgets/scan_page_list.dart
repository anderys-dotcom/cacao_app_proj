import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../app_spacing.dart';

/// Page controls never fetch images. Only the open action loads one page.
class ScanPageList extends StatelessWidget {
  const ScanPageList({
    super.key,
    required this.count,
    required this.open,
    this.sizeBytes,
    this.move,
    this.remove,
    this.retake,
    this.previewBytes,
  });
  final int count;
  final ValueChanged<int> open;
  final int Function(int)? sizeBytes;
  final void Function(int, int)? move;
  final ValueChanged<int>? remove, retake;
  final Uint8List Function(int)? previewBytes;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (var i = 0; i < count; i++)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: AppSpacing.small,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (previewBytes != null)
                  InkWell(
                    onTap: () => open(i),
                    child: Image.memory(
                      previewBytes!(i),
                      width: 64,
                      height: 80,
                      fit: BoxFit.cover,
                      semanticLabel: 'Preview page ${i + 1}',
                      errorBuilder: (_, _, _) =>
                          const Icon(Icons.broken_image_outlined),
                    ),
                  ),
                TextButton.icon(
                  onPressed: () => open(i),
                  icon: const Icon(Icons.image_outlined),
                  label: Text(
                    sizeBytes == null
                        ? 'Page ${i + 1}'
                        : 'Page ${i + 1} · ${(sizeBytes!(i) / 1000).ceil()} KB',
                  ),
                ),
              ],
            ),
            if (move != null && count > 1)
              Row(
                children: [
                  IconButton(
                    tooltip: 'Move page ${i + 1} up',
                    onPressed: i == 0 ? null : () => move!(i, i - 1),
                    icon: const Icon(Icons.arrow_upward),
                  ),
                  IconButton(
                    tooltip: 'Move page ${i + 1} down',
                    onPressed: i + 1 == count ? null : () => move!(i, i + 1),
                    icon: const Icon(Icons.arrow_downward),
                  ),
                ],
              ),
            if (retake != null || remove != null)
              Row(
                children: [
                  if (retake != null)
                    Expanded(
                      child: Tooltip(
                        message: 'Retake page ${i + 1}',
                        child: TextButton.icon(
                          onPressed: () => retake!(i),
                          icon: const Icon(Icons.camera_alt_outlined),
                          label: const Text('Retake'),
                        ),
                      ),
                    ),
                  if (remove != null)
                    Expanded(
                      child: Tooltip(
                        message: 'Remove page ${i + 1}',
                        child: TextButton.icon(
                          onPressed: () => remove!(i),
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('Remove'),
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
    ],
  );
}
