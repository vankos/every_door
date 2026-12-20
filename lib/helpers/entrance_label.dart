// Copyright 2022-2025 Ilya Zverev
// This file is a part of Every Door, distributed under GPL v3 or later version.
// Refer to LICENSE file and https://www.gnu.org/licenses/gpl-3.0.html for details.

/// Localized strings used to describe an entrance marker.
class EntranceLabelStrings {
  final String entrance;
  final String ref;
  final String flats;
  final Map<String, String> types;

  const EntranceLabelStrings({
    required this.entrance,
    required this.ref,
    required this.flats,
    required this.types,
  });
}

/// Builds a readable description of an entrance from its OSM tags
/// (type, ref and addr:flats). Used for marker accessibility labels
/// and tooltips. Falls back to the plain entrance noun when there are
/// no descriptive tags.
String buildEntranceLabel(Map<String, String> tags, EntranceLabelStrings strings) {
  final parts = <String>[];
  final type = tags['entrance']?.trim();
  if (type != null && type.isNotEmpty && type != 'yes') {
    parts.add(strings.types[type] ?? type);
  }
  final ref = tags['ref']?.trim();
  if (ref != null && ref.isNotEmpty) {
    parts.add('${strings.ref} $ref');
  }
  final flats = tags['addr:flats']?.trim();
  if (flats != null && flats.isNotEmpty) {
    parts.add('${strings.flats} $flats');
  }
  if (parts.isEmpty) return strings.entrance;
  return '${strings.entrance}: ${parts.join(', ')}';
}

/// Short visible badge label for an entrance marker.
String? buildEntranceBadgeLabel(Map<String, String> tags) {
  final ref = tags['ref']?.trim();
  if (ref != null && ref.isNotEmpty) return ref;
  final flats = tags['addr:flats']?.trim();
  if (flats != null && flats.isNotEmpty) return flats;
  return null;
}
