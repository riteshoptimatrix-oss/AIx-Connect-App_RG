import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../navigation/presentation/widgets/under_development_view.dart';

class MapPage extends StatelessWidget {
  const MapPage({super.key, this.initialAreaFilter});

  final String? initialAreaFilter;

  @override
  Widget build(BuildContext context) {
    return UnderDevelopmentView(
      title: 'Map',
      icon: Icons.map_outlined,
      accentColor: AppColors.ceruleanAccent,
      footer: initialAreaFilter != null && initialAreaFilter!.isNotEmpty
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.surfaceSubtle,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Selected filter: $initialAreaFilter',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            )
          : null,
    );
  }
}
