import 'package:flutter_test/flutter_test.dart';
import 'package:frontend/features/navigation/presentation/widgets/aix_bottom_nav_bar.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'AixBottomNavBar renders all 6 destinations without overflow on 320px and 390px viewports',
    (WidgetTester tester) async {
      int selectedIndex = 0;

      for (final width in const [320.0, 390.0]) {
        tester.view.physicalSize = Size(width, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (context, setState) {
                return Scaffold(
                  body: Center(child: Text('Tab $selectedIndex')),
                  bottomNavigationBar: AixBottomNavBar(
                    currentIndex: selectedIndex,
                    onDestinationSelected: (idx) {
                      setState(() => selectedIndex = idx);
                    },
                    destinations: const [
                      AixNavDestination(
                        label: 'Home',
                        icon: Icons.home_outlined,
                        selectedIcon: Icons.home_rounded,
                      ),
                      AixNavDestination(
                        label: 'Map',
                        icon: Icons.map_outlined,
                        selectedIcon: Icons.map_rounded,
                      ),
                      AixNavDestination(
                        label: 'Scan Card',
                        icon: Icons.document_scanner_outlined,
                        selectedIcon: Icons.document_scanner_rounded,
                      ),
                      AixNavDestination(
                        label: 'Contacts',
                        icon: Icons.contacts_outlined,
                        selectedIcon: Icons.contacts_rounded,
                      ),
                      AixNavDestination(
                        label: 'Connections',
                        icon: Icons.people_outline_rounded,
                        selectedIcon: Icons.people_rounded,
                        badgeCount: 12,
                      ),
                      AixNavDestination(
                        label: 'EventHub',
                        icon: Icons.event_note_outlined,
                        selectedIcon: Icons.event_note_rounded,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Home'), findsOneWidget);
        expect(find.text('Map'), findsOneWidget);
        expect(find.text('Scan Card'), findsOneWidget);
        expect(find.text('Contacts'), findsOneWidget);
        expect(find.text('Connections'), findsOneWidget);
        expect(find.text('EventHub'), findsOneWidget);
        expect(find.text('12'), findsOneWidget);

        await tester.tap(find.text('Connections'));
        await tester.pumpAndSettle();
        expect(selectedIndex, 4);
        expect(find.text('Tab 4'), findsOneWidget);

        await tester.tap(find.text('Scan Card'));
        await tester.pumpAndSettle();
        expect(selectedIndex, 2);
        expect(find.text('Tab 2'), findsOneWidget);
      }
    },
  );
}
