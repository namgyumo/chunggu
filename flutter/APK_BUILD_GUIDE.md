# 헤스티아 Android APK 빌드 가이드

## 1. 빌드 환경

- Flutter SDK와 Android SDK
- JDK 17
- USB 디버깅을 허용한 Android 기기 또는 에뮬레이터
- 프로젝트 루트: `cookware-control/flutter`

환경 확인:

```powershell
flutter doctor
flutter devices
flutter pub get
```

## 2. 실서비스 Firebase 설정

실제 센서 조회와 인덕션 제어가 가능한 Android APK에는 다음 파일이 필요하다.

```text
android/app/google-services.json
```

Firebase 프로젝트는 `cooking-40b85`, Android 애플리케이션 ID는
`com.kitchenguard.kitchen_guard`이다. Firebase 콘솔에서 Android 앱의
`google-services.json`을 다운로드해 위 경로에 둔다. 현재 Android 앱은 이
파일에서 네이티브 기본 Firebase 설정을 읽으므로 APK 빌드에
`lib/firebase_options.dart`는 필요하지 않다.

웹 등 다른 플랫폼까지 같은 Firebase 프로젝트로 빌드하려면 FlutterFire CLI로
플랫폼별 설정을 추가 생성한다.

```powershell
dart pub global activate flutterfire_cli
flutterfire configure --project=cooking-40b85 --platforms=android
```

Firebase 설정 파일에는 클라이언트 식별 정보가 포함되므로 공개 저장소에
커밋하지 않는다. 라즈베리파이용 `serviceAccountKey.json`은 APK 빌드에
필요하지 않으며 Flutter 폴더로 복사해서도 안 된다.

## 3. 검사와 APK 생성

```powershell
flutter test
flutter analyze
flutter build apk --release
```

생성 파일:

```text
build/app/outputs/flutter-apk/app-release.apk
```

용량을 줄인 ABI별 APK가 필요하면 다음 명령을 사용한다.

```powershell
flutter build apk --release --split-per-abi
```

현재 `android/app/build.gradle.kts`의 release 빌드는 개발 편의를 위해 디버그
키로 서명된다. 외부 배포 전에는 별도 업로드 키, `key.properties`, release
signingConfig를 구성해야 하며 키 파일과 비밀번호는 커밋하지 않는다.

## 4. 연결된 휴대폰에 설치

```powershell
flutter devices
adb install -r build/app/outputs/flutter-apk/app-release.apk
```

`-r`은 기존 앱의 데이터를 유지하면서 같은 서명의 APK를 덮어쓴다. 기존 앱과
서명이 다르면 먼저 제거해야 할 수 있으며, 제거하면 앱의 로컬 데이터도 삭제된다.

## 5. Firebase 없는 로컬 데모 APK

UI, 새 로고, 홈 화면, 모의 센서와 제어 흐름만 확인하려면 다음과 같이 빌드한다.
이 APK는 Firestore에 연결되지 않으므로 실제 인덕션을 제어하지 않는다.

```powershell
flutter build apk --debug --target lib/main_demo.dart
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```

복합 화재 강제 차단 로직은 Flutter 코드에 포함되지만, 데모 데이터는 실제 센서가
아니다. 실제 안전 검증은 Firebase 설정을 적용한 뒤 기기와 연결해서 수행해야 한다.
