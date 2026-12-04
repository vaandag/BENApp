# BENApp V205 — Profile and BEN World alignment

Branch: `ui/ben-design-system-v1`

## Profile presentation
- Restores the biography to a centered presentation and removes the visible “Hakkında” heading.
- Keeps the biography's saved typography and color options; edit affordance appears only while editing.
- Uses the same turquoise accent family as the primary 3D BEN World map.
- Preserves the dark map backdrop, avatar/name header, settings and notification actions, and rising dark teal information panel.
- Keeps a single compact statistics row for memories, located pins, followers and following.
- Loads the current user's own memory feed (up to the latest 100 server records) and merges locally pending drafts; other users' discover-feed memories do not inflate personal totals.
- Keeps the route, pin, badge, share, profile edit, account, safety, and logout entry points.

## Profile map preview
- The profile's background map is a passive visual preview, not a second map-navigation experience. The main BEN World map remains the app's sole interactive map and is still 3D MapLibre.
- The preview uses the same `MemoryGridLayout` engine as the main 3D map: closely located pins are laid out consistently and dense cells become count markers.
- Original GPS coordinates are never modified.
- Tapping an individual preview pin opens its memory; tapping a dense marker opens the memories in that cell.
- The “Kişisel Harita” preview action switches to the primary 3D BEN World map.
- The preview is tinted to match the 3D world's dark teal roads and turquoise pin language.

## Memory collections and cards
- Route cards open a list of the day's memories instead of silently opening only the first item.
- Pin cards display a meaningful memory title or content label instead of raw coordinates.
- Local and protected remote photo media can be used as route and pin-card covers; remote media uses the configured BEN API origin and existing authorization headers.

## Preserved behavior
- Avatar selection and upload; username and biography editing.
- Profile sharing and username copy.
- Theme selection, notifications, community, admin moderation, safety, account deletion, and logout.
- Memory detail navigation.
- Main 3D map and its discovery shelf/spatial layout are not otherwise modified.

## Verification
- GitHub Actions CI checks Flutter analysis and Flutter tests.
- iOS SideStore IPA still requires a separate manual `workflow_dispatch` after CI succeeds.
- Real-device iOS review remains necessary for final visual and native MapLibre verification.
