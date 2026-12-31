import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:baizhan_skill/character_excel_import.dart';

void main() {
  final old = CharacterExcelParser.parse(characterWorkbook());
  if (old.name != '测试角色' ||
      old.gender != '女性' ||
      old.skillLevels.length != 1 ||
      old.skillLevels['万花金创药'] != 8) {
    throw StateError('old template import failed');
  }
  print('PASS: old template import');
  final updated =
      CharacterExcelParser.parse(characterWorkbook(rank: 11, extraRows: '''
    <row r="71"><c r="A71" t="inlineStr"><is><t>哈桑</t></is></c><c r="B71" t="inlineStr"><is><t>毒刃重击</t></is></c><c r="C71" t="inlineStr"><is><t>紫蔓安神</t></is></c></row>
    <row r="72"><c r="B72"><v>12</v></c><c r="C72"><v>0</v></c></row>
    <row r="77"><c r="B77" t="inlineStr"><is><t>凝霜寒珠</t></is></c></row>
    <row r="78"><c r="B78"><v>13</v></c></row>
    '''));
  final expected = {'万花金创药': 11, '毒刃重击': 12, '紫蔓安神': 0, '凝霜寒珠': 13};
  if (updated.skillLevels.length != expected.length ||
      expected.entries.any((e) => updated.skillLevels[e.key] != e.value)) {
    throw StateError('extended template import failed: ${updated.skillLevels}');
  }
  print('PASS: ranks 11, 12, 13, zero and appended boss rows');
  final clamped = CharacterExcelParser.parse(characterWorkbook(rank: 14));
  if (clamped.skillLevels['万花金创药'] != 13) {
    throw StateError('rank cap not enforced');
  }
  print('PASS: current rank cap');
}

Uint8List characterWorkbook({int rank = 8, String extraRows = ''}) {
  final archive = Archive()
    ..addFile(ArchiveFile.string('xl/workbook.xml', '''
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
  <sheets><sheet name="测试角色" sheetId="1" r:id="rId1"/></sheets>
</workbook>'''))
    ..addFile(ArchiveFile.string('xl/_rels/workbook.xml.rels', '''
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Target="worksheets/sheet1.xml"/>
</Relationships>'''))
    ..addFile(ArchiveFile.string('xl/worksheets/sheet1.xml', '''
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData>
    <row r="1"><c r="A1" t="inlineStr"><is><t>角色性别</t></is></c></row>
    <row r="2"><c r="A2" t="inlineStr"><is><t>女性</t></is></c></row>
    <row r="4"><c r="A4" t="inlineStr"><is><t>首领名字</t></is></c></row>
    <row r="5"><c r="B5" t="inlineStr"><is><t>万花金创药</t></is></c></row>
    <row r="6"><c r="B6"><v>$rank</v></c></row>
    $extraRows
  </sheetData>
</worksheet>'''));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}
