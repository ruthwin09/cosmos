import 'dart:io';

Future<void> main() async {
 if(!File('pubspec.yaml').existsSync())throw StateError('Run from mobile');
 final temp=Directory.systemTemp.createTempSync('cosmos_');
 try{
  final output=Directory('${temp.path}/cosmos');
  final p=await Process.start('flutter',['create','--no-pub','--platforms=android,ios','--org','com.cosmosshop',output.path],runInShell:Platform.isWindows,mode:ProcessStartMode.inheritStdio);
  if(await p.exitCode!=0)throw StateError('Flutter project generation failed');
  for(final platform in ['android','ios']){
   if(Directory(platform).existsSync())continue;
   final base=Directory('${output.path}/$platform');
   for(final f in base.listSync(recursive:true,followLinks:false).whereType<File>()){
    final dest=File('$platform${f.path.substring(base.path.length)}');
    dest.parent.createSync(recursive:true);
    f.copySync(dest.path);
   }
   if(platform=='android'){
    final manifest=File('android/app/src/main/AndroidManifest.xml');
    manifest.writeAsStringSync(manifest.readAsStringSync().replaceFirst('<application','<uses-permission android:name="android.permission.INTERNET"/>\n    <application').replaceFirst('android:label="cosmos"','android:label="COSMOS"'));
    final debug=File('android/app/src/debug/AndroidManifest.xml');
    debug.writeAsStringSync(debug.readAsStringSync().replaceFirst('</manifest>','<application android:usesCleartextTraffic="true"/></manifest>'));
   }else{
    final info=File('ios/Runner/Info.plist');
    info.writeAsStringSync(info.readAsStringSync().replaceFirst('<string>Cosmos</string>','<string>COSMOS</string>'));
   }
  }
 }finally{temp.deleteSync(recursive:true);}
}
