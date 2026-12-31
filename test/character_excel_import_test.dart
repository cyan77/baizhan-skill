import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:baizhan_skill/boss_catalog_service.dart';
import 'package:baizhan_skill/character_excel_import.dart';
import 'package:baizhan_skill/main.dart';
import 'package:baizhan_skill/season_bosses.dart';
import 'package:flutter_test/flutter_test.dart';

import 'character_excel_import_contract.dart' as contract;

void main() {
  test('standalone Excel import contract', contract.main);
  test('parses a supported single-sheet character workbook', () {
    final data = CharacterExcelParser.parse(contract.characterWorkbook());

    expect(data.name, '测试角色');
    expect(data.gender, '女性');
    expect(data.skillLevels, {'万花金创药': 8});
  });

  test('imports rank 13 and clamps ranks above the new cap', () {
    final data =
        CharacterExcelParser.parse(contract.characterWorkbook(rank: 13));
    expect(data.skillLevels, {'万花金创药': 13});
    final clamped =
        CharacterExcelParser.parse(contract.characterWorkbook(rank: 14));
    expect(clamped.skillLevels, {'万花金创药': 13});
  });

  test('old all-ten workbook matches latest stats without learning new bosses',
      () {
    final catalog = RemoteBossCatalog.fromJson(
        jsonDecode(File('data/baizhan-bosses.json').readAsStringSync())
            as Map<String, dynamic>);
    final store = SkillStore()..statRules = catalog.rules;
    store.bosses.addAll(catalog.bosses
        .map((raw) => Boss.fromJson(Map<String, dynamic>.from(raw as Map))));
    final data = CharacterExcelData(
      name: '全十重',
      gender: '女性',
      skillLevels: {
        for (final boss in store.bosses.where((b) => !isNewSeasonBoss(b.name)))
          for (final skill in boss.skills) skill.name: 10,
      },
    );
    final draft = excelSkillLevelsForDraft(store, data, isNewCharacter: true);
    final previewSpirit =
        store.statForLevels('女性', (s) => draft[s.name] ?? 1, true);
    final previewStamina =
        store.statForLevels('女性', (s) => draft[s.name] ?? 1, false);
    expect(previewSpirit, 62290);
    expect(previewStamina, 61210);
    store.addCharacter(
        name: data.name,
        gender: data.gender,
        school: '未设置',
        mind: '未设置',
        position: '输出',
        skillLevelsByName: draft);
    final character = store.characters.single;
    expect(store.stat(character.id, true), previewSpirit);
    expect(store.stat(character.id, false), previewStamina);
    final newSkill =
        store.bosses.firstWhere((b) => isNewSeasonBoss(b.name)).skills.first;
    expect(character.levels[newSkill.id], 0);
    character.levels[newSkill.id] = 13;
    store.importCharacterExcel(data);
    expect(character.levels[newSkill.id], 13);
    expect(store.upgradeOverview(character).exactCount(13), 1);
    store.dispose();
  });

  test('rejects damaged workbooks with a readable format error', () {
    expect(() => CharacterExcelParser.parse(Uint8List.fromList([1, 2, 3])),
        throwsA(anyOf(isA<FormatException>(), isA<ArchiveException>())));
  });
}
