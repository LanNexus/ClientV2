import 'dart:convert';
import 'dart:typed_data';

/// Change one FName inside a tagged struct in a UE4 SaveGame file.
/// Unrelated properties, headers, and trailing data are kept byte-for-byte.
Uint8List updateGvasName(
  Uint8List bytes, {
  required String saveClass,
  required String property,
  required String structType,
  required String field,
  required String value,
}) {
  final reader = _Reader(bytes);
  if (reader.i32() != 0x53415647 || reader.i32() != 2 || reader.i32() < 503) {
    throw const FormatException('Unsupported UE4 save format');
  }
  reader.skip(10); // Engine version numbers and changelist
  reader.string();
  if (reader.i32() != 3) {
    throw const FormatException('Unsupported custom version format');
  }
  final versionCount = reader.i32();
  reader.skip(versionCount * 20);
  if (reader.string() != saveClass) {
    throw const FormatException('Unexpected save class');
  }

  final top = reader.properties();
  final container = top.tags[property];
  final nameData = _stringBytes(value);
  if (container == null) {
    final payload = [
      ..._tagBytes(field, 'NameProperty', nameData),
      ..._stringBytes('None'),
    ];
    final structHeader = [..._stringBytes(structType), ...Uint8List(16)];
    return _splice(
      bytes,
      top.end,
      top.end,
      _tagBytes(property, 'StructProperty', payload, structHeader),
    );
  }

  if (container.type != 'StructProperty' ||
      container.structType != structType) {
    throw const FormatException('Unexpected struct type');
  }
  final nested = _Reader(
    bytes,
    start: container.start,
    limit: container.end,
  ).properties();
  final original = nested.tags[field];
  if (original != null && original.type != 'NameProperty') {
    throw const FormatException('Unexpected name property type');
  }
  final replacement = original == null
      ? _tagBytes(field, 'NameProperty', nameData)
      : nameData;
  final start = original?.start ?? nested.end;
  final end = original?.end ?? nested.end;
  final delta = replacement.length - (end - start);
  final updated = _splice(bytes, start, end, replacement);
  final data = ByteData.sublistView(updated);
  if (original != null) {
    data.setInt32(original.sizeOffset, nameData.length, Endian.little);
  }
  data.setInt32(
    container.sizeOffset,
    container.end - container.start + delta,
    Endian.little,
  );
  return updated;
}

List<int> _intBytes(int value) =>
    (ByteData(4)..setInt32(0, value, Endian.little)).buffer.asUint8List();

List<int> _stringBytes(String value) {
  if (value.contains('\u0000')) {
    throw const FormatException('Save names cannot contain NUL');
  }
  if (value.codeUnits.every((unit) => unit < 128)) {
    return [..._intBytes(value.length + 1), ...value.codeUnits, 0];
  }
  return [
    ..._intBytes(-value.length - 1),
    for (final unit in value.codeUnits) ...[unit & 255, unit >> 8],
    0,
    0,
  ];
}

List<int> _tagBytes(
  String name,
  String type,
  List<int> value, [
  List<int> metadata = const [],
]) => [
  ..._stringBytes(name),
  ..._stringBytes(type),
  ..._intBytes(value.length),
  ..._intBytes(0), // Array index
  ...metadata,
  0, // No property GUID
  ...value,
];

Uint8List _splice(Uint8List bytes, int start, int end, List<int> value) {
  final updated = Uint8List(bytes.length + value.length - (end - start));
  updated.setRange(0, start, bytes);
  updated.setRange(start, start + value.length, value);
  updated.setRange(start + value.length, updated.length, bytes, end);
  return updated;
}

typedef _Tag = ({
  String type,
  String? structType,
  int start,
  int end,
  int sizeOffset,
});

class _Reader {
  final Uint8List bytes;
  final ByteData data;
  final int limit;
  int offset;

  _Reader(this.bytes, {int start = 0, int? limit})
    : offset = start,
      limit = limit ?? bytes.length,
      data = ByteData.sublistView(bytes);

  void skip(int length) {
    if (length < 0 || length > limit - offset) {
      throw const FormatException('Truncated UE4 save');
    }
    offset += length;
  }

  int i32() {
    final start = offset;
    skip(4);
    return data.getInt32(start, Endian.little);
  }

  int byte() {
    final start = offset;
    skip(1);
    return bytes[start];
  }

  String string() {
    final length = i32();
    if (length == 0) return '';
    final start = offset;
    if (length > 0) {
      skip(length);
      if (bytes[offset - 1] != 0)
        throw const FormatException('Invalid FString');
      return latin1.decode(Uint8List.sublistView(bytes, start, offset - 1));
    }
    skip(-length * 2);
    if (data.getUint16(offset - 2, Endian.little) != 0) {
      throw const FormatException('Invalid wide FString');
    }
    return String.fromCharCodes([
      for (var i = start; i < offset - 2; i += 2)
        data.getUint16(i, Endian.little),
    ]);
  }

  ({Map<String, _Tag> tags, int end}) properties() {
    final tags = <String, _Tag>{};
    while (true) {
      final start = offset;
      final name = string();
      if (name == 'None') return (tags: tags, end: start);
      final type = string();
      final sizeOffset = offset;
      final size = i32();
      final arrayIndex = i32();
      String? structType;
      switch (type) {
        case 'StructProperty':
          structType = string();
          skip(16);
        case 'BoolProperty':
          skip(1);
        case 'ByteProperty':
        case 'EnumProperty':
        case 'ArrayProperty':
        case 'SetProperty':
          string();
        case 'MapProperty':
          string();
          string();
      }
      final hasGuid = byte();
      if (hasGuid > 1)
        throw const FormatException('Invalid property GUID flag');
      if (hasGuid == 1) skip(16);
      final valueStart = offset;
      skip(size);
      if (arrayIndex == 0) {
        tags.putIfAbsent(
          name,
          () => (
            type: type,
            structType: structType,
            start: valueStart,
            end: offset,
            sizeOffset: sizeOffset,
          ),
        );
      }
    }
  }
}
