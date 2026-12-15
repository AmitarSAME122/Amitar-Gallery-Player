# Localization guide

The app supports Persian (`fa_IR`) and English (`en_US`). Persian is the default and uses RTL layout; English uses LTR layout. The same language setting is available in the top header and Settings page.

## Media-scoped player strings

Image, video and audio controls use their own localized labels and descriptions. Shared playback and library controls are translated once and reused only where they are applicable.

## Required rules

1. Use `AppController.t(persian, english)` for user-visible strings, status messages, errors, tooltips and dialog text.
2. Do not concatenate language-specific fragments; translate the complete sentence so word order and punctuation remain correct.
3. Use `Directionality` from the active app locale. Keep icons and media timeline direction intentional; not every visual timeline should reverse with text.
4. Use `EdgeInsetsDirectional`, `AlignmentDirectional`, `TextAlign.start/end` and directional navigation patterns for layout.
5. Provide a tooltip or semantic label for icon-only controls in both languages.
6. Keep identifiers, file paths, codec names, URLs and command-line flags unchanged. Translate their surrounding explanation only.
7. Test long Persian and English labels at compact and wide breakpoints; avoid clipping and overflow.

## Flutter localization wiring

The application imports its Material widgets and `MaterialApp` from `package:material_ui/material_ui.dart`. `GlobalMaterialLocalizations.delegates` provides the Material, Widgets and Cupertino localizations for `fa_IR` and `en_US`; a root `MaterialUiCompatibilityBridge` supports older plugin subtrees. Do not combine the new Material package with legacy Material delegates or legacy first-party widget imports.

## Flutter 3.50+ standalone Material migration and cross-platform compatibility

The app's own widgets, `MaterialApp`, `ThemeData` and Material localization types must all come from `package:material_ui/material_ui.dart`. Do **not** import `package:flutter/material.dart` for the application shell while registering `GlobalMaterialLocalizations.delegates` from `material_ui`: these are distinct type libraries, so the legacy `PopupMenuButton` can fail with `No MaterialLocalizations found` even when a delegate list appears to be configured.

Some plugins and editor subtrees may still use the legacy SDK Material library. The root `MaterialApp.builder` therefore wraps the complete Navigator subtree in `MaterialUiCompatibilityBridge`. This is intentionally app-wide so routes, dialogs, popup menus, and plugin overlays receive the matching legacy `ThemeData` and `MaterialLocalizations` on Web, Android, iOS, Windows, Linux and macOS. Keep `GlobalMaterialLocalizations.delegates` and the supported `fa_IR` / `en_US` locales on both the normal app root and startup-failure app. Do not mix the deprecated `flutter_localizations` Material delegates with `material_ui` delegates.

Regression coverage belongs in `test/material_localizations_test.dart`: one test for standalone Material widgets, and one for legacy plugin widgets under the app-wide compatibility bridge. Remove the bridge only after every legacy plugin dependency has migrated to `material_ui`.

## Surface preference key

The persisted surface-material preference uses the stable key `agp.surface`; its display name is localized, while the stored enum value remains language-independent.

## Review checklist

- Header language toggle updates all tabs, menus, dialogs and floating player tools.
- Settings language control reflects the same controller value.
- Persian uses RTL; English uses LTR.
- Snackbars, errors, tooltips, empty states, export sheets and About page are bilingual.
- Number, duration, file size and codec tokens remain readable in either direction.
