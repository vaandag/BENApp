# BENApp V204 — Profile refinement

Branch: `ui/ben-design-system-v1`

## Profile layout

- Retains the established dark map backdrop, profile header and pin-density indicator.
- Simplifies the header actions to profile settings and notifications; the community entry remains available inside profile settings.
- Gives the bottom profile panel a little more room for the map and calmer snap points.
- Replaces the centered biography block with a clear, left-aligned About card.
- Removes the duplicate horizontal metric chips and keeps one four-value statistics row: personal memories, located pins, followers and following.
- Keeps the memory routes, map pins, badges and profile sharing sections.
- Reduces route/pin card heights and removes redundant vertical gaps.
- Makes the profile options sheet scrollable on smaller screens.
- Corrects the memory total: it now counts the current user's memories (and local drafts with no owner ID), not everyone in the discover feed.

## Preserved behavior

- Avatar selection and upload.
- Profile name and biography editing.
- Profile share and username copy actions.
- Profile theme selection.
- Notifications, community, admin moderation, trust and safety, account deletion and logout.
- Route and memory detail navigation.
- Existing profile map presentation and pin-density indicator.

## Verification notes

- This is a UI refinement of the profile screen only.
- The active BEN World 3D map and its V203 viewport-discovery shelf are not modified.
- Device-level iOS and Android review is still required after the GitHub Actions checks pass.
