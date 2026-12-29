// Copyright 2022-2025 Ilya Zverev
// This file is a part of Every Door, distributed under GPL v3 or later version.
// Refer to LICENSE file and https://www.gnu.org/licenses/gpl-3.0.html for details.
import 'package:every_door/generated/l10n/app_localizations.dart';
import 'package:every_door/providers/ai_settings.dart';
import 'package:every_door/providers/shared_preferences.dart';
import 'package:every_door/screens/editor/photo_map.dart';
import 'package:every_door/screens/settings/ai.dart';
import 'package:every_door/widgets/ai_model_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryPrefs implements SharedPreferencesWithCache {
  final Map<String, Object?> values;

  _MemoryPrefs([Map<String, Object?>? initial]) : values = {...?initial};

  @override
  String? getString(String key) => values[key] as String?;

  @override
  Future<void> setString(String key, String value) async {
    values[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Unexpected prefs call: ${invocation.memberName}');
}

void main() {
  late _MemoryPrefs prefs;
  late ProviderContainer container;

  Future<void> createContainer({Map<String, Object?>? saved}) async {
    FlutterSecureStorage.setMockInitialValues({});
    prefs = _MemoryPrefs(saved);
    container = ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWith((ref) async => prefs)],
    );
    await container.read(sharedPrefsProvider.future);
    addTearDown(container.dispose);
  }

  Future<void> pumpPicker(
    WidgetTester tester, {
    Locale locale = const Locale('ru'),
    ThemeData? theme,
    Size? surfaceSize,
    double textScale = 1.0,
    Widget? home,
  }) async {
    if (surfaceSize != null) {
      tester.view.physicalSize = surfaceSize;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
    }
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: locale,
        theme: theme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: home ??
            const Scaffold(body: SingleChildScrollView(child: AiModelPicker())),
      ),
    ));
    await container.read(aiSettingsProvider.notifier).ensureApiKeyLoaded();
    await tester.pumpAndSettle();
  }

  Future<void> openDropdown(WidgetTester tester) async {
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
  }

  String fieldText(WidgetTester tester) =>
      tester.widget<TextFormField>(find.byType(TextFormField)).controller!.text;

  Finder inMenu(String text) => find.descendant(
        of: find.byType(DropdownMenuItem<String>),
        matching: find.text(text),
      );

  group('model data', () {
    test('suggests the approved models in order with the new default', () {
      expect(kAiModels.map((m) => m.id).toList(), [
        'qwen/qwen4-35b-a3b',
        'google/gemini-3.5-flash-lite',
        'google/gemini-4-hydrogen',
      ]);
      expect(kAiModels.map((m) => m.name).toList(), [
        'Qwen4-35B-A3B',
        'Gemini 3.5 Flash-Lite',
        'Gemini 4 Hydrogen',
      ]);
      expect(AiSettings.kDefaultModel, 'qwen/qwen4-35b-a3b');
      expect(kAiModels.map((m) => m.price!.inputPerMillion).toList(),
          [0.06, 0.30, 1.50]);
      expect(kAiModels.map((m) => m.price!.outputPerMillion).toList(),
          [0.36, 2.50, 7.50]);
      expect(kAiModels.map((m) => m.ocr).toList(), [66.56, 71.17, 87.21]);
    });

    test('estimates cost per 1000 objects and handles missing metrics', () {
      expect(kAiModels.map((m) => m.estimatedCostCents()).toList(),
          [42, 245, 975]);
      expect(lowestEstimatedCostCents(kAiModels), 42);

      const noData = AiModelOption('example/model', 'Example');
      expect(noData.estimatedCostCents(), isNull);
      expect(noData.ocr, isNull);
      expect(lowestEstimatedCostCents([noData]), isNull);
    });
  });

  group('AiModelPicker', () {
    testWidgets('uses the new default when no model is saved', (tester) async {
      await createContainer();
      await pumpPicker(tester);

      expect(container.read(aiSettingsProvider).model, 'qwen/qwen4-35b-a3b');
      expect(fieldText(tester), 'qwen/qwen4-35b-a3b');
      expect(find.text('Qwen4-35B-A3B'), findsOneWidget);
      // The comparison is only shown after opening the dropdown.
      expect(find.text('Сравнение моделей'), findsNothing);
      expect(find.textContaining('\$'), findsNothing);
    });

    testWidgets('shows names, ids, prices and OCR scores', (tester) async {
      await createContainer();
      await pumpPicker(tester, surfaceSize: const Size(600, 1200));
      await openDropdown(tester);

      expect(find.text('Сравнение моделей'), findsOneWidget);
      expect(find.textContaining('Оценка за 1'), findsOneWidget);
      expect(find.textContaining('OpenRouter · 29.12.2026'), findsOneWidget);
      for (final option in kAiModels) {
        expect(inMenu(option.name), findsOneWidget);
        expect(inMenu(option.id), findsOneWidget);
      }
      expect(find.text('≈ \$0.42'), findsOneWidget);
      expect(find.text('≈ \$2.45'), findsOneWidget);
      expect(find.text('≈ \$9.75'), findsOneWidget);
      expect(find.text('≈ \$0.84'), findsNothing);
      expect(find.text('Дешевле всех'), findsOneWidget);
      expect(find.text('Чтение текста: 66,6 / 100'), findsOneWidget);
      expect(find.text('Чтение текста: 71,2 / 100'), findsOneWidget);
      expect(find.text('Чтение текста: 87,2 / 100'), findsOneWidget);
      expect(find.text('Чтение текста: 62,9 / 100'), findsNothing);
      expect(find.textContaining('Цена зависит от фото и провайдера'),
          findsOneWidget);
      expect(
          find.textContaining('RF-OCRv2 (high, 600 заданий)'), findsOneWidget);
      expect(find.textContaining('не точность OSM-тегов'), findsOneWidget);
      expect(find.textContaining('тарификация фото'), findsNothing);

      // Previous suggested models are gone from the list.
      expect(find.text('Gemini 3.7 Flash'), findsNothing);
      expect(find.text('GPT-6 Luna'), findsNothing);
      expect(find.text('DeepSeek Flash Latest'), findsNothing);
      expect(find.text('Qwen3.8 Flash'), findsNothing);
      expect(inMenu('google/gemini-3.7-flash'), findsNothing);
      expect(inMenu('openai/gpt-6-luna'), findsNothing);
      expect(inMenu('~deepseek/deepseek-flash-latest'), findsNothing);
      expect(inMenu('qwen/qwen3.8-flash'), findsNothing);
    });

    testWidgets('keeps price and OCR score on one line when there is room',
        (tester) async {
      await createContainer();
      await pumpPicker(tester, surfaceSize: const Size(600, 1000));
      await openDropdown(tester);

      final price = tester.getCenter(find.text('≈ \$0.42'));
      final ocr = tester.getCenter(find.text('Чтение текста: 66,6 / 100'));
      expect((price.dy - ocr.dy).abs(), lessThan(2.0));
      expect(ocr.dx - price.dx, greaterThan(16.0));
      expect(tester.takeException(), isNull);
    });

    testWidgets('switches to another suggested model', (tester) async {
      await createContainer();
      await pumpPicker(tester);
      await openDropdown(tester);

      await tester.tap(find.text('Gemini 3.5 Flash-Lite').last);
      await tester.pumpAndSettle();

      expect(container.read(aiSettingsProvider).model,
          'google/gemini-3.5-flash-lite');
      expect(prefs.values['openrouter_model'], 'google/gemini-3.5-flash-lite');
      expect(find.text('Gemini 3.5 Flash-Lite'), findsOneWidget);
      expect(find.text('Сравнение моделей'), findsNothing);
    });

    testWidgets('keeps a saved legacy id and can switch from it',
        (tester) async {
      await createContainer(
          saved: {'openrouter_model': 'google/gemini-3.7-flash'});
      await pumpPicker(tester, surfaceSize: const Size(600, 1200));

      expect(
          container.read(aiSettingsProvider).model, 'google/gemini-3.7-flash');
      expect(prefs.values['openrouter_model'], 'google/gemini-3.7-flash');
      expect(fieldText(tester), 'google/gemini-3.7-flash');
      expect(find.text('Выберите модель'), findsOneWidget);
      expect(find.text('Gemini 3.7 Flash'), findsNothing);
      expect(find.textContaining('\$'), findsNothing);

      await openDropdown(tester);
      expect(find.text('Сравнение моделей'), findsOneWidget);
      expect(inMenu('google/gemini-3.7-flash'), findsNothing);

      await tester.tap(find.text('Gemini 4 Hydrogen').last);
      await tester.pumpAndSettle();

      expect(
          container.read(aiSettingsProvider).model, 'google/gemini-4-hydrogen');
      expect(prefs.values['openrouter_model'], 'google/gemini-4-hydrogen');
      expect(find.text('Gemini 4 Hydrogen'), findsOneWidget);
    });

    testWidgets('saves a custom model id without invented prices',
        (tester) async {
      await createContainer();
      await pumpPicker(tester, surfaceSize: const Size(600, 1200));

      await tester.enterText(
          find.byType(TextFormField), 'anthropic/claude-4-opus');
      await tester.pumpAndSettle();

      expect(
          container.read(aiSettingsProvider).model, 'anthropic/claude-4-opus');
      expect(prefs.values['openrouter_model'], 'anthropic/claude-4-opus');
      expect(find.text('Выберите модель'), findsOneWidget);
      expect(find.textContaining('\$'), findsNothing);

      await tester.enterText(find.byType(TextFormField), '');
      await tester.pumpAndSettle();
      expect(container.read(aiSettingsProvider).model, 'qwen/qwen4-35b-a3b');
      expect(prefs.values['openrouter_model'], 'qwen/qwen4-35b-a3b');
      expect(find.text('Qwen4-35B-A3B'), findsOneWidget);
    });

    testWidgets('keeps a saved Qwen3.8 id as manual and does not suggest it',
        (tester) async {
      await createContainer(saved: {'openrouter_model': 'qwen/qwen3.8-flash'});
      await pumpPicker(tester, surfaceSize: const Size(600, 1200));

      expect(container.read(aiSettingsProvider).model, 'qwen/qwen3.8-flash');
      expect(prefs.values['openrouter_model'], 'qwen/qwen3.8-flash');
      expect(fieldText(tester), 'qwen/qwen3.8-flash');
      expect(find.text('Выберите модель'), findsOneWidget);
      expect(find.text('Qwen3.8 Flash'), findsNothing);
      expect(find.textContaining('\$'), findsNothing);

      await openDropdown(tester);
      expect(find.text('Сравнение моделей'), findsOneWidget);
      expect(inMenu('Qwen3.8 Flash'), findsNothing);
      expect(inMenu('qwen/qwen3.8-flash'), findsNothing);
      expect(find.text('qwen/qwen3.8-flash'), findsOneWidget);
    });

    testWidgets('saves Qwen3.8 entered manually and does not suggest it',
        (tester) async {
      await createContainer();
      await pumpPicker(tester, surfaceSize: const Size(600, 1200));

      await tester.enterText(find.byType(TextFormField), 'qwen/qwen3.8-flash');
      await tester.pumpAndSettle();

      expect(container.read(aiSettingsProvider).model, 'qwen/qwen3.8-flash');
      expect(prefs.values['openrouter_model'], 'qwen/qwen3.8-flash');
      expect(find.text('Выберите модель'), findsOneWidget);

      await openDropdown(tester);
      expect(find.text('Сравнение моделей'), findsOneWidget);
      expect(inMenu('Qwen3.8 Flash'), findsNothing);
      expect(inMenu('qwen/qwen3.8-flash'), findsNothing);
    });

    testWidgets('localizes the comparison in English', (tester) async {
      await createContainer();
      await pumpPicker(tester,
          locale: const Locale('en'),
          surfaceSize: const Size(600, 1200),
          theme: ThemeData.light(useMaterial3: false));
      await openDropdown(tester);

      expect(find.text('Model comparison'), findsOneWidget);
      expect(find.textContaining('Estimate for 1,000 objects'), findsOneWidget);
      expect(find.textContaining('OpenRouter · 29.12.2026'), findsOneWidget);
      expect(find.text('≈ \$0.42'), findsOneWidget);
      expect(find.text('≈ \$0.84'), findsNothing);
      expect(find.text('Lowest price'), findsOneWidget);
      expect(find.text('Reading text: 66.6 / 100'), findsOneWidget);
      expect(find.text('Reading text: 71.2 / 100'), findsOneWidget);
      expect(find.text('Reading text: 87.2 / 100'), findsOneWidget);
      expect(find.text('Reading text: 62.9 / 100'), findsNothing);
      expect(find.textContaining('Cost depends on the photos and the provider'),
          findsOneWidget);
      expect(find.textContaining('RF-OCRv2 (high, 600 tasks)'), findsOneWidget);
      expect(find.textContaining('not OSM tag accuracy'), findsOneWidget);
    });

    testWidgets('fits a narrow screen with large text in dark theme',
        (tester) async {
      await createContainer();
      await pumpPicker(tester,
          surfaceSize: const Size(320, 568),
          theme: ThemeData.dark(useMaterial3: false),
          textScale: 2.0);
      expect(tester.takeException(), isNull);

      await openDropdown(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Сравнение моделей'), findsOneWidget);

      await tester.dragUntilVisible(
        find.text('Gemini 3.5 Flash-Lite'),
        find.byType(Scrollable).last,
        const Offset(0.0, -100.0),
      );
      await tester.ensureVisible(find.text('Gemini 3.5 Flash-Lite'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gemini 3.5 Flash-Lite').last);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(container.read(aiSettingsProvider).model,
          'google/gemini-3.5-flash-lite');
    });
  });

  group('usage places', () {
    testWidgets('settings page shows the same picker', (tester) async {
      await createContainer();
      await pumpPicker(tester,
          surfaceSize: const Size(600, 1000), home: const AiSettingsPage());

      expect(find.text('Qwen4-35B-A3B'), findsOneWidget);
      expect(find.text('Сравнение моделей'), findsNothing);

      await openDropdown(tester);
      expect(find.text('Сравнение моделей'), findsOneWidget);
      await tester.tap(find.text('Gemini 3.5 Flash-Lite').last);
      await tester.pumpAndSettle();

      expect(container.read(aiSettingsProvider).model,
          'google/gemini-3.5-flash-lite');
      expect(find.text('Gemini 3.5 Flash-Lite'), findsOneWidget);
    });

    testWidgets('photo mapping screen keeps the closed picker compact',
        (tester) async {
      await createContainer();
      await pumpPicker(tester,
          surfaceSize: const Size(360, 800),
          theme: ThemeData.dark(useMaterial3: false),
          home: const PhotoMapPage(photos: []));

      expect(find.text('Qwen4-35B-A3B'), findsOneWidget);
      expect(find.text('Сравнение моделей'), findsNothing);
      expect(tester.takeException(), isNull);

      await openDropdown(tester);
      expect(find.text('Сравнение моделей'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
