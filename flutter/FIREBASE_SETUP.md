# Firebase 설정 필요

이 저장소는 공개(public)라서 Firebase 클라이언트 설정 파일은 올리지 않았습니다.
Android APK를 빌드하려면 아래 파일을 직접 준비해야 합니다:

- `android/app/google-services.json`

iOS를 빌드할 때는 `ios/Runner/GoogleService-Info.plist`도 필요합니다. 웹 등
다른 플랫폼까지 구성할 때는 FlutterFire CLI로 `lib/firebase_options.dart`를
추가 생성할 수 있습니다.

Firebase 콘솔에서 프로젝트를 만든 뒤, FlutterFire CLI로 생성하세요:

```bash
dart pub global activate flutterfire_cli
flutterfire configure
```

라즈베리파이 쪽 `serviceAccountKey.json`(Firebase Admin SDK 비공개 키)도
같은 이유로 올리지 않았습니다 - Firebase 콘솔 > 프로젝트 설정 > 서비스 계정
에서 새로 발급받아 `raspberry/` 폴더에 두세요 (커밋하지 말 것).
