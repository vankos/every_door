// Copyright 2022-2025 Ilya Zverev
// This file is a part of Every Door, distributed under GPL v3 or later version.
// Refer to LICENSE file and https://www.gnu.org/licenses/gpl-3.0.html for details.
import 'package:every_door/helpers/tags/element_kind.dart';
import 'package:every_door/models/amenity.dart';
import 'package:every_door/models/osm_element.dart';

/// Relation type linking a venue with its entrances.
/// See https://wiki.openstreetmap.org/wiki/Relation:provides_feature
const kProvidesFeatureType = 'provides_feature';
const kProvidesFeatureTagKey = 'type';
const kProvidesFeatureTargetRole = 'target';
const kProvidesFeatureEntranceRole = 'entrance';

/// Returns the relation members that should be used for [change],
/// taking pending member edits into account.
List<OsmMember> effectiveMembers(OsmChange change) =>
    change.newMembers ?? change.element?.members ?? const <OsmMember>[];

/// Whether [el] is a `type=provides_feature` relation.
bool isProvidesFeatureElement(OsmElement el) =>
    el.type == OsmElementType.relation &&
    el.tags[kProvidesFeatureTagKey] == kProvidesFeatureType;

/// Whether [change] is a `type=provides_feature` relation change.
bool isProvidesFeatureChange(OsmChange change) {
  if (change.element != null && change.element!.type != OsmElementType.relation)
    return false;
  if (change.element == null &&
      change.newMembers == null &&
      change.getFullTags()[kProvidesFeatureTagKey] != kProvidesFeatureType) {
    return false;
  }
  return change.getFullTags()[kProvidesFeatureTagKey] == kProvidesFeatureType;
}

/// Whether [change] has a member with role `target` pointing to [targetId].
bool providesFeatureHasTarget(OsmChange change, OsmId targetId) {
  if (!isProvidesFeatureChange(change)) return false;
  return effectiveMembers(change)
      .any((m) => m.role == kProvidesFeatureTargetRole && m.id == targetId);
}

/// Returns node ids linked as entrances, ignoring other member roles.
/// A deleted relation has no linked entrances.
List<OsmId> linkedEntrances(OsmChange relation) {
  if (relation.isDeleted) return const <OsmId>[];
  return effectiveMembers(relation)
      .where((m) =>
          m.role == kProvidesFeatureEntranceRole &&
          m.id.type == OsmElementType.node)
      .map((m) => m.id)
      .toList();
}

/// Finds the provides_feature relation for [targetId] in [changes].
OsmChange? findProvidesFeatureRelation(
    Iterable<OsmChange> changes, OsmId targetId) {
  for (final change in changes) {
    if (providesFeatureHasTarget(change, targetId)) return change;
  }
  return null;
}

/// A stable negative placeholder id for an object that exists only locally
/// and has not been uploaded yet. It is kept far away from the small negative
/// ids assigned to new objects during upload.
int temporaryIdForDatabaseId(String databaseId) {
  // FNV-1a 32-bit hash, stable across runs and platforms.
  var hash = 0x811c9dc5;
  for (final unit in databaseId.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return -(1000000000 + hash % 1000000000);
}

/// The OSM id used for a venue in relation members. For a new venue it is
/// a temporary negative id that is replaced with a placeholder on upload.
OsmId targetIdForVenue(OsmChange venue) =>
    venue.element?.id ??
    OsmId(OsmElementType.node, temporaryIdForDatabaseId(venue.databaseId));

/// The OSM id used for an entrance change in relation members. For a new
/// entrance it is a temporary negative id replaced during upload.
OsmId entranceIdForChange(OsmChange entrance) =>
    entrance.element?.id ??
    OsmId(OsmElementType.node, temporaryIdForDatabaseId(entrance.databaseId));

/// Whether the POI editor should show the entrance selection field.
/// Only venue/amenity objects get it; buildings, addresses and entrances
/// themselves do not.
bool supportsEntranceLink(OsmChange change) {
  if (change.isFixmeNote()) return false;
  return ElementKind.matchChange(change) == ElementKind.amenity;
}

/// Builds members for a provides_feature relation: preserves non-entrance
/// members (including the target), replaces all `entrance` members with the
/// given set, and adds the target if it is missing.
List<OsmMember> buildProvidesFeatureMembers({
  required OsmId targetId,
  required Iterable<OsmId> entranceIds,
  Iterable<OsmMember> existing = const <OsmMember>[],
}) {
  final result = <OsmMember>[];
  var hasTarget = false;
  for (final member in existing) {
    if (member.role == kProvidesFeatureEntranceRole) continue;
    result.add(member);
    if (member.role == kProvidesFeatureTargetRole && member.id == targetId) {
      hasTarget = true;
    }
  }
  if (!hasTarget) {
    result.insert(0, OsmMember(targetId, kProvidesFeatureTargetRole));
  }
  final seen = <OsmId>{};
  for (final id in entranceIds) {
    if (id.type != OsmElementType.node || !seen.add(id)) continue;
    result.add(OsmMember(id, kProvidesFeatureEntranceRole));
  }
  return result;
}

/// What to do with the relation change calculated by [planProvidesFeatureUpdate].
enum ProvidesFeatureAction {
  /// Nothing changed and nothing needs to be saved.
  none,

  /// Save [ProvidesFeatureResult.change] with `changesProvider.saveChange`.
  /// This covers new relations, modified relations and hard deletions of
  /// existing relations (when the change has `isHardDeleted` set).
  save,

  /// Delete a locally created relation that has never been uploaded yet.
  deleteLocal,
}

class ProvidesFeatureResult {
  final ProvidesFeatureAction action;
  final OsmChange? change;

  const ProvidesFeatureResult(this.action, [this.change]);

  bool get isNone => action == ProvidesFeatureAction.none;
}

/// Decides how to update the provides_feature relation for [venue] so it links
/// exactly [entranceIds].
///
/// Behavior when no entrances are selected: the link is removed. A new,
/// never uploaded relation change is simply deleted; an existing OSM relation
/// is scheduled for deletion, because a provides_feature relation with no
/// entrances has no purpose. If a pending relation deletion exists and
/// entrances are selected again, the deletion is reverted by saving a fresh
/// modification of the same relation.
ProvidesFeatureResult planProvidesFeatureUpdate({
  required OsmChange venue,
  required Iterable<OsmId> entranceIds,
  OsmChange? existingRelation,
}) {
  final targetId = targetIdForVenue(venue);
  final ids = <OsmId>[];
  final seen = <OsmId>{};
  for (final id in entranceIds) {
    if (id.type == OsmElementType.node && seen.add(id)) ids.add(id);
  }

  if (existingRelation == null) {
    if (ids.isEmpty) return const ProvidesFeatureResult(ProvidesFeatureAction.none);
    final members = buildProvidesFeatureMembers(
      targetId: targetId,
      entranceIds: ids,
    );
    final change = OsmChange.create(
      tags: {kProvidesFeatureTagKey: kProvidesFeatureType},
      location: venue.location,
      source: venue.source,
      newMembers: members,
    );
    return ProvidesFeatureResult(ProvidesFeatureAction.save, change);
  }

  if (ids.isEmpty) {
    if (existingRelation.isNew) {
      return ProvidesFeatureResult(
          ProvidesFeatureAction.deleteLocal, existingRelation);
    }
    final deletion = OsmChange(
      existingRelation.element!,
      hardDeleted: true,
      databaseId: existingRelation.databaseId,
    );
    return ProvidesFeatureResult(ProvidesFeatureAction.save, deletion);
  }

  final currentMembers =
      existingRelation.isDeleted ? (existingRelation.element?.members ?? const <OsmMember>[]) : effectiveMembers(existingRelation);
  final newMembers = buildProvidesFeatureMembers(
    targetId: targetId,
    entranceIds: ids,
    existing: currentMembers,
  );

  if (existingRelation.isDeleted) {
    // Pending deletion: revive the relation with the new member list.
    final baseMembers = existingRelation.element?.members ?? const <OsmMember>[];
    return ProvidesFeatureResult(
      ProvidesFeatureAction.save,
      OsmChange(
        existingRelation.element!,
        newMembers: _membersEqual(baseMembers, newMembers) ? null : newMembers,
        databaseId: existingRelation.databaseId,
      ),
    );
  }

  final baseMembers = existingRelation.element?.members ?? const <OsmMember>[];
  final same = _membersEqual(baseMembers, newMembers);
  final change = existingRelation.copy();
  change.newMembers = same ? null : newMembers;
  return ProvidesFeatureResult(ProvidesFeatureAction.save, change);
}

bool _membersEqual(List<OsmMember> a, List<OsmMember> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
