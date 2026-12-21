# Majority Rules

Flutter app (`app/`) + Spring Boot receipt backend (`backend/`).

## 1. Firebase
1. Create a Firebase project. Enable **Authentication → Anonymous** and create a **Firestore** database.
2. `dart pub global activate flutterfire_cli`
3. In `app/`: `flutter create . --project-name majority_rules --platforms=android,ios,web`
   (adds platform folders; keeps `lib/` and `pubspec.yaml`), then `flutterfire configure`
   (overwrites `lib/firebase_options.dart`).
4. Deploy rules: `firebase deploy --only firestore:rules` (uses `app/firestore.rules`).
5. `flutter pub upgrade --major-versions`, then `flutter pub get`.

Platform notes: iOS needs `NSCameraUsageDescription` and `NSPhotoLibraryUsageDescription` in
`ios/Runner/Info.plist`. Android may need `minSdkVersion 23` for Firebase.

## 2. Backend
Local (needs Java 21 + Maven, and `tesseract` on PATH for the free OCR path):
```
cd backend && mvn spring-boot:run
```
Optional better accuracy: `export OPENAI_API_KEY=sk-...` (falls back to Tesseract if the call fails).

Deploy: the `Dockerfile` installs Tesseract. Any container host works; free tiers that sleep
when idle are exactly what the app's wake-up polling is built for. Set `OPENAI_API_KEY` as a
secret env var on the host, never in the app.

## 3. Run the app
```
flutter run --dart-define=API_URL=https://your-backend.example.com
```
Android emulator default is `http://10.0.2.2:8080` (your machine's localhost).

## How it works
- Room doc `rooms/{code}` holds `phase` (lobby → suggest → vote → results). Every client streams it,
  so the host changing phase moves everyone together.
- Bracket: host shuffles ideas and pairs them; an odd count gives one idea a bye (never the same idea
  twice if avoidable). "Close round" tallies votes (ties broken randomly) and builds the next round.
- Receipts: app pings `/health` until the server is awake, uploads, then polls the job. Split math
  runs on the server in integer cents, so totals always add up exactly.

## Known limits
- The host's device tallies rounds; a determined cheater with a modified client could tamper. Move
  `closeRound` into a Cloud Function for strict fairness.
- Receipt jobs are held in memory (lost on restart). The backend endpoints are unauthenticated;
  add Firebase ID-token verification before making it public.
- I could not compile or run anything in my sandbox (no Flutter, and Maven Central is blocked),
  so expect to fix a typo or two on the first build.
