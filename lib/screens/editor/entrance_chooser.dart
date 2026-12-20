// Copyright 2022-2025 Ilya Zverev
// This file is a part of Every Door, distributed under GPL v3 or later version.
// Refer to LICENSE file and https://www.gnu.org/licenses/gpl-3.0.html for details.
import 'package:every_door/constants.dart';
import 'package:every_door/helpers/building_contours.dart';
import 'package:every_door/helpers/entrance_label.dart';
import 'package:every_door/helpers/geometry/equirectangular.dart';
import 'package:every_door/helpers/provides_feature.dart';
import 'package:every_door/helpers/tags/element_kind.dart';
import 'package:every_door/models/amenity.dart';
import 'package:every_door/models/osm_element.dart';
import 'package:every_door/providers/changes.dart';
import 'package:every_door/providers/cur_imagery.dart';
import 'package:every_door/providers/location.dart';
import 'package:every_door/providers/overlays.dart';
import 'package:every_door/providers/osm_data.dart';
import 'package:every_door/widgets/attribution.dart';
import 'package:every_door/widgets/pin_marker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:every_door/generated/l10n/app_localizations.dart'
    show AppLocalizations;

const kEntranceChooserRadius = 100; // meters around the venue

/// Map page for choosing building entrances to link with a venue.
/// Returns the selected [OsmId] list on confirm, or null when cancelled.
class EntranceChooserPage extends ConsumerStatefulWidget {
  final LatLng location;
  final OsmChange? venue;
  final List<OsmId> selected;

  const EntranceChooserPage({
    required this.location,
    this.venue,
    this.selected = const [],
  });

  @override
  ConsumerState<EntranceChooserPage> createState() =>
      _EntranceChooserPageState();
}

class _EntranceChooserPageState extends ConsumerState<EntranceChooserPage> {
  late final Set<OsmId> selected;
  List<OsmChange> entrances = [];
  bool loading = true;
  bool loadFailed = false;

  @override
  void initState() {
    super.initState();
    selected = Set<OsmId>.of(widget.selected);
    if (kBuildingContours.style == null) {
      kBuildingContours.initialize().then((_) {
        if (mounted) setState(() {});
      });
    }
    loadEntrances();
  }

  bool _isEntrance(OsmChange change) =>
      change.isPoint &&
      !change.isDeleted &&
      change['entrance'] != null &&
      ElementKind.entrance.matchesChange(change);

  Future<void> retryLoadEntrances() async {
    setState(() {
      loading = true;
      loadFailed = false;
      entrances = [];
    });
    await loadEntrances();
  }

  Future<void> loadEntrances() async {
    final osmData = ref.read(osmDataProvider);
    final changes = ref.read(changesProvider.notifier);
    const distance = DistanceEquirectangular();
    final found = <String, OsmChange>{};
    var failed = false;

    void addNearby(OsmChange change) {
      if (!_isEntrance(change)) return;
      if (distance(widget.location, change.location) >
          kEntranceChooserRadius) return;
      found[change.uniqueId] = change;
    }

    try {
      // Local database rows (wrapped into changes) plus pending changes.
      final data =
          await osmData.getElements(widget.location, kEntranceChooserRadius);
      data.forEach(addNearby);
      changes.all().forEach(addNearby);

      // Keep already linked entrances visible even if they are not nearby.
      final knownIds =
          found.values.map((e) => entranceIdForChange(e)).toSet();
      for (final id in widget.selected) {
        if (id.type != OsmElementType.node ||
            id.ref <= 0 ||
            knownIds.contains(id)) continue;
        final change = await osmData.getElement(id);
        if (change != null && _isEntrance(change)) {
          found[change.uniqueId] = change;
        }
      }
    } catch (_) {
      failed = true;
    }

    if (!mounted) return;
    if (failed) {
      setState(() {
        entrances = [];
        loading = false;
        loadFailed = true;
      });
      return;
    }

    final list = found.values.toList();
    list.sort((a, b) => distance(widget.location, a.location)
        .compareTo(distance(widget.location, b.location)));
    setState(() {
      entrances = list;
      loading = false;
      loadFailed = false;
    });
  }

  void toggleEntrance(OsmChange entrance) {
    final id = entranceIdForChange(entrance);
    setState(() {
      if (!selected.remove(id)) selected.add(id);
    });
  }

  EntranceLabelStrings buildLabelStrings(AppLocalizations loc) {
    return EntranceLabelStrings(
      entrance: loc.fieldEntranceLink,
      ref: loc.entranceRef,
      flats: loc.entranceFlats,
      types: {
        'main': loc.entranceTypeMain,
        'staircase': loc.entranceTypeStaircase,
        'home': loc.entranceTypeHome,
        'shop': loc.entranceTypeShop,
        'service': loc.entranceTypeService,
        'garage': loc.entranceTypeGarage,
        'emergency': loc.entranceTypeEmergency,
      },
    );
  }

  Marker buildEntranceMarker(
      OsmChange entrance, EntranceLabelStrings labels) {
    final isSelected = selected.contains(entranceIdForChange(entrance));
    final tags = entrance.getFullTags();
    final badgeLabel = buildEntranceBadgeLabel(tags);
    final description = buildEntranceLabel(tags, labels);
    return Marker(
      point: entrance.location,
      width: 64.0,
      height: 64.0,
      alignment: Alignment.center,
      child: Semantics(
        button: true,
        selected: isSelected,
        label: description,
        onTap: () => toggleEntrance(entrance),
        child: Tooltip(
          message: description,
          excludeFromSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: () => toggleEntrance(entrance),
            child: ExcludeSemantics(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Container(
                    width: 44.0,
                    height: 44.0,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isSelected ? Colors.green : Colors.white,
                      border: Border.all(
                        color: isSelected ? Colors.white : Colors.black54,
                        width: isSelected ? 3.0 : 1.5,
                      ),
                      boxShadow: const [
                        BoxShadow(color: Colors.black26, blurRadius: 3.0),
                      ],
                    ),
                    child: Icon(
                      Icons.door_front_door,
                      size: 26.0,
                      color: isSelected ? Colors.white : Colors.black87,
                    ),
                  ),
                  if (isSelected)
                    Positioned(
                      right: 4.0,
                      top: 4.0,
                      child: Container(
                        padding: const EdgeInsets.all(2.0),
                        decoration: BoxDecoration(
                          color: Colors.green.shade800,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.check,
                            size: 12.0, color: Colors.white),
                      ),
                    ),
                  if (badgeLabel != null)
                    Positioned(
                      left: 2.0,
                      right: 2.0,
                      bottom: 0.0,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4.0, vertical: 1.0),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(4.0),
                        ),
                        child: Text(
                          badgeLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          softWrap: false,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 11.0,
                            color: Colors.black87,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget buildNoticeCard(
    BuildContext context, {
    required Widget icon,
    required String message,
    Widget? action,
  }) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420.0),
        child: Card(
          margin: const EdgeInsets.all(12.0),
          child: Padding(
            padding: const EdgeInsets.all(12.0),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2.0),
                  child: icon,
                ),
                const SizedBox(width: 10.0),
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(message),
                      if (action != null) ...[
                        const SizedBox(height: 8.0),
                        action,
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget buildBottomStatus(
      BuildContext context, AppLocalizations loc) {
    final scheme = Theme.of(context).colorScheme;
    final showRemoveHint = !loadFailed &&
        selected.isEmpty &&
        widget.selected.isNotEmpty;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showRemoveHint)
            Card(
              margin: const EdgeInsets.only(bottom: 8.0),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 18.0,
                      color: scheme.onSurface.withValues(alpha: 0.7),
                    ),
                    const SizedBox(width: 8.0),
                    Flexible(
                      child: Text(loc.entrancesChooseRemoveHint),
                    ),
                  ],
                ),
              ),
            ),
          Semantics(
            liveRegion: true,
            child: Material(
              elevation: 3.0,
              borderRadius: BorderRadius.circular(20.0),
              color: scheme.surface,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14.0, vertical: 8.0),
                child: Text(
                  selected.isEmpty
                      ? loc.fieldEntranceLinkNone
                      : loc.fieldEntranceLinkCount(selected.length),
                  style: TextStyle(
                    fontSize: 14.0,
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final imagery = ref.watch(selectedImageryProvider);
    final isOSM = ref.watch(imageryIsBaseProvider);
    final labels = buildLabelStrings(loc);
    final scheme = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.of(context).padding.bottom;
    double initialZoom = ref.watch(zoomProvider);
    if (initialZoom < 18) initialZoom = 18;

    return Scaffold(
      appBar: AppBar(
        title: Text(loc.entrancesChooseTitle),
        actions: [
          IconButton(
            onPressed: () {
              setState(() {
                ref.read(imageryIsBaseProvider.notifier).toggle();
              });
            },
            icon: Icon(isOSM ? Icons.map_outlined : Icons.map),
            tooltip: loc.navImagery,
          ),
        ],
      ),
      body: Stack(
        children: [
          FlutterMap(
            options: MapOptions(
              initialCenter: widget.location,
              initialZoom: initialZoom,
              minZoom: 17.0,
              maxZoom: kEditMaxZoom,
              initialRotation: ref.watch(rotationProvider),
              interactionOptions: InteractionOptions(
                flags: InteractiveFlag.all -
                    InteractiveFlag.flingAnimation -
                    InteractiveFlag.rotate,
                rotationThreshold: kRotationThreshold,
              ),
            ),
            children: [
              imagery.buildLayer(reset: true),
              ...ref
                  .watch(overlayImageryProvider)
                  .map((i) => i.buildLayer(reset: true)),
              if (!isOSM && kBuildingContours.style != null)
                kBuildingContours.buildLayer(),
              AttributionWidget(imagery),
              MarkerLayer(
                markers: [
                  for (final entrance in entrances)
                    buildEntranceMarker(entrance, labels),
                  PinMarker(widget.location,
                      color: Colors.blue.shade800, blend: false),
                ],
              ),
            ],
          ),
          if (loading) const Center(child: CircularProgressIndicator()),
          if (!loading && loadFailed)
            buildNoticeCard(
              context,
              icon: Icon(Icons.error_outline, color: scheme.error),
              message: loc.entrancesChooseLoadError,
              action: TextButton.icon(
                onPressed: retryLoadEntrances,
                icon: const Icon(Icons.refresh),
                label: Text(loc.entrancesChooseRetry),
              ),
            )
          else if (!loading && entrances.isEmpty)
            buildNoticeCard(
              context,
              icon: Icon(
                Icons.info_outline,
                color: scheme.onSurface.withValues(alpha: 0.7),
              ),
              message: loc.entrancesChooseEmpty,
            ),
          if (!loading)
            Positioned(
              left: 12.0,
              right: 12.0,
              bottom: 84.0 + bottomInset,
              child: Center(child: buildBottomStatus(context, loc)),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.pop(context, selected.toList()),
        icon: const Icon(Icons.check),
        label: Text(loc.entrancesChooseConfirm),
      ),
    );
  }
}
