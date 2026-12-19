/// Application configuration read from environment variables only.
/// No secrets are ever stored in the repository.
class AppConfig {
  AppConfig({
    required this.env,
    required this.port,
    required this.databaseUrl,
    required this.redisUrl,
    required this.s3Endpoint,
    required this.s3AccessKey,
    required this.s3SecretKey,
    required this.s3Bucket,
    required this.jwtSecret,
  });

  final String env;
  final int port;
  final String databaseUrl;
  final String redisUrl;
  final String s3Endpoint;
  final String s3AccessKey;
  final String s3SecretKey;
  final String s3Bucket;
  final String jwtSecret;

  bool get isProduction => env == 'production';

  /// Builds the config from [environment]. Throws [ConfigException] listing
  /// every missing required variable at once.
  factory AppConfig.fromEnvironment(Map<String, String> environment) {
    final missing = <String>[];
    String need(String key) {
      final v = environment[key];
      if (v == null || v.isEmpty) {
        missing.add(key);
        return '';
      }
      return v;
    }

    final cfg = AppConfig(
      env: environment['APP_ENV'] ?? 'development',
      port: int.tryParse(environment['PORT'] ?? '') ?? 8080,
      databaseUrl: need('DATABASE_URL'),
      redisUrl: need('REDIS_URL'),
      s3Endpoint: need('S3_ENDPOINT'),
      s3AccessKey: need('S3_ACCESS_KEY'),
      s3SecretKey: need('S3_SECRET_KEY'),
      s3Bucket: need('S3_BUCKET'),
      jwtSecret: need('JWT_SECRET'),
    );
    if (missing.isNotEmpty) {
      throw ConfigException('Missing required env vars: ${missing.join(', ')}');
    }
    if (cfg.isProduction && cfg.jwtSecret.length < 32) {
      throw ConfigException('JWT_SECRET must be at least 32 chars in production');
    }
    return cfg;
  }
}

class ConfigException implements Exception {
  ConfigException(this.message);
  final String message;
  @override
  String toString() => 'ConfigException: $message';
}
