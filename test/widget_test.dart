import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:benapp/app.dart';
import 'package:benapp/screens/ben_particle_splash_screen.dart';

const _secureStorageChannel =
    MethodChannel('plugins.it_nomads.com/flutter_secure_storage');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_secureStorageChannel, (call) async => null);
  });

  testWidgets('BENApp shows the minimal turquoise BEN loading screen',
      (tester) async {
    await tester.pumpWidget(const BENApp());
    expect(find.byType(MaterialApp), findsOneWidget);
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.title, 'BEN');
    expect(find.byType(BENParticleSplashScreen), findsOneWidget);
    expect(find.text('BEN APP.'), findsOneWidget);
    expect(find.byKey(const ValueKey('ben-startup-label')), findsOneWidget);
    expect(find.byKey(const ValueKey('ben-loading-track')), findsOneWidget);

    // The Flutter overlay must match the native turquoise launch screen and
    // must not flash the yellow logo between launch and the first app page.
    expect(find.byKey(const ValueKey('ben-startup-logo')), findsNothing);
    expect(find.byType(Image), findsNothing);

    final label = tester.widget<Text>(
      find.byKey(const ValueKey('ben-startup-label')),
    );
    expect(label.style?.color, const Color(0xFF35D6C0));
    expect(label.style?.fontSize, 10);
    expect(label.style?.fontWeight, FontWeight.w900);

    final splash = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(splash.backgroundColor, const Color(0xFF07110F));
  });

  testWidgets('loading bar advances during session restore and completes when ready',
      (tester) async {
    var finished = false;
    await tester.pumpWidget(
      MaterialApp(
        home: BENParticleSplashScreen(
          isReady: false,
          onFinished: () => finished = true,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 900));
    final loading = tester.widget<LinearProgressIndicator>(
      find.byKey(const ValueKey('ben-loading-progress')),
    );
    expect(loading.value, greaterThan(0.20));
    expect(loading.value, lessThan(0.92));
    expect(loading.valueColor!.value, Colors.white);
    expect(finished, isFalse);

    await tester.pumpWidget(
      MaterialApp(
        home: BENParticleSplashScreen(
          isReady: true,
          onFinished: () => finished = true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    final complete = tester.widget<LinearProgressIndicator>(
      find.byKey(const ValueKey('ben-loading-progress')),
    );
    expect(complete.value, 1);
    expect(finished, isTrue);
  });
}
