/// Информация о свежем релизе.
class ReleaseInfo {
  final String tagName;
  final String version;
  final String body;
  final String apkUrl;
  final String apkName;

  const ReleaseInfo({
    required this.tagName,
    required this.version,
    required this.body,
    required this.apkUrl,
    required this.apkName,
  });
}

enum UpdateStatus { upToDate, available, error }

class UpdateCheckResult {
  final UpdateStatus status;
  final ReleaseInfo? release;
  final String? error;

  const UpdateCheckResult._(this.status, {this.release, this.error});

  const UpdateCheckResult.upToDate() : this._(UpdateStatus.upToDate);
  const UpdateCheckResult.available(ReleaseInfo r)
      : this._(UpdateStatus.available, release: r);
  const UpdateCheckResult.error(String e)
      : this._(UpdateStatus.error, error: e);
}
