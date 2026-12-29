// Copyright 2022-2025 Ilya Zverev
// This file is a part of Every Door, distributed under GPL v3 or later version.
// Refer to LICENSE file and https://www.gnu.org/licenses/gpl-3.0.html for details.
import 'package:every_door/constants.dart';
import 'package:every_door/providers/ai_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:every_door/generated/l10n/app_localizations.dart'
    show AppLocalizations;

/// Fields for choosing a photo recognition model: a dropdown with the
/// suggested vision models and a text field for any other OpenRouter
/// model id. The choice is saved immediately.
class AiModelPicker extends ConsumerStatefulWidget {
  final EdgeInsets padding;
  final bool enabled;

  const AiModelPicker({
    this.padding = const EdgeInsets.fromLTRB(10.0, 10.0, 10.0, 0),
    this.enabled = true,
    super.key,
  });

  @override
  ConsumerState<AiModelPicker> createState() => _AiModelPickerState();
}

class _AiModelPickerState extends ConsumerState<AiModelPicker> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller =
        TextEditingController(text: ref.read(aiSettingsProvider).model);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _chooseModel(String value) {
    _controller.text = value;
    ref.read(aiSettingsProvider.notifier).saveModel(value);
  }

  String _formatUsd(int cents) =>
      '\$${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';

  Widget _buildComparisonHeader(BuildContext context, AppLocalizations loc) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            loc.aiModelCompareTitle,
            style: theme.textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2.0),
          Text(
            loc.aiModelPriceHeading(kAiPriceSnapshotDate, kAiPriceObjects),
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _buildOption(BuildContext context, AppLocalizations loc,
      AiModelOption option, int? lowestCost) {
    final theme = Theme.of(context);
    final secondaryColor = theme.colorScheme.onSurfaceVariant;
    final cost = option.estimatedCostCents();
    final isLowest = cost != null && cost == lowestCost;
    final ocr = option.ocr;
    final metricsStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurface,
      fontWeight: FontWeight.w500,
    );
    final idStyle = theme.textTheme.bodySmall?.copyWith(
      color: secondaryColor,
      fontSize: 12.0,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: 6.0,
            runSpacing: 2.0,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(option.name),
              if (isLowest)
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 6.0, vertical: 1.0),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.onSurface.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(4.0),
                    border: Border.all(
                      color:
                          theme.colorScheme.onSurface.withValues(alpha: 0.18),
                    ),
                  ),
                  child: Text(
                    loc.aiModelLowestPrice,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurface,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0.0,
                      height: 1.2,
                    ),
                  ),
                ),
            ],
          ),
          if (cost != null || ocr != null) ...[
            const SizedBox(height: 4.0),
            Wrap(
              spacing: 16.0,
              runSpacing: 2.0,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (cost != null)
                  Text(
                    loc.aiModelPriceEstimate(_formatUsd(cost)),
                    style: metricsStyle,
                  ),
                if (ocr != null)
                  Text(loc.aiModelOcrValue(ocr), style: metricsStyle),
              ],
            ),
          ],
          const SizedBox(height: 2.0),
          Text(option.id, style: idStyle),
        ],
      ),
    );
  }

  Widget _buildFootnote(BuildContext context, AppLocalizations loc) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            loc.aiModelFootnote(
              kAiInputTokensPerObject,
              kAiOutputTokensPerObject,
            ),
            style: style,
          ),
          const SizedBox(height: 4.0),
          Text(loc.aiModelOcrFootnote, style: style),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final model = ref.watch(aiSettingsProvider).model;
    final lowestCost = lowestEstimatedCostCents(kAiModels);
    return Column(
      children: [
        Padding(
          padding: widget.padding,
          child: DropdownButtonFormField<String>(
            // The key makes the field show the actual model, including
            // when it was typed into the field below or changed elsewhere.
            key: ValueKey(model),
            initialValue:
                kAiModels.any((option) => option.id == model) ? model : null,
            isExpanded: true,
            decoration: InputDecoration(
              label: Text(loc.aiModelLabel),
              prefixIcon: const Icon(Icons.smart_toy),
            ),
            hint: Text(loc.aiModelChoose),
            // The button shows only the name: there is no room for the id
            // in a one-line dropdown field, unlike in the opened menu.
            selectedItemBuilder: (context) => [
              const SizedBox.shrink(),
              for (final option in kAiModels)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(option.name, overflow: TextOverflow.ellipsis),
                ),
              const SizedBox.shrink(),
            ],
            items: [
              DropdownMenuItem<String>(
                enabled: false,
                child: _buildComparisonHeader(context, loc),
              ),
              for (final option in kAiModels)
                DropdownMenuItem(
                  value: option.id,
                  child: _buildOption(context, loc, option, lowestCost),
                ),
              DropdownMenuItem<String>(
                enabled: false,
                child: _buildFootnote(context, loc),
              ),
            ],
            onChanged: widget.enabled
                ? (value) {
                    if (value == null) return;
                    _chooseModel(value);
                  }
                : null,
          ),
        ),
        Padding(
          padding: widget.padding,
          child: TextFormField(
            controller: _controller,
            enabled: widget.enabled,
            style: kFieldTextStyle,
            decoration: InputDecoration(
              label: Text(loc.aiModelCustomLabel),
              hintText: loc.aiModelHint,
              prefixIcon: const Icon(Icons.edit),
            ),
            onChanged: (value) {
              ref.read(aiSettingsProvider.notifier).saveModel(value);
            },
          ),
        ),
      ],
    );
  }
}
