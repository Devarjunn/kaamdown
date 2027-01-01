/// Compile-time feature flags for Kaamdown V3.
///
/// Shared/Teams collaboration is temporarily disabled in V3 personal builds
/// while all collaboration code, tests, migrations, and hosted records remain
/// preserved for future restoration.
///
/// Restore with: `--dart-define=ENABLE_SHARED=true`
const bool enableShared = bool.fromEnvironment(
  'ENABLE_SHARED',
  defaultValue: false,
);
