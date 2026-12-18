import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';

class CardSidePickerCard extends StatelessWidget {
  const CardSidePickerCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.isRequired,
    required this.imageBytes,
    required this.filename,
    required this.isBusy,
    this.showCameraButton = true,
    required this.onCameraTap,
    required this.onGalleryTap,
    required this.onRemoveTap,
  });

  final String title;
  final String subtitle;
  final bool isRequired;
  final Uint8List? imageBytes;
  final String? filename;
  final bool isBusy;
  final bool showCameraButton;
  final VoidCallback onCameraTap;
  final VoidCallback onGalleryTap;
  final VoidCallback onRemoveTap;

  @override
  Widget build(BuildContext context) {
    final hasImage = imageBytes != null;

    return Material(
      color: AppColors.surfaceWhite,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: hasImage
              ? AppColors.indigoPrimary.withValues(alpha: 0.45)
              : AppColors.borderLight,
          width: hasImage ? 1.5 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: (isRequired
                            ? AppColors.magentaRose
                            : AppColors.ceruleanAccent)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    isRequired ? 'Required' : 'Optional',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: isRequired
                          ? AppColors.magentaRose
                          : AppColors.ceruleanAccent,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 14),
            if (hasImage) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  height: 170,
                  color: AppColors.surfaceSubtle,
                  child: Image.memory(
                    imageBytes!,
                    fit: BoxFit.contain,
                    width: double.infinity,
                    errorBuilder: (_, _, _) => const Center(
                      child: Icon(
                        Icons.broken_image_outlined,
                        color: AppColors.textMuted,
                        size: 36,
                      ),
                    ),
                  ),
                ),
              ),
              if (filename != null) ...[
                const SizedBox(height: 8),
                Text(
                  filename!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (showCameraButton)
                    OutlinedButton.icon(
                      onPressed: isBusy ? null : onCameraTap,
                      icon: const Icon(Icons.camera_alt_outlined, size: 17),
                      label: const Text('Retake'),
                    ),
                  OutlinedButton.icon(
                    onPressed: isBusy ? null : onGalleryTap,
                    icon: const Icon(Icons.photo_library_outlined, size: 17),
                    label: const Text('Replace'),
                  ),
                  TextButton.icon(
                    onPressed: isBusy ? null : onRemoveTap,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.error,
                    ),
                    icon: const Icon(Icons.delete_outline_rounded, size: 17),
                    label: const Text('Remove'),
                  ),
                ],
              ),
            ] else ...[
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 22,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.borderLight),
                ),
                child: Column(
                  children: [
                    Icon(
                      Icons.add_photo_alternate_outlined,
                      size: 34,
                      color: isRequired
                          ? AppColors.indigoPrimary
                          : AppColors.ceruleanAccent,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      isRequired
                          ? 'Capture or upload the front of the card'
                          : 'Skip if there is no back side',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      alignment: WrapAlignment.center,
                      children: [
                        if (showCameraButton)
                          ElevatedButton.icon(
                            onPressed: isBusy ? null : onCameraTap,
                            style: ElevatedButton.styleFrom(
                              minimumSize: const Size(0, 40),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                            ),
                            icon: const Icon(
                              Icons.camera_alt_outlined,
                              size: 17,
                            ),
                            label: const Text('Camera'),
                          ),
                        ElevatedButton.icon(
                          onPressed: isBusy ? null : onGalleryTap,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: showCameraButton
                                ? AppColors.surfaceWhite
                                : AppColors.indigoPrimary,
                            foregroundColor: showCameraButton
                                ? AppColors.indigoPrimary
                                : Colors.white,
                            side: showCameraButton
                                ? const BorderSide(
                                    color: AppColors.indigoPrimary,
                                  )
                                : null,
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                          ),
                          icon: const Icon(
                            Icons.photo_library_outlined,
                            size: 17,
                          ),
                          label: Text(
                            showCameraButton ? 'Gallery' : 'Upload from Gallery',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
