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
    this.onCropTap,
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
  final VoidCallback? onCropTap;
  final VoidCallback onRemoveTap;

  @override
  Widget build(BuildContext context) {
    final hasImage = imageBytes != null;

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceWhite,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: hasImage
              ? AppColors.indigoPrimary.withValues(alpha: 0.45)
              : AppColors.borderLight.withValues(alpha: 0.75),
          width: hasImage ? 1.4 : 0.8,
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.indigoPrimary.withValues(alpha: 0.07),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 5,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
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
                        letterSpacing: -0.2,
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
                  borderRadius: BorderRadius.circular(18),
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
                        style: OutlinedButton.styleFrom(
                          shape: const StadiumBorder(),
                        ),
                        icon: const Icon(Icons.camera_alt_outlined, size: 17),
                        label: const Text('Retake'),
                      ),
                    OutlinedButton.icon(
                      onPressed: isBusy ? null : onGalleryTap,
                      style: OutlinedButton.styleFrom(
                        shape: const StadiumBorder(),
                      ),
                      icon: const Icon(Icons.photo_library_outlined, size: 17),
                      label: const Text('Replace'),
                    ),
                    if (onCropTap != null)
                      OutlinedButton.icon(
                        onPressed: isBusy ? null : onCropTap,
                        style: OutlinedButton.styleFrom(
                          shape: const StadiumBorder(),
                        ),
                        icon: const Icon(Icons.crop_rounded, size: 17),
                        label: const Text('Crop'),
                      ),
                    TextButton.icon(
                      onPressed: isBusy ? null : onRemoveTap,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.error,
                        shape: const StadiumBorder(),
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
                    color: AppColors.surfaceSubtle.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: AppColors.borderLight.withValues(alpha: 0.8),
                      width: 0.8,
                    ),
                  ),
                  child: Column(
                    children: [
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: (isRequired
                                  ? AppColors.indigoPrimary
                                  : AppColors.ceruleanAccent)
                              .withValues(alpha: 0.11),
                          border: Border.all(
                            color: (isRequired
                                    ? AppColors.indigoPrimary
                                    : AppColors.ceruleanAccent)
                                .withValues(alpha: 0.18),
                            width: 0.8,
                          ),
                        ),
                        child: Icon(
                          Icons.add_photo_alternate_outlined,
                          size: 26,
                          color: isRequired
                              ? AppColors.indigoPrimary
                              : AppColors.ceruleanAccent,
                        ),
                      ),
                      const SizedBox(height: 12),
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
                                minimumSize: const Size(0, 42),
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 18),
                                shape: const StadiumBorder(),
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
                                  ? BorderSide(
                                      color: AppColors.indigoPrimary
                                          .withValues(alpha: 0.6),
                                    )
                                  : null,
                              minimumSize: const Size(0, 42),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 18),
                              shape: const StadiumBorder(),
                            ),
                            icon: const Icon(
                              Icons.photo_library_outlined,
                              size: 17,
                            ),
                            label: Text(
                              showCameraButton
                                  ? 'Gallery'
                                  : 'Upload from Gallery',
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
      ),
    );
  }
}
