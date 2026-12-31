#!/usr/bin/env python3
"""Adjusts the android/ folder made by `flutter create`. Every edit must match."""
import pathlib
import re
import shutil
import sys

root = pathlib.Path(__file__).resolve().parent.parent
android = root / 'android'


def sub(path, pattern, repl, count=1):
    text = path.read_text()
    new, n = re.subn(pattern, repl, text, count=count, flags=re.M)
    if n != count:
        sys.exit(f'configure_android: {pattern!r} matched {n} times in {path}')
    path.write_text(new)


gradle = android / 'app' / 'build.gradle.kts'
if not gradle.exists():
    sys.exit(f'configure_android: {gradle} not found')
sub(gradle, r'applicationId\s*=\s*"[^"]*"', 'applicationId = "iq.aldiwan.pharmacy.next"')
sub(gradle, r'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = maxOf(23, flutter.minSdkVersion)')
sub(gradle, r'versionCode\s*=\s*flutter\.versionCode', 'versionCode = (System.getenv("GITHUB_RUN_NUMBER") ?: "1").toInt()')
sub(gradle, r'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)', 'signingConfig = signingConfigs.getByName("diwan")')
# No debug fallback: a different signature would force an uninstall later.
sub(gradle, r'^(\s*)buildTypes\s*\{', r'''\1signingConfigs {
\1    create("diwan") {
\1        val ks = System.getenv("DIWAN_KEYSTORE")
\1        if (ks != null) {
\1            storeFile = file(ks)
\1            storePassword = System.getenv("DIWAN_STORE_PASS")
\1            keyAlias = "diwan"
\1            keyPassword = System.getenv("DIWAN_STORE_PASS")
\1        }
\1    }
\1}

\1buildTypes {''')

manifest = android / 'app' / 'src' / 'main' / 'AndroidManifest.xml'
sub(manifest, r'android:label="[^"]*"', 'android:label="ديوان الجديد"')
sub(manifest, r'^(\s*)<application', r'''\1<uses-permission android:name="android.permission.INTERNET"/>
\1<uses-permission android:name="android.permission.CAMERA"/>
\1<uses-permission android:name="android.permission.VIBRATE"/>
\1<uses-feature android:name="android.hardware.camera" android:required="false"/>
\1<uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30"/>
\1<uses-permission android:name="android.permission.BLUETOOTH_CONNECT"/>
\1<uses-feature android:name="android.hardware.bluetooth" android:required="false"/>
\1<uses-feature android:name="android.hardware.usb.host" android:required="false"/>
\1<application''')
# android:allowBackup off: stock and cost must not leave the phone in backups.
sub(manifest, r'^(\s*)<application', r'\1<application\n\1    android:allowBackup="false"')
sub(manifest, r'android:name="\.MainActivity"', 'android:name=".MainActivity"\n            android:screenOrientation="portrait"')
# «استيراد فاتورة المذخر»: a picture or a PDF shared to the app (from WhatsApp, the files…)
sub(manifest, r'^(\s*)</activity>', r'''\1    <intent-filter>
\1        <action android:name="android.intent.action.SEND"/>
\1        <category android:name="android.intent.category.DEFAULT"/>
\1        <data android:mimeType="image/*"/>
\1        <data android:mimeType="application/pdf"/>
\1    </intent-filter>
\1    <intent-filter>
\1        <action android:name="android.intent.action.VIEW"/>
\1        <category android:name="android.intent.category.DEFAULT"/>
\1        <data android:mimeType="application/pdf"/>
\1    </intent-filter>
\1</activity>''')

# Share and print: one FileProvider, limited to cache/share.
sub(manifest, r'^(\s*)</application>', r'''\1    <provider android:name=".ShareProvider" android:authorities="${applicationId}.share" android:exported="false" android:grantUriPermissions="true">
\1        <meta-data android:name="android.support.FILE_PROVIDER_PATHS" android:resource="@xml/share_paths"/>
\1    </provider>
\1</application>''')
paths = android / 'app' / 'src' / 'main' / 'res' / 'xml'
paths.mkdir(parents=True, exist_ok=True)
(paths / 'share_paths.xml').write_text('<paths><cache-path name="share" path="share/"/></paths>\n')
# ML Kit's Latin text reader with its model inside the app (no download on the phone)
gradle.write_text(gradle.read_text() + '\ndependencies {\n    implementation("androidx.core:core:1.13.1")\n    implementation("androidx.exifinterface:exifinterface:1.3.7")\n    implementation("com.google.mlkit:text-recognition:16.0.1")\n}\n')

# Debug builds only: the Firebase emulators speak plain HTTP.
debug = android / 'app' / 'src' / 'debug' / 'AndroidManifest.xml'
sub(debug, r'</manifest>', '    <application android:usesCleartextTraffic="true"/>\n</manifest>')

# The sale sounds (web posBeep): the files of assets/sounds, no plugin.
activity = list((android / 'app' / 'src' / 'main').rglob('MainActivity.kt'))
if len(activity) != 1:
    sys.exit(f'configure_android: {len(activity)} MainActivity.kt files')
package = re.search(r'^package .+$', activity[0].read_text(), flags=re.M)
if package is None:
    sys.exit('configure_android: no package line in MainActivity.kt')
activity[0].write_text(package.group(0) + '\n' + (root / 'tool' / 'MainActivity.kt.in').read_text())

res = android / 'app' / 'src' / 'main' / 'res'
for src in sorted((root / 'tool' / 'android_res').glob('mipmap-*/ic_launcher.png')):
    dst = res / src.parent.name / src.name
    if not dst.exists():
        sys.exit(f'configure_android: {dst} not found')
    shutil.copyfile(src, dst)

# Android lint crashes inside a plugin (NoSuchMethodError in the lint tool itself,
# firebase_core:lintVitalAnalyzeRelease). It is a release style check only.
top = android / 'build.gradle.kts'
if not top.exists():
    sys.exit(f'configure_android: {top} not found')
top.write_text(top.read_text() + '''
subprojects {
    tasks.matching { it.name.startsWith("lintVital") }.configureEach { enabled = false }
}
''')

print(gradle.read_text())
print(manifest.read_text())
