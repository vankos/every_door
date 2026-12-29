# Vibe mapping: adding points from photos

This fork of [Every Door](https://github.com/Zverik/every_door) adds photo
mapping: take a photo of a place, and an AI model suggests OSM tags for it,
then fills the fields of the detected preset.

## How it works

1. Tap the "+" button to add a point: the type chooser screen opens.
2. Tap the camera icon in the top right corner of the type chooser.
3. Choose "Take a photo" or "Open existing photos": the system picker
   allows selecting several photos at once.
4. On the next screen you can add more photos with the "+" tile: for
   example, one photo of the signboard with the name and another one with
   the opening hours. Tap a photo to view it full screen; remove it with
   the cross in its corner.
5. Optionally describe what to map on the photos (for example,
   "this is a pharmacy"). Right below the comment you can also switch the
   recognition model without opening the settings.
6. Tap "Recognize tags": all photos and the comment are sent to the
   [OpenRouter](https://openrouter.ai/) API. Recognition goes in two
   passes: first the model suggests the object type and main OSM tags,
   then the app detects the preset (the template) for that type and sends
   its field list to the model, so the model fills in the fields the user
   would normally see in the editor. While the model is working, a status
   bar shows the current step: "Determining the type…" and then
   "Filling in the fields…". The tags are put into a new point and the
   usual editor opens, with the field list detected from those tags.
7. Check and fix the tags as usual, then save the point.

## Configuration

Open "Settings" → "Photo mapping" → "OpenRouter API":

* **API key** — create one at https://openrouter.ai/keys.
  It is stored in the secure storage (Android Keystore, iOS keychain),
  not in plain preferences.
* **Image recognition model** — choose one of the suggested vision models
  (all of them support image input on OpenRouter):

  | Model | OpenRouter id | OpenRouter price per 1M tokens, input / output, USD | Estimate per 1000 objects | RF-OCRv2 score /100 |
  | --- | --- | --- | --- | --- |
  | Qwen3.8 Flash (default) | `qwen/qwen3.8-flash` | 0.15 / 0.47 | ≈ $0.84 | 62.93 |
  | Gemini 3.5 Flash-Lite | `google/gemini-3.5-flash-lite` | 0.30 / 2.50 | ≈ $2.45 | 71.17 |
  | Qwen4-35B-A3B | `qwen/qwen4-35b-a3b` | 0.06 / 0.36 | ≈ $0.42 | 66.56 |
  | Gemini 4 Hydrogen | `google/gemini-4-hydrogen` | 1.50 / 7.50 | ≈ $9.75 | 87.21 |

  The comparison is shown inside the opened model dropdown in both the
  settings and the photo mapping screen, so the closed picker stays compact
  on the photo screen. It lists the full model name and id, the estimated
  cost, the text-reading score, and marks the lowest price. Values live
  with the model in `lib/providers/ai_settings.dart`; missing metrics are
  simply not shown for a model that has none.

  Price estimate scenario: 4000 input + 500 output tokens in total across
  both recognition stages per object, for 1000 objects. Prices are an
  OpenRouter snapshot from 29.12.2026
  (https://openrouter.ai/models). Actual spending depends on the photos and
  the provider; this is not a per-photo tariff.

  Text-reading scores are `text.metrics.overall` from the external Roboflow
  RF-OCRv2 benchmark, effort high, 600 tasks, one run per model:
  https://github.com/roboflow/vlm-exam/blob/main/web/benchmark_summary.json
  (`generated_at` 2026-12-21T21:31:43Z), methodology
  https://github.com/roboflow/vlm-exam#mixed-text-benchmark. This is a
  photo text recognition test, not OSM tag accuracy; the app does not
  change any model parameters for it.

  Any other model id can be entered in the text field below the list;
  no cost or score is shown for a manual id. Previously saved model ids
  (including ones no longer in the suggested list) are kept as-is and are
  not migrated. The same model picker is available on the photo mapping
  screen itself, below the comment field.

Without an API key the camera button suggests opening the settings.

## Versioning

Versions are date-based, like in the other projects: `YYYY.MM.DD`, and the
git tag repeats it with a `v` prefix — `v2026.12.20`. A second release on
the same day gets a suffix: `v2026.12.20.1`, `v2026.12.20.2`, and so on.
There is no bump script, so a release means updating three places before
tagging:

* `pubspec.yaml` — `version: YYYY.MM.DD+YYYYMMDDNN` (the part after `+` is
  the Android `versionCode`: the date digits times 100 plus the release
  number of that day, e.g. `2026.12.20` → `2026122000`,
  `2026.12.20.1` → `2026122001`; it always grows from release to release
  and must stay below 2100000000).
* `lib/constants.dart` — `kAppVersion`, shown in "About", used for
  `User-Agent`, OSM changeset tags, and as the `presets.db` cache key.
* The git tag itself, e.g. `git tag v2026.12.20 && git push origin v2026.12.20`.

The tag is the source of truth for the build: the workflow takes the version
and the versionCode from its name (`--build-name`, `--build-number`), so a
mismatched `pubspec.yaml` only affects local builds, not the published APK.

## Releases

APKs are built on GitHub Actions (`.github/workflows/build-apk.yml`):

* **Manually**: Actions → "Build Android APK" → Run workflow,
  choose the flavor (`prod` by default). The APK is attached to the run
  as an artifact (kept for 60 days). The version is taken from
  `pubspec.yaml`.
* **By tag**: push a tag like `v2026.11.17` — the workflow builds the APK
  and publishes a GitHub release with the APK attached, named
  `EveryDoor-<flavor>-<version>-<commit>.apk`. The release title is
  "Every Door: Vibe mapping <version>". If a `RELEASE_NOTES.md` file exists
  in the repository root, it is used as the release description; otherwise
  GitHub generates the notes.

The APK is signed with a personal key (keystore secrets
`KEYSTORE_JKS` and `KEYSTORE_PASSWORD` in the repository). The same key
is used for local builds when `android/key.properties` and
`keystore/everydoor.jks` are present (both are gitignored).

Keep a backup of the keystore and its password: without them you cannot
update an installed app, only reinstall it (losing app data).

Note: the `prod` flavor has the same package id as the official Every
Door, but a different signature, so an installed official app has to be
removed first. The `beta` flavor (`info.zverev.ilya.every_door.beta`)
installs alongside it.

## Privacy

Photos and the comment are sent to OpenRouter and the model provider
(twice: first to detect the object type, then to fill the preset fields).
Suggested tags may be wrong: they are only a draft, review them before
uploading to OpenStreetMap.

## Implementation notes

* `lib/providers/ai_settings.dart` — OpenRouter settings (key + model list).
* `lib/providers/ai_tags.dart` — the OpenRouter chat completions client
  (base64 image + text), the JSON-to-tags parser, and the two prompts:
  `kSystemPrompt` for the object type and `kFillFieldsPrompt` for the
  preset fields.
* `lib/helpers/ai_fields.dart` — converts editor fields to the compact
  field descriptions sent to the model. Single-tag fields are sent as one
  key; the payment field and multi-value fields (diet, currency, ...) are
  sent as a `keys` list, where each key is filled with `yes` or `no`.
  Address fields (which need a set of `addr:*` tags), `manyCombo` fields
  and sections are skipped. Choice fields carry their option lists, capped
  to keep the prompt small and marked as "closed" when custom values are
  not allowed.
* `lib/screens/editor/photo_map.dart` — the system picker (`pickPhotos`:
  one photo from the camera, several from the gallery), the photo preview,
  the comment field, the model picker, the "Recognize tags" button, and the
  status bar with the current step. After the first response it detects the
  preset with `PresetProvider.getPresetForTags`, builds the editor field
  list with `StandardEditorFieldsBuilder`, and asks the model to fill it.
  Returns a `Preset` with the AI tags.
* `lib/widgets/ai_model_picker.dart` — the model dropdown and the custom
  model id field, shared by the settings and photo mapping screens.
* `lib/screens/editor/types.dart` — the camera button on the type chooser.
* `lib/screens/settings/ai.dart` — the settings page.
* `test/ai_tags_test.dart` — unit tests for the tags parser.
* `test/ai_fields_test.dart` — unit tests for the field descriptions.

The returned tags are passed to the editor as a preset of type
`PresetType.nsi`, so the editor detects the actual preset by the tags and
loads its field list, while keeping all the AI-suggested tags.

## Local build notes (Windows)

This project needs a few extra steps when building locally:

* `assets/presets.db` is not in the repository (it is gitignored):
  download it from https://textual.ru/presets.db.
* `flutter gen-l10n` requires a stub `lib/l10n/app_zh.arb` (CI creates it):
  `echo '{}' > lib/l10n/app_zh.arb`.
* The Android app has `prod` and `beta` flavors, so the build command is
  `flutter build apk --flavor prod` (without the flavor Flutter complains
  it cannot find the apk).
* Debug builds install alongside the release build: `android/app/build.gradle`
  adds `.debug` to the application id for the debug build type and sets the
  launcher name to "Every Door (debug)" (e.g.
  `info.zverev.ilya.every_door.debug` for the `prod` flavor), so a debug
  build neither replaces nor conflicts with the installed release app.
* Commands that build the `objective_c` native assets hook
  (`dart run build_runner build`, `flutter test`) need a Flutter SDK path
  without spaces (otherwise the hook fails to compile). If the SDK is in
  a path with spaces, create a junction and run Flutter through it:

  ```powershell
  New-Item -ItemType Junction -Path "C:\flutter" -Target "<path-to-flutter-sdk>"
  C:\flutter\bin\flutter.bat build apk --flavor prod
  ```

  After a failed hook build, delete the `.dart_tool/hooks_runner`
  directory: the bad result is cached there, and every next command keeps
  failing with "Could not find a command named ...hook.dill" until it is
  removed.
