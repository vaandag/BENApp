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
    expect(theme.listTileTheme.iconColor, BenTokens.cyan);
    expect(theme.progressIndicatorTheme.color, BenTokens.cyan);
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
      'lib/screens/ben_3d_map_screen.dart':
          'Immersive map renderer owns the map canvas and floating overlays.',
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
      'lib/screens/ben_3d_map_screen.dart':
          'Immersive map canvas owns its viewport and floating controls.',
      'lib/screens/ben_particle_splash_screen.dart':
          'Standalone animated startup experience.',
      'lib/screens/ben_splash_screen.dart':
          'Standalone animated startup experience.',
      'lib/screens/splash_screen.dart':
          'Legacy standalone startup experience pending cleanup.',
      'lib/screens/map_screen.dart':
          'Deprecated legacy map compatibility widget; the app host uses the active map surface.',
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

  test('feature card modules share the BEN surface foundation', () {
    final profile = File('lib/screens/profile_screen.dart').readAsStringSync();
    final world = File('lib/screens/world_discovery_hub_screen.dart').readAsStringSync();
    final clans = File('lib/screens/clan_hub_screen.dart').readAsStringSync();
    final activities = File('lib/screens/clan_activities_screen.dart').readAsStringSync();
    final memoryCard = File('lib/widgets/memory_card.dart').readAsStringSync();
    final home = File('lib/screens/home_screen.dart').readAsStringSync();

    expect(profile, contains('BenSurface('));
    expect(world, contains('BenSurface('));
    expect(clans, contains('BenSurface('));
    expect(activities, contains('BenSurface('));
    expect(memoryCard, contains('BenSurface('));
    expect(home, contains('BenSurface('));
    expect(home, contains('semanticLabel:'));
  });

  test('primary top bar exposes map tools and profile sections by context', () {
    final main = File('lib/screens/main_screen.dart').readAsStringSync();
    final map = File('lib/screens/ben_3d_map_screen.dart').readAsStringSync();
    final profile = File('lib/screens/profile_screen.dart').readAsStringSync();

    expect(main, contains('Widget _mapTopBar()'));
    expect(main, contains('Widget _profileTopBar()'));
    expect(main, contains('_selectedIndex == 1) return _mapTopBar()'));
    expect(main, contains('_selectedIndex == 4) return _profileTopBar()'));
    expect(main, contains("_profileSectionChip('Anılar'"));
    expect(main, contains("_profileSectionChip('Harita'"));
    expect(main, contains("_profileSectionChip('Gelişim'"));
    expect(map, contains('setToolbarContentFilter'));
    expect(map, contains('openMapLayersFromToolbar'));
    expect(map, contains('toggleStreetModeFromToolbar'));
    expect(map, contains('locateUserFromToolbar'));
    expect(profile, isNot(contains('_profileSectionSelector')));
    expect(profile, contains('_showConnections(showFollowers: true)'));
    expect(profile, contains('_showConnections(showFollowers: false)'));
    expect(profile, isNot(contains('GÖRÜNÜM')));
  });

  testWidgets('BEN surface respects compact width and large text scaling',
      (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: BenSurface(
              radius: const BorderRadius.all(Radius.circular(BenTokens.radiusMd)),
              customDecoration: const BoxDecoration(
                color: BenTokens.panel,
                borderRadius: BorderRadius.all(Radius.circular(BenTokens.radiusMd)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  Text('BEN World içerik kartı'),
                  SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Chip(label: Text('Profil')),
                      Chip(label: Text('Kulüp etkinlikleri')),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(BenSurface), findsOneWidget);
    expect(tester.takeException(), isNull);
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
