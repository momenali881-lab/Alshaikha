from pathlib import Path
import shutil
import re

root = Path(__file__).resolve().parents[1]
apps = {
    "admin_app": ("com.example.al_sheikha_admin", "AdminMainActivity.kt"),
    "client_app": ("com.example.al_sheikha_client", "ClientMainActivity.kt"),
}
# Shared Dart address data is copied into each Flutter app's lib tree.
for app in ("admin_app", "client_app"):
    app_shared = root / app / "lib" / "shared"
    app_shared.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(root / "shared" / "iraq_locations.dart",
                    app_shared / "iraq_locations.dart")
    shutil.copyfile(root / "shared" / "notification_service.dart",
                    app_shared / "notification_service.dart")
    shutil.copyfile(root / "shared" / "one_signal_service.dart",
                    app_shared / "one_signal_service.dart")
    shutil.copyfile(root / "shared" / "one_signal_subscription_gate.dart",
                    app_shared / "one_signal_subscription_gate.dart")

for app, (package, activity_file) in apps.items():
    android = root / app / "android"
    source = root / "shared" / "android"
    pkg_dir = android / "app" / "src" / "main" / "kotlin" / Path(*package.split("."))
    pkg_dir.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source / activity_file, pkg_dir / "MainActivity.kt")
    if app == "admin_app":
        shutil.copyfile(source / "SharedDataProvider.kt", pkg_dir / "SharedDataProvider.kt")
        shutil.copyfile(source / "SharedStoreChannel.kt", pkg_dir / "SharedStoreChannel.kt")
    else:
        shutil.copyfile(source / "ClientSharedStoreChannel.kt", pkg_dir / "ClientSharedStoreChannel.kt")

    # flutter_local_notifications requires Android core library desugaring.
    gradle_file = android / "app" / "build.gradle.kts"
    gradle_text = gradle_file.read_text(encoding="utf-8")
    # Newer Android plugins (including the lifecycle dependency used by file_picker)
    # require compileSdk 36+. Keep targetSdk/minSdk unchanged; this only raises the
    # compile API available to the build.
    # Flutter's generated Kotlin DSL may use either a numeric value or
    # flutter.compileSdkVersion. Force the app module's compile SDK explicitly.
    gradle_text, compile_count = re.subn(
        r"(?m)^(\s*compileSdk\s*=\s*).*$",
        r"\g<1>36",
        gradle_text,
        count=1,
    )
    if compile_count == 0:
        raise RuntimeError(f"Missing compileSdk assignment in {gradle_file}")
    if "compileSdk = 36" not in gradle_text:
        raise RuntimeError(f"compileSdk 36 was not applied in {gradle_file}")
    if "isCoreLibraryDesugaringEnabled" not in gradle_text:
        compile_options = re.search(r"compileOptions\s*\{", gradle_text)
        if not compile_options:
            raise RuntimeError(f"Missing compileOptions block in {gradle_file}")
        insert_at = compile_options.end()
        gradle_text = (gradle_text[:insert_at] +
                       "\n        isCoreLibraryDesugaringEnabled = true" +
                       gradle_text[insert_at:])
    if "desugar_jdk_libs" not in gradle_text:
        dependencies = re.search(r"dependencies\s*\{", gradle_text)
        if dependencies:
            insert_at = dependencies.end()
            gradle_text = (gradle_text[:insert_at] +
                           '\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")' +
                           gradle_text[insert_at:])
        else:
            gradle_text += ('\ndependencies {\n' +
                            '    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")\n' +
                            '}\n')
    # Sign every release APK with the same permanent key used by the installed #499 apps.
    # Merely restoring ~/.android/debug.keystore is not enough: Flutter's generated
    # release config may otherwise select a runner-generated debug identity.
    if 'create("alshaikhaRelease")' not in gradle_text:
        build_types = re.search(r"(?m)^(\\s*)buildTypes\\s*\\{", gradle_text)
        if not build_types:
            raise RuntimeError(f"Missing buildTypes block in {gradle_file}")
        indent = build_types.group(1)
        signing_block = (
            indent + 'signingConfigs {\\n' +
            indent + '    create("alshaikhaRelease") {\\n' +
            indent + '        storeFile = file(System.getProperty("user.home") + "/.android/debug.keystore")\\n' +
            indent + '        storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD") ?: error("Missing ANDROID_KEYSTORE_PASSWORD")\\n' +
            indent + '        keyAlias = System.getenv("ANDROID_KEY_ALIAS") ?: error("Missing ANDROID_KEY_ALIAS")\\n' +
            indent + '        keyPassword = System.getenv("ANDROID_KEY_PASSWORD") ?: error("Missing ANDROID_KEY_PASSWORD")\\n' +
            indent + '    }\\n' +
            indent + '}\\n'
        )
        gradle_text = gradle_text[:build_types.start()] + signing_block + gradle_text[build_types.start():]
    gradle_text, release_signing_count = re.subn(
        r'signingConfig\\s*=\\s*signingConfigs\\.getByName\\("debug"\\)',
        'signingConfig = signingConfigs.getByName("alshaikhaRelease")',
        gradle_text,
        count=1,
    )
    if release_signing_count != 1:
        raise RuntimeError(f"Could not set permanent release signing config in {gradle_file}")
    gradle_file.write_text(gradle_text, encoding="utf-8")

    manifest = android / "app" / "src" / "main" / "AndroidManifest.xml"
    text = manifest.read_text()
    manifest_start = text.find('<manifest')
    close = text.find('>', manifest_start)
    permission_lines = [
        '<uses-permission android:name="android.permission.INTERNET" />',
        '<uses-permission android:name="android.permission.POST_NOTIFICATIONS" />',
        '<uses-permission android:name="android.permission.VIBRATE" />',
    ]
    if app == "client_app":
        permission_lines.append('<uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES" />')
    missing_permissions = [
        line for line in permission_lines
        if line.split('"')[1] not in text
    ]
    if missing_permissions:
        text = (text[:close + 1] + '\n    ' +
                '\n    '.join(missing_permissions) + text[close + 1:])
    if app == "admin_app":
        marker = '<application'
        addition = '''<permission android:name="com.example.al_sheikha_admin.permission.SHARED_DATA" android:protectionLevel="normal" />
    '''
        text = text.replace(marker, addition + marker, 1)
        app_close = '</application>'
        provider = '''<provider
            android:name="com.example.al_sheikha_admin.SharedDataProvider"
            android:authorities="com.example.al_sheikha_admin.shared"
            android:exported="true"
            android:readPermission="com.example.al_sheikha_admin.permission.SHARED_DATA"
            android:writePermission="com.example.al_sheikha_admin.permission.SHARED_DATA" />
        '''
        text = text.replace(app_close, provider + app_close, 1)
    else:
        marker = '<application'
        permission = '<uses-permission android:name="com.example.al_sheikha_admin.permission.SHARED_DATA" />\n    '
        text = text.replace(marker, permission + marker, 1)
    # Ensure Android resizes the Flutter window instead of panning content
    # behind the soft keyboard. This applies to both generated Android apps.
    activity_pattern = r'(<activity\b[^>]*android:name="[^"]*MainActivity"[^>]*)(>)'
    match = re.search(activity_pattern, text, flags=re.DOTALL)
    if match:
        activity_tag = match.group(1)
        if 'android:windowSoftInputMode=' in activity_tag:
            activity_tag = re.sub(r'android:windowSoftInputMode="[^"]*"',
                                  'android:windowSoftInputMode="adjustResize"', activity_tag)
        else:
            activity_tag += ' android:windowSoftInputMode="adjustResize"'
        # Let the customer app draw into the display-cutout/status-bar area so
        # the pink background fills the entire screen behind the camera cutout.
        if app == "client_app" and 'android:windowLayoutInDisplayCutoutMode=' not in activity_tag:
            activity_tag += ' android:windowLayoutInDisplayCutoutMode="shortEdges"'
        text = text[:match.start()] + activity_tag + match.group(2) + text[match.end():]
    # Use the user's exact uploaded artwork as the launcher icon in both apps.
    if app == "client_app":
        text = text.replace('android:label="al_sheikha_client"', 'android:label="الشيخة"')
        text = text.replace('android:label="Flutter"', 'android:label="الشيخة"')
    icon_source = root / "assets" / "launcher_icon.jpg"
    if not icon_source.is_file():
        raise FileNotFoundError(f"Missing original launcher image: {icon_source}")
    with icon_source.open("rb") as image_file:
        signature = image_file.read(8)
    if signature.startswith(bytes.fromhex("ffd8ff")):
        icon_extension = ".jpg"
    elif signature.startswith(bytes.fromhex("89504e470d0a1a0a")):
        icon_extension = ".png"
    else:
        raise ValueError("Launcher image must be a JPEG or PNG file")
    # Flutter's adaptive launcher XML takes precedence over density PNG/JPEG
    # files on Android 8+. Remove the generated defaults so the uploaded artwork
    # is the icon actually selected by Android on modern launchers.
    adaptive_icons = android / "app" / "src" / "main" / "res" / "mipmap-anydpi-v26"
    for adaptive_name in ("ic_launcher.xml", "ic_launcher_round.xml"):
        (adaptive_icons / adaptive_name).unlink(missing_ok=True)

    for density, size in (("mdpi", 48), ("hdpi", 72), ("xhdpi", 96),
                          ("xxhdpi", 144), ("xxxhdpi", 192)):
        mipmap = android / "app" / "src" / "main" / "res" / f"mipmap-{density}"
        mipmap.mkdir(parents=True, exist_ok=True)
        # Remove Flutter's generated launcher files first. Android treats
        # ic_launcher.png and ic_launcher.jpg as the same resource name, so
        # keeping both extensions causes a duplicate-resource build failure.
        for stale_extension in (".png", ".jpg", ".webp"):
            stale_icon = mipmap / f"ic_launcher{stale_extension}"
            if stale_icon.exists() and stale_icon.name != f"ic_launcher{icon_extension}":
                stale_icon.unlink()
        # Resize the unchanged artwork to Android launcher density dimensions.
        from PIL import Image
        with Image.open(icon_source) as original:
            resized = original.convert("RGB").resize((size, size), Image.Resampling.LANCZOS)
            resized.save(mipmap / f"ic_launcher{icon_extension}", quality=100, subsampling=0)

    # Preserve the untouched native launch resources generated by `flutter create`.
    # No custom launch image or additional in-app splash is installed.

    manifest.write_text(text, encoding="utf-8")