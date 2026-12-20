import 'package:every_door/helpers/entrance_label.dart';
import 'package:test/test.dart';

void main() {
  const strings = EntranceLabelStrings(
    entrance: 'Entrance',
    ref: 'Ref',
    flats: 'Flats',
    types: {
      'main': 'main',
      'staircase': 'staircase',
    },
  );

  test('Builds entrance description from tags', () {
    expect(
      buildEntranceLabel(
        {'entrance': 'staircase', 'ref': '2', 'addr:flats': '1-3'},
        strings,
      ),
      'Entrance: staircase, Ref 2, Flats 1-3',
    );
    expect(
      buildEntranceLabel({'entrance': 'service', 'ref': ' A '}, strings),
      'Entrance: service, Ref A',
    );
    expect(
      buildEntranceLabel({'entrance': 'yes'}, strings),
      'Entrance',
    );
    expect(buildEntranceLabel(const {}, strings), 'Entrance');
  });

  test('Builds short badge label', () {
    expect(buildEntranceBadgeLabel({'ref': ' 12 ', 'addr:flats': '1-3'}), '12');
    expect(buildEntranceBadgeLabel({'addr:flats': '1-3'}), '1-3');
    expect(buildEntranceBadgeLabel({'entrance': 'main'}), isNull);
  });
}
