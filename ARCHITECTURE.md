# 소프트웨어 아키텍처

!소프트웨어\_아키텍처.png

## README

## 구성 요소

### 1. Flutter 앱

- **역할**: 사용자가 조작하는 모바일 클라이언트 (Android/iOS)
- **언어**: Dart
- **주요 기능**: 전원/온도 제어 UI, 실시간 상태 대시보드, 이력 조회, 푸시 알림 수신

### 2. 라즈베리파이 — BLE 서버 (Python)

- **역할**: Flutter 앱과 BLE GATT로 페어링·통신하는 BLE Peripheral 서버
- **언어**: Python (BlueZ 기반 BLE 라이브러리)
- **책임**: 앱에서 받은 명령을 파싱해 UART로 아두이노에 전달, 아두이노 응답을 다시 BLE로 앱에 전달

### 3. 라즈베리파이 — FastAPI 서버 (Python)

- **역할**: 외부 시스템 연동용 HTTP/WebSocket 서버 + Firebase 연동 담당
- **언어**: Python (FastAPI)
- **책임**: BLE 서버로부터 IPC 큐로 상태를 전달받아, 조건에 따라 Firebase에 이력을 쓰고 FCM 알림을 트리거

### 4. 아두이노 (하드웨어)

- **역할**: GPIO 기반 실제 액추에이터 제어
- **언어**: C++ (Arduino 스케치)
- **책임**: 인덕션 전원/화력 제어, 열·화염·CO 감지 센서 값 수집

### 5. Firebase

- **FCM**: 긴급 알림(과열·화염·CO 감지 등)을 Flutter 앱에 푸시
- **Firestore**: 제어·알림 이력 저장 및 조회

---

## 통신 프로토콜

| 구간                                | 프로토콜          | 방향                                |
| ----------------------------------- | ----------------- | ----------------------------------- |
| Flutter 앱 ↔ 라즈베리파이(BLE 서버) | BLE GATT          | 양방향                              |
| 라즈베리파이(BLE 서버) ↔ 아두이노   | Serial (UART)     | 양방향                              |
| BLE 서버 → FastAPI 서버             | IPC 큐            | 단방향                              |
| FastAPI 서버 → Firebase (FCM)       | HTTPS (Admin SDK) | 단방향 — Sending Trigger            |
| FastAPI 서버 → Firebase (Firestore) | HTTPS (Admin SDK) | 단방향 — Write                      |
| Firebase (FCM) → Flutter 앱         | FCM Push          | 단방향 — Push Noti                  |
| Flutter 앱 → Firebase (Firestore)   | Firestore SDK     | 단방향 — Read (앱이 직접 조회 요청) |

---

## 데이터 흐름 설명

### 제어 명령 흐름 (앱 → 하드웨어)

1. 사용자가 Flutter 앱에서 전원 ON/OFF 또는 목표 온도를 조작
2. BLE GATT Write로 라즈베리파이 BLE 서버에 명령 전달
3. BLE 서버가 명령을 파싱해 UART로 아두이노에 전달
4. 아두이노가 GPIO로 실제 인덕션 전원/화력 제어

### 센서 값 응답 흐름 (하드웨어 → 앱)

1. 아두이노가 열/화염/CO 센서 값을 UART로 라즈베리파이 BLE 서버에 전달
2. BLE 서버가 BLE Notify로 Flutter 앱에 실시간 전달
3. 동시에 IPC 큐를 통해 FastAPI 서버에도 상태 전달

### 이력·알림 흐름 (라즈베리파이 → Firebase → 앱)

1. FastAPI 서버가 IPC 큐로 받은 상태를 판단 (임계값 초과 여부 등)
2. **긴급 상황(과열·화염·CO 감지)** → Firebase Admin SDK로 FCM 발송 트리거 → Firebase가 Flutter 앱에 Push 알림 전달
3. **모든 제어·알림 이벤트** → Firebase Admin SDK로 Firestore에 Write (이력 저장)
4. Flutter 앱은 이력 화면 진입 시 Firestore에 **직접 Read 요청**을 보내 이력 데이터를 조회 (FCM과 달리 앱이 먼저 요청하는 Pull 방식)

> **Push vs Pull 구분**: FCM 알림은 Firebase가 앱에 먼저 밀어 넣는 **Push**이고, Firestore 이력 조회는 앱이 먼저 쿼리를 요청하는 **Pull**입니다. 다이어그램에서도 이 두 흐름의 화살표 방향이 서로 반대(Push Noti는 Firebase→앱, Read는 앱→Firebase)로 그려집니다.

---

## 언어 요약

| 구성 요소                              | 언어                                                             |
| -------------------------------------- | ---------------------------------------------------------------- |
| Flutter 앱                             | Dart                                                             |
| 라즈베리파이 (BLE 서버 + FastAPI 서버) | Python                                                           |
| 아두이노                               | C++ (Arduino)                                                    |
| Firebase                               | 관리형 서비스 (직접 구현 없음, Admin SDK/Dart 플러그인으로 연동) |

# 소프트웨어 - 하드웨어 아키텍처

!소프트웨어*하드웨어*아키텍처.png

## README

## 시스템 아키텍처

시스템은 4개 영역(Device, Raspberry Pi, Firebase, Flutter)으로 구성됨.

- **Device 영역**
  - 화염·온도·연기 센서 → ESP32에 직접 연결 (아날로그 ADC / I2C)
  - 인덕션 시뮬레이션용 아두이노 목업 별도 존재
  - ESP32와 인덕션 목업은 서로 연결되어 있지 않고, 각자 독립적으로 Raspberry Pi와 통신
- **Device → Raspberry Pi**
  - 인덕션 목업 ↔ `Python Local Communicate` : UART, **양방향**
  - ESP32 → `Python Local Communicate` : WiFi, 단방향
  - UART, WiFi 두 인터페이스가 하나의 프로세스로 수렴
- **Raspberry Pi 내부**
  - `Python Local Communicate` : UART(인덕션 목업) / WiFi(ESP32) / BLE GATT(Flutter) 전담
  - `Python Cloud Integration` : Firebase 연동 전담
  - 두 프로세스는 **IPC Queue**로 양방향 통신
  - 역할 분리 이유: 근거리 통신 장애가 클라우드 연동에 영향 주지 않도록 격리
- **Raspberry Pi → Firebase**
  - `Cloud Integration` → Firestore : Write (센서로그·기기상태 기록)
  - `Cloud Integration` → FCM : Sending Trigger (위험 감지 시 알림 발송)
  - Firestore → `Cloud Integration` : Listen (원격 제어 명령 실시간 구독)
- **Firebase → Flutter**
  - FCM → Flutter : Noti (푸시 알림)
  - Firestore ↔ Flutter : Read(상태 조회) / Write Command(원격 제어 명령) — **양방향**
- **Raspberry Pi ↔ Flutter (로컬 경로)**
  - `Local Communicate` ↔ Flutter : BLE GATT, **양방향**
  - Firebase를 거치지 않는 별도 경로 — 집 안(근거리)에서 인터넷 없이 즉시 제어 목적
- **경로 요약**
  - 원격 경로: 센서/인덕션 → Local Communicate → IPC Queue → Cloud Integration → Firestore/FCM → Flutter
  - 로컬 경로: Flutter ↔ BLE GATT ↔ Local Communicate ↔ UART ↔ 인덕션 목업

## 하드웨어 구성

| 구성요소      | 모델                         | 역할                                                    |
| ------------- | ---------------------------- | ------------------------------------------------------- |
| 화염센서      | IR Flame Sensor (KY-026류)   | 유지화재 등 발화 감지                                   |
| 온도센서      | MLX90614                     | 냄비/조리물 비접촉 표면온도 측정                        |
| 연기센서      | GSAT11 (오감테크놀러지)      | 탄내/연기 감지                                          |
| 센서 엣지노드 | ESP32 (WROOM-32 / LOLIN D32) | 센서 아날로그/I2C 신호 수집, WiFi 통신                  |
| 인덕션 목업   | Arduino + 디스플레이 + 버튼  | 실제 인덕션 대신 온도 상승을 시뮬레이션하는 데모용 목업 |
| 중앙 서버     | Raspberry Pi                 | 로컬 통신 처리 + 클라우드 연동                          |

> 실제 인덕션을 SSR로 직접 차단하는 방식은 감전/화재 위험 및 분해 리스크로 인해 채택하지
> 않고, 아두이노 기반 시뮬레이션 목업으로 대체함.

## 소프트웨어 구성

| 구성요소                   | 역할                                                                                                        |
| -------------------------- | ----------------------------------------------------------------------------------------------------------- |
| Python – Local Communicate | UART(인덕션 목업), WiFi(ESP32 센서), BLE GATT(Flutter) 인터페이스 통합 처리                                 |
| Python – Cloud Integration | Firestore 기록/구독, FCM 알림 트리거 담당. Local Communicate와 IPC Queue로 통신 (프로세스 분리로 장애 격리) |
| Firestore                  | 센서 로그, 기기 상태, 원격 제어 명령 저장소                                                                 |
| FCM                        | 위험 감지 시 푸시 알림 발송                                                                                 |
| Flutter 앱                 | 실시간 상태 확인, 로컬(BLE)/원격(Firestore) 제어, 알림 수신                                                 |

## 통신 프로토콜

| 구간                   | 프로토콜            | 비고                                                                       |
| ---------------------- | ------------------- | -------------------------------------------------------------------------- |
| 센서 → ESP32           | 아날로그(ADC) / I2C | 화염·연기: ADC1 채널 사용(WiFi 사용 시 ADC2 오작동 이슈로 회피), 온도: I2C |
| ESP32 → Pi             | WiFi                | 홈 네트워크 내 로컬 통신 (원격 접속 경로 아님)                             |
| 인덕션 목업 ↔ Pi       | UART (양방향)       | 상태 전송 + 원격 차단 명령 반영을 위해 양방향 필수                         |
| Pi (Local) ↔ Flutter   | BLE GATT            | 근거리 직접 제어, 인터넷 불필요                                            |
| Pi (Cloud) ↔ Firestore | Write / Listen      | 센서로그 기록 + 원격 명령 실시간 구독(onSnapshot)                          |
| Firestore ↔ Flutter    | Read / Write        | 원격 상태 조회 + 원격 제어 명령 전송                                       |
| FCM → Flutter          | Push                | 위험 감지 알림                                                             |

## 데이터 흐름 시나리오

- **정상 모니터링**
  - 센서 → ESP32 → (WiFi) → Local Communicate → (IPC Queue) → Cloud Integration → Firestore 기록 → Flutter가 Read로 상태 확인
- **위험 감지 (자동 차단)**
  - 센서 임계치 초과 → ESP32/Local Communicate 판단 → 인덕션 목업에 즉시 차단 반영(UART)
  - Cloud Integration이 Firestore 기록 + FCM 트리거 → Flutter 푸시 알림 수신
- **원격 제어**
  - Flutter에서 명령 작성 → Firestore Write → Cloud Integration이 Listen으로 감지 → IPC Queue로 Local Communicate 전달 → UART로 인덕션 목업에 명령 반영
- **로컬 제어**
  - Flutter ↔ BLE GATT ↔ Local Communicate ↔ UART ↔ 인덕션 목업 (Firebase 경유하지 않는 최단 경로)

# 아키텍처

!최종아키텍처.png

### README

# 모바일 기반 조리기구 제어 및 관리 — 시스템 아키텍처

## 개요

인덕션(가스레인지 대체 조리기구)의 상태를 실시간으로 모니터링하고, 화재·가스 위험을 감지해 사용자에게 알리며, 조리 이력과 알림 이력을 조회할 수 있는 시스템이다. 하드웨어(인덕션, 화재감지기)와 모바일 앱(Flutter) 사이를 라즈베리파이 허브와 Firebase(Firestore, FCM)가 연결한다.

---

## 전체 구조도

```
[Device]                              [HUB]
Induction ─UART(양방향)─ ESP32 ─WiFi(MQTT)─ Python Local Communicate ─IPC Queue─ Python Cloud Integration
                                                    ▲                                      │
                                              GPIO(직결)                                    │ Listen/Write, Sending Trigger
                                                    │                                      ▼
                                            화염/CO 센서 (Raspberry Pi)              ┌───────────────┐
                                                                                    │   Firebase     │
                                                                                    │ Firestore/FCM  │
                                                                                    └───────┬───────┘
                                                                                       Read/Write, Noti
                                                                                            ▼
                                                                                        Flutter 앱
```

---

## 구성 요소와 선택 이유

### 1. Device (인덕션 유닛) — 아두이노 + ESP32

- **아두이노**: 실제 상용 인덕션 대신 학습·프로토타입 목적으로 간단히 구현한 모의 인덕션. 냄비 온도 센서를 직접 읽고, 릴레이/LED로 "가열 중" 상태를 표현한다.
- **ESP32**: 아두이노와 UART로 연결되어 센서값을 전달받고, 동시에 WiFi로 라즈베리파이와 통신한다. 아두이노 자체에는 WiFi가 없기 때문에 ESP32가 무선 통신 역할을 전담한다.
- **UART를 양방향으로 쓰는 이유**: 물리적으로 새 선을 하나 더 놓을 필요 없이, 기존 TX/RX 라인으로 "센서값 전송(아두이노→ESP32)"과 "제어 명령 수신(ESP32→아두이노)"을 동시에 처리할 수 있기 때문이다.

### 2. Device ↔ HUB 통신 — WiFi 위의 MQTT

- ESP32와 라즈베리파이 사이 통신에는 **MQTT**를 사용한다.
- 처음에는 FastAPI(HTTP) 방식도 고려했으나, HTTP는 "요청-응답" 구조라 라즈베리파이가 ESP32에게 먼저 제어 명령을 보낼 방법이 마땅치 않다(ESP32가 계속 폴링하거나, ESP32도 서버를 띄워야 함). MQTT는 발행/구독 구조라 양방향 통신이 대칭적으로 쉽다.
  - `induction/sensor` 토픽: ESP32 발행 → 라즈베리파이 구독 (센서값 보고)
  - `induction/control` 토픽: 라즈베리파이 발행 → ESP32 구독 (전원·온도 제어 명령)
- 추가로 MQTT의 Last Will 기능을 이용하면 연결이 끊겼을 때 자동으로 감지할 수 있어, "센서 연결 끊김 알림" 요구사항 구현에도 유리하다.

### 3. HUB (라즈베리파이) — 화재감지기를 겸함

- 라즈베리파이는 물리적으로 **화재감지기 유닛 안**에 위치하며, 두 가지 역할을 동시에 수행한다.
  1. **로컬 역할**: 자신에게 GPIO로 직결된 화염 센서·CO 센서 값을 직접 읽는다.
  2. **허브 역할**: ESP32로부터 MQTT로 받은 인덕션 데이터를 취합하고, Firestore에 기록하며 위험 감지 시 FCM 발송을 트리거한다.
- 별도의 중앙 서버(3번째 박스)를 두지 않고 화재감지기 안에 라즈베리파이를 통합한 이유는, 이미 계획했던 라즈베리파이를 그대로 재사용해 기기 수와 비용, 무선 홉 수를 줄이기 위함이다.
- 화염/CO 센서를 GPIO에 **직결**하는 이유는 별도의 마이크로컨트롤러(ESP32 등)를 하나 더 두지 않아도 될 만큼 단순한 센서 읽기 작업이기 때문이다. 다만 GPIO는 3.3V까지만 견디므로, 5V 출력 센서 모듈을 쓸 경우 레벨시프터/전압분배 저항이 필요하다.
- **Python Local Communicate**: MQTT 클라이언트 역할. 라즈베리파이에 설치된 Mosquitto 브로커를 통해 ESP32와 메시지를 주고받는다.
- **Python Cloud Integration**: 로컬에서 취합된 데이터를 Firestore에 쓰고, 위험 상황이면 FCM 발송을 트리거하는 프로세스. 두 Python 프로세스는 `IPC Queue`로 데이터를 주고받아 역할을 분리했다 (로컬 통신 로직과 클라우드 연동 로직을 독립적으로 유지보수하기 위함).

### 4. Firebase — Firestore + FCM

- **Firestore**: 센서 이력(`sensor_readings`), 조리 세션 이력(`cooking_sessions`), 기기 현재 상태(`inductions`), 알림 이력(`notifications`) 4개 컬렉션을 저장하는 NoSQL 데이터베이스. Flutter의 실시간 구독(`snapshots()`) 기능으로 앱이 열려 있는 동안 데이터 변경을 즉시 받아볼 수 있다.
- **FCM(Firebase Cloud Messaging)**: 앱이 백그라운드거나 완전히 종료된 상태에서도 위험 알림(불꽃/CO 감지, 과열 경고 등)을 전달하기 위해 사용한다. 일반적인 앱 내 로직이나 로컬 알림은 앱이 실행 중이지 않으면 동작하지 않지만, FCM은 OS 차원의 푸시 서비스라 이 제약에서 자유롭다.
- Firestore와 FCM을 함께 쓰는 이유는 역할이 다르기 때문이다. Firestore는 "이력을 저장하고 실시간으로 화면에 반영"하는 용도, FCM은 "앱 상태와 무관하게 즉시 알려야 하는 위험 상황"을 위한 용도로 서로 보완적이다.

### 5. Flutter 앱

- Firestore를 구독해 실시간 온도 그래프, 기기 상태, 이력 목록, 알림 목록을 화면에 표시한다.
- FCM을 통해 수신한 알림은 동시에 Firestore `notifications`에도 기록되어, 푸시 알림과 알림 이력이 항상 일치하도록 한다.
- 밖에 있을 때도(인덕션·라즈베리파이와 직접 연결되지 않은 상태) Firestore/FCM은 인터넷을 통해 동작하므로 원격 모니터링과 알림이 가능하다.

---

## 데이터 흐름 시나리오

### 시나리오 1 — 평상시 센서 모니터링

```
냄비 온도센서 → 아두이노 → (UART) → ESP32 → (MQTT) → 라즈베리파이(Python Local Communicate)
                                                              → (IPC Queue) → Python Cloud Integration
                                                              → Firestore(sensor_readings, inductions) 기록
                                                              → Flutter가 실시간 구독으로 화면에 표시
```

### 시나리오 2 — 사용자가 전원/온도 제어

```
Flutter 앱 → Firestore/서버 트리거 → Python Cloud Integration → (IPC Queue)
    → Python Local Communicate → (MQTT, induction/control 토픽) → ESP32 → (UART) → 아두이노(인덕션) 동작
```

### 시나리오 3 — 화재/CO 감지

```
화염·CO 센서 → 라즈베리파이 GPIO(직결) → Python Local Communicate
    → (IPC Queue) → Python Cloud Integration
    → Firestore(notifications) 기록 + FCM 발송 트리거
    → FCM이 Flutter 앱에 즉시 푸시 알림 (앱이 꺼져 있어도 도달)
```

---

## 주요 설계 결정 요약

| 결정                                                     | 이유                                                                                                               |
| -------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------ |
| 화재감지기에 별도 ESP32 대신 라즈베리파이 직결           | 이미 계획된 라즈베리파이 재사용, 기기 수·비용·무선 홉 절감                                                         |
| ESP32↔라즈베리파이 통신을 MQTT로 (FastAPI 아님)          | 발행/구독 구조가 양방향 통신에 더 자연스럽고, 연결 끊김 감지(LWT) 기능 활용 가능                                   |
| Flutter↔라즈베리파이 BLE 직결 링크 제거                  | Firestore 실시간 구독이 집 안/밖 모두 커버하므로 별도 로컬 프로토콜 불필요, 구조 단순화                            |
| 이력 데이터는 Firestore, 즉시 알림은 FCM으로 이원화      | 이력 저장(비동기, 지속성)과 긴급 알림(즉시성, 앱 상태 무관)의 요구사항이 서로 다르기 때문                          |
| 센서 이력을 온도·불꽃·CO 통합 문서 하나로 저장           | Firestore는 문서 단위 쓰기가 비용 단위이므로, 같은 시점에 함께 생성·조회되는 데이터는 하나로 묶는 것이 원칙에 맞음 |
| 사용자 정보 관리 DB 제외, 인증은 QR+커스텀 토큰으로 대체 | 로그인 화면 없이도 기기 소유권을 증명하고 Firestore 접근을 제한할 수 있는 최소한의 보안 확보                       |

---

## 향후 확장 고려 사항

- 카메라 기능 추가 시: 실시간 스트리밍은 라즈베리파이→앱 로컬 스트리밍, 이벤트 스냅샷은 Firebase Cloud Storage에 저장 후 URL만 Firestore에 기록
- 오래된 `sensor_readings` 자동 정리를 위한 Firestore TTL 정책 적용
- 최초 페어링(WiFi 프로비저닝 + QR 스캔) 플로우 구현
