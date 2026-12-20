// Copyright 2022-2025 Ilya Zverev
// This file is a part of Every Door, distributed under GPL v3 or later version.
// Refer to LICENSE file and https://www.gnu.org/licenses/gpl-3.0.html for details.
import 'package:every_door/constants.dart';
import 'package:every_door/models/amenity.dart';
import 'package:every_door/models/field.dart';
import 'package:every_door/models/osm_element.dart';
import 'package:every_door/providers/changes.dart';
import 'package:every_door/providers/entrance_link.dart';
import 'package:every_door/providers/osm_data.dart';
import 'package:every_door/screens/editor/entrance_chooser.dart';
import 'package:every_door/generated/l10n/app_localizations.dart'
    show AppLocalizations;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const kEntranceLinkFieldKey = 'entrance_link';

/// Editor field that links a venue with one or several building entrances
/// using a `type=provides_feature` OSM relation.
class EntranceLinkPresetField extends PresetField {
  EntranceLinkPresetField({required super.label})
      : super(
          key: kEntranceLinkFieldKey,
          icon: Icons.door_front_door_outlined,
        );

  @override
  Widget buildWidget(OsmChange element) => EntranceLinkField(this, element);

  @override
  bool hasRelevantKey(Map<String, String> tags) => false;
}

class EntranceLinkField extends ConsumerStatefulWidget {
  final EntranceLinkPresetField field;
  final OsmChange element;

  const EntranceLinkField(this.field, this.element, {super.key});

  @override
  ConsumerState<EntranceLinkField> createState() => _EntranceLinkFieldState();
}

class _EntranceLinkFieldState extends ConsumerState<EntranceLinkField> {
  List<OsmId> selected = [];
  List<OsmId> original = [];
  bool loading = true;
  bool loadFailed = false;

  @override
  void initState() {
    super.initState();
    loadSelection();
  }

  Future<void> retryLoad() async {
    setState(() {
      loading = true;
      loadFailed = false;
    });
    await loadSelection();
  }

  bool sameIds(List<OsmId> a, List<OsmId> b) {
    if (a.length != b.length) return false;
    final set = b.toSet();
    return a.every(set.contains);
  }

  Future<void> loadSelection() async {
    final venueId = widget.element.databaseId;
    final draft = ref.read(entranceLinkDraftsProvider)[venueId];
    if (draft != null) {
      selected = List.of(draft);
    }
    try {
      final info = await findLinkedEntrances(
        osmData: ref.read(osmDataProvider),
        changes: ref.read(changesProvider.notifier),
        venue: widget.element,
      );
      if (!mounted) return;
      setState(() {
        original = List.of(info.entrances);
        if (draft == null) selected = List.of(info.entrances);
        loading = false;
        loadFailed = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        loading = false;
        loadFailed = true;
      });
    }
  }

  Future<void> chooseEntrances() async {
    final result = await Navigator.push<List<OsmId>>(
      context,
      MaterialPageRoute(
        builder: (context) => EntranceChooserPage(
          location: widget.element.location,
          venue: widget.element,
          selected: selected,
        ),
      ),
    );
    if (result == null || !mounted) return;
    final ids = <OsmId>[];
    final seen = <OsmId>{};
    for (final id in result) {
      if (id.type == OsmElementType.node && seen.add(id)) ids.add(id);
    }
    final drafts = ref.read(entranceLinkDraftsProvider.notifier);
    if (sameIds(ids, original)) {
      drafts.clearDraft(widget.element.databaseId);
    } else {
      drafts.setDraft(widget.element.databaseId, ids);
    }
    setState(() {
      selected = ids;
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final String text;
    if (loading) {
      text = '…';
    } else if (loadFailed) {
      text = loc.fieldEntranceLinkError;
    } else if (selected.isEmpty) {
      text = loc.fieldEntranceLinkNone;
    } else {
      text = loc.fieldEntranceLinkCount(selected.length);
    }
    final style = loadFailed
        ? kFieldTextStyle.copyWith(color: Theme.of(context).colorScheme.error)
        : kFieldTextStyle;
    final onTap = loading
        ? null
        : loadFailed
            ? retryLoad
            : chooseEntrances;
    return Tooltip(
      message: widget.field.label,
      child: InkWell(
        onTap: onTap,
        child: InputDecorator(
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            isDense: true,
            contentPadding:
                EdgeInsets.symmetric(horizontal: 12.0, vertical: 10.0),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  text,
                  style: style,
                  softWrap: true,
                ),
              ),
              if (loading)
                const SizedBox(
                  width: 16.0,
                  height: 16.0,
                  child: CircularProgressIndicator(strokeWidth: 2.0),
                )
              else
                const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
