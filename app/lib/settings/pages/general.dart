part of '../home.dart';

final _generalSettingsPage = SettingsLeapPage<ButterflySettings>(
  displayName: (context) => AppLocalizations.of(context).general,
  icon: PhosphorIconsLight.gear,
  appBarBuilder: _butterflyAppBar,
  sections: {
    'about': SettingsLeapSection(
      displayName: (context) => AppLocalizations.of(context).information,
      settings: [
        SettingsLeapCustomSetting(
          displayName: (context) => AppLocalizations.of(context).currentVersion,
          builder: _currentVersionSetting,
        ),
        SettingsLeapActionSetting(
          displayName: (context) =>
              AppLocalizations.of(context).thirdPartyLicenses,
          icon: PhosphorIconsLight.file,
          onTap: (context) => showLicensePage(context: context),
        ),
      ],
    ),
  },
);

Widget _currentVersionSetting(BuildContext context, ButterflySettings state) {
  return FutureBuilder<String>(
    future: getCurrentVersion(),
    builder: (context, snapshot) {
      final currentVersion = snapshot.data ?? '?';
      final currentVersionName = '$shortApplicationName $currentVersion';
      return ListTile(
        title: Text(AppLocalizations.of(context).currentVersion),
        subtitle: Text(currentVersionName),
        onTap: () => saveToClipboard(context, currentVersion),
      );
    },
  );
}
