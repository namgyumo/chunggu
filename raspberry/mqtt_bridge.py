#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
ESP32(가상 인덕션)와의 MQTT 통신.

블루투스는 ESP32가 자기 상태를 알려주는 방법이 없어서(토글 명령만 지원),
라즈베리파이가 추정하는 상태가 실제 하드웨어와 어긋나 반대로 동작하는 문제가
있었다. MQTT는 ESP32가 상태 바뀔 때마다 retained 메시지로 "진짜" 상태를
스스로 알려주므로, 라즈베리파이는 더 이상 추정할 필요가 없다.

이 라즈베리파이 자신이 MQTT 브로커(Mosquitto)를 겸한다 (localhost:1883).

토픽 (deviceId 는 ESP32 스케치와 반드시 일치해야 함):
  발행: induction/{deviceId}/cmd          예) {"powerOn":true,"heatLevel":3}
  구독: induction/{deviceId}/state         예) {"powerOn":true,"heatLevel":3}
  구독: induction/{deviceId}/availability   "online" 또는 "offline" (LWT)
"""

import json
import threading
import paho.mqtt.client as mqtt

MQTT_BROKER_HOST = "localhost"  # 이 라즈베리파이 자신이 브로커
MQTT_BROKER_PORT = 1883

_state_lock = threading.Lock()
_esp_power = None
_esp_heat = None
_esp_online = False

# ESP32가 새 상태를 보고할 때마다 호출할 콜백. (power, heat) 를 인자로 받는다.
# combine.py 가 이걸로 Firestore 동기화를 건다 - mqtt_bridge 는 Firestore를
# 몰라도 되게 하기 위한 콜백 방식.
_on_state_change = None


def _topic(name, device_id):
    return f"induction/{device_id}/{name}"


def get_state():
    """(powerOn, heatLevel, online) 스냅샷을 스레드 안전하게 반환."""
    with _state_lock:
        return _esp_power, _esp_heat, _esp_online


def publish_cmd(device_id, power_on, heat_level):
    payload = json.dumps({"powerOn": power_on, "heatLevel": heat_level})
    _client.publish(_topic("cmd", device_id), payload)
    print(f"\n[MQTT] 명령 발행: {payload}\n> ", end="", flush=True)


def _make_on_connect(device_id):
    def on_connect(client, userdata, flags, rc):
        if rc == 0:
            print("\n[MQTT] 브로커 연결됨\n> ", end="", flush=True)
            client.subscribe(_topic("state", device_id))
            client.subscribe(_topic("availability", device_id))
        else:
            print(f"\n[MQTT] 브로커 연결 실패 (rc={rc})\n> ", end="", flush=True)

    return on_connect


def _make_on_message(device_id):
    state_topic = _topic("state", device_id)
    availability_topic = _topic("availability", device_id)

    def on_message(client, userdata, msg):
        global _esp_power, _esp_heat, _esp_online

        if msg.topic == availability_topic:
            with _state_lock:
                _esp_online = msg.payload.decode() == "online"
            print(f"\n[MQTT] ESP32 availability: {msg.payload.decode()}\n> ", end="", flush=True)
            return

        if msg.topic == state_topic:
            try:
                data = json.loads(msg.payload.decode())
            except (json.JSONDecodeError, UnicodeDecodeError) as e:
                print(f"\n[MQTT] state 파싱 실패: {e}\n> ", end="", flush=True)
                return

            with _state_lock:
                _esp_power = bool(data.get("powerOn", _esp_power))
                _esp_heat = int(data.get("heatLevel", _esp_heat or 0))
                esp_power, esp_heat = _esp_power, _esp_heat

            print(
                f"\n[MQTT] ESP32 상태 수신: powerOn={esp_power} heatLevel={esp_heat}\n> ",
                end="", flush=True,
            )

            if _on_state_change is not None:
                _on_state_change(esp_power, esp_heat)

    return on_message


try:
    # paho-mqtt 2.x: 콜백 시그니처가 바뀌어서 VERSION1을 명시해야 기존
    # (client, userdata, flags, rc) / (client, userdata, msg) 형태로 동작한다.
    _client = mqtt.Client(
        callback_api_version=mqtt.CallbackAPIVersion.VERSION1,
        client_id="combine-py",
    )
except AttributeError:
    # paho-mqtt 1.x: callback_api_version 인자 자체가 없다.
    _client = mqtt.Client(client_id="combine-py")


def start(device_id, on_state_change=None):
    """MQTT 연결을 시작한다. on_state_change(power, heat) 는 ESP32가 새
    상태를 보고할 때마다 호출된다 (Firestore 동기화 등에 사용)."""
    global _on_state_change
    _on_state_change = on_state_change
    _client.on_connect = _make_on_connect(device_id)
    _client.on_message = _make_on_message(device_id)
    _client.connect(MQTT_BROKER_HOST, MQTT_BROKER_PORT, keepalive=30)
    _client.loop_start()  # 백그라운드 스레드에서 송수신 처리


def stop():
    _client.loop_stop()
    _client.disconnect()
