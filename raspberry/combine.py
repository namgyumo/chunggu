#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
라즈베리파이 최종 통합 진입점 - sensors / mqtt_bridge / firestore_sync 를
조립해서 스레드를 띄우고, 수동 테스트용 CLI를 제공한다.

실제 로직은 각 모듈에 있다:
  sensors.py        MCP3008로 화염/연기/온도 아날로그 읽기
  mqtt_bridge.py     ESP32와의 MQTT 통신 (브로커는 이 라즈베리파이 자신)
  firestore_sync.py  Firestore 기록/구독, 안전 워치독(하트비트/타이머/온도)

사전 준비:
  sudo apt install libgpiod2 mosquitto mosquitto-clients -y
  pip3 install spidev firebase-admin paho-mqtt --break-system-packages
  raspi-config에서 SPI 활성화 후 재부팅
  serviceAccountKey.json 을 이 파일과 같은 폴더에 둘 것

실행:
  sudo python3 combine.py
"""

import threading
import time

import sensors
import mqtt_bridge
import firestore_sync

DEVICE_ID = "induction-01"

running = True
_last_temp_c = None  # sensor_reader_thread 가 갱신, temperature_watchdog_thread 가 읽음


def is_running():
    return running


def on_esp_state_change(power, heat):
    """ESP32가 새 상태를 보고할 때마다 mqtt_bridge가 호출 -> Firestore 반영."""
    firestore_sync.sync_esp_state(power, heat)


def on_remote_command(target_power, target_heat):
    """Firestore에서 온 원격 명령 -> ESP32로 전달."""
    mqtt_bridge.publish_cmd(DEVICE_ID, target_power, target_heat)


def get_esp_power():
    power, _heat, _online = mqtt_bridge.get_state()
    return bool(power)


def get_esp_state_pair():
    power, heat, _online = mqtt_bridge.get_state()
    return power, heat


def shutdown_induction():
    mqtt_bridge.publish_cmd(DEVICE_ID, False, 0)


def finish_cooking():
    """인덕션 전원은 유지하고 가열만 멈춘다."""
    power, _heat, _online = mqtt_bridge.get_state()
    if power:
        mqtt_bridge.publish_cmd(DEVICE_ID, True, 0)


def get_last_temp():
    return _last_temp_c


def sensor_reader_thread():
    global _last_temp_c
    while running:
        try:
            flame_detected, flame_percent, flame_voltage = sensors.read_flame()
            flame_str = f"{'감지됨' if flame_detected else '정상'} (세기 {flame_percent:.1f}%, {flame_voltage:.3f}V)"
        except Exception as e:
            flame_detected = False
            flame_str = f"읽기 실패: {e}"

        try:
            smoke_detected, smoke_ppm, smoke_voltage = sensors.read_smoke()
            if smoke_ppm is not None:
                smoke_str = f"{'감지됨' if smoke_detected else '정상'} (약 {smoke_ppm:.0f}ppm, {smoke_voltage:.3f}V)"
            else:
                smoke_str = f"{'감지됨' if smoke_detected else '정상'} (캘리브레이션 전, {smoke_voltage:.3f}V)"
        except Exception as e:
            smoke_detected = False
            smoke_ppm = None
            smoke_str = f"읽기 실패: {e}"

        temp_c = None
        try:
            temp_c, raw, voltage = sensors.read_temperature()
            _last_temp_c = temp_c
            temp_str = f"{temp_c:.2f}°C (ADC={raw}, {voltage:.3f}V)"
        except Exception as e:
            temp_str = f"읽기 실패: {e}"

        print(
            f"\n[화염] {flame_str}   [연기] {smoke_str}   [온도] {temp_str}\n> ",
            end="", flush=True,
        )

        esp_power, _esp_heat, esp_online = mqtt_bridge.get_state()

        # 전원이 꺼져있으면 기록할 필요가 없다 - 쓰기 횟수만 아낀다.
        if esp_power:
            firestore_sync.write_sensor_snapshot(
                flame_detected, smoke_detected, smoke_ppm, temp_c, esp_power, esp_online
            )

        time.sleep(3.0)


def main():
    global running

    print("라즈베리파이 통합 실행: MQTT(ESP32) + 화염/연기/온도(MCP3008 아날로그) + Firebase", flush=True)

    firestore_sync.init(DEVICE_ID)
    mqtt_bridge.start(DEVICE_ID, on_state_change=on_esp_state_change)
    sensors.calibrate_mq7(seconds=10)  # 시작 시 깨끗한 공기 기준으로 MQ-7 캘리브레이션

    print("명령어: 숫자(0~9) -> ESP32로 화력 전송 / p -> 전원 토글 / q -> 종료", flush=True)

    firestore_sync.start_cloud_listener(get_esp_state_pair, on_remote_command)
    firestore_sync.start_danger_push_listener()
    threading.Thread(target=sensor_reader_thread, daemon=True).start()
    threading.Thread(
        target=firestore_sync.heartbeat_watchdog_thread,
        args=(get_esp_power, shutdown_induction, is_running),
        daemon=True,
    ).start()
    threading.Thread(
        target=firestore_sync.timer_watchdog_thread,
        args=(get_esp_power, finish_cooking, is_running),
        daemon=True,
    ).start()
    threading.Thread(
        target=firestore_sync.temperature_watchdog_thread,
        args=(get_last_temp, get_esp_power, shutdown_induction, is_running),
        daemon=True,
    ).start()

    try:
        while True:
            try:
                cmd = input("> ").strip().lower()
            except EOFError:
                # 터미널 없이(백그라운드/SSH 파이프) 실행되는 경우: 수동 입력 없이
                # 센서 스레드 + Firestore 구독 + MQTT 만으로 계속 동작한다.
                time.sleep(1)
                continue
            if cmd == "q":
                running = False
                break
            elif cmd == "p":
                current_power, current_heat, _online = mqtt_bridge.get_state()
                current_power = bool(current_power)
                current_heat = current_heat or 0
                next_power = not current_power
                next_heat = current_heat if next_power else 0
                if next_power and next_heat == 0:
                    next_heat = 1
                mqtt_bridge.publish_cmd(DEVICE_ID, next_power, next_heat)
                firestore_sync.write_manual_command({"powerOn": next_power, "heatLevel": next_heat})
            elif cmd.isdigit() and 0 <= int(cmd) <= 9:
                level = int(cmd)
                current_power, _heat, _online = mqtt_bridge.get_state()
                mqtt_bridge.publish_cmd(DEVICE_ID, bool(current_power), level)
                firestore_sync.write_manual_command({"heatLevel": level})
            else:
                print("0~9 사이 숫자, p(전원 토글), 또는 q 를 입력하세요.")
    except KeyboardInterrupt:
        running = False

    mqtt_bridge.stop()
    sensors.close()
    print("종료합니다.")


if __name__ == "__main__":
    main()
