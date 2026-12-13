import '../utils/firestore_parsers.dart';

class TaxParameters {
  final double dppThreshold;
  final double dpcThreshold;
  final double socialInsuranceRate;
  final double healthInsuranceRate;
  final double taxRate;
  final double basicTaxRelief;
  final double child1Relief;
  final double child2Relief;
  final double child3PlusRelief;
  final double disability12Relief;
  final double disability3Relief;
  final double ztpRelief;
  final DateTime? effectiveFrom;
  final int version;
  final DateTime? updatedAt;
  final String? changeNote;

  const TaxParameters({
    this.dppThreshold = 10500.0,
    this.dpcThreshold = 4500.0,
    this.socialInsuranceRate = 0.071,
    this.healthInsuranceRate = 0.045,
    this.taxRate = 0.15,
    this.basicTaxRelief = 2570.0,
    this.child1Relief = 1267.0,
    this.child2Relief = 1860.0,
    this.child3PlusRelief = 2320.0,
    this.disability12Relief = 210.0,
    this.disability3Relief = 420.0,
    this.ztpRelief = 1345.0,
    this.effectiveFrom,
    this.version = 0,
    this.updatedAt,
    this.changeNote,
  });

  TaxParameters copyWith({
    double? dppThreshold,
    double? dpcThreshold,
    double? socialInsuranceRate,
    double? healthInsuranceRate,
    double? taxRate,
    double? basicTaxRelief,
    double? child1Relief,
    double? child2Relief,
    double? child3PlusRelief,
    double? disability12Relief,
    double? disability3Relief,
    double? ztpRelief,
    DateTime? effectiveFrom,
    int? version,
    DateTime? updatedAt,
    String? changeNote,
  }) {
    return TaxParameters(
      dppThreshold: dppThreshold ?? this.dppThreshold,
      dpcThreshold: dpcThreshold ?? this.dpcThreshold,
      socialInsuranceRate: socialInsuranceRate ?? this.socialInsuranceRate,
      healthInsuranceRate: healthInsuranceRate ?? this.healthInsuranceRate,
      taxRate: taxRate ?? this.taxRate,
      basicTaxRelief: basicTaxRelief ?? this.basicTaxRelief,
      child1Relief: child1Relief ?? this.child1Relief,
      child2Relief: child2Relief ?? this.child2Relief,
      child3PlusRelief: child3PlusRelief ?? this.child3PlusRelief,
      disability12Relief: disability12Relief ?? this.disability12Relief,
      disability3Relief: disability3Relief ?? this.disability3Relief,
      ztpRelief: ztpRelief ?? this.ztpRelief,
      effectiveFrom: effectiveFrom ?? this.effectiveFrom,
      version: version ?? this.version,
      updatedAt: updatedAt ?? this.updatedAt,
      changeNote: changeNote ?? this.changeNote,
    );
  }

  factory TaxParameters.fromJson(Map<String, dynamic> json) {
    const defaults = TaxParameters();
    return TaxParameters(
      dppThreshold: parseFlexibleDouble(json['dppThreshold'], fallback: defaults.dppThreshold),
      dpcThreshold: parseFlexibleDouble(json['dpcThreshold'], fallback: defaults.dpcThreshold),
      socialInsuranceRate: parseFlexibleDouble(json['socialInsuranceRate'], fallback: defaults.socialInsuranceRate),
      healthInsuranceRate: parseFlexibleDouble(json['healthInsuranceRate'], fallback: defaults.healthInsuranceRate),
      taxRate: parseFlexibleDouble(json['taxRate'], fallback: defaults.taxRate),
      basicTaxRelief: parseFlexibleDouble(json['basicTaxRelief'], fallback: defaults.basicTaxRelief),
      child1Relief: parseFlexibleDouble(json['child1Relief'], fallback: defaults.child1Relief),
      child2Relief: parseFlexibleDouble(json['child2Relief'], fallback: defaults.child2Relief),
      child3PlusRelief: parseFlexibleDouble(json['child3PlusRelief'], fallback: defaults.child3PlusRelief),
      disability12Relief: parseFlexibleDouble(json['disability12Relief'], fallback: defaults.disability12Relief),
      disability3Relief: parseFlexibleDouble(json['disability3Relief'], fallback: defaults.disability3Relief),
      ztpRelief: parseFlexibleDouble(json['ztpRelief'], fallback: defaults.ztpRelief),
      effectiveFrom: parseFlexibleDateTime(json['effectiveFrom']),
      version: parseFlexibleInt(json['version']),
      updatedAt: parseFlexibleDateTime(json['updatedAt']),
      changeNote: json['changeNote'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'dppThreshold': dppThreshold,
        'dpcThreshold': dpcThreshold,
        'socialInsuranceRate': socialInsuranceRate,
        'healthInsuranceRate': healthInsuranceRate,
        'taxRate': taxRate,
        'basicTaxRelief': basicTaxRelief,
        'child1Relief': child1Relief,
        'child2Relief': child2Relief,
        'child3PlusRelief': child3PlusRelief,
        'disability12Relief': disability12Relief,
        'disability3Relief': disability3Relief,
        'ztpRelief': ztpRelief,
        if (effectiveFrom != null) 'effectiveFrom': effectiveFrom!.toIso8601String(),
        'version': version,
        if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
        if (changeNote != null) 'changeNote': changeNote,
      };
}

class TaxCalculationResult {
  final double grossWage;
  final double socialInsurance;
  final double healthInsurance;
  final double taxBeforeRelief;
  final double appliedTaxRelief;
  final double appliedChildRelief;
  final double taxBonus;
  final double taxFinal;
  final double netWage;
  final double netHourly;
  final bool paysInsurance;
  final String noticeTitle;
  final String noticeDesc;
  final String noticeType; // 'safe', 'warning', 'info'

  const TaxCalculationResult({
    required this.grossWage,
    required this.socialInsurance,
    required this.healthInsurance,
    required this.taxBeforeRelief,
    required this.appliedTaxRelief,
    required this.appliedChildRelief,
    this.taxBonus = 0.0,
    required this.taxFinal,
    required this.netWage,
    required this.netHourly,
    required this.paysInsurance,
    required this.noticeTitle,
    required this.noticeDesc,
    required this.noticeType,
  });
}
