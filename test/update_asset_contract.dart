import 'package:baizhan_skill/update_service.dart';

void check(bool condition, String label) {
  if (!condition) throw StateError(label);
  print('PASS: $label');
}

void main() {
  final page =
      Uri.parse('https://github.com/cyan77/baizhan-skill/releases/tag/v0.1.40');
  final names = {
    windowsPortableAssetName: 'BaizhanSkill-Windows-x64-v0.1.40.zip',
    windowsInstallerAssetName: 'BaizhanSkill-Windows-x64-Setup-v0.1.40.exe',
    macosInstallerAssetName: 'BaizhanSkill-macOS-Setup-v0.1.40.pkg',
  };
  final assets = <String, Uri>{};
  for (final entry in names.entries) {
    check(versionedAssetName(entry.key, 'v0.1.40+42') == entry.value,
        'versioned ${entry.key}');
    assets[entry.value] = page.replace(path: '/download/${entry.value}');
    assets[entry.key] = page.replace(path: '/download/${entry.key}');
  }
  final release =
      AppRelease(version: '0.1.40', notes: '', pageUri: page, assets: assets);
  for (final entry in names.entries) {
    check(release.downloadUriForAsset(entry.key) == assets[entry.value],
        'prefer matching versioned ${entry.key}');
    assets.remove(entry.value);
    check(release.downloadUriForAsset(entry.key) == assets[entry.key],
        'legacy fallback ${entry.key}');
    assets.remove(entry.key);
    assets[versionedAssetName(entry.key, '0.1.39')] = page;
    check(release.downloadUriForAsset(entry.key) == null,
        'never select wrong version ${entry.key}');
  }
}
