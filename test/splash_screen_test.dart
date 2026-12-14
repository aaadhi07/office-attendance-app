import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rebs_hrms/presentation/screens/splash_screen.dart';

void main() {
  testWidgets('SplashScreen displays branding and transitions after duration', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SplashScreen(
          displayDuration: const Duration(milliseconds: 500),
          nextBuilder: (_) => const Scaffold(
            body: Center(child: Text('Next Destination')),
          ),
        ),
      ),
    );

    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('REBS HRMS'), findsOneWidget);
    expect(find.text('Attendance  •  Leave  •  Workforce'), findsOneWidget);
    expect(find.byIcon(Icons.work_history_rounded), findsOneWidget);
    expect(find.text('Next Destination'), findsNothing);

    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(find.text('Next Destination'), findsOneWidget);
    expect(find.text('REBS HRMS'), findsNothing);
  });
}
