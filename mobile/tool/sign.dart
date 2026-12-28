import 'dart:io';

void main() {
  final file = File('android/app/build.gradle.kts');
  final source = file.readAsStringSync();
  if (source.contains('create("cosmosRelease")')) return;
  const old = 'signingConfig = signingConfigs.getByName("debug")';
  if (!source.contains(old) || !source.contains('buildTypes {')) {
    throw StateError(
      'Unknown Gradle template. Check the release signing block.',
    );
  }
  file.writeAsStringSync(
    source
        .replaceFirst('buildTypes {', '''
 signingConfigs {
     create("cosmosRelease") {
         storeFile = file(System.getenv("STORE_FILE") ?: error("Set STORE_FILE"))
         storePassword = System.getenv("STORE_PASSWORD")
         keyAlias = System.getenv("KEY_ALIAS")
         keyPassword = System.getenv("KEY_PASSWORD")
     }
 }
 buildTypes {''')
        .replaceFirst(
          old,
          'signingConfig = signingConfigs.getByName("cosmosRelease")',
        ),
  );
}
