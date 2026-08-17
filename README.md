# cookware-control
모바일 기반 조리 기구 제어

## 폴더 구조

```
raspberry/   라즈베리파이 - 센서 읽기, ESP32와의 MQTT 통신, Firestore 동기화
esp32/       ESP32 아두이노 스케치 (가상 인덕션 - 버튼/7세그먼트 제어)
firebase/    Firestore 설정 (인덱스, 호스팅 설정 등)
flutter/     모바일 앱 (Kitchen Guard)
```

### raspberry/
- `sensors.py` - MCP3008을 통한 화염/연기(MQ-7)/온도(NTC) 아날로그 읽기
- `mqtt_bridge.py` - ESP32와의 MQTT 통신 (이 라즈베리파이가 브로커도 겸함)
- `firestore_sync.py` - Firestore 기록/구독, 안전 워치독(앱 하트비트, 자동 종료 타이머)
- `combine.py` - 위 세 모듈을 조립하는 진입점 (`sudo python3 combine.py`)

### esp32/
- `induction_esp32_mqtt.ino` - 현재 사용 중인 버전 (와이파이 + MQTT)
- `induction_esp32_bluetooth.ino` - 블루투스(SPP) 버전 (와이파이 불안정한
  네트워크 환경 대비용 대안)

### flutter/
Firebase 클라이언트 설정 파일은 저장소가 공개라서 제외했습니다.
`flutter/FIREBASE_SETUP.md` 참고.
