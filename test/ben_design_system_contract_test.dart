import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:benapp/core/theme/app_theme.dart';
import 'package:benapp/core/theme/app_tokens.dart';
import 'package:benapp/widgets/ben_app_bar.dart';
import 'package:benapp/widgets/ben_page_scaffold.dart';
import 'package:benapp/widgets/ben_secondary_bottom_nav.dart';
import 'package:benapp/widgets/ben_state_panel.dart';
import 'package:benapp/widgets/ben_surface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('BEN theme uses the canonical dark palette', () {
    final theme = AppTheme.dark();

    expect(theme.brightness, Brightness.dark);
    expect(theme.colorScheme.primary, BenTokens.cyan);
    expect(theme.colorScheme.secondary, BenTokens.gold);
    expect(theme.scaffoldBackgroundColor, BenTokens.night);
    expect(theme.colorScheme.surface, BenTokens.panel);
    expect(theme.colorScheme.onSurface, BenTokens.white);
  });

  test('the primary BEN map stays on the normal FlutterMap path', () {
    final mainSource = File('lib/screens/main_screen.dart').readAsStringSync();
    final mapSource = File('lib/screens/map_screen.dart').readAsStringSync();
    final entrypoint = File('lib/main.dart').readAsStringSync();
    final dependencies = File('pubspec.yaml').readAsStringSync();

    expect(mainSource, contains("import 'map_screen.dart';"));
    expect(mainSource, contains('MapScreen('));
    expect(mainSource, isNot(contains("ben_3d_map_screen.dart")));
    expect(mainSource, isNot(contains('Ben3DMapScreen(')));
    expect(mapSource, contains('FlutterMap('));
    expect(mapSource, contains('Future<void> openWorldEvent(int eventId)'));
    expect(mapSource, contains('void openPlaceSearch()'));
    expect(mapSource, contains('void submitPlaceSearch()'));
    expect(mapSource, contains('void closePlaceSearch()'));
    expect(entrypoint, isNot(contains('maplibre_gl')));
    expect(dependencies, isNot(contains('maplibre_gl:')));
    expect(File('lib/screens/ben_3d_map_screen.dart').existsSync(), isFalse);
  });

  test('production screens do not create raw Flutter AppBars', () {
    final rawAppBar = RegExp(r'\bAppBar\s*\(');
    final violations = <String>[];

    for (final entity in Directory('lib').listSync(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      if (rawAppBar.hasMatch(source)) {
        violations.add(entity.path);
      }
    }

    expect(
      violations,
      isEmpty,
      reason: 'Use BENAppBar for standard pages. Full-screen custom headers '
          'must use BEN shared surfaces and design tokens. Violations: ' +
          violations.join(', '),
    );
  });


  test('ordinary BEN routes must use the shared page shell', () {
    // Explicit Scaffold owners:
    // - BENPageScaffold is the one shared implementation for ordinary routes.
    // - MainScreen owns the global five-tab host; Home is embedded within it.
    // - The immersive map renderer owns its canvas and floating overlays.
    // - Splash screens are standalone launch experiences.
    const scaffoldExceptions = <String, String>{
      'lib/widgets/ben_page_scaffold.dart':
          'The shared page shell implementation owns the single Scaffold allowed for ordinary routes.',
      'lib/widgets/ben_memory_tree.dart':
          'Dedicated full-screen memory-tree experience uses a custom immersive backdrop and header, not an ordinary route shell.',
      'lib/screens/main_screen.dart':
          'Global five-tab application shell owns its own navigation.',
      'lib/screens/home_screen.dart':
          'Home is embedded inside MainScreen; another shell would nest navigation.',
      'lib/screens/ben_particle_splash_screen.dart':
          'Standalone animated brand splash.',
      'lib/screens/ben_splash_screen.dart':
          'Standalone brand splash.',
      'lib/screens/splash_screen.dart':
          'Standalone legacy splash pending cleanup.',
    };
    // Every standalone screen module must opt into the shared shell. The
    // exceptions below are embedded panels, compatibility delegates, or
    // deliberately immersive app experiences rather than ordinary routes.
    const screenShellExceptions = <String, String>{
      'lib/screens/main_screen.dart':
          'Global tab host owns the top-level application navigation.',
      'lib/screens/ben_particle_splash_screen.dart':
          'Standalone animated startup experience.',
      'lib/screens/ben_splash_screen.dart':
          'Standalone animated startup experience.',
      'lib/screens/splash_screen.dart':
          'Legacy standalone startup experience pending cleanup.',
      'lib/screens/map_screen.dart':
          'Primary normal FlutterMap tab surface is hosted by MainScreen, not a standalone page route.',
      'lib/screens/memory_detail_screen.dart':
          'Compatibility delegate that forwards the destination to MemoryFullscreenViewer.',
      'lib/screens/clan_activities_screen.dart':
          'Clan activities panel is embedded inside ClanHub and must not create a nested shell.',
      'lib/screens/world_event_chat_screen.dart':
          'Event-scoped chat is a bottom-sheet panel, not a page route.',
    };
    final screenShellViolations = <String>[];
    for (final entity in Directory('lib/screens').listSync(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(Platform.pathSeparator, '/');
      final source = entity.readAsStringSync();
      if (!source.contains('BENPageScaffold(') &&
          !screenShellExceptions.containsKey(path)) {
        screenShellViolations.add(path);
      }
    }
    for (final entry in screenShellExceptions.entries) {
      expect(
        File(entry.key).existsSync(),
        isTrue,
        reason: 'Review or remove obsolete screen-shell exception: ${entry.key}',
      );
    }
    expect(
      screenShellViolations,
      isEmpty,
      reason: 'Every standalone screen must use BENPageScaffold. Embedded, '
          'compatibility and immersive experiences require an explicit '
          'documented exception: ${screenShellViolations.join(', ')}',
    );

    final rawScaffold = RegExp(r'\bScaffold\s*\(');
    final violations = <String>[];

    for (final entity in Directory('lib').listSync(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path.replaceAll(Platform.pathSeparator, '/');
      final source = entity.readAsStringSync();
      final count = rawScaffold.allMatches(source).length;
      if (count == 0) continue;

      if (!scaffoldExceptions.containsKey(path)) {
        violations.add('$path ($count raw Scaffold constructors)');
      }
    }

    for (final entry in scaffoldExceptions.entries) {
      final file = File(entry.key);
      expect(file.existsSync(), isTrue,
          reason: 'Review or remove obsolete shell exception: ${entry.key}');
      if (file.existsSync()) {
        expect(
          rawScaffold.allMatches(file.readAsStringSync()).length,
          1,
          reason: '${entry.key}: ${entry.value}',
        );
      }
    }

    expect(
      violations,
      isEmpty,
      reason: 'Ordinary routes and feature pages under lib must use BENPageScaffold. '
          'Keep raw Scaffold only for documented app-shell/immersive exceptions: '
          '${violations.join(', ')}',
    );
  });

  testWidgets('BEN page shell can intentionally hide secondary navigation',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: BENPageScaffold(
          showBottomNavigation: false,
          body: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(BENPageScaffold), findsOneWidget);
    expect(find.byType(BENSecondaryBottomNav), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('BEN state panel uses shared surface and supports retry',
      (tester) async {
    var retried = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: BenStatePanel(
            icon: Icons.error_outline_rounded,
            title: 'İçerik yüklenemedi',
            message: 'Bağlantını kontrol edip yeniden deneyebilirsin.',
            actionLabel: 'Tekrar dene',
            onAction: () => retried = true,
            isError: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(BenStatePanel), findsOneWidget);
    expect(find.byType(BenSurface), findsOneWidget);
    expect(find.text('İçerik yüklenemedi'), findsOneWidget);
    await tester.tap(find.text('Tekrar dene'));
    await tester.pump();
    expect(retried, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('BEN page scaffold supplies shared app bar and bottom navigation',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: BENPageScaffold(
          appBar: BENAppBar(
            title: Text('BEN sayfa standardı'),
          ),
          body: const SizedBox.expand(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(BENPageScaffold), findsOneWidget);
    expect(find.byType(BENAppBar), findsOneWidget);
    expect(find.byType(BENSecondaryBottomNav), findsOneWidget);
    expect(find.text('BEN sayfa standardı'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
