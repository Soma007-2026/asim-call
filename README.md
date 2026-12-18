# Asim Call | عاصم كول

Free voice & video calling for Android and iOS: one-to-one calls and group calls of up to **10 people** (including the creator).
100% free for users: no subscriptions, fees, card details or paid time limits.

**Developed by Asim Yahya**

| | |
|---|---|
| App | Flutter (one code base for Android + iOS), Arabic + English, RTL/LTR, light/dark |
| Backend | Supabase: Auth, Postgres + RLS, Realtime, Storage, Edge Functions |
| Media | LiveKit (WebRTC SFU), with STUN/TURN |
| Push | Firebase Cloud Messaging (Android + iOS alerts), APNs VoIP/PushKit + CallKit (iOS incoming calls) |
| Since 1.1 | phone sign-in, contact sync (hashed), friends with live status, 1:1 + group chat (photos, video, files, voice notes, location, receipts), background calls + PiP, more privacy controls |

---

## 1. Project layout

```
AsimCall/
├─ app/                          Flutter application
│  ├─ lib/
│  │  ├─ main.dart, app.dart     start-up, theme, locale, "Developed by Asim Yahya" bar
│  │  ├─ core/                   env, l10n (ar/en), theme, router, errors, shared widgets
│  │  ├─ data/                   models + Supabase repositories
│  │  ├─ services/               CallManager (1:1), GroupCallManager, CallKit, push, presence
│  │  └─ features/               all 23 screens (auth, home, contacts, call, group, history,
│  │                             notifications, settings, about)
│  ├─ assets/logo/               logo.svg, app_icon.png, adaptive foreground, splash, wordmark
│  ├─ android/                   manifest, Gradle (KTS), signing, ProGuard
│  ├─ ios/                       Info.plist, AppDelegate (PushKit → CallKit), entitlements, Podfile
│  ├─ test/                      unit/widget tests
│  └─ env.example.json           public app config template
├─ supabase/
│  ├─ migrations/                schema, business logic, RLS, webhook helpers
│  ├─ functions/                 call, room, livekit-webhook, push-notify (+ _shared)
│  ├─ tests/                     pgTAP tests (10-person cap, auth, RLS)
│  └─ config.toml
├─ livekit/livekit.yaml          self-hosted LiveKit config (optional)
├─ tools/render_logo.ps1         re-renders the logo PNGs (Windows, no extra tools)
├─ .github/workflows/build.yml   CI: DB tests, APK, AAB, unsigned iOS
└─ .env.example                  SERVER secrets template (Edge Functions)
```

### The 23 screens

Splash · Welcome · Login · Register · Email verification · Forgot password (+ set new password) · Home ·
Contacts (friends / contacts / requests) · Search users · User profile · Incoming call · Outgoing call ·
Voice call · Video call · Create group call · Group call (voice) · Group video call · Join room ·
Call history · Notifications · Settings (+ edit profile, change password, notifications, blocked users) ·
Privacy · About.

"Developed by Asim Yahya" is injected once by `MaterialApp.builder` (`app/lib/app.dart`), under the
navigator. It therefore sits at the bottom of every route, dialog and bottom sheet. It doesn't scroll
and stays visible when the keyboard opens or the screen rotates.

---

## 2. Architecture

```
 Flutter app ──HTTPS──► Supabase Auth / PostgREST (RLS)   profiles, contacts, history, notifications
     │        ──WSS───► Supabase Realtime                   ringing, call state, participants
     │        ──HTTPS─► Edge Functions  call / room          validate in SQL → LiveKit token → push
     │                        │  (LIVEKIT_API_SECRET, FCM & APNs keys live ONLY here)
     │                        ├──► FCM HTTP v1  (Android data push → full-screen incoming call)
     │                        └──► APNs VoIP    (iOS PushKit → CallKit)
     └──WSS/WebRTC (DTLS-SRTP)──► LiveKit SFU (+TURN) ──webhook──► livekit-webhook function
```

**1:1 call:** `call {action:start}` → `create_call()` checks that the email is verified, nobody is blocked,
privacy allows it and the callee isn't busy → caller gets a LiveKit token and joins → callee's phones ring
(Realtime while the app is open, FCM data push on Android, VoIP push on iOS) → `accept` → token → both in
the room. The `calls` row drives the state machine (ringing → accepted → ended / rejected / missed /
cancelled). History rows and missed-call notifications are written by the server.

**Group call:** `room {action:create}` → room with an 8-character code and a secret invite token
(expires after 24 h; the admin can generate a new one). `room {action:join}` → `join_room()`:

* locks the room row (`SELECT … FOR UPDATE`), so concurrent joins from any number of devices are
  processed one at a time;
* releases seats whose heartbeat is older than 90 s (crashed apps);
* refuses with `room_full` once 10 seats are active. The app shows
  «عذراً، وصلت المكالمة إلى الحد الأقصى للمشاركين (10 أشخاص).»;
* the same user on a second device keeps their single seat (LiveKit identity = user id);
* the LiveKit room is also created with `maxParticipants = 10` as a second limit.

If the admin leaves, the call continues and admin passes to the person who joined earliest.
The admin can mute someone, remove someone (they can't rejoin unless invited again), or end the call for
everyone. Each of these actions is checked on the server first.

---

## 3. Accounts & keys you need

Everything below has a free tier. **None of these services has been connected or tested by the code
author.** You must create the accounts, put in the keys and run the tests in section 6.

| Service | What for | Where the key goes |
|---|---|---|
| **Supabase** project | auth, DB, realtime, storage, functions | URL + anon key → `app/env.json`; the rest is automatic |
| **LiveKit Cloud** (or self-host `livekit/livekit.yaml`) | audio/video, TURN | `LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET` → Supabase secrets |
| **Firebase** project | push notifications | `google-services.json` → `app/android/app/`, `GoogleService-Info.plist` → `app/ios/Runner/` (via Xcode), service-account JSON → `FCM_SERVICE_ACCOUNT_JSON` secret |
| **Apple Developer** account ($99/yr, Apple's fee, not a user fee) | iOS builds + APNs VoIP key | `.p8` key → `APNS_*` secrets |
| **Google Play Console** ($25 one-time) | publishing the AAB | upload keystore → `app/android/key.properties` |

---

## 4. Setup

### 4.1 Supabase

```bash
npm i -g supabase            # or: scoop install supabase / brew install supabase/tap/supabase
supabase login
supabase link --project-ref YOUR-PROJECT-REF
supabase db push             # applies supabase/migrations/*
```

Dashboard settings:

1. **Authentication → Sign In / Providers → Email**: enable *Confirm email*.
2. **Authentication → URL Configuration**: Site URL `asimcall://auth-callback`, and add
   `asimcall://auth-callback` to *Redirect URLs*.
3. (Recommended) **Authentication → SMTP**: use your own SMTP. The built-in mailer only sends a
   handful of emails per hour.

Secrets and functions:

```bash
cp .env.example supabase/.env      # fill in the values
supabase secrets set --env-file supabase/.env
supabase functions deploy call
supabase functions deploy room
supabase functions deploy livekit-webhook --no-verify-jwt
supabase functions deploy push-notify --no-verify-jwt
```

**Database webhook** (friend requests / missed calls → push): Dashboard → *Database → Webhooks →
Create*. Table `notifications`, event `INSERT`, type *Supabase Edge Function* `push-notify`, add HTTP
header `x-webhook-secret: <PUSH_WEBHOOK_SECRET>`.

### 4.2 LiveKit

* **LiveKit Cloud:** create a project, then copy the WebSocket URL and an API key/secret into the secrets
  above. TURN is included.
  Settings → Webhooks → add `https://YOUR-PROJECT-REF.supabase.co/functions/v1/livekit-webhook`
  signed with the same API key.
* **Self-hosted:** use `livekit/livekit.yaml` (TURN/TLS on, `max_participants: 10`).

### 4.3 Firebase

1. Create a Firebase project. Add an Android app `com.asimyahya.asimcall` and an iOS app with the same
   bundle id.
2. Download `google-services.json` → `app/android/app/`.
   Download `GoogleService-Info.plist` → add it to `Runner` in Xcode.
3. iOS: Firebase → Project settings → Cloud Messaging → upload your APNs auth key (.p8).
4. Service account JSON → `FCM_SERVICE_ACCOUNT_JSON` secret.

Without Firebase files the app still builds and runs; push is simply disabled (calls still ring while the
app is open, via Realtime).

### 4.4 Flutter app

Requirements: Flutter **3.29+** (CI uses 3.35.x), JDK 17, Android SDK 36; Xcode 16 + CocoaPods for iOS.

```bash
cd app
flutter create --platforms=android,ios --org com.asimyahya --project-name asimcall .   # adds generated files, keeps ours
cp env.example.json env.json          # fill SUPABASE_URL + SUPABASE_ANON_KEY
flutter pub get
dart run flutter_launcher_icons       # app icons from assets/logo
dart run flutter_native_splash:create # splash screen
flutter run --dart-define-from-file=env.json
```

iOS one-time Xcode steps (`app/ios/Runner.xcworkspace`):
*Signing & Capabilities* → set your Team; add **Push Notifications** and **Background Modes**
(Audio, Voice over IP, Remote notifications); set *Code Signing Entitlements* to `Runner/Runner.entitlements`.
Optionally add a 1-colour image asset named `CallKitLogo` (CallKit button icon).

### 4.5 Builds

```bash
# Android test APK
flutter build apk --release --dart-define-from-file=env.json
# Android App Bundle for Google Play (needs android/key.properties, see below)
flutter build appbundle --release --dart-define-from-file=env.json
# iOS (then Product → Archive in Xcode, or use Transporter)
flutter build ipa --release --dart-define-from-file=env.json
```

**Android release signing:**
```bash
keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```
Then create `app/android/key.properties` (never commit it):
```
storeFile=upload-keystore.jks
storePassword=…
keyAlias=upload
keyPassword=…
```
Put `upload-keystore.jks` in `app/android/app/`. Without `key.properties`, release builds use the debug
key. That's fine for a test APK, but Google Play rejects it.

**CI:** `.github/workflows/build.yml` runs the database tests, type-checks the functions, and builds the
APK, AAB and an unsigned iOS app. Add the secrets listed at the top of the file.

---

## 5. Security

* RLS is enabled on every table. Anonymous users can read nothing.
* Other users' emails are hidden by **column privileges**: the `email` column is not granted to
  `authenticated`. Email search is exact-match only, server-side, and can be turned off by the user.
* Users can update only their own row, and only editable columns. `id`, `email` and `created_at`
  are protected by a trigger.
* Calls, rooms, participants and history can't be written by clients. All changes go through
  `SECURITY DEFINER` functions that re-check `auth.uid()`, email verification, blocking, privacy and
  admin rights.
* Room invite tokens aren't selectable. Members get them through `get_room_invite()`, and the admin can
  rotate them. Removed users can't rejoin unless they are invited again.
* LiveKit, FCM and APNs secrets exist only in Edge Function secrets. The app only ships the Supabase
  URL + anon key (public by design).
* Webhooks are authenticated: LiveKit by its signed JWT, `push-notify` by a shared secret.
* Media is encrypted in transit (WebRTC DTLS-SRTP), and signalling uses HTTPS/WSS.
* Camera and microphone permissions are requested only when a call starts. The photo library is
  requested only when choosing an avatar.
* Users can block others. Blocked users can't find, call or friend the blocker.

---

## 6. Test plan (must be done on real devices before release)

**Status:** Steps 8, 9 and 11 have automated tests in `supabase/tests/room_capacity.test.sql`, alongside
checks for unverified accounts and email privacy. Run them with `supabase test db` (CI does too).
**No item has been run yet.** No Flutter SDK, devices or service accounts were available when the code
was written.

| # | Test | How |
|---|---|---|
| 1 | Two accounts | Register A and B with different emails |
| 2 | Login / logout | incl. "Remember me" off → restart app → back at Welcome |
| 3 | Email verification | sign-in before confirming → verification screen; link opens app |
| 4 | Voice call between two phones | A calls B; mute, speaker, duration, end |
| 5 | Video call between two phones | front/back camera, camera off, speaker, Wi-Fi ↔ 4G |
| 6 | Incoming call in background / closed | **Android:** app swiped away, B rings full-screen. **iOS:** app closed, CallKit rings (needs VoIP key, real device) |
| 7 | Create group room | name, type, invite friends, share link |
| 8 | 10 participants | pgTAP test + 10 real devices/accounts |
| 9 | 11th participant refused | pgTAP test + real 11th device → message shown |
| 10 | A participant leaves | grid updates for everyone |
| 11 | Creator leaves, call continues | pgTAP test (admin hand-over) + devices |
| 12 | Network loss & return | airplane mode 10 s → "Reconnecting…" → back |
| 13 | Notifications | friend request, accept, room invite, missed call; app open / background / closed |
| 14 | Permissions | non-admin can't mute/remove (403 `not_room_admin`); deny mic → message |
| 15 | Database protection | with B's token try `select email from users` → permission denied; try updating A's row → 0 rows |

### Call sounds (1.2)

| Sound | When | Source |
|---|---|---|
| Incoming ringtone + vibration, app in front (Android) | until accept / decline / caller hangs up / 45 s | the phone's own ringtone (`CallRinger.kt`); silent, vibrate-only and Do Not Disturb are respected |
| Incoming, app in background or screen locked | same | full-screen call notification (Android) or CallKit (iOS), rung by the system |
| Ringback for the caller | from placing the call until it is answered, rejected, cancelled or timed out | local file `assets/sounds/ringback.wav` (425 Hz, 1 s on / 4 s off), never audio from the other side |
| Group call: invitee rings | as for 1:1; shows the inviter, the room name and how many people are in the call | `GroupInviteManager` + push `group_invite` |
| Group call: creator hears ringback | until the first invitee joins (45 s at most) | `ringback.wav` |
| Call ended | short tone | `assets/sounds/call_end.wav` |

All sounds are driven by the call state in `services/call_sounds.dart`, so none can outlive its call.
**Android 13+** blocks the call notification (and its ringtone) until the user allows notifications. The
app asks at sign-in. **Android 14+** needs the "full-screen notifications" permission to show the call
screen over the lock screen; the app opens that setting once. **Ringing while the app is closed or in the
background needs Firebase (Android) and APNs VoIP (iOS)** (section 4.3). Without them, a closed app is
not woken for calls.

### Known platform limits

* **iOS** can only wake a closed app for a call through **PushKit + CallKit**. You need a real device,
  the APNs `.p8` key and `APNS_PRODUCTION` matching the build type. The simulator can't receive VoIP pushes.
* **Android 14+:** full-screen incoming-call UI needs the "full-screen notifications" permission. Some
  vendors (Xiaomi, Huawei, Oppo…) also need the app excluded from battery optimisation.
* If a user declines on the native UI while the app process is completely dead, the caller is told when
  the 45-second ring times out (the call is recorded as missed), not instantly.
* Supabase's built-in email sender is rate-limited. Configure SMTP for real use.
* **Phone sign-in has no SMS verification** (by design: free, no SMS provider). A phone number is a
  second sign-in name for an account whose e-mail is verified. Someone could register another person's
  number first; that number then belongs to their account and contact sync would match it. Add an SMS
  provider (e.g. Twilio Verify through Supabase Auth) later if this matters.
* Phone sign-in goes through the `auth-phone` Edge Function, so Supabase's sign-in rate limit is shared by
  all phone sign-ins from that function (8 failed attempts per number per 15 minutes are also enforced).
* **Background calls:** Android keeps calls alive with a foreground service (microphone / camera) and
  supports picture-in-picture (Android 8+, automatic on Android 12+). On **iOS** audio continues in the
  background through the `audio` + `voip` modes and CallKit, but the system pauses the camera in the
  background and there is no video picture-in-picture.
* **Chat notifications when the app is closed** need Firebase (section 4.3). Without it, new messages
  appear in-app (banner + unread badges) only while the app is open.
* Chat media lives in the private `chat-media` bucket (50 MB per file), readable only by members of
  that chat through signed URLs. Profile photos stay in the public `avatars` bucket (URL is unguessable,
  and the URL itself is hidden from people your privacy settings exclude).

---

## 7. Free-app policy

Registration, sign-in, every call type, rooms, invitations, history and notifications are free. There are
no payments, subscriptions, card fields or paid limits anywhere in the code. Server and bandwidth costs
(Supabase, LiveKit, Firebase) are paid by the app owner. All have free tiers. LiveKit Cloud usage beyond
its free minutes is billed to the owner's LiveKit account, so watch the dashboard as usage grows.

---

Developed by **Asim Yahya**.
