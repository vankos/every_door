// Copyright 2022-2025 Ilya Zverev
// This file is a part of Every Door, distributed under GPL v3 or later version.
// Refer to LICENSE file and https://www.gnu.org/licenses/gpl-3.0.html for details.
import 'package:every_door/providers/shared_preferences.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:logging/logging.dart';

final aiSettingsProvider =
    NotifierProvider<AiSettingsProvider, AiSettings>(AiSettingsProvider.new);

/// OpenRouter prices in USD per million input and output tokens.
class AiModelPrice {
  final double inputPerMillion;
  final double outputPerMillion;

  const AiModelPrice({
    required this.inputPerMillion,
    required this.outputPerMillion,
  });
}

/// Price estimate scenario: tokens spent on one object across both
/// recognition passes, and the number of objects the estimate is for.
const kAiPriceSnapshotDate = '29.12.2026';
const kAiPriceObjects = 1000;
const kAiInputTokensPerObject = 4000;
const kAiOutputTokensPerObject = 500;

/// A vision model suggested for photo mapping: an OpenRouter model id,
/// a short name to show in the settings, and optional verified comparison
/// data (price and text-on-photo reading benchmark).
class AiModelOption {
  final String id;
  final String name;
  final AiModelPrice? price;

  /// RF-OCRv2 text-on-photo benchmark score (out of 100, effort high),
  /// or null when it has not been measured. Kept next to the model so the
  /// UI has one source.
  final double? ocr;

  const AiModelOption(this.id, this.name, {this.price, this.ocr});

  /// Estimated cost in US cents for [objects] objects, or null when the
  /// price is unknown. Tokens are multiplied by the USD price per million
  /// and divided by 10000 (1M tokens * $1 = 100 cents), with one final
  /// round to cents: 0.835 USD becomes 84 cents.
  int? estimatedCostCents({int objects = kAiPriceObjects}) {
    final p = price;
    if (p == null) return null;
    final costCents = objects *
        (kAiInputTokensPerObject * p.inputPerMillion +
            kAiOutputTokensPerObject * p.outputPerMillion) /
        10000;
    return costCents.round();
  }
}

/// The lowest estimated cost among [models], in US cents, or null when
/// none of them has a known price.
int? lowestEstimatedCostCents(Iterable<AiModelOption> models) {
  int? lowest;
  for (final model in models) {
    final cost = model.estimatedCostCents();
    if (cost != null && (lowest == null || cost < lowest)) {
      lowest = cost;
    }
  }
  return lowest;
}

/// Models with image input suggested in the model picker.
/// OCR scores are `text.metrics.overall` from Roboflow RF-OCRv2, effort high:
/// https://github.com/roboflow/vlm-exam/blob/main/web/benchmark_summary.json
const kAiModels = <AiModelOption>[
  AiModelOption('qwen/qwen3.8-flash', 'Qwen3.8 Flash',
      price: AiModelPrice(inputPerMillion: 0.15, outputPerMillion: 0.47),
      ocr: 62.93),
  AiModelOption('google/gemini-3.5-flash-lite', 'Gemini 3.5 Flash-Lite',
      price: AiModelPrice(inputPerMillion: 0.30, outputPerMillion: 2.50),
      ocr: 71.17),
  AiModelOption('qwen/qwen4-35b-a3b', 'Qwen4-35B-A3B',
      price: AiModelPrice(inputPerMillion: 0.06, outputPerMillion: 0.36),
      ocr: 66.56),
  AiModelOption('google/gemini-4-hydrogen', 'Gemini 4 Hydrogen',
      price: AiModelPrice(inputPerMillion: 1.50, outputPerMillion: 7.50),
      ocr: 87.21),
];

/// Settings for the photo-to-tags mapping: the OpenRouter API key
/// and the name of a vision model.
class AiSettings {
  /// A vision model that is available on OpenRouter by default.
  static const kDefaultModel = 'qwen/qwen3.8-flash';

  final String apiKey;
  final String model;

  const AiSettings({this.apiKey = '', this.model = kDefaultModel});

  bool get isConfigured => apiKey.isNotEmpty && model.isNotEmpty;

  AiSettings copyWith({String? apiKey, String? model}) => AiSettings(
        apiKey: apiKey ?? this.apiKey,
        model: model ?? this.model,
      );
}

class AiSettingsProvider extends Notifier<AiSettings> {
  static final _logger = Logger('AiSettings');
  static const _kApiKey = 'openrouter_api_key';
  static const _kModel = 'openrouter_model';
  static const _secure = FlutterSecureStorage();

  Future<void>? _apiKeyLoad;

  @override
  AiSettings build() {
    // The API key is a secret, it is stored in the secure storage,
    // which can only be read asynchronously.
    _apiKeyLoad = _loadApiKey();
    final prefs = ref.read(sharedPrefsProvider).requireValue;
    return AiSettings(
      model: prefs.getString(_kModel) ?? AiSettings.kDefaultModel,
    );
  }

  /// Waits until the API key is read from the secure storage.
  Future<void> ensureApiKeyLoaded() => _apiKeyLoad ?? Future.value();

  Future<void> _loadApiKey() async {
    try {
      final key = await _secure.read(key: _kApiKey);
      if (key != null && key != state.apiKey) {
        state = state.copyWith(apiKey: key);
      }
    } on PlatformException catch (e) {
      _logger.warning('Failed to read OpenRouter API key', e);
    }
  }

  Future<void> saveApiKey(String value) async {
    value = value.trim();
    state = state.copyWith(apiKey: value);
    try {
      if (value.isEmpty) {
        await _secure.delete(key: _kApiKey);
      } else {
        await _secure.write(key: _kApiKey, value: value);
      }
    } on PlatformException catch (e) {
      _logger.warning('Failed to save OpenRouter API key', e);
    }
  }

  Future<void> saveModel(String value) async {
    value = value.trim();
    state =
        state.copyWith(model: value.isEmpty ? AiSettings.kDefaultModel : value);
    final prefs = ref.read(sharedPrefsProvider).requireValue;
    await prefs.setString(_kModel, state.model);
  }
}
