# Firebase 설정 필요

이 저장소는 공개(public)라서 Firebase API 키가 포함된 클라이언트 설정 파일은
올리지 않았습니다. 아래 파일들을 직접 생성해야 앱이 빌드됩니다:

- `android/app/google-services.json`
- `ios/Runner/GoogleService-Info.plist`
- `lib/firebase_options.dart`

Firebase 콘솔에서 프로젝트를 만든 뒤, FlutterFire CLI로 생성하세요:

```bash
dart pub global activate flutterfire_cli
flutterfire configure
```

라즈베리파이 쪽 `serviceAccountKey.json`(Firebase Admin SDK 비공개 키)도
같은 이유로 올리지 않았습니다 - Firebase 콘솔 > 프로젝트 설정 > 서비스 계정
에서 새로 발급받아 `raspberry/` 폴더에 두세요 (커밋하지 말 것).
