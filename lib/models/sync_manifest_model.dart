import '../utils/firestore_parsers.dart';

class SyncManifest {
  final int lawExplanationsVersion;
  final int taxParametersVersion;
  final DateTime? lastUpdatedAt;

  const SyncManifest({
    this.lawExplanationsVersion = 0,
    this.taxParametersVersion = 0,
    this.lastUpdatedAt,
  });

  bool needsLawExplanationsUpdate(int localVersion) =>
      lawExplanationsVersion > localVersion;

  bool needsTaxParametersUpdate(int localVersion) =>
      taxParametersVersion > localVersion;

  factory SyncManifest.fromJson(Map<String, dynamic> json) {
    return SyncManifest(
      lawExplanationsVersion: parseFlexibleInt(json['lawExplanationsVersion']),
      taxParametersVersion: parseFlexibleInt(json['taxParametersVersion']),
      lastUpdatedAt: parseFlexibleDateTime(json['lastUpdatedAt']),
    );
  }

  Map<String, dynamic> toJson() => {
        'lawExplanationsVersion': lawExplanationsVersion,
        'taxParametersVersion': taxParametersVersion,
        if (lastUpdatedAt != null) 'lastUpdatedAt': lastUpdatedAt!.toIso8601String(),
      };
}
