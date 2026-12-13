class NotificationSettings {
  final bool enabled;
  final bool contractEndReminder;
  final bool probationEndReminder;
  final bool hourLimitReminder;
  final bool lawUpdatesTopic;
  final bool calculatorUpdatesTopic;

  const NotificationSettings({
    this.enabled = false,
    this.contractEndReminder = true,
    this.probationEndReminder = true,
    this.hourLimitReminder = true,
    this.lawUpdatesTopic = true,
    this.calculatorUpdatesTopic = true,
  });

  NotificationSettings copyWith({
    bool? enabled,
    bool? contractEndReminder,
    bool? probationEndReminder,
    bool? hourLimitReminder,
    bool? lawUpdatesTopic,
    bool? calculatorUpdatesTopic,
  }) {
    return NotificationSettings(
      enabled: enabled ?? this.enabled,
      contractEndReminder: contractEndReminder ?? this.contractEndReminder,
      probationEndReminder: probationEndReminder ?? this.probationEndReminder,
      hourLimitReminder: hourLimitReminder ?? this.hourLimitReminder,
      lawUpdatesTopic: lawUpdatesTopic ?? this.lawUpdatesTopic,
      calculatorUpdatesTopic: calculatorUpdatesTopic ?? this.calculatorUpdatesTopic,
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'contractEndReminder': contractEndReminder,
        'probationEndReminder': probationEndReminder,
        'hourLimitReminder': hourLimitReminder,
        'lawUpdatesTopic': lawUpdatesTopic,
        'calculatorUpdatesTopic': calculatorUpdatesTopic,
      };

  factory NotificationSettings.fromJson(Map<String, dynamic> json) {
    return NotificationSettings(
      enabled: json['enabled'] as bool? ?? false,
      contractEndReminder: json['contractEndReminder'] as bool? ?? true,
      probationEndReminder: json['probationEndReminder'] as bool? ?? true,
      hourLimitReminder: json['hourLimitReminder'] as bool? ?? true,
      lawUpdatesTopic: json['lawUpdatesTopic'] as bool? ?? true,
      calculatorUpdatesTopic: json['calculatorUpdatesTopic'] as bool? ?? true,
    );
  }
}
