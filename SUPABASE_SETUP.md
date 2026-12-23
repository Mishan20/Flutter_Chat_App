# MI Chat - Supabase Setup Guide

## 1. Create a Free Supabase Project
1. Go to [https://supabase.com](https://supabase.com) and sign in.
2. Click **New Project**, give it a name (e.g. `mi-chat`), set a database password, and select a region close to you (e.g. `ap-south-1` Mumbai).

## 2. Run the Database Schema
1. Open **SQL Editor** -> **New query** in your Supabase dashboard.
2. Copy the entire contents of `supabase/schema.sql` from this project.
3. Paste and click **Run**.

This creates:
- `profiles`, `conversations`, `messages` tables with Row Level Security (RLS)
- `get_or_create_conversation()` RPC function
- Automatic profile creation trigger on sign up
- Automatic conversation `last_message` update trigger
- Realtime enabled for live chat & online status
- `chat-media` storage bucket for avatars and chat images

## 3. Configure Email Auth (Quick Testing Tip)
For easy testing on your Android phones without waiting for confirmation emails:
1. Go to **Authentication** -> **Providers** -> **Email**.
2. Disable **Confirm email** (you can re-enable it later for production).

## 4. Add Your Keys to the App
1. Go to **Project Settings** -> **API**.
2. Copy **Project URL** and **anon public** key.
3. Paste them into `lib/config/supabase_config.dart`.

## 5. Run & Build for Android
```bash
flutter pub get
flutter run
```
To build an installable APK for your Android phone:
```bash
flutter build apk --release
```
The APK will be generated at `build/app/outputs/flutter-apk/app-release.apk`.
