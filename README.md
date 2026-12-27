# Majority Rules

A Flutter app with two tools for groups:

- **Majority Rules**: everyone in a room suggests ideas, then a knockout bracket vote picks the winner.
- **Split a receipt**: snap a photo, fix anything misread, and see who owes what, tax and tip included.

The Flutter app lives in the repo root (`lib/`). A small Spring Boot service in `backend/` does free OCR
for users without an OpenAI key. Everything else, including the split math, runs in the app.

## Screenshots

### Majority Rules

| Welcome | Home | Room code | Ideas |
|:-:|:-:|:-:|:-:|
| <img src="docs/screenshots/welcome.png" width="200" alt="Welcome screen asking for your name"> | <img src="docs/screenshots/home.png" width="200" alt="Home screen with the two tools"> | <img src="docs/screenshots/room.png" width="200" alt="Room code to share"> | <img src="docs/screenshots/ideas.png" width="200" alt="Everyone adds ideas"> |

| Voting | Winner |
|:-:|:-:|
| <img src="docs/screenshots/voting.png" width="200" alt="A bracket round, with a free pass for the odd idea out"> | <img src="docs/screenshots/winner.png" width="200" alt="The winning idea"> |

### Split a receipt

| Review the receipt | Who owes what |
|:-:|:-:|
| <img src="docs/screenshots/receipt.png" width="200" alt="Scanned items, tax and tip, ready to fix"> | <img src="docs/screenshots/by-item.png" width="200" alt="Split by item, tax and tip included"> |

## Bring your own OpenAI key

Receipts are read most accurately by OpenAI vision, using **each user's own OpenAI API key**:

- In the app, tap the key icon on *Split a receipt* and paste a key from
  [platform.openai.com/api-keys](https://platform.openai.com/api-keys).
- The key is kept in the device's secure storage (Keychain / Android Keystore) and sent **only to
  api.openai.com**, straight from the phone. It never touches the backend, and usage is billed to the
  user's own OpenAI account.
- With no key, the app falls back to free Tesseract OCR on the backend (fine for clear printed receipts).
- Optional: pick the model with `--dart-define=OPENAI_MODEL=gpt-4o-mini` (the default).

## 1. Firebase
1. Create a Firebase project. Enable **Authentication → Anonymous** and create a **Firestore** database.
2. `dart pub global activate flutterfire_cli`, then `flutterfire configure` in the repo root
   (rewrites `lib/firebase_options.dart` and `android/app/google-services.json` for your project).
3. Deploy the security rules: `firebase deploy --only firestore:rules`.

## 2. Backend
Local (needs Java 17+ and Tesseract: on PATH, or set `OCR_TESSERACT` to its full path, e.g. `C:\Program Files\Tesseract-OCR\tesseract.exe`):
```
cd backend && mvn spring-boot:run
cd backend && mvn test                    # OCR parsing tests
```
Deploy to Render (free): in the Render dashboard choose **New > Blueprint**, pick this repo, and
apply. `render.yaml` sets up a free Docker web service from `backend/Dockerfile`, which builds the jar
and installs Tesseract. It redeploys only when `backend/` changes. The backend needs **no secrets**.
The free plan sleeps after 15 idle minutes; that's fine, because the app pings `/health` and waits
(up to 3 minutes) for it to wake. Any other container host works with the same `Dockerfile`.

## 3. Run the app
```
flutter pub get
flutter test
flutter run                                               # uses the Render backend
flutter run --dart-define=API_URL=http://10.0.2.2:8080    # local backend, from the Android emulator
```
By default the app uses the hosted backend at `https://majorityrules-receipts.onrender.com`. If you
deploy your own, pass its URL as `API_URL`. Plain `http` is allowed only in debug builds, so release
builds need an `https` backend.

## How it works
- Room doc `rooms/{code}` holds `phase` (lobby → suggest → vote → results). Every client streams it,
  so when the host changes phase everyone moves together.
- Bracket: the host shuffles ideas and pairs them. An odd count gives one idea a bye (never the same
  idea twice if avoidable). "Close round" tallies votes (ties broken randomly) and builds the next round.
- Firestore rules only accept ideas during *suggest* and votes for the open round during *vote*, from
  players in the room, with one vote per player per match.
- Receipts: OpenAI (with the user's key) or backend OCR produces line items, which the user can edit.
  The split runs in the app (`lib/services/split.dart`) in integer cents (largest-remainder rounding),
  so shares always add up to the exact total and work with no server.

## Known limits
- The host's device tallies rounds, so a host with a modified client could tamper. For strict fairness,
  move `closeRound` into a Cloud Function.
- Backend OCR jobs are kept in memory for 15 minutes and lost on restart (the app tells the user to
  retry). The backend endpoints are unauthenticated. They hold no secrets, but add Firebase ID-token
  verification if you want to stop other people from using your OCR server.
