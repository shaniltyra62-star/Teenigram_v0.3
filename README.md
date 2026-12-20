# Teenigram (Flutter + Supabase)

Features: email + Google login, profiles with photos, 1:1 chats, groups, channels
(admins post, others read), realtime messages, photos, replies, edit, delete,
emoji reactions, read ticks, unread badges.

## A. Set up Supabase (do this first, from your phone is fine)
1. supabase.com -> your project -> SQL Editor -> New query.
2. Paste ALL of supabase/schema.sql -> Run. Safe to run again later. Everything it creates starts with tg_
   (tg_messages, tg_profiles, ...), so it never clashes with tables already in your project.
   After it runs, Table Editor should list tg_profiles, tg_conversations, tg_members, tg_messages, tg_reactions.
3. Authentication -> URL Configuration -> add redirect URL: io.teenigram.app://login-callback/
4. For quick testing: Authentication -> Sign In / Providers -> Email -> turn OFF "Confirm email".
5. Google login (optional, do after the rest works):
   - Google Cloud Console -> APIs & Services -> Credentials -> Create OAuth client ID -> type "Web application".
   - Authorized redirect URI: https://astqkrhebkiihrtpvqle.supabase.co/auth/v1/callback
   - Supabase -> Authentication -> Providers -> Google -> enable, paste Client ID + Secret.

## B. Get the app on your phone

### Option 1: no computer (GitHub builds the Android APK for you)
1. Create a free GitHub account, make a new repository, upload everything in this folder
   (including the hidden .github folder).
2. Repository -> Actions -> "Build Teenigram APK" -> Run workflow. Wait about 8 minutes.
3. Open the finished run -> Artifacts -> teenigram-apk -> download, unzip, install app-release.apk
   (allow "install unknown apps" when Android asks).

### Option 2: on a computer
    flutter create --org io.teenigram --project-name teenigram .
    python3 tool/patch_android.py
    flutter pub get
    flutter run            # phone plugged in with USB debugging on
    flutter build apk      # or make an installable APK

iPhone builds need a Mac with Xcode. Add this to ios/Runner/Info.plist for the photo picker and Google login:
    <key>NSPhotoLibraryUsageDescription</key><string>Send photos in chats</string>
    <key>CFBundleURLTypes</key><array><dict><key>CFBundleURLSchemes</key>
    <array><string>io.teenigram.app</string></array></dict></array>

Never put your Supabase secret / service_role key in the app. The publishable key in lib/config.dart is the safe one.
