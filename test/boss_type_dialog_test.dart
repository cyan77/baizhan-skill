import 'dart:convert';
import 'dart:io';

import 'package:baizhan_skill/main.dart';
import 'package:baizhan_skill/training_book.dart';
import 'package:baizhan_skill/boss_catalog_service.dart';
import 'package:baizhan_skill/sync_service.dart';
import 'package:baizhan_skill/update_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const localStorageChannel = MethodChannel('baizhan_skill/local_storage');
  setUpAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(localStorageChannel, (call) async => false);
  });
  tearDownAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(localStorageChannel, null);
  });

  test('release versions compare numerically', () {
    expect(isVersionNewer('0.1.3', '0.1.2'), isTrue);
    expect(isVersionNewer('v0.2.0', '0.1.9'), isTrue);
    expect(isVersionNewer('0.1.2', '0.1.2+3'), isFalse);
  });

  test('Windows update assets match the installed package type', () {
    expect(windowsUpdateAssetName(installed: true),
        'BaizhanSkill-Windows-x64-Setup.exe');
    expect(windowsUpdateAssetName(installed: false),
        'BaizhanSkill-Windows-x64.zip');
    expect(
        isWindowsInstalledExecutablePath(
            r'C:\Program Files\BaizhanSkill\baizhan_skill.exe'),
        isTrue);
    expect(
        isWindowsInstalledExecutablePath(
            r'D:\Downloads\BaizhanSkill\baizhan_skill.exe'),
        isFalse);
  });

  test('release download uses the platform asset instead of the tag page', () {
    final release = AppRelease(
        version: '0.1.20',
        notes: '',
        pageUri: Uri.parse(
            'https://github.com/cyan77/baizhan-skill/releases/tag/v0.1.20'),
        assets: const {
          windowsPortableAssetName:
              'https://github.com/cyan77/baizhan-skill/releases/download/v0.1.20/BaizhanSkill-Windows-x64.zip',
          windowsInstallerAssetName:
              'https://github.com/cyan77/baizhan-skill/releases/download/v0.1.20/BaizhanSkill-Windows-x64-Setup.exe',
          macosInstallerAssetName:
              'https://github.com/cyan77/baizhan-skill/releases/download/v0.1.20/BaizhanSkill-macOS-Setup.pkg'
        }.map((key, value) => MapEntry(key, Uri.parse(value))));

    final expected = Platform.isWindows
        ? windowsUpdateAssetName(installed: isWindowsInstalledBuild())
        : Platform.isMacOS
            ? macosInstallerAssetName
            : null;
    expect(release.platformDownloadUri?.path,
        expected == null ? release.pageUri.path : contains(expected));
  });

  test('navigation configuration supports visibility and ordering', () {
    final store = SkillStore();
    store.setNavigationConfiguration(
        ['bosses', 'characters', 'all', 'featured'],
        {'bosses', 'all'},
        {'bosses': '首领设置'});

    expect(store.navigationOrder.first, 'bosses');
    expect(store.navigationVisible, {'bosses', 'all'});
    expect(store.navigationLabels['bosses'], '首领设置');
    expect(
        navigationPageOptions.firstWhere((item) => item.id == 'featured').label,
        '关注技能');
    expect(navigationPageOptions.firstWhere((item) => item.id == 'all').label,
        '首领技能');
  });

  test('legacy skill navigation is merged into one entry', () async {
    SharedPreferences.setMockInitialValues({
      SkillStore.storageKey: jsonEncode({
        'characters': [],
        'bosses': [],
        'importantSkills': [],
        'purpleSkills': [],
        'maxSkillRank': 10,
        'selectedCharacterId': '',
        'page': 2,
        'navigationOrder': [
          'important',
          'tradable',
          'all',
          'characters',
          'bosses'
        ],
        'navigationVisible': ['important', 'tradable', 'all'],
        'navigationLabels': <String, String>{}
      })
    });
    final store = SkillStore(
        bossCatalogService: _FakeBossCatalogService(RemoteBossCatalog(
            version: 1, updatedAt: '', notes: '', bosses: [])));

    await store.load();

    expect(store.navigationOrder, containsAllInOrder(['featured', 'all']));
    expect(store.navigationOrder.where((id) => id == 'featured'), hasLength(1));
    expect(store.navigationVisible, containsAll({'featured', 'all'}));
    expect(store.page, 1);
    expect(store.featuredSkillsTab, 1);
  });

  test('weekly CD uses Monday as the start of each week', () {
    expect(currentWeekKey(DateTime(2026, 9, 21)), '2026-09-21');
    expect(currentWeekKey(DateTime(2026, 9, 27)), '2026-09-21');
    expect(currentWeekKey(DateTime(2026, 9, 28)), '2026-09-28');
  });

  test('scheduled local data migration writes to the selected file', () async {
    final directory = await Directory.systemTemp.createTemp('baizhan-test-');
    addTearDown(() => directory.delete(recursive: true));
    final target = File('${directory.path}/baizhan-skill-data.json');
    final raw = jsonEncode({
      'characters': [],
      'bosses': [],
      'importantSkills': [],
      'purpleSkills': [],
      'maxSkillRank': 10,
      'selectedCharacterId': '',
      'page': 0,
      'navigationOrder': defaultNavigationOrder,
      'navigationVisible': defaultNavigationVisible,
      'navigationLabels': <String, String>{}
    });
    SharedPreferences.setMockInitialValues({
      SkillStore.storageKey: raw,
      SkillStore.pendingLocalDataPathKey: target.path
    });

    final store = SkillStore(
        bossCatalogService: _FakeBossCatalogService(RemoteBossCatalog(
            version: 1, updatedAt: '', notes: '', bosses: [])));
    await store.load();

    expect(store.localDataPath, target.path);
    expect(store.localDataMigrationPending, isFalse);
    expect(await target.readAsString(), raw);
    expect(
        (await SharedPreferences.getInstance())
            .getString(SkillStore.storageKey),
        isNull);
  });

  test('local data migration completes immediately without a restart',
      () async {
    final directory = await Directory.systemTemp.createTemp('baizhan-test-');
    addTearDown(() => directory.delete(recursive: true));
    final target = File('${directory.path}/immediate-data.json');
    SharedPreferences.setMockInitialValues({});
    final store = SkillStore(
        bossCatalogService: _FakeBossCatalogService(RemoteBossCatalog(
            version: 1, updatedAt: '', notes: '', bosses: [])));
    await store.load();

    await store.migrateLocalData(target.path);

    expect(store.localDataPath, target.path);
    expect(store.localDataMigrationPending, isFalse);
    expect(await target.exists(), isTrue);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString(SkillStore.localDataPathKey), target.path);
    expect(preferences.getString(SkillStore.pendingLocalDataPathKey), isNull);
  });

  test('failed local data migration remains retryable', () async {
    final directory = await Directory.systemTemp.createTemp('baizhan-test-');
    addTearDown(() => directory.delete(recursive: true));
    SharedPreferences.setMockInitialValues({});
    final store = SkillStore(
        bossCatalogService: _FakeBossCatalogService(RemoteBossCatalog(
            version: 1, updatedAt: '', notes: '', bosses: [])));
    await store.load();

    await expectLater(
        store.migrateLocalData(directory.path), throwsA(anything));

    expect(store.localDataMigrationPending, isTrue);
    expect(store.pendingLocalDataPath, directory.path);
    expect(store.localDataLocationLabel(), contains('点击重试'));
  });

  test('Boss collection progress uses the next rank target', () {
    final store = SkillStore();
    final boss = Boss(
        id: 'progress-boss',
        name: '进度 Boss',
        spirit: 24,
        stamina: 56,
        skills: List.generate(
            4, (index) => Skill(id: 'progress-$index', name: '技能$index')));
    final character = CharacterData(
        id: 'progress-character',
        name: '进度角色',
        gender: '女性',
        school: '未设置',
        mind: '未设置',
        position: 'dps',
        levels: const {
          'progress-0': 8,
          'progress-1': 8,
          'progress-2': 9,
          'progress-3': 10
        });
    store.bosses.add(boss);
    store.characters.add(character);

    final progress = bossCollectionProgress(store, character, boss);
    expect(progress.completedRank, 8);
    expect(progress.strategyRank, 9);
    expect(progress.collectedSkills, 2);
    expect(progress.totalSkills, 4);
    expect(chineseRankLabel(progress.strategyRank), '九重');
  });

  test('summary skill rank edits sync all matching skill records', () {
    final store = SkillStore();
    store.bosses.add(Boss(
        id: 'summary-boss',
        name: '汇总首领',
        spirit: 40,
        stamina: 40,
        skills: [
          Skill(id: 'summary-skill-1', name: '汇总技能'),
          Skill(id: 'summary-skill-2', name: '汇总技能')
        ]));
    store.characters.add(CharacterData(
        id: 'summary-character',
        name: '汇总角色',
        gender: '女性',
        school: '未设置',
        mind: '未设置',
        position: '输出',
        levels: const {}));

    store.setLevelForSkillName('summary-character', '汇总技能', 7);

    expect(store.level('summary-character', 'summary-skill-1'), 7);
    expect(store.level('summary-character', 'summary-skill-2'), 7);
    expect(store.skillLevelForName('summary-character', '汇总技能'), 7);
  });

  testWidgets('all skills strategy header toggles Boss ordering',
      (tester) async {
    final store = SkillStore();
    final highBoss = Boss(
        id: 'high-boss',
        name: '高进度首领',
        spirit: 40,
        stamina: 40,
        skills: [Skill(id: 'high-skill', name: '高进度技能')]);
    final lowBoss = Boss(
        id: 'low-boss',
        name: '低进度首领',
        spirit: 40,
        stamina: 40,
        skills: [Skill(id: 'low-skill', name: '低进度技能')]);
    final character = CharacterData(
        id: 'sort-character',
        name: '排序角色',
        gender: '女性',
        school: '未设置',
        mind: '未设置',
        position: 'dps',
        levels: const {'high-skill': 9, 'low-skill': 7});
    store.bosses.addAll([lowBoss, highBoss]);
    store.characters.add(character);
    store.selectedCharacterId = character.id;

    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AllSkillsPage(store: store))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置当前角色全部技能重数'));
    await tester.pumpAndSettle();
    expect(find.text('7 重'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('低进度首领')).dy,
        lessThan(tester.getTopLeft(find.text('高进度首领')).dy));

    await tester.tap(find.text('攻略进度'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('高进度首领')).dy,
        lessThan(tester.getTopLeft(find.text('低进度首领')).dy));

    await tester.tap(find.text('攻略进度'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('低进度首领')).dy,
        lessThan(tester.getTopLeft(find.text('高进度首领')).dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('important and tradable skills share one switchable page',
      (tester) async {
    final store = SkillStore();
    store.bosses.add(Boss(
        id: 'featured-boss',
        name: '汇总首领',
        spirit: 40,
        stamina: 40,
        skills: [
          Skill(id: 'important-skill', name: '测试重要技能'),
          Skill(id: 'tradable-skill', name: '测试可交易技能', tradable: true)
        ]));
    store.characters.add(CharacterData(
        id: 'featured-character',
        name: '汇总角色',
        gender: '女性',
        school: '万花',
        mind: '花间游',
        position: '输出',
        levels: const {'important-skill': 13, 'tradable-skill': 11}));
    store.characters.add(CharacterData(
        id: 'completed-featured-character',
        name: '已完成角色',
        gender: '女性',
        school: '万花',
        mind: '花间游',
        position: '输出',
        levels: const {'important-skill': 13, 'tradable-skill': 13}));
    store.importantSkills.add('测试重要技能');
    store.purpleSkills.add('测试可交易技能');

    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: FeaturedSkillsPage(store: store))));
    await tester.pumpAndSettle();
    expect(find.text('重要技能'), findsOneWidget);
    expect(find.text('可交易技能'), findsOneWidget);
    expect(find.text('1 个重要技能'), findsOneWidget);
    expect(find.text('添加技能'), findsOneWidget);
    expect(find.text('测试重要技能'), findsOneWidget);
    expect(find.text('测试可交易技能'), findsNothing);
    expect(find.text('2/2 个角色已全部收集'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    await tester.tap(find.text('测试重要技能'));
    await tester.pumpAndSettle();
    expect(find.text('汇总角色'), findsOneWidget);
    await tester.tap(find.text('只看未完成'));
    await tester.pumpAndSettle();
    expect(find.text('测试重要技能'), findsNothing);
    expect(find.text('没有符合条件的技能'), findsOneWidget);

    await tester.tap(find.text('可交易技能'));
    await tester.pumpAndSettle();
    expect(find.text('测试重要技能'), findsNothing);
    expect(find.text('1 个可交易技能'), findsOneWidget);
    expect(find.text('添加技能'), findsNothing);
    expect(find.text('测试可交易技能'), findsOneWidget);
    expect(find.text('1/2 个角色已全部收集'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget);
    await tester.tap(find.text('只看未完成'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('测试可交易技能'));
    await tester.pumpAndSettle();
    expect(find.text('汇总角色'), findsOneWidget);
    expect(find.text('已完成角色'), findsNothing);
    expect(find.text('0/1 个角色已全部收集'), findsOneWidget);
    expect(find.byTooltip('增加一重'), findsOneWidget);
    await tester.tap(find.byTooltip('增加一重'));
    await tester.pump();
    await tester.tap(find.byTooltip('增加一重'));
    await tester.pumpAndSettle();
    expect(store.skillLevelForName('featured-character', '测试可交易技能'), 13);
    expect(find.text('测试可交易技能'), findsOneWidget);
    expect(find.text('汇总角色'), findsOneWidget);
    expect(find.text('1/1 个角色已全部收集'), findsOneWidget);
    await tester.tap(find.text('重新筛选'));
    await tester.pumpAndSettle();
    expect(find.text('测试可交易技能'), findsNothing);
    expect(find.text('没有符合条件的技能'), findsOneWidget);
    await tester.tap(find.text('只看未完成'));
    await tester.pumpAndSettle();
    expect(find.text('测试可交易技能'), findsOneWidget);
    expect(find.text('2/2 个角色已全部收集'), findsOneWidget);
    expect(store.featuredSkillsTab, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('all skills shows Boss progress for every character',
      (tester) async {
    final store = SkillStore();
    store.bosses.add(Boss(
        id: 'progress-view-boss',
        name: '进度视图首领',
        type: '精英',
        spirit: 40,
        stamina: 40,
        skills: [
          Skill(id: 'progress-view-skill-1', name: '进度技能一', tradable: true),
          Skill(id: 'progress-view-skill-2', name: '进度技能二')
        ]));
    store.bosses.add(Boss(
        id: 'normal-progress-view-boss',
        name: '普通进度首领',
        type: '普通',
        spirit: 200,
        stamina: 200,
        skills: [Skill(id: 'normal-progress-view-skill', name: '普通进度技能')]));
    store.characters.addAll([
      CharacterData(
          id: 'complete-character',
          name: '完整角色',
          gender: '女性',
          school: '万花',
          mind: '花间游',
          position: '输出',
          levels: const {
            'progress-view-skill-1': 13,
            'progress-view-skill-2': 13
          }),
      CharacterData(
          id: 'incomplete-character',
          name: '缺失角色',
          gender: '女性',
          school: '天策',
          mind: '傲血战意',
          position: '输出',
          levels: const {
            'progress-view-skill-1': 6,
            'progress-view-skill-2': 0
          })
    ]);

    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AllSkillsPage(store: store))));
    await tester.pumpAndSettle();
    expect(find.text('全部角色'), findsOneWidget);
    final skillDescription = tester.getRect(find.text('切换角色后可按首领和技能重数筛选。'));
    final bulkButton = tester.getRect(find.byIcon(Icons.layers_outlined));
    expect(
        (skillDescription.center.dy - bulkButton.center.dy).abs(), lessThan(2));
    await tester.tap(find.text('首领进度'));
    await tester.pumpAndSettle();

    expect(find.text('全部角色'), findsOneWidget);
    expect(find.text('全部类型'), findsOneWidget);
    final incompleteChip = tester.getRect(find.byType(FilterChip));
    expect(incompleteChip.width, lessThanOrEqualTo(138));
    expect(incompleteChip.height, lessThanOrEqualTo(42));
    final progressDescription =
        tester.getRect(find.text('按首领查看 2 个角色的技能收集情况，点击重数可以修改。'));
    expect((progressDescription.center.dy - incompleteChip.center.dy).abs(),
        lessThan(2));
    expect(find.textContaining('1/2 个角色已全部收集'), findsOneWidget);
    await tester.tap(find.text('进度视图首领'));
    await tester.pumpAndSettle();
    expect(find.text('完整角色'), findsOneWidget);
    expect(find.text('缺失角色'), findsOneWidget);
    expect(find.text('进度技能一'), findsOneWidget);
    expect(find.text('进度技能二'), findsOneWidget);
    expect(tester.widget<Text>(find.text('进度技能一')).style?.color, purple);
    expect(tester.widget<Text>(find.text('进度技能二')).style?.color, muted);
    expect(find.text('2/2'), findsOneWidget);
    expect(find.text('0/2'), findsOneWidget);
    await tester.tap(find.text('全部类型'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('精英').last);
    await tester.pumpAndSettle();
    expect(find.text('进度视图首领'), findsWidgets);
    expect(find.text('普通进度首领'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('progress-character-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(InkWell, '缺失角色'));
    await tester.pumpAndSettle();
    expect(find.text('完整角色'), findsNothing);
    expect(find.textContaining('0/1 个角色已全部收集'), findsOneWidget);
    await tester.tap(find.text('只看未完成'));
    await tester.pumpAndSettle();
    expect(find.textContaining('0/1 个角色已全部收集'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('all skills character filter follows home until changed manually',
      (tester) async {
    final store = SkillStore();
    store.characters.addAll([
      CharacterData(
          id: 'home-character',
          name: '首页角色',
          gender: '女性',
          school: '万花',
          mind: '花间游',
          position: '输出',
          levels: const {}),
      CharacterData(
          id: 'manual-character',
          name: '手动角色',
          gender: '男性',
          school: '天策',
          mind: '傲血战意',
          position: '输出',
          levels: const {})
    ]);
    store.selectedCharacterId = 'home-character';
    store.skillPageFilters[3] =
        (characterId: 'manual-character', maxRank: 0, query: '');

    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AllSkillsPage(store: store))));
    await tester.pumpAndSettle();
    expect(find.text('首页角色'), findsOneWidget);
    expect(find.text('手动角色'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    store.manuallySelectedSkillPageCharacters.add(3);
    store.skillPageFilters[3] =
        (characterId: 'manual-character', maxRank: 0, query: '');
    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: AllSkillsPage(store: store))));
    await tester.pumpAndSettle();
    expect(find.text('手动角色'), findsOneWidget);
    expect(find.text('首页角色'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('character preview expands skills and edits their ranks',
      (tester) async {
    final store = SkillStore();
    store.maxSkillRank = 11;
    final skill = Skill(id: 'preview-skill', name: '预览技能');
    store.bosses.add(Boss(
        id: 'preview-boss',
        name: '预览首领',
        spirit: 24,
        stamina: 56,
        skills: [skill]));
    final overrides = <String, int>{};

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => showCharacterDraftPreview(
                        context, store, overrides, 1, '女性'),
                    child: const Text('打开预览'))))));
    await tester.tap(find.text('打开预览'));
    await tester.pumpAndSettle();

    expect(find.text('攻略进度'), findsOneWidget);
    expect(find.text('收集进度'), findsOneWidget);
    expect(find.text('精神'), findsOneWidget);
    expect(find.text('耐力'), findsOneWidget);
    await tester.tap(find.text('预览首领'));
    await tester.pumpAndSettle();
    expect(find.text('预览技能'), findsOneWidget);
    expect(find.text('1 重'), findsOneWidget);

    await tester.tap(find.text('1 重'));
    await tester.pumpAndSettle();
    expect(find.text('11 重'), findsOneWidget);
    await tester.tap(find.text('8 重').last);
    await tester.pumpAndSettle();
    expect(overrides['预览技能'], 8);
    expect(tester.takeException(), isNull);
  });

  testWidgets('home book needs fits inside a narrow fourth card',
      (tester) async {
    final store = SkillStore();
    store.bosses.add(Boss(
        id: 'narrow-boss',
        name: '窄卡片首领',
        spirit: 40,
        stamina: 40,
        skills: [
          Skill(id: 'one', name: '窄技能一'),
          Skill(id: 'two', name: '窄技能二')
        ]));
    final character = CharacterData(
        id: 'narrow-home',
        name: '测试角色',
        gender: '女性',
        school: '未设置',
        mind: '未设置',
        position: 'dps',
        levels: const {'one': 1, 'two': 10});
    store.characters.add(character);

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                    width: 136,
                    child:
                        HomeBookNeeds(store: store, character: character))))));

    expect(tester.takeException(), isNull);
    expect(find.text(trainingBookName), findsOneWidget);
    expect(find.text('13 本'), findsOneWidget);
    expect(find.text('通本1'), findsNothing);
    expect(find.text('通本4'), findsNothing);
  });

  testWidgets('home character labels and filters show the requested details',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final store = SkillStore();
    final dualMind = CharacterData(
        id: 'dual-mind',
        name: '双心法角色',
        gender: '女性',
        school: '万花',
        mind: '花间游',
        position: '输出',
        swapPoints: 20,
        levels: const {});
    final singleMind = CharacterData(
        id: 'single-mind',
        name: '单心法角色',
        gender: '男性',
        school: '丐帮',
        mind: '笑尘诀',
        position: '输出',
        swapPoints: 8,
        levels: const {});
    store.characters.addAll([dualMind, singleMind]);
    store.selectedCharacterId = dualMind.id;

    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: HomePage(store: store))));
    await tester.pumpAndSettle();

    expect(find.text('花间游 · 20'), findsOneWidget);
    expect(find.text('丐帮 · 8'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty);
    expect(find.text('全部定位'), findsOneWidget);
    expect(find.text('当前查看：双心法角色 · 万花 · 花间游 · 换将点 20'), findsOneWidget);

    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('输入筛选'), findsNothing);
    await tester.enterText(find.byType(TextField), '万');
    await tester.pumpAndSettle();
    expect(find.text('万花'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Boss management supports drag ordering', (tester) async {
    final store = SkillStore();
    store.bosses.addAll([
      Boss(id: 'first', name: '第一个 Boss', spirit: 0, stamina: 0, skills: []),
      Boss(id: 'second', name: '第二个 Boss', spirit: 0, stamina: 0, skills: [])
    ]);

    await tester.pumpWidget(MaterialApp(home: BossPage(store: store)));
    await tester.pumpAndSettle();
    await tester.drag(
        find.byIcon(Icons.drag_indicator).first, const Offset(0, 220));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(store.bosses.map((boss) => boss.id), ['second', 'first']);
  });

  testWidgets('Boss catalogue is read-only except for display ordering',
      (tester) async {
    final store = SkillStore();
    final boss = Boss(
        id: 'catalogue',
        name: '资料首领',
        spirit: 24,
        stamina: 56,
        skills: [Skill(id: 'catalogue-skill', name: '资料技能', tradable: true)]);
    store.bosses.add(boss);
    await tester.pumpWidget(MaterialApp(home: BossPage(store: store)));
    await tester.pumpAndSettle();

    for (final label in [
      '录入新首领', '导出全部', '增量导入',
      '最高重 13 重', '检查数据更新'
    ]) {
      expect(find.text(label), findsNothing);
    }
    for (final tooltip in ['编辑首领', '删除首领', '新增技能']) {
      expect(find.byTooltip(tooltip), findsNothing);
    }
    expect(find.text('资料首领'), findsOneWidget);
    expect(find.text('资料技能'), findsOneWidget);
    expect(find.text('精 +24'), findsOneWidget);
    expect(find.text('耐 +56'), findsOneWidget);
    expect(find.byIcon(Icons.drag_indicator), findsOneWidget);
    await tester.tap(find.text('资料技能'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(boss.skills.single.tradable, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('character skill dialog edits rank only', (tester) async {
    final store = SkillStore();
    final skill = Skill(id: 'skill', name: '测试技能', tradable: true);
    store.bosses.add(Boss(
        id: 'boss', name: '测试首领', spirit: 40, stamina: 40, skills: [skill]));
    final character = CharacterData(
        id: 'character', name: '测试角色', gender: '女性', school: '万花',
        mind: '花间游', position: '输出', levels: {'skill': 1});
    store.characters.add(character);
    store.selectedCharacterId = character.id;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(
        builder: (context) => TextButton(
            onPressed: () => showSkillDialog(context, store, skill),
            child: const Text('查看重数'))))));
    await tester.tap(find.text('查看重数'));
    await tester.pumpAndSettle();
    expect(find.text('当前重数'), findsOneWidget);
    expect(find.text('技能名称'), findsNothing);
    expect(find.text('可交易技能'), findsNothing);
    expect(find.text('删除技能'), findsNothing);
    await tester.tap(find.byTooltip('增加一重'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(store.level(character.id, skill.id), 2);
    expect(skill.tradable, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('closing edit character dialog disposes cleanly', (tester) async {
    final store = SkillStore();
    final character = CharacterData(
        id: 'edit-character',
        name: '测试角色',
        gender: '女性',
        school: '万花',
        mind: '花间游',
        position: '输出',
        levels: const {});
    store.characters.add(character);

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => showCharacterDialog(context, store,
                        character: character),
                    child: const Text('编辑角色'))))));

    await tester.tap(find.text('编辑角色'));
    await tester.pumpAndSettle();
    expect(find.text('测试角色'), findsOneWidget);
    expect(find.text('导入 Excel'), findsOneWidget);
    expect(find.text('导入图片'), findsOneWidget);
    expect(find.text('预览技能与属性'), findsOneWidget);

    await tester.ensureVisible(find.text('预览技能与属性'));
    await tester.tap(find.text('预览技能与属性'));
    await tester.pumpAndSettle();
    expect(find.text('角色技能预览'), findsOneWidget);
    await tester.tap(find.text('关闭预览'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('编辑角色'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('character cards do not open the editor from double tap',
      (tester) async {
    final store = SkillStore();
    store.characters.add(CharacterData(
        id: 'card-character',
        name: '卡片角色',
        gender: '女性',
        school: '未设置',
        mind: '未设置',
        position: '输出',
        levels: const {}));

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: CharacterManagementPage(store: store))));
    await tester.pumpAndSettle();

    expect(find.text('双击编辑角色'), findsNothing);
    await tester.tap(find.text('卡片角色'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('卡片角色'));
    await tester.pumpAndSettle();
    expect(find.text('编辑角色'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('character card edit icon opens the editor', (tester) async {
    final store = SkillStore();
    store.characters.add(CharacterData(
        id: 'icon-character',
        name: '图标角色',
        gender: '女性',
        school: '未设置',
        mind: '未设置',
        position: '输出',
        levels: const {}));

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: CharacterManagementPage(store: store))));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    expect(find.text('编辑角色'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('add character dialog lays out shared dropdowns cleanly',
      (tester) async {
    final store = SkillStore();

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => showCharacterDialog(context, store),
                    child: const Text('添加角色'))))));

    await tester.tap(find.text('添加角色'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('新增角色'), findsOneWidget);
    expect(find.text('角色性别'), findsOneWidget);
    expect(find.text('门派'), findsOneWidget);
    expect(find.text('心法'), findsOneWidget);
    expect(find.text('定位'), findsOneWidget);
    expect(find.text('换将点'), findsOneWidget);
    expect(find.text('本周 CD'), findsOneWidget);
    expect(find.text('全部技能重数'), findsOneWidget);
    expect(find.text('导入 Excel'), findsOneWidget);
    expect(find.text('导入图片'), findsOneWidget);
    expect(find.text('预览技能与属性'), findsOneWidget);

    await tester.ensureVisible(find.text('预览技能与属性'));
    await tester.tap(find.text('预览技能与属性'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('角色技能预览'), findsOneWidget);
    expect(find.text('关闭预览'), findsOneWidget);
  });

  testWidgets('editing character preview saves changed skill levels',
      (tester) async {
    final store = SkillStore();
    store.bosses.add(Boss(
        id: 'edit-preview-boss',
        name: '编辑预览首领',
        spirit: 40,
        stamina: 40,
        skills: [Skill(id: 'edit-preview-skill', name: '编辑预览技能')]));
    final character = CharacterData(
        id: 'edit-preview-character',
        name: '编辑预览角色',
        gender: '女性',
        school: '未设置',
        mind: '未设置',
        position: '输出',
        levels: const {'edit-preview-skill': 3});
    store.characters.add(character);

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => showCharacterDialog(context, store,
                        character: character),
                    child: const Text('编辑预览角色'))))));

    await tester.tap(find.text('编辑预览角色'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('预览技能与属性'));
    await tester.tap(find.text('预览技能与属性'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('编辑预览首领'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('3 重').last);
    await tester.tap(find.text('3 重').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('8 重').last);
    await tester.tap(find.text('8 重').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('关闭预览'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(store.level(character.id, 'edit-preview-skill'), 8);
    expect(tester.takeException(), isNull);
  });

  test('new characters default every skill to rank one and support batching',
      () {
    final store = SkillStore();
    store.bosses.add(Boss(
        id: 'boss',
        name: 'Boss',
        spirit: 40,
        stamina: 40,
        skills: [
          Skill(id: 'skill-a', name: '技能 A'),
          Skill(id: 'skill-b', name: '技能 B')
        ]));

    store.addCharacter(
        name: '角色', gender: '女性', school: '未设置', mind: '未设置', position: 'dps');
    final character = store.characters.single;
    expect(character.levels.values, everyElement(1));

    store.setAllSkillLevels(8, characterId: character.id);
    expect(character.levels.values, everyElement(8));
  });

  testWidgets('editing character supports setting all skill ranks',
      (tester) async {
    final store = SkillStore();
    store.bosses.add(Boss(
        id: 'batch-edit-boss',
        name: '批量编辑首领',
        spirit: 40,
        stamina: 40,
        skills: [
          Skill(id: 'batch-edit-a', name: '批量技能 A'),
          Skill(id: 'batch-edit-b', name: '批量技能 B')
        ]));
    final character = CharacterData(
        id: 'batch-edit-character',
        name: '批量编辑角色',
        gender: '女性',
        school: '未设置',
        mind: '未设置',
        position: '输出',
        levels: const {'batch-edit-a': 2, 'batch-edit-b': 5});
    store.characters.add(character);

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () => showCharacterDialog(context, store,
                        character: character),
                    child: const Text('打开批量编辑'))))));
    await tester.tap(find.text('打开批量编辑'));
    await tester.pumpAndSettle();

    expect(find.text('2 重'), findsOneWidget);
    await tester.ensureVisible(find.text('2 重').first);
    await tester.tap(find.text('2 重').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('8 重').last);
    await tester.tap(find.text('8 重').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(store.level(character.id, 'batch-edit-a'), 8);
    expect(store.level(character.id, 'batch-edit-b'), 8);
    expect(tester.takeException(), isNull);
  });

  test('book needs sum current-season costs for applicable skills only', () {
    final store = SkillStore();
    final skills = [
      ...List.generate(14,
          (index) => Skill(id: 'book-$index', name: '通本技能$index')),
      Skill(id: 'gender-only', name: '蛮熊碎颅击'),
      Skill(id: 'unlearned', name: '未学习技能')
    ];
    store.bosses.add(Boss(
        id: 'book-boss',
        name: '通本首领',
        spirit: 40,
        stamina: 40,
        skills: skills));
    final character = CharacterData(
        id: 'book-character',
        name: '通本角色',
        gender: '女性',
        school: '未设置',
        mind: '未设置',
        position: '输出',
        levels: {
          for (var rank = 0; rank <= 13; rank++) 'book-$rank': rank,
          'gender-only': 0,
          'removed-skill': 0,
        });
    store.characters.add(character);

    // Nine ranks 0–8 at eight books each, plus ranks 9 and 10,
    // and one unlearned skill. Gender-inapplicable and stale IDs excluded.
    expect(store.bookNeeds(character.id), 9 * 8 + 7 + 5 + 8);
    expect(store.bookNeeds('missing-character'), 0);
    final male = CharacterData(
        id: 'book-male',
        name: '男性角色',
        gender: '男性',
        school: '未设置',
        mind: '未设置',
        position: '输出',
        levels: character.levels);
    store.characters.add(male);
    expect(store.bookNeeds(male.id), 100);
    for (final skill in skills) {
      character.levels[skill.id] = 11;
    }
    expect(store.bookNeeds(character.id), 0);
    store.dispose();
  });

  test('skill rank rules unlock only the newly added rank range', () {
    final store = SkillStore();

    expect(store.maxSkillRank, 13);
    expect(store.statRules.editableFromRank, 14);
    expect(store.statRules.rankMultipliers[10], 33.75);
    expect(store.statRules.rankMultipliers[11], 56.25);
    expect(store.statRules.rankMultipliers[12], 80);
    expect(store.statRules.rankMultipliers[13], 125);

    store.setMaxSkillRank(15);
    expect(store.statRules.editableFromRank, 14);
    expect(store.statRules.rankMultipliers.containsKey(14), isTrue);
    expect(store.statRules.rankMultipliers.containsKey(15), isTrue);

    store.applyMaxSkillRankSettings(
        value: 15,
        rankMultipliers: const {11: 41.5, 14: 190, 15: 285},
        threeSkillBonuses: const {});
    expect(store.statRules.rankMultipliers[11], 56.25);
    expect(store.statRules.rankMultipliers[14], 190);

    store.setMaxSkillRank(16);
    expect(store.statRules.editableFromRank, 16);
    expect(store.statRules.rankMultipliers[14], 190);
  });

  test('the current 1-10 rank rules stay read-only after restoring old data',
      () {
    final rules = BossStatRules.fromJson(
      {
        'rankMultipliers': {'1': 99},
        'threeSkillBonuses': {'10': 99999},
        'editableFromRank': 1,
      },
      maxSkillRank: 10,
    );

    expect(rules.editableFromRank, 11);
    expect(rules.rankMultipliers[1], 1);
    expect(rules.threeSkillBonuses[10], 1000);
    final restored = BossStatRules.fromJson(rules.toJson(), maxSkillRank: 13);
    expect(restored.tenSkillBonuses[11], 1440);
    expect(restored.twentySkillBonuses[13], 2880);
    expect(minimumEditableRankFor(10), 11);
  });

  test('remote Boss catalogs carry spirit and stamina rules', () {
    final catalog = RemoteBossCatalog.fromJson({
      'type': 'baizhan-bosses',
      'version': 5,
      'maxSkillRank': 11,
      'rules': {
        'rankMultipliers': {'11': 48.5},
        'threeSkillBonuses': {'11': 16000},
        'editableFromRank': 11
      },
      'bosses': []
    });

    expect(catalog.maxSkillRank, 13);
    expect(catalog.rules.rankMultipliers[11], 56.25);
    expect(catalog.rules.threeSkillBonuses[11], 1200);
    expect(catalog.rules.tenSkillBonuses[11], 1440);
    expect(catalog.rules.twentySkillBonuses[11], 2160);
    expect(catalog.rules.editableFromRank, 14);
  });

  test('imported skill ranks override the selected default rank', () {
    final store = SkillStore();
    store.bosses.add(Boss(
        id: 'boss',
        name: 'Boss',
        spirit: 40,
        stamina: 40,
        skills: [
          Skill(id: 'skill-a', name: '技能 A'),
          Skill(id: 'skill-b', name: '技能 B')
        ]));

    store.addCharacter(
        name: '角色',
        gender: '女性',
        school: '未设置',
        mind: '未设置',
        position: 'dps',
        initialSkillLevel: 4,
        skillLevelsByName: const {'技能 A': 9});

    expect(store.characters.single.levels['skill-a'], 9);
    expect(store.characters.single.levels['skill-b'], 4);
  });

  test('male aliases map to shared skills and swap the gender Boss stats', () {
    final store = SkillStore();
    store.bosses.add(Boss(
        id: 'gender-boss',
        name: '杜姬欣/钱宗龙',
        spirit: 56,
        stamina: 24,
        skills: [
          Skill(id: 's1', name: '剑心通明'),
          Skill(id: 's2', name: '帝骖龙翔'),
          Skill(id: 's3', name: '水遁水流闪'),
          Skill(id: 's4', name: '蛮熊碎颅击')
        ]));

    store.addCharacter(
        name: '男角色',
        gender: '男性',
        school: '未设置',
        mind: '未设置',
        position: 'dps',
        skillLevelsByName: const {'巨猿劈山': 6, '顽抗': 7, '水遁水流闪': 8, '蛮熊碎颅击': 9});
    final character = store.characters.single;

    expect(character.levels['s1'], 6);
    expect(character.levels['s2'], 7);
    expect(character.levels['s3'], 8);
    expect(character.levels['s4'], 9);
    expect(bossNameForGender(store.bosses.single, character.gender), '钱宗龙');
    expect(skillNameForGender(store.bosses.single.skills[0], character.gender),
        '巨猿劈山');
    expect(skillNameForGender(store.bosses.single.skills[2], character.gender),
        '水遁水流闪');
    expect(skillNameForGender(store.bosses.single.skills[3], character.gender),
        '蛮熊碎颅击');
    expect(bossStatForGender(store.bosses.single, character.gender, true), 24);
    expect(
        bossStatForGender(store.bosses.single, character.gender, false), 56);
    expect(store.rankFor(character.id, store.bosses.single), 6);

    final female = CharacterData(
        id: 'female',
        name: '女角色',
        gender: '女性',
        school: '未设置',
        mind: '未设置',
        position: 'dps',
        levels: const {'s1': 5, 's2': 5, 's3': 5, 's4': 1});
    store.characters.add(female);
    expect(store.rankFor(female.id, store.bosses.single), 5);
  });

  test('characters can be reordered without disturbing archived entries', () {
    final store = SkillStore();
    store.characters.addAll([
      CharacterData(
          id: 'first',
          name: '角色一',
          gender: '女性',
          school: '未设置',
          mind: '未设置',
          position: 'dps',
          levels: {}),
      CharacterData(
          id: 'archived',
          name: '已归档',
          gender: '女性',
          school: '未设置',
          mind: '未设置',
          position: 'dps',
          levels: {},
          archived: true),
      CharacterData(
          id: 'second',
          name: '角色二',
          gender: '男性',
          school: '未设置',
          mind: '未设置',
          position: 'dps',
          levels: {})
    ]);

    store.reorderCharacter('second', 'first');

    expect(store.activeCharacters.map((item) => item.id), ['second', 'first']);
    expect(store.characters.map((item) => item.id),
        ['second', 'archived', 'first']);
  });

  test('character drag ordering inserts before the target', () {
    final store = SkillStore();
    store.characters.addAll([
      CharacterData(
          id: 'insert-first',
          name: '插入一',
          gender: '女性',
          school: '未设置',
          mind: '未设置',
          position: 'dps',
          levels: const {}),
      CharacterData(
          id: 'insert-second',
          name: '插入二',
          gender: '女性',
          school: '未设置',
          mind: '未设置',
          position: 'dps',
          levels: const {}),
      CharacterData(
          id: 'insert-third',
          name: '插入三',
          gender: '女性',
          school: '未设置',
          mind: '未设置',
          position: 'dps',
          levels: const {})
    ]);

    store.reorderCharacter('insert-first', 'insert-third');

    expect(store.characters.map((item) => item.id),
        ['insert-second', 'insert-first', 'insert-third']);
  });

  testWidgets('character cards can be long-pressed and dragged to reorder',
      (tester) async {
    final store = SkillStore();
    store.characters.addAll([
      CharacterData(
          id: 'drag-first',
          name: '拖动一',
          gender: '女性',
          school: '未设置',
          mind: '未设置',
          position: '输出',
          levels: const {}),
      CharacterData(
          id: 'drag-second',
          name: '拖动二',
          gender: '男性',
          school: '未设置',
          mind: '未设置',
          position: '输出',
          levels: const {})
    ]);

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: CharacterManagementPage(store: store))));
    await tester.pumpAndSettle();

    final gesture =
        await tester.startGesture(tester.getCenter(find.text('拖动二')));
    await tester.pump(const Duration(milliseconds: 600));
    await gesture.moveTo(tester.getCenter(find.text('拖动一')));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(
        store.characters.map((item) => item.id), ['drag-second', 'drag-first']);
    expect(tester.takeException(), isNull);
  });

  test('disabling a character removes it from selection and active lists', () {
    final store = SkillStore();
    final first = CharacterData(
        id: 'enabled-character',
        name: '启用角色',
        gender: '女性',
        school: '未设置',
        mind: '未设置',
        position: '输出',
        levels: const {});
    final second = CharacterData(
        id: 'other-character',
        name: '其他角色',
        gender: '男性',
        school: '未设置',
        mind: '未设置',
        position: '输出',
        levels: const {});
    store.characters.addAll([first, second]);
    store.selectedCharacterId = first.id;

    store.setCharacterArchived(first, true);

    expect(first.archived, isTrue);
    expect(store.activeCharacters.map((item) => item.id), [second.id]);
    expect(store.selectedCharacterId, second.id);
    store.selectCharacter(first.id);
    expect(store.selectedCharacterId, second.id);
  });

  testWidgets('character status icon follows the enabled style and toggles',
      (tester) async {
    final store = SkillStore();
    final character = CharacterData(
        id: 'status-character',
        name: '状态角色',
        gender: '女性',
        school: '未设置',
        mind: '未设置',
        position: '输出',
        levels: const {});
    store.characters.add(character);

    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ListenableBuilder(
                listenable: store,
                builder: (context, _) =>
                    CharacterManagementPage(store: store)))));
    await tester.pumpAndSettle();

    expect(find.text('精神 1,000'), findsOneWidget);
    expect(find.text('耐力 1,000'), findsOneWidget);
    expect(find.text('0% 技能重数进度'), findsOneWidget);
    expect(find.byIcon(Icons.toggle_on_rounded), findsOneWidget);
    await tester.tap(find.byIcon(Icons.toggle_on_rounded));
    await tester.pumpAndSettle();

    expect(character.archived, isTrue);
    expect(store.activeCharacters, isEmpty);
    expect(find.byIcon(Icons.toggle_off_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('remote Boss updates preserve ranks and default new skills to one',
      () async {
    final store = SkillStore();
    store.bosses.add(Boss(
        id: 'boss-a',
        name: '旧 Boss',
        spirit: 40,
        stamina: 40,
        skills: [Skill(id: 'skill-a', name: '保留技能')]));
    store.characters.add(CharacterData(
        id: 'character',
        name: '角色',
        gender: '女性',
        school: '未设置',
        mind: '未设置',
        position: 'dps',
        levels: const {'skill-a': 8}));
    store.availableBossCatalog = RemoteBossCatalog(
        version: 2,
        updatedAt: '2026-09-21',
        notes: '测试更新',
        bosses: [
          {
            'id': 'boss-a',
            'name': '新 Boss',
            'type': '精英',
            'spirit': 240,
            'stamina': 560,
            'skills': [
              {'id': 'skill-a', 'name': '保留技能', 'tradable': false},
              {'id': 'skill-b', 'name': '新增技能', 'tradable': true}
            ]
          }
        ]);

    await store.applyBossCatalogUpdate();

    expect(store.bossCatalogVersion, 2);
    expect(store.bosses.single.name, '新 Boss');
    expect(store.bosses.single.spirit, 24);
    expect(store.bosses.single.stamina, 56);
    expect(store.characters.single.levels['skill-a'], 8);
    expect(store.characters.single.levels['skill-b'], 1);
    expect(store.purpleSkills, contains('新增技能'));
  });

  test('skipping a Boss catalog version suppresses automatic prompts',
      () async {
    final catalog = RemoteBossCatalog(
        version: 2, updatedAt: '2026-09-21', notes: '测试更新', bosses: []);
    final service = _FakeBossCatalogService(catalog);
    final store = SkillStore(bossCatalogService: service)
      ..bossCatalogVersion = 1
      ..availableBossCatalog = catalog;

    await store.skipBossCatalogUpdate();

    expect(store.availableBossCatalog, isNull);
    expect(store.skippedBossCatalogVersion, 2);
    expect(await store.checkForBossCatalogUpdate(), isFalse);
    expect(store.availableBossCatalog, isNull);
    expect(await store.checkForBossCatalogUpdate(manual: true), isTrue);
    expect(store.availableBossCatalog?.version, 2);
  });

  test('newer cloud backup is detected before upload and prevents overwrite',
      () async {
    final service = _FakeWebDavSyncService();
    final store = SkillStore(webDavSyncService: service)
      ..syncConfig = const SyncConfig(
          url: 'https://example.com',
          username: 'user',
          password: 'password',
          remotePath: '/backup.json')
      ..lastSyncAt = DateTime(2026, 9, 20);

    final checked = await store.checkForNewerBackup();
    final synced = await store.syncNow();

    expect(checked, isTrue);
    expect(store.newerRemoteBackup?.path, '/newer.json');
    expect(synced, isFalse);
    expect(service.uploadCalled, isFalse);
    expect(store.syncMessage, contains('请先恢复'));
  });

  test('local and remote edits require an explicit conflict choice', () async {
    final service = _FakeWebDavSyncService();
    final store = SkillStore(
        webDavSyncService: service, syncSettingsStore: _FakeSyncSettingsStore())
      ..syncConfig = const SyncConfig(
          url: 'https://example.com',
          username: 'user',
          password: 'password',
          remotePath: '/backup.json')
      ..lastSyncAt = DateTime(2026, 9, 20);
    store.addCharacter(
        name: '本地修改', gender: '女性', school: '未设置', mind: '未设置', position: '输出');

    await store.checkForNewerBackup();
    expect(store.hasSyncConflict, isTrue);
    expect(await store.syncNow(), isFalse);
    expect(store.syncMessage, contains('本地和云端'));
    expect(service.uploadCalled, isFalse);

    expect(await store.syncNow(overwriteRemoteConflict: true), isTrue,
        reason: store.syncMessage ?? '没有同步结果');
    expect(service.uploadCalled, isTrue);
  });

  test('non-conflicting local and remote edits are merged and uploaded',
      () async {
    final service = _FakeWebDavSyncService(
        downloadPayload: jsonEncode({
      'characters': [
        {
          'id': 'remote-character',
          'name': '云端修改',
          'gender': '女性',
          'school': '未设置',
          'mind': '未设置',
          'position': '输出',
          'swapPoints': 0,
          'weeklyCompletedWeek': '',
          'levels': <String, int>{},
          'archived': false
        }
      ],
      'bosses': <Map<String, dynamic>>[],
      'importantSkills': <String>[],
      'purpleSkills': <String>[],
      'maxSkillRank': 10,
      'rules': <String, dynamic>{}
    }));
    final store = SkillStore(
        webDavSyncService: service, syncSettingsStore: _FakeSyncSettingsStore())
      ..syncConfig = const SyncConfig(
          url: 'https://example.com',
          username: 'user',
          password: 'password',
          remotePath: '/backup.json');
    expect(await store.syncNow(), isTrue);
    store.lastSyncAt = DateTime(2026, 9, 20);
    store.addCharacter(
        name: '本地修改', gender: '女性', school: '未设置', mind: '未设置', position: '输出');
    await store.checkForNewerBackup();

    final result = await store.mergeRemoteChanges(store.newerRemoteBackup!);

    expect(result.merged, isTrue, reason: result.message);
    expect(store.characters.map((character) => character.name),
        containsAll(<String>['本地修改', '云端修改']));
    expect(service.uploadCalled, isTrue);
  });

  test('changing the WebDAV target clears the previous sync cursor', () async {
    final settings = _FakeSyncSettingsStore();
    final store = SkillStore(
        syncSettingsStore: settings,
        webDavSyncService: _FakeWebDavSyncService(backups: const []))
      ..syncConfig = const SyncConfig(
          url: 'https://old.example.com',
          username: 'old-user',
          password: 'old-password',
          remotePath: '/old.json')
      ..lastSyncAt = DateTime(2026, 9, 20)
      ..currentRemoteBackupPath = '/old-backup.json'
      ..remoteBackups = const [
        RemoteBackup(name: '旧备份', path: '/old-backup.json')
      ];

    await store.saveSyncConfig(const SyncConfig(
        url: 'https://new.example.com',
        username: 'new-user',
        password: 'new-password',
        remotePath: '/new.json'));

    expect(store.lastSyncAt, isNull);
    expect(store.currentRemoteBackupPath, isNull);
    expect(store.remoteBackups, isEmpty);
    expect(settings.clearSyncCursorCalled, isTrue);
  });

  test('invalid cloud backup does not erase current local data', () async {
    final service = _FakeWebDavSyncService(
        downloadPayload: '{"characters": [], "importantSkills": []}');
    final store = SkillStore(webDavSyncService: service)
      ..syncConfig = const SyncConfig(
          url: 'https://example.com',
          username: 'user',
          password: 'password',
          remotePath: '/backup.json')
      ..bosses.add(Boss(
          id: 'safe-boss',
          name: '保留 Boss',
          spirit: 40,
          stamina: 40,
          skills: []));

    final restored = await store.restoreRemoteBackup(
        const RemoteBackup(name: 'broken.json', path: '/broken.json'));

    expect(restored, isFalse);
    expect(store.bosses.single.name, '保留 Boss');
  });

  testWidgets('remote backup list marks latest and current versions',
      (tester) async {
    final store = SkillStore()
      ..syncConfig = const SyncConfig(
          url: 'https://example.com',
          username: 'user',
          password: 'password',
          remotePath: '/backup.json')
      ..currentRemoteBackupPath = '/latest.json'
      ..remoteBackups = const [
        RemoteBackup(name: '最新备份', path: '/latest.json'),
        RemoteBackup(name: '历史备份', path: '/older.json')
      ];

    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: SyncBackupPage(store: store))));
    await tester.pumpAndSettle();

    expect(find.text('当前版本'), findsOneWidget);
    expect(find.text('最新版本'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sync page always shows backup list and connection test',
      (tester) async {
    final store = SkillStore();

    await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: SyncBackupPage(store: store))));
    await tester.pumpAndSettle();

    expect(find.text('远程备份列表'), findsOneWidget);
    expect(find.text('配置并测试 WebDAV 后，这里会显示远程备份'), findsOneWidget);

    await tester.tap(find.text('配置'));
    await tester.pumpAndSettle();

    expect(find.text('测试连接'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('home sync settings opens sync configuration page',
      (tester) async {
    final store = SkillStore();
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester
        .pumpWidget(MaterialApp(home: Scaffold(body: HomePage(store: store))));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('同步设置'));

    expect(store.page, 7);
  });

  test('connection test accepts unsaved draft configuration', () async {
    final service = _FakeWebDavSyncService();
    final store = SkillStore(webDavSyncService: service);
    const draft = SyncConfig(
        url: 'https://draft.example.com',
        username: 'draft-user',
        password: 'draft-password',
        remotePath: '/draft.json');

    final connected = await store.testSyncConnection(draft);

    expect(connected, isTrue);
    expect(service.testedConfig, same(draft));
    expect(store.syncConfig, isNull);
  });
}

class _FakeBossCatalogService extends BossCatalogService {
  _FakeBossCatalogService(this.catalog);

  final RemoteBossCatalog catalog;

  @override
  Future<RemoteBossCatalog> fetch() async => catalog;
}

class _FakeSyncSettingsStore extends SyncSettingsStore {
  bool clearSyncCursorCalled = false;

  @override
  Future<void> save(SyncConfig config) async {}

  @override
  Future<void> clearSyncCursor() async {
    clearSyncCursorCalled = true;
  }

  @override
  Future<void> saveLastSyncAt(DateTime value) async {}

  @override
  Future<void> saveCurrentBackupPath(String? path) async {}

  @override
  Future<void> saveLastSyncedData(String data) async {}
}

class _FakeWebDavSyncService extends WebDavSyncService {
  _FakeWebDavSyncService({this.downloadPayload = '{}', this.backups});

  final String downloadPayload;
  final List<RemoteBackup>? backups;
  bool uploadCalled = false;
  String? lastUploadPayload;
  SyncConfig? testedConfig;

  @override
  Future<void> testConnection(SyncConfig config) async {
    testedConfig = config;
  }

  @override
  Future<List<RemoteBackup>> listBackups(SyncConfig config) async =>
      backups ??
      [
        RemoteBackup(
            name: 'backup_20260921_120000000_device.json',
            path: '/newer.json',
            modifiedAt: DateTime(2026, 9, 21, 12))
      ];

  @override
  Future<RemoteBackup> upload(SyncConfig config, String json) async {
    uploadCalled = true;
    lastUploadPayload = json;
    return const RemoteBackup(name: 'uploaded.json', path: '/uploaded.json');
  }

  @override
  Future<String> downloadBackup(SyncConfig config, RemoteBackup backup) async =>
      downloadPayload;
}
