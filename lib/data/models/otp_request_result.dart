/// Policy and deadlines for this specific challenge, provided by the backend.
class OtpRequestResult {
  const OtpRequestResult(
      {required this.codeLength,
      required this.lifetimeMinutes,
      required this.maxFailedAttempts,
      required this.expiresAt,
      required this.resendAvailableAt,
      required this.channel,
      required this.maskedDestination});

  final int codeLength;
  final int lifetimeMinutes;
  final int maxFailedAttempts;
  final DateTime expiresAt;
  final DateTime resendAvailableAt;
  final String channel;
  final String maskedDestination;

  factory OtpRequestResult.fromJson(Map<String, dynamic> json) =>
      OtpRequestResult(
        codeLength: (json['codeLength'] as num?)?.toInt() ?? 6,
        lifetimeMinutes: (json['lifetimeMinutes'] as num?)?.toInt() ?? 5,
        maxFailedAttempts: (json['maxFailedAttempts'] as num?)?.toInt() ?? 5,
        expiresAt: DateTime.parse(json['expiresAt'] as String),
        resendAvailableAt: DateTime.parse(json['resendAvailableAt'] as String),
        channel: json['channel'] as String? ?? 'Email',
        maskedDestination: json['maskedDestination'] as String? ??
            json['maskedEmail'] as String? ??
            '',
      );
}
