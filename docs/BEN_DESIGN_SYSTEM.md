# BEN Design System

Status: active implementation contract for `ui/ben-design-system-v1`.

The purpose of this document is to keep every BEN screen visually coherent. A new screen must extend the existing system; it must not introduce a parallel color palette, page shell, navigation bar, typography scale, or component style.

## 1. Single sources of truth

- `lib/core/theme/app_tokens.dart` is the source of truth for brand colors, semantic colors, surface colors, spacing, radii, borders, and motion durations.
- `lib/core/theme/app_theme.dart` defines the application-wide Material theme, including text styles, cards, inputs, buttons, chips, sheets, dialogs, and navigation.
- `lib/widgets/ben_page_scaffold.dart` is the only page-shell implementation for ordinary pushed routes.
- `lib/widgets/ben_app_bar.dart` is the standard page header.
- `lib/widgets/ben_secondary_bottom_nav.dart` is the shared five-item BEN navigation used by ordinary secondary routes.
- `lib/widgets/ben_surface.dart` provides reusable BEN surfaces, section titles, and icon buttons.
- `lib/widgets/ben_state_panel.dart` provides shared empty, unavailable, and recoverable-error states with contextual actions.
- `lib/widgets/ben_state_panel.dart` provides the standard empty/error state layout and recoverable retry action.
- `lib/widgets/ben_button.dart` provides standard primary, secondary, ghost, and danger actions.
- `lib/core/navigation/ben_page_transitions.dart` and the BEN navigation helpers own page transitions and navigation conventions.

Do not duplicate these definitions inside individual screens. When a design value needs to change globally, change its canonical token or theme definition.

## 2. Brand and visual language

- The app uses the BEN dark visual language: deep night backgrounds, layered navy/teal panels, and restrained glass surfaces.
- Cyan/turquoise is the primary interactive accent. It is used for active controls, focus, selected navigation, and key emphasis.
- Gold is reserved for memory/achievement and warning emphasis. Danger and success must use their semantic tokens.
- Shared cards and surfaces use the common radius, border, shadow, and spacing tokens. Avoid one-off gradients, glows, outlines, and corner radii.
- Text hierarchy comes from the app text theme. Use theme text styles and modify only the semantic emphasis needed by the screen.
- Motion uses the shared durations and curves. Avoid unrelated per-screen animation timings for common interactions.

Feature-specific colors are allowed only when they communicate real content (for example a user's own selected profile text color or a map's data visualization). Such colors must not replace the shared app chrome or general component palette.

## 3. Rules for page routes

Every ordinary full-page destination must:

1. Return `BENPageScaffold`, not a raw Flutter `Scaffold`.
2. Use `BENAppBar` for its standard top header.
3. Use the shared bottom navigation by default. Hide it only for a focused sub-flow that should not display global navigation, such as an editor or a dedicated full-screen experience.
4. Use the app theme and `BenTokens` for screen-level backgrounds, spacing, and semantic colors.
5. Use common BEN components for cards, buttons, section titles, notices, and icon actions wherever the component already exists.

A screen must not create its own bottom navigation or independently redefine the global header. Do not nest `BENPageScaffold` inside another page shell.

## 4. Rules for embedded content and immersive experiences

Not every widget is a page. Bottom sheets, chat panels, tab contents, cards, and embedded feature panels should not create a second page shell. They must use shared BEN surfaces, tokens, typography, and interaction components.

The following Scaffold owners are explicit exceptions in the current app:

- `lib/widgets/ben_page_scaffold.dart`: the shared shell itself.
- `lib/widgets/ben_memory_tree.dart`: dedicated full-screen memory-tree experience with its own immersive backdrop and focused header.
- `lib/screens/main_screen.dart`: global five-tab application host.
- `lib/screens/home_screen.dart`: embedded Home destination hosted by MainScreen.
- `lib/screens/map_screen.dart`: primary normal FlutterMap tab surface, hosted by MainScreen.
- `lib/screens/ben_particle_splash_screen.dart`, `lib/screens/ben_splash_screen.dart`, and `lib/screens/splash_screen.dart`: standalone splash implementations.

These exceptions are not a general permission for new pages to use raw Scaffold. If the map implementation or splash architecture changes, update this list and its contract test together. A bottom sheet or embedded widget does not qualify as a page-shell exception merely because it looks different.

The route-module contract also requires every Dart screen under `lib/screens/` to construct `BENPageScaffold`, unless it is one of these deliberately non-route modules:

- `main_screen.dart`: the global tab host.
- `map_screen.dart`: primary FlutterMap tab surface, not a pushed page route.
- `ben_particle_splash_screen.dart`, `ben_splash_screen.dart`, and `splash_screen.dart`: standalone startup experiences.
- `map_screen.dart`: primary normal FlutterMap destination hosted by the main tab shell.
- `memory_detail_screen.dart`: compatibility delegate to `MemoryFullscreenViewer`.
- `clan_activities_screen.dart`: an embedded panel hosted by the clan hub.
- `world_event_chat_screen.dart`: event chat bottom sheet.

These are explicit architectural roles, not templates for new screens. Any new standalone destination must use the shared shell. A new exception requires a clear architectural reason, documentation here, and a matching contract-test entry.

## 5. Adding a new screen

Before implementing a new destination:

- Decide whether it is a full page, an embedded feature, or an immersive surface.
- For a full page, begin with `BENPageScaffold` and `BENAppBar`.
- Use `BenTokens`, the app theme, `BenSurface`, `BenStatePanel`, `BenSectionTitle`, and `BenButton` before creating a new component.
- Repeated collection, clan activity, wallet, creator-earnings, and memory timeline cards should use `BenSurface`; media memories and the private journal may keep their content-specific visual treatments while sourcing palette values from semantic tokens.
- Use semantic color tokens instead of hard-coded brand colors.
- Reuse the established spacing, radius, typography, and motion scales.
- Use `BenStatePanel` for empty and recoverable error states so their surface, spacing, typography, and retry action remain consistent.
- Preserve existing navigation, content behavior, accessibility semantics, and loading/error/empty states.
- Add a reusable component to `lib/widgets` only when it solves a pattern shared by more than one feature. Keep feature-specific content in its feature module.

## 6. Automated design-system gate

The design-system contract is tested in:

```sh
flutter test test/ben_design_system_contract_test.dart
```

The contract currently checks that:

- production code does not construct raw Flutter AppBars;
- every standalone screen under `lib/screens/` uses the shared page shell or an explicit embedded/immersive exception;
- the main navigation mounts the normal `MapScreen`/`FlutterMap` path, not `Ben3DMapScreen`;
- the normal map keeps its event deep-link and place-search entry points;
- ordinary routes across the entire `lib/` tree use the shared page shell;
- only the documented Scaffold owners are exempt;
- the BEN theme uses the canonical palette;
- the shared shell supplies its standard app bar and bottom navigation;
- a focused page can explicitly hide the secondary navigation;
- the shared state panel is built on `BenSurface` and its contextual action works;
- feature-specific palettes such as private journal paper and translucent profile overlays come from named `BenTokens` rather than inline hex values.

The repository quality workflow also runs `flutter analyze` and the full `flutter test` suite. A UI change is not considered verified until the quality workflow for the latest branch head completes successfully.

When a legitimate new exception is required, document its reason here and add it to `test/ben_design_system_contract_test.dart` in the same change. Do not weaken or delete a contract merely to make a failing screen pass.

## 7. Current implementation note

The design-system contract and shared page shell are being adopted across existing screens incrementally. A screen passing the shell test does not automatically mean its internal cards, forms, content hierarchy, empty states, or motion have been visually audited. Those still need feature-level review and migration to shared components.

This document governs visual consistency only. It does not authorize changing the app's product scope, map engine, navigation model, or backend behavior.
