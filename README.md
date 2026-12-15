# Smart School — 3 APK

Principal, Teacher aur Student ke 3 alag Android apps, ek hi Flutter codebase se.

- `SmartSchool-Principal.apk` — Live stats, attendance/admission approvals, notices, fees filter, calendar
- `SmartSchool-Teacher.apk` — 1-tap attendance, class attendance, homework, notices
- `SmartSchool-Student.apk` — Digital ID card, attendance ring, homework, notices, AI Study chat (demo)

## Role kaise badalta hai?

Code me role build-time par set hota hai:

```bash
flutter build apk --release --dart-define=ROLE=principal
flutter build apk --release --dart-define=ROLE=teacher
flutter build apk --release --dart-define=ROLE=student
```

GitHub Actions workflow (`.github/workflows/build.yml`) teeno APK ek saath banata hai,
har APK ka alag naam (`com.smartschool.principal` aadi) aur alag app label lagata hai,
taaki teeno ek hi phone me saath install ho sakein.

## Premium Theme (lock hai)

- Dark navy → violet gradient header, saffron PREMIUM badge, animated cards/numbers
- Har app ka apna premium icon (`assets/icons/<role>/`) — P / T / S letter ke saath
- Khulne wali screen (splash) dark navy premium (`android_res/`)
- Upar wali status bar dark navy lock hai (`lib/main.dart` me SystemChrome)

Aage ke har change me yehi premium theme rakhi jayegi.

## Abhi ye demo version hai

- Data abhi app ke andar (demo data) hai — dusre phone se live sync nahi hota.
- Live sync (teacher ne attendance lagai, principal ko dikhi) ke liye next step Firebase backend jodna hai.
- AI Study chat abhi demo logic hai (multiplication, photosynthesis jaise sawalon ke jawab).

## Build

GitHub par `main` branch par push karte hi Actions 3 APK bana dega.
APK file phone ke size/type hisaab se ek universal APK per role banta hai.
