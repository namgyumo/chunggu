/*
  가상 인덕션 (ESP32) - WiFi + MQTT 버전

  기존 블루투스(rfcomm, 토글 'p'/숫자 '0'~'9') 방식을 MQTT로 교체.
  ESP32가 자기 상태(전원/화력)를 항상 retained 메시지로 알려주기 때문에,
  라즈베리파이나 앱이 언제 접속해도 항상 "진짜" 상태를 알 수 있다
  (기존 방식의 "토글 추정이 실제와 반대로 어긋나는" 문제가 구조적으로 해결됨).

  배선:
    [7세그먼트 5161AS, 공통 캐소드]
      a → IO23   b → IO22   c → IO19   d → IO18
      e → IO17   f → IO16   g → IO15
      (세그먼트 핀 HIGH = 켜짐)
    [버튼] (INPUT_PULLUP, 눌리면 LOW)
      화력 내리기 → IO25
      화력 올리기 → IO26
      전원        → IO27

  MQTT 토픽 (deviceId = "induction-01"):
    구독: induction/induction-01/cmd    예) {"powerOn":true,"heatLevel":3}
    발행: induction/induction-01/state  (retained) 예) {"powerOn":true,"heatLevel":3}

  브로커 위치: mDNS와 UDP 브로드캐스트 둘 다 시도해봤지만, 일부 공유기가
  기기간 브로드캐스트/멀티캐스트를 막고 있어서 신뢰할 수 없었다. 대신
  와이파이 설정 포털(Induction-Setup) 화면에 "라즈베리파이 IP" 입력칸을
  하나 추가해서, 사람이 직접 입력한 값을 저장해 쓴다 (최초 설치 시 기사가,
  이후 재설정이 필요할 때는 사용자가 직접 입력 - 앱에서 라즈베리파이의
  현재 IP를 보여주는 화면과 짝을 이룬다). 어떤 공유기 환경에서도 100%
  동작하는 유일한 방법이라 이 방식을 택함.

  필요 라이브러리 (Arduino IDE 라이브러리 매니저에서 설치):
    - WiFiManager (tzapu)
    - PubSubClient (knolleary)
    - ArduinoJson (bblanchon)
    - Preferences 는 ESP32 코어 내장이라 별도 설치 불필요
*/

#include <WiFi.h>
#include <WiFiManager.h>
#include <PubSubClient.h>
#include <ArduinoJson.h>
#include <Preferences.h>

// ===== 사용자 설정 =====
const char* DEVICE_ID = "induction-01";
const uint16_t MQTT_BROKER_PORT = 1883;
char brokerIpBuf[16] = "";  // 저장된 라즈베리파이 IP 문자열 ("255.255.255.255" + null)
IPAddress mqttBrokerIP;

// ===== 세그먼트 핀 (a,b,c,d,e,f,g) =====
const int SEG_PINS[7] = {4, 5, 18, 19 ,21, 22, 23};

// 0~9 숫자별 세그먼트 on/off 패턴 (a,b,c,d,e,f,g 순서, 1=켜짐)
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

// 버튼 디바운스 (ms)
const unsigned long DEBOUNCE_MS = 200;
unsigned long lastHeatDownPress = 0;
unsigned long lastHeatUpPress = 0;
unsigned long lastPowerPress = 0;

// ===== 상태 =====
bool powerOn = false;
int heatLevel = 0;

Preferences prefs;
WiFiClient wifiClient;
PubSubClient mqttClient(wifiClient);

char cmdTopic[64];
char stateTopic[64];
char availTopic[64];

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

void publishState() {
    StaticJsonDocument<128> doc;
    doc["powerOn"] = powerOn;
    doc["heatLevel"] = heatLevel;
    char payload[128];
    size_t n = serializeJson(doc, payload);
    mqttClient.publish(stateTopic, (uint8_t*)payload, n, true);  // retained
    Serial.printf("[상태 발행] powerOn=%d heatLevel=%d\n", powerOn, heatLevel);
}

void applyState(bool newPowerOn, int newHeatLevel) {
    newHeatLevel = constrain(newHeatLevel, 0, 9);
    if (newPowerOn == powerOn && newHeatLevel == heatLevel) return;
    powerOn = newPowerOn;
    heatLevel = newHeatLevel;
    updateDisplay();
    saveState();
    publishState();
}

void onMqttMessage(char* topic, byte* payload, unsigned int length) {
    StaticJsonDocument<128> doc;
    DeserializationError err = deserializeJson(doc, payload, length);
    if (err) {
        Serial.printf("[MQTT] JSON 파싱 실패: %s\n", err.c_str());
        return;
    }

    bool nextPower = doc["powerOn"].isNull() ? powerOn : doc["powerOn"].as<bool>();
    int nextHeat = doc["heatLevel"].isNull() ? heatLevel : doc["heatLevel"].as<int>();
    Serial.printf("[MQTT] 명령 수신: powerOn=%d heatLevel=%d\n", nextPower, nextHeat);
    applyState(nextPower, nextHeat);
}

void connectWifi() {
    // 저장돼있던 라즈베리파이 IP를 먼저 불러온다 (이미 설정된 적 있으면
    // 포털이 안 떠도 이 값을 그대로 쓴다).
    prefs.getString("brokerIp", brokerIpBuf, sizeof(brokerIpBuf));

    WiFiManager wm;
    // 와이파이 정보 입력 화면에 "라즈베리파이 IP" 칸을 하나 추가한다.
    // 기본값은 위에서 불러온 저장값 - 재설정 때 이전 값이 미리 채워져 보인다.
    WiFiManagerParameter brokerIpParam(
        "brokerIp", "라즈베리파이 IP 주소 (예: 192.168.0.10)", brokerIpBuf, sizeof(brokerIpBuf)
    );
    wm.addParameter(&brokerIpParam);

    // 저장된 와이파이 정보가 없거나 접속 실패하면 "Induction-Setup" 핫스팟을 띄워
    // 휴대폰으로 설정할 수 있게 한다. 성공하면 이후 재부팅 시 자동 재접속.
    bool ok = wm.autoConnect("Induction-Setup");
    if (!ok) {
        Serial.println("와이파이 연결 실패, 재부팅합니다.");
        delay(3000);
        ESP.restart();
    }

    // 포털이 실제로 떠서 사용자가 입력했다면 그 값을 저장한다. 포털이 안
    // 떴으면(이미 저장된 와이파이로 자동 접속됨) 여기 값은 위에서 불러온
    // 기존 저장값 그대로라 다시 저장해도 변화 없다.
    const char* enteredIp = brokerIpParam.getValue();
    if (strlen(enteredIp) > 0) {
        strncpy(brokerIpBuf, enteredIp, sizeof(brokerIpBuf) - 1);
        prefs.putString("brokerIp", brokerIpBuf);
    }

    // ESP32 기본 와이파이 절전모드(modem sleep) 때문에 MQTT 연결이
    // 간헐적으로 끊기는 경우가 흔하다 (rc=-4 타임아웃 등) - 꺼둔다.
    WiFi.setSleep(false);

    Serial.print("와이파이 연결됨. IP: ");
    Serial.println(WiFi.localIP());
    Serial.print("설정된 라즈베리파이 IP: ");
    Serial.println(brokerIpBuf);
}

void connectMqtt() {
    if (strlen(brokerIpBuf) == 0 || !mqttBrokerIP.fromString(brokerIpBuf)) {
        Serial.println("라즈베리파이 IP가 설정되지 않았거나 형식이 잘못됐습니다. "
                        "리셋 후 Induction-Setup 화면에서 다시 입력해주세요.");
        delay(5000);
        return;  // loop() 에서 계속 재시도하며 이 메시지를 반복 출력한다
    }

    mqttClient.setServer(mqttBrokerIP, MQTT_BROKER_PORT);
    mqttClient.setCallback(onMqttMessage);

    while (!mqttClient.connected()) {
        Serial.print("MQTT 브로커 연결 시도... ");
        // LWT: 비정상 종료 시 자동으로 offline 발행
        bool ok = mqttClient.connect(
            DEVICE_ID,
            availTopic, 0, true, "offline"
        );
        if (ok) {
            Serial.println("연결됨!");
            mqttClient.publish(availTopic, "online", true);
            mqttClient.subscribe(cmdTopic);
            publishState();  // 부팅 시 현재(저장된) 상태를 즉시 알림
        } else {
            Serial.printf("실패(rc=%d), 2초 후 재시도\n", mqttClient.state());
            delay(2000);
        }
    }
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
        // 앱 쪽과 동일한 관례: 켜지면 화력 0일 때 1로, 꺼지면 0으로.
        int nextHeat = nextPower ? (heatLevel == 0 ? 1 : heatLevel) : 0;
        applyState(nextPower, nextHeat);
    }
}

void setup() {
    Serial.begin(115200);

    for (int i = 0; i < 7; i++) {
        pinMode(SEG_PINS[i], OUTPUT);
    }
    pinMode(BTN_HEAT_DOWN, INPUT_PULLUP);
    pinMode(BTN_HEAT_UP, INPUT_PULLUP);
    pinMode(BTN_POWER, INPUT_PULLUP);

    snprintf(cmdTopic, sizeof(cmdTopic), "induction/%s/cmd", DEVICE_ID);
    snprintf(stateTopic, sizeof(stateTopic), "induction/%s/state", DEVICE_ID);
    snprintf(availTopic, sizeof(availTopic), "induction/%s/availability", DEVICE_ID);

    prefs.begin("induction", false);
    powerOn = prefs.getBool("powerOn", false);
    heatLevel = prefs.getInt("heatLevel", 0);
    updateDisplay();

    connectWifi();
    connectMqtt();
}

void loop() {
    if (!mqttClient.connected()) {
        connectMqtt();
    }
    mqttClient.loop();
    handleButtons();
}
