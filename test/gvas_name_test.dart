import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lannexus/data/services/gvas_name.dart';

List<int> _i32(int n) =>
    (ByteData(4)..setInt32(0, n, Endian.little)).buffer.asUint8List();

List<int> _string(String value) => [
  ..._i32(value.length + 1),
  ...ascii.encode(value),
  0,
];

Uint8List _emptySave() => Uint8List.fromList([
  ...ascii.encode('GVAS'),
  ..._i32(2),
  ..._i32(518),
  ...Uint8List(10),
  ..._string('test'),
  ..._i32(3),
  ..._i32(0),
  ..._string('/Test/Profile'),
  ..._string('None'),
  ..._i32(0),
]);

Uint8List _rename(Uint8List bytes, String name) => updateGvasName(
  bytes,
  saveClass: '/Test/Profile',
  property: 'Profile',
  structType: 'ProfileStruct',
  field: 'Name',
  value: name,
);

List<int> _tag(
  String field,
  String type,
  List<int> payload, {
  List<int> metadata = const [],
}) => [
  ..._string(field),
  ..._string(type),
  ..._i32(payload.length),
  ..._i32(0),
  ...metadata,
  0,
  ...payload,
];

Uint8List _saveWithSettings(String name) {
  final empty = _emptySave();
  final end = _string('None').length + 4;
  return Uint8List.fromList([
    ...empty.take(empty.length - end),
    ..._tag(
      'Profile',
      'StructProperty',
      [
        ..._tag('Name', 'NameProperty', _string(name)),
        ..._tag('Rank', 'IntProperty', _i32(12)),
        ..._string('None'),
      ],
      metadata: [..._string('ProfileStruct'), ...Uint8List(16)],
    ),
    ..._tag('Progress', 'IntProperty', _i32(32)),
    ...empty.skip(empty.length - end),
  ]);
}

void main() {
  test('adds a name to an empty save and replaces it on a repeat update', () {
    final template = _emptySave();
    final short = _rename(template, 'First');
    expect(latin1.decode(short), contains('First'));
    final long = _rename(short, 'Another Name');
    expect(latin1.decode(long), isNot(contains('First')));
    expect(long, _rename(template, 'Another Name'));
    expect(_rename(long, 'First'), short);
  });

  test('rejects a truncated file rather than replacing its contents', () {
    final full = _rename(_emptySave(), 'First');
    expect(
      () => _rename(Uint8List.sublistView(full, 0, full.length - 12), 'Next'),
      throwsFormatException,
    );
  });

  test('keeps sibling and top-level settings byte-for-byte', () {
    expect(
      _rename(_saveWithSettings('First'), 'Another Name'),
      _saveWithSettings('Another Name'),
    );
  });
}
