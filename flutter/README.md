# 헤스티아 Flutter 앱

인덕션 상태와 화염·CO 센서를 모니터링하고 전원·화력·안전 기능을 제어하는 Flutter 앱입니다.
전체 시스템 구성과 백엔드 설계는 [ARCHITECTURE.md](ARCHITECTURE.md)를 함께 참고하세요.

## 현재 구현 범위

- 앱 시작 및 최초 기기 등록 온보딩
- 실제 카메라 QR 코드 촬영 또는 기기 키 직접 입력
- 실시간 상태 대시보드와 온도 그래프
- 인덕션 전원과 조리 시작·종료를 분리한 제어 상태
- 1분 단위로 직접 설정하는 다이얼 조리 타이머
- 제한 온도 설정과 초과 시 자동 조리 종료 시뮬레이션
- 최대 연속 사용시간 기반 자동 조리 종료
- 긴급 전원 차단 확인 흐름
- 조리 이력과 위험·상태 알림
- 앱 실행 중 실시간 위험 알림 배너
- 기기 및 알림 설정 화면

현재 센서 데이터와 명령 응답은 모두
[`MockDeviceRepository`](lib/data/mock/mock_device_repository.dart)에서 제공합니다.
QR 인식은 실제 카메라와 ML Kit로 동작합니다. 인식한 기기 키의 서버 유효성·만료·중복 검증은 아직 모의 응답입니다.

## 실행 및 검증

```bash
flutter pub get
flutter run
```

```bash
flutter analyze
flutter test
```

## 전체 연결 구조

화면은 카메라, Firebase, REST API 같은 외부 기술을 직접 호출하지 않습니다.
모든 기기 데이터와 제어 명령은 `DeviceRepository`를 통해 전달하는 구조입니다.

```text
QR 촬영 ─┐
         ├── DeviceRegistrationFlow ── DeviceRegistrationService ── 등록 API
키 입력 ─┘                                      │
                                                └── device ID / 인증 정보
                                                            │
                                                            ▼
KitchenGuardApp ───────────────────── DeviceRepository ── AppShell
                                                       ├── DashboardScreen
                                                       ├── HistoryScreen
                                                       ├── NotificationsScreen
                                                       └── SettingsScreen
```

`DeviceRegistrationService`는 실제 키 검증 API 연동 시 추가할 권장 접점이며, 현재 코드에는 아직 없습니다.
앱의 기존 기능 화면은 [`DeviceRepository`](lib/core/repositories/device_repository.dart)를
기준으로 이미 분리되어 있습니다.

## 기능별 접점

| 기능 | 화면 시작점 | 현재 데이터·동작 | 실제 연동 접점 |
| --- | --- | --- | --- |
| 앱 시작/최초 설정 | [`KitchenGuardApp`](lib/app/kitchen_guard_app.dart) | 메모리의 `initialSetupCompleted` 값으로 진입 화면 결정 | 로컬 설정 저장소에서 최초 등록 완료 여부 조회 |
| QR 등록 | [`DeviceRegistrationFlow`](lib/features/onboarding/device_registration_flow.dart) | 카메라로 QR payload를 읽고 키·URL·JSON 형식을 기기 키로 변환 | 인식한 키를 등록 서비스에 전달해 유효성·귀속 확인 |
| 키 직접 입력 | `DeviceRegistrationFlow` | 8~20자 영문·숫자 키를 화면에서 형식 검증 | 서버에서 키 유효성·만료·중복 등록 확인 후 사용자 계정에 귀속 |
| 연결 상태 | 대시보드와 설정 화면 | `snapshot.connection` | 등록된 device ID의 heartbeat 또는 실시간 채널 상태를 `DeviceConnection`으로 변환 |
| 실시간 센서 | [`DashboardScreen`](lib/features/dashboard/dashboard_screen.dart) | mock 온도 상승과 고정 센서 값 | MQTT, WebSocket 또는 Firestore 구독 결과로 `DeviceSnapshot` 갱신 |
| 인덕션 전원 | `DashboardScreen` | `repository.setPower` | 기기 자체의 켜짐·꺼짐 명령과 ACK 반영 |
| 조리 시작·종료 | `DashboardScreen` | `startCooking`, `finishCooking` | 전원은 유지한 채 가열 세션만 시작하거나 종료 |
| 화력 제어 | `DashboardScreen` | `repository.setHeatLevel` | 조리 중에만 화력 명령 전송, 허용 범위 검증, ACK 반영 |
| 온도 보호 | `DashboardScreen` | `setTemperatureProtectionEnabled`, `setTemperatureLimit` | 정책을 기기 제어부에 저장하고 적용 결과 구독 |
| 조리 타이머 | `DashboardScreen` | 다이얼로 1분 단위 설정·변경·취소, Android 알림센터 카운트다운, iOS Live Activity | 설정 시간을 기기 타이머 또는 서버 작업과 동기화 |
| 긴급 정지 | `DashboardScreen` | `repository.emergencyStop` | 최우선 정지 명령 전송과 실제 차단 ACK 확인 |
| 조리 이력 | [`HistoryScreen`](lib/features/history/history_screen.dart) | `repository.sessions` | Firestore, REST API 또는 로컬 DB 조회 |
| 알림 목록 | [`NotificationsScreen`](lib/features/notifications/notifications_screen.dart) | `repository.notifications` | 서버 알림 이력과 읽음 상태 동기화 |
| 실시간 배너 | [`AppShell`](lib/features/shell/app_shell.dart) | 가장 최근 알림 변경을 감지해 SnackBar 표시 | 실시간 이벤트 또는 push 수신 결과를 저장소에 추가 |
| 알림 설정 | [`SettingsScreen`](lib/features/settings/settings_screen.dart) | 저장소 메모리 값 변경 | 로컬 설정 저장 및 서버 push topic 구독 변경 |

## 핵심 Repository 계약

[`DeviceRepository`](lib/core/repositories/device_repository.dart)는 UI와 실제 데이터 소스 사이의
핵심 경계입니다.

### 읽기 데이터

| 속성 | 모델 | 사용처 |
| --- | --- | --- |
| `snapshot` | [`DeviceSnapshot`](lib/core/models/device_snapshot.dart) | 연결, 기기 전원, 조리, 화력, 온도, 센서, 타이머, 명령 상태 |
| `sessions` | [`CookingSession`](lib/core/models/cooking_session.dart) | 조리 이력과 통계 |
| `notifications` | [`GuardNotification`](lib/core/models/guard_notification.dart) | 알림 목록, 상세, 실시간 배너 |
| `dangerAlertsEnabled` | `bool` | 위험 알림 설정 |
| `statusAlertsEnabled` | `bool` | 상태 알림 설정 |

### 쓰기 명령

```dart
Future<void> setPower(bool enabled);
Future<void> startCooking();
Future<void> finishCooking();
Future<void> setHeatLevel(int level);
Future<void> setTemperatureProtectionEnabled(bool enabled);
Future<void> setTemperatureLimit(double celsius);
Future<void> startCookingTimer(Duration duration);
Future<void> extendCookingTimer(Duration duration);
Future<void> cancelCookingTimer();
Future<void> emergencyStop();
```

실제 구현체는 명령을 보낸 직후 완료 처리하지 말고 다음 상태를 순서대로 반영해야 합니다.

```text
사용자 조작
  → CommandState.pending
  → 기기/서버 명령 전송
  → 기기 ACK 수신
  → CommandState.applied 또는 CommandState.failed
  → notifyListeners()
  → 화면 자동 갱신
```

`notifyListeners()`가 호출되면 `AppShell`의 `AnimatedBuilder`를 통해 모든 기능 화면이
같은 최신 상태를 다시 읽습니다. 새 데이터 소스를 연결하더라도 화면별 `setState`에
외부 통신 코드를 추가하지 않는 것이 원칙입니다.

## QR 및 기기 키 등록 접점

현재 [`DeviceRegistrationFlow`](lib/features/onboarding/device_registration_flow.dart)의 QR 인식은
`mobile_scanner`의 실제 카메라 프리뷰를 사용합니다. 인식 후 키 검증 상태만 위젯 내부의 `Timer`로 전환되며, 실제 연동에서는 등록 로직을 별도 서비스로 추출합니다.

권장 계약 예시는 다음과 같습니다.

```dart
abstract interface class DeviceRegistrationService {
  Future<RegisteredDevice> registerWithKey(String key);

  Future<RegisteredDevice> registerWithQrPayload(String payload);
}
```

등록 과정에서 확인해야 할 순서는 다음과 같습니다.

1. QR 방식은 카메라 권한을 요청하고 QR payload를 읽습니다.
2. 직접 입력 방식은 공백·하이픈·대소문자를 정규화하고 기본 형식을 검사합니다.
3. 키를 등록 API에 전송해 유효성, 만료 여부, 중복 등록 여부를 확인합니다.
4. 서버가 반환한 device ID와 사용자 접근 권한을 안전하게 저장합니다.
5. 등록된 device ID로 `DeviceRepository`의 실시간 데이터 구독을 시작합니다.
6. 첫 기기 상태를 정상 수신하면 등록 완료 화면을 표시합니다.

카메라 권한 거부와 잘못된 QR은 현재 스캔 화면에서 안내합니다. 존재하지 않는 키, 만료된 키, 이미 등록된 기기,
네트워크 오류 상태는 등록 API 연동 때 추가해야 합니다. QR에는 원본 기기 키, 등록 URL 또는 `deviceKey` JSON을 담을 수 있으며,
앱은 두 입력 방식을 최종적으로 같은 `registerWithKey` 규칙으로 처리하는 편이 단순합니다.

기기 키는 비밀번호처럼 취급합니다. 로그나 분석 이벤트에 원문을 기록하지 않고,
TLS를 통해 전송하며, 서버 검증이 끝난 뒤에는 원본 키 대신 device ID와 제한된 인증 정보만 저장합니다.
가능하면 키를 일회성 또는 재발급 가능한 값으로 설계합니다.

## 최초 등록 완료 여부 저장

현재 `initialSetupCompleted`는 앱 실행 중에만 유지됩니다. 앱을 재실행하면 온보딩이 다시
표시됩니다. 실제 앱에서는 다음과 같은 로컬 저장소 접점을 추가합니다.

```dart
abstract interface class SetupStore {
  Future<bool> isRegistrationCompleted();

  Future<String?> registeredDeviceId();

  Future<void> saveRegistration(String deviceId);

  Future<void> clear();
}
```

앱 시작 시 저장된 완료 여부와 device ID를 먼저 읽고, 등록 정보가 유효하면 `AppShell`로
진입합니다. 등록이 해제됐거나 인증 정보가 만료됐다면 다시 등록 화면으로 이동합니다.

## 실시간 센서 데이터 접점

외부에서 받은 센서 패킷은 UI로 직접 전달하지 않고 `DeviceSnapshot`으로 변환합니다.

```text
기기 통신 채널 / MQTT / WebSocket / Firestore snapshot
  → 패킷 검증 및 단위 변환
  → DeviceSnapshot 갱신
  → notifyListeners()
  → 대시보드, 설정, 알림 배너 동시 갱신
```

주요 필드의 의미는 다음과 같습니다.

- `connection`: 기기 온라인 여부
- `isPoweredOn`: 인덕션 기기 자체의 전원 상태
- `isCooking`: 실제 가열·조리 진행 상태
- `heatLevel`: 조리 중 적용되는 화력 단계
- `currentTemperature`, `temperatureHistory`: 현재 온도와 그래프 데이터
- `flameDetected`, `coPpm`: 위험 센서 데이터
- `safetyPolicy`: 현재 기기에 실제 적용된 안전 정책
- `timerEndsAt`, `cookingStartedAt`: 타이머와 연속 사용시간 기준
- `commandState`, `commandMessage`: 마지막 명령 처리 상태
- `lastUpdated`: 마지막으로 정상 데이터를 받은 시각

패킷 유실이나 연결 끊김을 판단할 때는 `lastUpdated`를 사용하고, 일정 시간 이상 새 데이터가
없으면 `connection`을 `offline`으로 전환해야 합니다.

## 안전 기능의 책임 범위

mock 저장소는 데모를 위해 앱 내부에서 제한 온도, 타이머, 최대 사용시간을 검사하고
조리를 자동 종료합니다. 이때 일반 자동 종료는 기기 전원을 유지하고 가열만 멈추며,
긴급 전원 차단만 기기 전원을 끕니다. 실제 제품에서는 안전 규칙과 물리적 가열 차단을
반드시 라즈베리파이 또는 기기 제어부에서 수행해야 합니다.

앱의 역할은 다음으로 제한합니다.

- 안전 정책 설정 요청
- 기기에 실제 적용된 정책과 상태 구독
- 차단 결과와 원인 표시
- 위험 알림 전달
- 사용자의 긴급 정지 요청과 ACK 표시

앱이 종료되거나 네트워크 연결이 끊겨도 기기 자체 안전 규칙은 계속 동작해야 합니다.

## 실제 구현체 연결 방법

실제 데이터 소스가 준비되면 `DeviceRepository`를 구현한 클래스를 만들고 앱 루트에
주입합니다.

```dart
final registration = await setupStore.loadRegistration();
final repository = ApiDeviceRepository(
  registeredDevice: registration,
);

runApp(
  KitchenGuardApp(
    repository: repository,
    initialSetupCompleted: await setupStore.isRegistrationCompleted(),
  ),
);
```

Firebase를 사용하는 경우에도 `FirebaseDeviceRepository`처럼 같은 계약을 구현하면
화면 코드는 그대로 유지할 수 있습니다.

## Android 홈 화면 위젯

홈 화면에 헤스티아 위젯을 추가하면 연결 상태, 현재 온도, 조리 상태와 타이머를
확인할 수 있습니다. 큰 위젯에서는 전원, 조리 시작·종료, 즉시 정지를 제어합니다.

- 제어 버튼은 앱 화면을 열지 않고 기존 `DeviceRepository` 명령을 실행합니다.
- 앱 프로세스가 종료된 상태에서는 UI 없는 Flutter 엔진이 등록된 `deviceId`로
  동일한 저장소를 잠시 실행한 뒤 자동으로 종료됩니다.
- 버튼이 아닌 위젯 카드 영역을 누를 때만 앱이 열립니다.
- 기기가 오프라인이거나 전원이 필요한 명령은 실행되지 않으며 비활성 색상으로
  표시됩니다.

## 앱 밖 시스템 알림과 조리 타이머

Android 13 이상에서는 앱 시작 직후 시스템 알림 권한을 요청합니다. 권한을 허용하면 다음처럼 동작합니다.

- 조리 타이머를 시작하면 알림센터에 남은 시간이 초 단위로 표시됩니다.
- 타이머를 연장하거나 취소하면 알림센터의 타이머도 함께 갱신되거나 제거됩니다.
- 타이머 종료 알림은 Android에 예약되므로 앱이 백그라운드이거나 프로세스가 종료된 뒤에도 표시됩니다.
- 과열, 자동 조리 종료, 긴급 정지 같은 알림은 앱 사용 중이거나 백그라운드일 때 시스템 알림으로 표시됩니다.
- 새 위험·상태 알림은 앱 사용 중에도 헤드업 팝업으로 표시되고 전체 내용이 잠금화면에 노출됩니다.
- 알림은 잠금화면에서 앱을 자동으로 열지 않으며 사용자가 알림을 직접 눌렀을 때만 앱으로 이동합니다.
- 알림 소리·진동·무음은 휴대폰 모드와 Android 알림 채널의 사용자 설정을 따릅니다.
- 진행 중인 타이머는 일반 상태표시줄 아이콘과 알림센터 카운트다운으로 계속 확인할 수 있습니다.
- iOS 16.1 이상에서는 잠금화면 Live Activity가 표시되며, Dynamic Island가 있는 iPhone에서는 컴팩트·확장·미니멀 형태로 남은 시간이 표시됩니다.
- 대시보드의 `현재/최근 조리 시간` 카드와 이력 카드에서 조리 시작·종료 시각을 확인할 수 있습니다.

에뮬레이터에서는 앱에서 타이머를 시작한 뒤 홈 버튼을 누르고 화면 위에서 아래로 내려 알림센터를 확인합니다. 알림이 보이지 않으면 Android의 `설정 > 알림 > 앱 알림 > 헤스티아`에서 알림 허용 상태를 확인합니다.

잠금화면 내용·팝업·소리·진동·상태표시줄 아이콘은 사용자가 Android 알림 채널 설정에서 언제든 변경할 수 있습니다.

iOS Live Activity는 [`KitchenGuardLiveActivity`](ios/KitchenGuardLiveActivity) 확장 타깃에서 그리며, [`AppDelegate.swift`](ios/Runner/AppDelegate.swift)의 플랫폼 채널이 시작·연장·취소를 ActivityKit으로 전달합니다. 실제 iPhone에서 확인할 때는 다음 조건이 필요합니다.

1. iOS 16.1 이상에서 앱의 `설정 > 헤스티아 > 실시간 현황`을 허용합니다.
2. 앱에서 조리 타이머를 시작한 뒤 홈 화면 또는 잠금화면으로 이동합니다.
3. Dynamic Island 지원 iPhone에서는 상단 섬을 길게 눌러 확장 화면도 확인합니다.
4. 타이머 연장·취소·조리 종료 시 Live Activity가 함께 갱신되거나 제거되는지 확인합니다.

Windows에서는 iOS 앱과 WidgetKit 확장을 빌드할 수 없습니다. iOS 실기기 검증과 서명은 macOS의 Xcode에서 `ios/Runner.xcworkspace`를 열고 Runner 타깃의 Team을 선택한 뒤 실행해야 합니다. 앱 버전을 변경하면 Runner와 `KitchenGuardLiveActivity` 확장 타깃의 Version/Build 값도 같게 유지합니다.

현재 센서와 기기 연결은 `MockDeviceRepository`가 앱 프로세스 안에서 모의로 생성합니다. 따라서 앱이 완전히 종료된 동안 새로 발생하는 과열·연결 끊김 알림까지 받으려면 실제 기기 이벤트를 서버로 전달하고 FCM/APNs 푸시를 추가해야 합니다. 로컬에 이미 설정된 타이머의 종료 알림은 이와 별개로 동작합니다.

## 권장 구현 순서

1. `DeviceRegistrationService`와 `SetupStore` 계약을 추가합니다.
2. 등록 키 발급·검증·기기 귀속 API를 구현합니다.
3. `DeviceRegistrationFlow`의 `Timer`를 등록 API 응답으로 교체합니다.
4. device ID와 등록 완료 여부를 저장하되 원본 키는 저장하지 않습니다.
5. `DeviceRepository` 실제 구현체에서 실시간 센서 데이터와 명령 ACK를 매핑합니다.
6. 잘못된 키·중복 등록·네트워크 오류·등록 해제 화면 상태를 추가합니다.
7. 실제 기기 없이 검증할 수 있도록 등록 서비스와 repository mock 테스트를 유지합니다.

## 테스트 접점

- [`widget_test.dart`](test/widget_test.dart): QR 또는 직접 입력으로 기기를 등록하고 대시보드에 진입하는 흐름 검증
- [`mock_device_repository_test.dart`](test/mock_device_repository_test.dart): 안전 차단, 타이머, 알림 상태 검증

실제 등록 API를 추가할 때는 `DeviceRegistrationService` 가짜 구현을 사용해
카메라 권한 거부, 잘못된 키, 만료된 키, 중복 등록, 네트워크 오류를 각각 테스트해야 합니다.
