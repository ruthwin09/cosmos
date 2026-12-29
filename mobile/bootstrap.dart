import 'dart:io';

Future<void> main() async {
  if (!File('pubspec.yaml').existsSync()) throw StateError('Run from mobile');
  final temp = Directory.systemTemp.createTempSync('cosmos_');
  try {
    final output = Directory('${temp.path}/cosmos');
    final p = await Process.start(
      'flutter',
      [
        'create',
        '--no-pub',
        '--platforms=android,ios',
        '--org',
        'com.cosmosshop',
        output.path,
      ],
      runInShell: Platform.isWindows,
      mode: ProcessStartMode.inheritStdio,
    );
    if (await p.exitCode != 0)
      throw StateError('Flutter project generation failed');
    for (final platform in ['android', 'ios']) {
      if (Directory(platform).existsSync()) continue;
      final base = Directory('${output.path}/$platform');
      for (final f
          in base
              .listSync(recursive: true, followLinks: false)
              .whereType<File>()) {
        final dest = File('$platform${f.path.substring(base.path.length)}');
        dest.parent.createSync(recursive: true);
        f.copySync(dest.path);
      }
      if (platform == 'android') {
        final manifest = File('android/app/src/main/AndroidManifest.xml');
        manifest.writeAsStringSync(
          manifest
              .readAsStringSync()
              .replaceFirst(
                '<application',
                '<uses-permission android:name="android.permission.INTERNET"/>\n    <uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION"/>\n    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"/>\n    <application',
              )
              .replaceFirst('android:label="cosmos"', 'android:label="COSMOS"'),
        );
        final android = manifest.readAsStringSync();
        manifest.writeAsStringSync(
          android.replaceFirst('</application>', '''
      <activity android:name="com.linusu.flutter_web_auth_2.CallbackActivity" android:exported="true" android:taskAffinity="">
        <intent-filter>
          <action android:name="android.intent.action.VIEW"/>
          <category android:name="android.intent.category.DEFAULT"/>
          <category android:name="android.intent.category.BROWSABLE"/>
          <data android:scheme="com.cosmosshop.cosmos" android:host="login"/>
        </intent-filter>
      </activity>
    </application>'''),
        );
        final debug = File('android/app/src/debug/AndroidManifest.xml');
        debug.writeAsStringSync(
          debug.readAsStringSync().replaceFirst(
            '</manifest>',
            '<application android:usesCleartextTraffic="true"/></manifest>',
          ),
        );
      } else {
        final info = File('ios/Runner/Info.plist');
        info.writeAsStringSync(
          info
              .readAsStringSync()
              .replaceFirst(
                '<dict>',
                '<dict><key>NSLocationWhenInUseUsageDescription</key><string>Fill your delivery address using your current location.</string>',
              )
              .replaceFirst(
                '<string>Cosmos</string>',
                '<string>COSMOS</string>',
              ),
        );
      }
    }
  } finally {
    temp.deleteSync(recursive: true);
  }
}
