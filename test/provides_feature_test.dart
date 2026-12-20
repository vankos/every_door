import 'dart:convert';

import 'package:every_door/helpers/osm_api_converters.dart';
import 'package:every_door/helpers/provides_feature.dart';
import 'package:every_door/helpers/tags/element_kind.dart';
import 'package:every_door/models/amenity.dart';
import 'package:every_door/models/osm_element.dart';
import 'package:every_door/providers/osm_api.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:test/test.dart';
import 'package:xml/xml.dart';

const kLocation = LatLng(55.75, 37.62);

OsmElement makeNode(int id, Map<String, String> tags) => OsmElement(
      source: 'osm',
      id: OsmId(OsmElementType.node, id),
      version: 1,
      timestamp: DateTime(2024),
      tags: tags,
      center: kLocation,
    );

OsmElement makeRelation(int id, List<OsmMember> members,
        {int version = 1, Map<String, String>? tags}) =>
    OsmElement(
      source: 'osm',
      id: OsmId(OsmElementType.relation, id),
      version: version,
      timestamp: DateTime(2024),
      tags: tags ?? {'type': kProvidesFeatureType},
      center: kLocation,
      members: members,
    );

OsmChange makeVenue({int id = 100}) =>
    OsmChange(makeNode(id, {'shop': 'cafe', 'name': 'Cafe'}));

OsmChange makeRelationChange(int id, List<OsmMember> members) =>
    OsmChange(makeRelation(id, members));

void main() {
  ElementKind.reset();

  test('Entrance link is shown only for venues', () {
    final venue = OsmChange.create(
        tags: {'amenity': 'cafe'}, location: kLocation, source: 'osm');
    expect(supportsEntranceLink(venue), isTrue);

    final building = OsmChange.create(
        tags: {'building': 'yes'}, location: kLocation, source: 'osm');
    expect(supportsEntranceLink(building), isFalse);

    final address = OsmChange.create(
        tags: {'addr:housenumber': '1'}, location: kLocation, source: 'osm');
    expect(supportsEntranceLink(address), isFalse);

    final entrance = OsmChange.create(
        tags: {'entrance': 'main'}, location: kLocation, source: 'osm');
    expect(supportsEntranceLink(entrance), isFalse);

    final tree = OsmChange.create(
        tags: {'natural': 'tree'}, location: kLocation, source: 'osm');
    expect(supportsEntranceLink(tree), isFalse);

    final fixme = OsmChange.create(
        tags: {'amenity': 'fixme', 'fixme': 'type', 'fixme:type': 'test'},
        location: kLocation,
        source: 'osm');
    expect(supportsEntranceLink(fixme), isFalse);
  });

  test('Creates a new provides_feature relation for a venue', () {
    final venue = makeVenue();
    final target = targetIdForVenue(venue);
    expect(target, OsmId(OsmElementType.node, 100));

    final result = planProvidesFeatureUpdate(
      venue: venue,
      entranceIds: [
        OsmId(OsmElementType.node, 1),
        OsmId(OsmElementType.node, 2),
        OsmId(OsmElementType.node, 1), // duplicate
      ],
    );
    expect(result.action, ProvidesFeatureAction.save);
    final change = result.change!;
    expect(change.isNew, isTrue);
    expect(change.elementType, OsmElementType.relation);
    expect(change.getFullTags(), {'type': kProvidesFeatureType});

    final members = effectiveMembers(change);
    expect(members.where((m) => m.role == kProvidesFeatureTargetRole).length,
        1);
    expect(members.first, OsmMember(target, kProvidesFeatureTargetRole));
    expect(
      linkedEntrances(change),
      [
        OsmId(OsmElementType.node, 1),
        OsmId(OsmElementType.node, 2),
      ],
    );
    expect(members.length, 3);

    change.newId = -1;
    final element = change.toElement();
    expect(element.type, OsmElementType.relation);
    expect(element.members, members);
  });

  test('Updates an existing relation without duplicating it', () {
    final venue = makeVenue();
    final relation = makeRelationChange(10, [
      OsmMember(targetIdForVenue(venue), kProvidesFeatureTargetRole),
      const OsmMember(OsmId(OsmElementType.node, 1), kProvidesFeatureEntranceRole),
    ]);

    expect(
      findProvidesFeatureRelation([makeVenue(), relation], targetIdForVenue(venue)),
      same(relation),
    );
    expect(
      findProvidesFeatureRelation([makeVenue()], targetIdForVenue(venue)),
      isNull,
    );

    final result = planProvidesFeatureUpdate(
      venue: venue,
      entranceIds: [
        const OsmId(OsmElementType.node, 1),
        const OsmId(OsmElementType.node, 2),
      ],
      existingRelation: relation,
    );
    expect(result.action, ProvidesFeatureAction.save);
    final change = result.change!;
    expect(change.isNew, isFalse);
    expect(change.element!.id, const OsmId(OsmElementType.relation, 10));
    expect(
      linkedEntrances(change),
      [OsmId(OsmElementType.node, 1), OsmId(OsmElementType.node, 2)],
    );
    expect(change.newMembers!.length, 3);
    expect(
      change.newMembers!
          .where((m) => m.role == kProvidesFeatureTargetRole)
          .length,
      1,
    );

    // Saving the same selection again marks nothing as modified.
    final relationWithBoth = makeRelationChange(10, [
      OsmMember(targetIdForVenue(venue), kProvidesFeatureTargetRole),
      const OsmMember(OsmId(OsmElementType.node, 1), kProvidesFeatureEntranceRole),
      const OsmMember(OsmId(OsmElementType.node, 2), kProvidesFeatureEntranceRole),
    ]);
    final again = planProvidesFeatureUpdate(
      venue: venue,
      entranceIds: [
        const OsmId(OsmElementType.node, 1),
        const OsmId(OsmElementType.node, 2),
      ],
      existingRelation: relationWithBoth,
    );
    expect(again.action, ProvidesFeatureAction.save);
    expect(again.change!.newMembers, isNull);
    expect(again.change!.isModified, isFalse);
  });

  test('Removes entrances by deleting the relation when none selected', () {
    final venue = makeVenue();

    final existing = makeRelationChange(10, [
      OsmMember(targetIdForVenue(venue), kProvidesFeatureTargetRole),
      const OsmMember(OsmId(OsmElementType.node, 1), kProvidesFeatureEntranceRole),
    ]);
    final deletion = planProvidesFeatureUpdate(
      venue: venue,
      entranceIds: const [],
      existingRelation: existing,
    );
    expect(deletion.action, ProvidesFeatureAction.save);
    expect(deletion.change!.isHardDeleted, isTrue);
    expect(deletion.change!.isNew, isFalse);
    expect(deletion.change!.id, const OsmId(OsmElementType.relation, 10));

    final newRelation = OsmChange.create(
      tags: {'type': kProvidesFeatureType},
      location: kLocation,
      source: 'osm',
      newMembers: [
        OsmMember(targetIdForVenue(venue), kProvidesFeatureTargetRole),
        const OsmMember(OsmId(OsmElementType.node, 1), kProvidesFeatureEntranceRole),
      ],
    );
    final localDeletion = planProvidesFeatureUpdate(
      venue: venue,
      entranceIds: const [],
      existingRelation: newRelation,
    );
    expect(localDeletion.action, ProvidesFeatureAction.deleteLocal);
    expect(localDeletion.change, same(newRelation));

    // A pending deletion is reverted when an entrance is selected again.
    final pendingDeletion = OsmChange(
      makeRelation(10, [
        OsmMember(targetIdForVenue(venue), kProvidesFeatureTargetRole),
        const OsmMember(OsmId(OsmElementType.node, 1), kProvidesFeatureEntranceRole),
      ]),
      hardDeleted: true,
    );
    expect(linkedEntrances(pendingDeletion), isEmpty);
    final revived = planProvidesFeatureUpdate(
      venue: venue,
      entranceIds: const [OsmId(OsmElementType.node, 1)],
      existingRelation: pendingDeletion,
    );
    expect(revived.action, ProvidesFeatureAction.save);
    expect(revived.change!.isHardDeleted, isFalse);
    expect(revived.change!.isModified, isFalse);
  });

  test('New venue and entrance use stable temporary ids', () {
    final venue = OsmChange.create(
      tags: {'amenity': 'cafe'},
      location: kLocation,
      source: 'osm',
      databaseId: 'venue-uuid',
    );
    final entrance = OsmChange.create(
      tags: {'entrance': 'main'},
      location: kLocation,
      source: 'osm',
      databaseId: 'entrance-uuid',
    );
    final venueTemp = temporaryIdForDatabaseId('venue-uuid');
    final entranceTemp = temporaryIdForDatabaseId('entrance-uuid');
    expect(venueTemp, lessThan(-999999));
    expect(venueTemp, equals(temporaryIdForDatabaseId('venue-uuid')));
    expect(venueTemp, isNot(equals(entranceTemp)));

    final venueId = targetIdForVenue(venue);
    expect(venueId, OsmId(OsmElementType.node, venueTemp));
    expect(entranceIdForChange(entrance), OsmId(OsmElementType.node, entranceTemp));

    final result = planProvidesFeatureUpdate(
      venue: venue,
      entranceIds: [entranceIdForChange(entrance)],
    );
    final change = result.change!;
    expect(effectiveMembers(change), [
      OsmMember(venueId, kProvidesFeatureTargetRole),
      OsmMember(entranceIdForChange(entrance), kProvidesFeatureEntranceRole),
    ]);
  });

  test('Upload XML links new relation members to placeholders', () {
    final container = ProviderContainer();
    try {
      final api = container.read(osmApiProvider);
      final venue = OsmChange.create(
        tags: {'amenity': 'cafe'},
        location: kLocation,
        source: 'osm',
        databaseId: 'venue-uuid',
      );
      final entrance = OsmChange.create(
        tags: {'entrance': 'main'},
        location: kLocation,
        source: 'osm',
        databaseId: 'entrance-uuid',
      );
      final relation = planProvidesFeatureUpdate(
        venue: venue,
        entranceIds: [entranceIdForChange(entrance)],
      ).change!;

      final changes = [relation, venue, entrance]..sort();
      expect(changes.last, same(relation));
      expect(relation.compareTo(venue), greaterThan(0));
      expect(venue.compareTo(relation), lessThan(0));

      final idMap = <OsmId, OsmElement>{};
      final xml = api.buildOsmChange(changes, '99', idMap);
      final doc = XmlDocument.parse(xml);
      expect(doc.findAllElements('create').length, equals(3));

      XmlElement nodeWithTag(String key, String value) =>
          doc.findAllElements('node').firstWhere((node) => node
              .findElements('tag')
              .any((tag) =>
                  tag.getAttribute('k') == key &&
                  tag.getAttribute('v') == value));

      final venueXml = nodeWithTag('amenity', 'cafe');
      final entranceXml = nodeWithTag('entrance', 'main');
      final relationXml = doc.findAllElements('relation').single;

      final venueId = int.parse(venueXml.getAttribute('id')!);
      final entranceId = int.parse(entranceXml.getAttribute('id')!);
      final relationId = int.parse(relationXml.getAttribute('id')!);
      expect(venueId, lessThan(0));
      expect(entranceId, lessThan(0));
      expect(relationId, lessThan(0));
      expect(venueId, isNot(equals(entranceId)));
      expect(relationId, isNot(equals(venueId)));
      expect(venue.newId, venueId);
      expect(entrance.newId, entranceId);

      final members = relationXml.findElements('member').toList();
      expect(members.length, equals(2));
      expect(
        members.any((m) =>
            m.getAttribute('type') == 'node' &&
            int.parse(m.getAttribute('ref')!) == venueId &&
            m.getAttribute('role') == kProvidesFeatureTargetRole),
        isTrue,
      );
      expect(
        members.any((m) =>
            m.getAttribute('type') == 'node' &&
            int.parse(m.getAttribute('ref')!) == entranceId &&
            m.getAttribute('role') == kProvidesFeatureEntranceRole),
        isTrue,
      );
      expect(
        relationXml
            .findElements('tag')
            .any((t) => t.getAttribute('k') == 'type' && t.getAttribute('v') == kProvidesFeatureType),
        isTrue,
      );
      expect(relationXml.parentElement!.name.local, 'create');
      expect(idMap.length, equals(3));
      expect(
        idMap[OsmId(OsmElementType.relation, relationId)]!.members,
        [
          OsmMember(OsmId(OsmElementType.node, venueId), kProvidesFeatureTargetRole),
          OsmMember(OsmId(OsmElementType.node, entranceId), kProvidesFeatureEntranceRole),
        ],
      );
    } finally {
      container.dispose();
    }
  });

  test('Upload XML modifies an existing provides_feature relation', () {
    final container = ProviderContainer();
    try {
      final api = container.read(osmApiProvider);
      final venue = makeVenue();
      final existing = makeRelationChange(10, [
        OsmMember(targetIdForVenue(venue), kProvidesFeatureTargetRole),
        const OsmMember(OsmId(OsmElementType.node, 1), kProvidesFeatureEntranceRole),
      ]);
      final change = planProvidesFeatureUpdate(
        venue: venue,
        entranceIds: const [OsmId(OsmElementType.node, 2)],
        existingRelation: existing,
      ).change!;

      final xml = api.buildOsmChange([change], '99');
      final doc = XmlDocument.parse(xml);
      final relationXml = doc.findAllElements('relation').single;
      expect(relationXml.parentElement!.name.local, 'modify');
      expect(relationXml.getAttribute('id'), '10');
      expect(relationXml.getAttribute('version'), '1');
      final members = relationXml.findElements('member').toList();
      expect(members.length, equals(2));
      expect(
        members.any((m) =>
            m.getAttribute('role') == kProvidesFeatureTargetRole &&
            m.getAttribute('ref') == '100'),
        isTrue,
      );
      expect(
        members.any((m) =>
            m.getAttribute('role') == kProvidesFeatureEntranceRole &&
            m.getAttribute('type') == 'node' &&
            m.getAttribute('ref') == '2'),
        isTrue,
      );
      expect(
        members.any((m) => m.getAttribute('ref') == '1'),
        isFalse,
      );
    } finally {
      container.dispose();
    }
  });

  test('Change JSON round-trips relation members for new and modified relations', () {
    final newRelation = OsmChange.create(
      tags: {'type': kProvidesFeatureType},
      location: kLocation,
      source: 'osm',
      databaseId: 'new-rel',
      newMembers: [
        const OsmMember(OsmId(OsmElementType.node, 100), kProvidesFeatureTargetRole),
        const OsmMember(OsmId(OsmElementType.node, 1), kProvidesFeatureEntranceRole),
      ],
    );
    final newRow = {...newRelation.toJson(), 'version': null};
    final parsedNew = OsmChange.fromJson(newRow);
    expect(parsedNew.isNew, isTrue);
    expect(parsedNew.databaseId, 'new-rel');
    expect(parsedNew.elementType, OsmElementType.relation);
    expect(parsedNew.newMembers, newRelation.newMembers);
    expect(linkedEntrances(parsedNew), [const OsmId(OsmElementType.node, 1)]);

    final element = makeRelation(10, [
      const OsmMember(OsmId(OsmElementType.node, 100), kProvidesFeatureTargetRole),
      const OsmMember(OsmId(OsmElementType.node, 1), kProvidesFeatureEntranceRole),
    ]);
    final modified = OsmChange(element, newMembers: [
      const OsmMember(OsmId(OsmElementType.node, 100), kProvidesFeatureTargetRole),
      const OsmMember(OsmId(OsmElementType.node, 2), kProvidesFeatureEntranceRole),
    ]);
    final modifiedRow = {...element.toJson(), ...modified.toJson()};
    modifiedRow['new_tags'] = json.encode(modified.newTags);
    final parsedModified = OsmChange.fromJson(modifiedRow);
    expect(parsedModified.isNew, isFalse);
    expect(parsedModified.element!.id, const OsmId(OsmElementType.relation, 10));
    expect(parsedModified.newMembers, modified.newMembers);
    expect(linkedEntrances(parsedModified),
        [const OsmId(OsmElementType.node, 2)]);
  });

  test('Detects provides_feature relation changes', () {
    expect(isProvidesFeatureChange(makeRelationChange(10, [])), isTrue);
    expect(
      isProvidesFeatureChange(OsmChange.create(
        tags: {'type': kProvidesFeatureType},
        location: kLocation,
        source: 'osm',
        newMembers: const [
          OsmMember(OsmId(OsmElementType.node, 100), kProvidesFeatureTargetRole),
        ],
      )),
      isTrue,
    );
    expect(isProvidesFeatureChange(makeVenue()), isFalse);
    expect(
      isProvidesFeatureChange(OsmChange(makeRelation(11, const [],
          tags: {'type': 'route'}))),
      isFalse,
    );
  });

  test('FilterAmenities keeps provides_feature relations', () {
    final venue = makeNode(100, {'shop': 'cafe'});
    final relation = makeRelation(10, [
      const OsmMember(OsmId(OsmElementType.node, 100), kProvidesFeatureTargetRole),
      const OsmMember(OsmId(OsmElementType.node, 1), kProvidesFeatureEntranceRole),
    ]);
    final otherRelation = makeRelation(11, [
      const OsmMember(OsmId(OsmElementType.node, 100), ''),
    ], tags: {'type': 'route'});
    final result = const FilterAmenities()
        .convert([venue, relation, otherRelation]);
    expect(result, contains(relation));
    expect(result, contains(venue));
    expect(result, isNot(contains(otherRelation)));
  });
}
