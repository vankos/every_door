// Copyright 2022-2025 Ilya Zverev
// This file is a part of Every Door, distributed under GPL v3 or later version.
// Refer to LICENSE file and https://www.gnu.org/licenses/gpl-3.0.html for details.
import 'package:every_door/helpers/provides_feature.dart';
import 'package:every_door/models/amenity.dart';
import 'package:every_door/models/osm_element.dart';
import 'package:every_door/providers/changes.dart';
import 'package:every_door/providers/osm_data.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Search radius for finding a provides_feature relation for a venue.
const kEntranceLinkSearchRadius = 150;

/// Pending entrance selections keyed by the venue's database id.
/// The map only contains venues whose selection was changed in the editor
/// but not saved yet.
final entranceLinkDraftsProvider =
    NotifierProvider<EntranceLinkDrafts, Map<String, List<OsmId>>>(
        EntranceLinkDrafts.new);

class EntranceLinkDrafts extends Notifier<Map<String, List<OsmId>>> {
  @override
  Map<String, List<OsmId>> build() => const {};

  void setDraft(String venueId, List<OsmId> ids) {
    state = {
      ...state,
      venueId: List<OsmId>.unmodifiable(ids),
    };
  }

  void clearDraft(String venueId) {
    if (!state.containsKey(venueId)) return;
    final next = Map<String, List<OsmId>>.of(state);
    next.remove(venueId);
    state = next;
  }
}

class EntranceLinkInfo {
  final OsmChange? relation;
  final List<OsmId> entrances;

  const EntranceLinkInfo(this.relation, this.entrances);
}

Future<List<OsmChange>> _collectCandidates(OsmDataHelper osmData,
    ChangesProvider changes, OsmChange venue) async {
  final data =
      await osmData.getElements(venue.location, kEntranceLinkSearchRadius);
  final map = <String, OsmChange>{};
  for (final change in data) {
    map[change.uniqueId] = change;
  }
  // New and modified changes are always relevant, even if the relation was
  // saved without its center being in the local database.
  for (final change in changes.all()) {
    map[change.uniqueId] = change;
  }
  return map.values.toList();
}

/// Looks up the provides_feature relation for [venue] and its entrance ids.
Future<EntranceLinkInfo> findLinkedEntrances({
  required OsmDataHelper osmData,
  required ChangesProvider changes,
  required OsmChange venue,
}) async {
  final candidates = await _collectCandidates(osmData, changes, venue);
  final relation =
      findProvidesFeatureRelation(candidates, targetIdForVenue(venue));
  return EntranceLinkInfo(
    relation,
    relation == null ? const <OsmId>[] : linkedEntrances(relation),
  );
}

/// Saves the entrance selection for [venue] as a provides_feature relation
/// change in [changes]. See [planProvidesFeatureUpdate] for the behavior when
/// no entrances are selected.
Future<void> saveEntranceLink({
  required OsmDataHelper osmData,
  required ChangesProvider changes,
  required OsmChange venue,
  required Iterable<OsmId> entranceIds,
}) async {
  final candidates = await _collectCandidates(osmData, changes, venue);
  final existing =
      findProvidesFeatureRelation(candidates, targetIdForVenue(venue));
  final result = planProvidesFeatureUpdate(
    venue: venue,
    entranceIds: entranceIds,
    existingRelation: existing,
  );
  switch (result.action) {
    case ProvidesFeatureAction.none:
      break;
    case ProvidesFeatureAction.save:
      await changes.saveChange(result.change!);
      break;
    case ProvidesFeatureAction.deleteLocal:
      await changes.deleteChange(result.change!);
      break;
  }
}
