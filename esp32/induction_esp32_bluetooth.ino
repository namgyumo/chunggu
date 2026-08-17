/*
  가상 인덕션 (ESP32) - 블루투스(SPP) 버전

  MQTT/와이파이 버전(induction_esp32.ino)은 네트워크 환경에 따라 지연/끊김이
  너무 심해서(최대 3초 지연, 25~50% 패킷 손실 확인됨) 블루투스로 되돌린 버전.
  기존 라즈베리파이 combine.py 의 블루투스 프로토콜과 100% 호환되면서,
  추가로 "상태 보고" 줄을 보내서 라즈베리파이가 실제 상태를 항상 알 수 있게 한다
  (기존 방식은 토글 명령만 보내고 결과를 몰라서 상태가 반대로 꼬이는 문제가 있었음).

  배선: (induction_esp32.ino 와 동일)
    [7세그먼트 5161AS, 공통 캐소드]
      a → IO23   b → IO22   c → IO19   d → IO18
      e → IO17   f → IO16   g → IO15
    [버튼] (INPUT_PULLUP, 눌리면 LOW)
      화력 내리기 → IO25
      화력 올리기 → IO26
      전원        → IO27

  블루투스 프로토콜 (라즈베리파이 <-> ESP32):
    라즈베리파이 → ESP32 (기존 combine.py 그대로 호환):
      '0'~'9'  : 화력을 그 값으로 설정
      'p'      : 전원 토글
    ESP32 → 라즈베리파이 (신규 - 상태 보고):
      "STATE:<0 or 1>,<0~9>\n"  예) "STATE:1,5\n" = 전원 켜짐, 화력 5단
      상태가 바뀔 때마다(버튼이든 원격 명령이든) + 블루투스 연결 직후 1회 전송.
      라즈베리파이는 이 줄을 파싱해서 _last_power/_last_heat 를 실제 값으로
      동기화하면 되고, 더 이상 상태를 "추정"할 필요가 없어진다.

  장치 이름: ESP32_7Segment (기존과 동일하게 유지 - MAC 주소는 하드웨어
  고유값이라 이름을 바꿔도 안 바뀌므로, 라즈베리파이 combine.py의
  ESP32_MAC 값은 그대로 써도 된다).
*/

#include "BluetoothSerial.h"
#include <Preferences.h>

#if !defined(CONFIG_BT_ENABLED) || !defined(CONFIG_BLUEDROID_ENABLED)
#error 이 보드/설정에서는 클래식 블루투스가 활성화되어 있지 않습니다. (도구 > Partition Scheme 등 확인)
#endif

BluetoothSerial SerialBT;
Preferences prefs;

// ===== 세그먼트 핀 (a,b,c,d,e,f,g) =====
const int SEG_PINS[7] = {23, 22, 19, 18, 17, 16, 15};

const bool DIGIT_PATTERNS[10][7] = {
    {1, 1, 1, 1, 1, 1, 0},  // 0
    {0, 1, 1, 0, 0, 0, 0},  // 1
    {1, 1, 0, 1, 1, 0, 1},  // 2
    {1, 1, 1, 1, 0, 0, 1},  // 3
    {0, 1, 1, 0, 0, 1, 1},  // 4
    {1, 0, 1, 1, 0, 1, 1},  // 5
    {1, 0, 1, 1, 1, 1, 1},  // 6
    {1, 1, 1, 0, 0, 0, 0},  // 7
    {1, 1, 1, 1, 1, 1, 1},  // 8
    {1, 1, 1, 1, 0, 1, 1},  // 9
};

// ===== 버튼 핀 =====
const int BTN_HEAT_DOWN = 25;
const int BTN_HEAT_UP = 26;
const int BTN_POWER = 27;

const unsigned long DEBOUNCE_MS = 200;
unsigned long lastHeatDownPress = 0;
unsigned long lastHeatUpPress = 0;
unsigned long lastPowerPress = 0;

// ===== 상태 =====
bool powerOn = false;
int heatLevel = 0;
bool wasBtConnected = false;

void setSegments(bool on, int digit) {
    if (!on) {
        for (int i = 0; i < 7; i++) digitalWrite(SEG_PINS[i], LOW);
        return;
    }
    digit = constrain(digit, 0, 9);
    for (int i = 0; i < 7; i++) {
        digitalWrite(SEG_PINS[i], DIGIT_PATTERNS[digit][i] ? HIGH : LOW);
    }
}

void updateDisplay() {
    setSegments(powerOn, heatLevel);
}

void saveState() {
    prefs.putBool("powerOn", powerOn);
    prefs.putInt("heatLevel", heatLevel);
}

void reportState() {
    // 라즈베리파이가 파싱할 상태 보고 줄. 항상 이 형식으로만 보낸다.
    SerialBT.printf("STATE:%d,%d\n", powerOn ? 1 : 0, heatLevel);
}

void applyState(bool newPowerOn, int newHeatLevel) {
    newHeatLevel = constrain(newHeatLevel, 0, 9);
    if (newPowerOn == powerOn && newHeatLevel == heatLevel) return;
    powerOn = newPowerOn;
    heatLevel = newHeatLevel;
    updateDisplay();
    saveState();
    reportState();
}

void handleButtons() {
    unsigned long now = millis();

    if (digitalRead(BTN_HEAT_DOWN) == LOW && now - lastHeatDownPress > DEBOUNCE_MS) {
        lastHeatDownPress = now;
        applyState(powerOn, heatLevel - 1);
    }
    if (digitalRead(BTN_HEAT_UP) == LOW && now - lastHeatUpPress > DEBOUNCE_MS) {
        lastHeatUpPress = now;
        applyState(powerOn, heatLevel + 1);
    }
    if (digitalRead(BTN_POWER) == LOW && now - lastPowerPress > DEBOUNCE_MS) {
        lastPowerPress = now;
        bool nextPower = !powerOn;
        int nextHeat = nextPower ? (heatLevel == 0 ? 1 : heatLevel) : 0;
        applyState(nextPower, nextHeat);
    }
}

void handleIncomingCommand(char c) {
    if (c == 'p') {
        bool nextPower = !powerOn;
        int nextHeat = nextPower ? (heatLevel == 0 ? 1 : heatLevel) : 0;
        Serial.println("[BT] 명령 수신: 전원 토글");
        applyState(nextPower, nextHeat);
    } else if (c >= '0' && c <= '9') {
        int level = c - '0';
        Serial.printf("[BT] 명령 수신: 화력 %d단\n", level);
        applyState(powerOn, level);
    }
    // 그 외 문자는 무시 (개행 등)
}

void setup() {
    Serial.begin(115200);

    for (int i = 0; i < 7; i++) {
        pinMode(SEG_PINS[i], OUTPUT);
    }
    pinMode(BTN_HEAT_DOWN, INPUT_PULLUP);
    pinMode(BTN_HEAT_UP, INPUT_PULLUP);
    pinMode(BTN_POWER, INPUT_PULLUP);

    prefs.begin("induction", false);
    powerOn = prefs.getBool("powerOn", false);
    heatLevel = prefs.getInt("heatLevel", 0);
    updateDisplay();

    SerialBT.begin("ESP32_7Segment");
    Serial.println("블루투스 시작됨. 장치이름 ESP32_7Segment");
}

void loop() {
    bool nowConnected = SerialBT.hasClient();
    if (nowConnected && !wasBtConnected) {
        Serial.println("[BT] 라즈베리파이 연결됨 - 현재 상태 보고");
        reportState();  // 연결 직후 진짜 상태를 즉시 알려줌 (재연결마다 동기화)
    }
    wasBtConnected = nowConnected;

    while (SerialBT.available()) {
        char c = (char)SerialBT.read();
        handleIncomingCommand(c);
    }

    handleButtons();
}
