/// GitHub Releases auto-update configuration.
class UpdateConfig {
  static const String githubOwner = 'Mishan20';
  static const String githubRepo = 'Flutter_Chat_App';

  static String get latestReleaseApiUrl =>
      'https://api.github.com/repos/$githubOwner/$githubRepo/releases/latest';

  static String get releasesPageUrl =>
      'https://github.com/$githubOwner/$githubRepo/releases';
}
