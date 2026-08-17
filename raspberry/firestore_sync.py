#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Firestore 연동 - 센서값/상태 기록, 원격 명령 구독, 안전 워치독.

  - 센서값을 읽을 때마다 Firestore sensor_readings 컬렉션에 기록하고
    inductions/{deviceId} 문서를 갱신한다 (기기 → 클라우드, Flutter 앱이
    이 값을 실시간 구독해서 화면에 보여준다).
  - inductions/{deviceId} 문서를 실시간 구독(on_snapshot)해서, Flutter 앱이
    powerOn / heatLevel 을 바꾸면 그 변경을 감지해 콜백으로 알려준다
    (combine.py 가 이 콜백에서 mqtt_bridge.publish_cmd 를 호출해 ESP32에
    전달한다 - 목표 상태를 그대로 보냄, 토글 아님).
  - 앱이 강제종료되면 멈추는 appHeartbeat, 앱이 설정한 자동 종료 타이머
    (timerEndsAt) 을 감시해서, 앱이 꺼져있어도 안전하게 자동 종료한다.

이 모듈은 mqtt_bridge 를 직접 모른다 - ESP32에 명령을 보내야 할 때는
호출자가 넘겨준 콜백(publish_cmd_fn)을 통해서만 한다.
"""

import os
import socket
import threading
import time

import firebase_admin
from firebase_admin import credentials, firestore

# 앱이 살아있는 동안 5초 주기로 보내는 appHeartbeat가 이 시간 이상 끊기면
# (강제종료, 크래시, 와이파이 단절 등) 인덕션이 켜진 채로 방치되지 않도록
# 자동으로 전원을 끈다.
HEARTBEAT_TIMEOUT_SECONDS = 15.0

# 앱의 온도 그래프는 "최근 40분"에 24개 점만 보여주므로(40분/24 ≈ 100초),
# 3초마다 쓸 필요가 전혀 없다. 화염/연기 감지가 실제로 바뀔 때는 이 간격과
# 무관하게 즉시 쓴다(안전 우선) - sensor_reader_thread 쪽에서 처리.
SENSOR_WRITE_INTERVAL = 100.0

_device_id = None
_db = None
_induction_ref = None

_lock = threading.Lock()
_last_heartbeat_seen = None       # 마지막으로 heartbeat를 받은 로컬 시각(time.time())
_timer_ends_at = None             # datetime (aware) 또는 None
_last_seen_cloud_power = None     # on_remote_command 콜백이 마지막으로 처리한 값
_last_seen_cloud_heat = None


def init(device_id, key_path=None):
    global _device_id, _db, _induction_ref
    _device_id = device_id
    if key_path is None:
        key_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "serviceAccountKey.json")
    cred = credentials.Certificate(key_path)
    firebase_admin.initialize_app(cred)
    _db = firestore.client()
    _induction_ref = _db.collection("inductions").document(device_id)


def get_local_ip():
    """
    이 라즈베리파이의 현재 로컬 IP를 알아낸다. 실제로 패킷을 보내지는 않고
    소켓에 목적지를 지정만 해서(OS가 라우팅에 쓸 로컬 인터페이스를 고르게)
    그 결과로 잡힌 로컬 주소를 읽는 흔한 방식이다.

    ESP32는 mDNS/UDP 브로드캐스트 둘 다 일부 공유기에서 막혀 안정적으로
    찾을 수 없었기 때문에, 이 IP를 Firestore에 기록해두고 앱이 보여주면
    사용자가 인덕션의 와이파이 설정 화면에 직접 입력하는 방식으로 대신한다.
    """
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("8.8.8.8", 80))
        return s.getsockname()[0]
    except OSError:
        return None
    finally:
        s.close()


def write_sensor_snapshot(flame_detected, smoke_detected, smoke_ppm, temp_c, powered_on, online):
    """sensor_readings에 기록하고 inductions 문서도 함께 갱신한다."""
    try:
        reading = {
            "deviceId": _device_id,
            "t": firestore.SERVER_TIMESTAMP,
            "flame": flame_detected,
            "co": smoke_detected,
            "power": bool(powered_on),
        }
        if temp_c is not None:
            reading["potTemp"] = temp_c
        if smoke_ppm is not None:
            reading["coPpm"] = smoke_ppm
        _db.collection("sensor_readings").document().set(reading)

        induction_update = {
            "deviceId": _device_id,
            "connectionStatus": "connected" if online else "offline",
            "updatedAt": firestore.SERVER_TIMESTAMP,
        }
        if temp_c is not None:
            induction_update["currentPotTemp"] = temp_c
        local_ip = get_local_ip()
        if local_ip is not None:
            induction_update["piLocalIp"] = local_ip
        _induction_ref.set(induction_update, merge=True)
    except Exception as e:
        print(f"\n[Firebase] 센서 값 기록 실패: {e}\n> ", end="", flush=True)


def sync_esp_state(power, heat):
    """
    ESP32가 보고하는 진짜 상태(물리 버튼으로 바뀐 것 포함)를 Firestore에도
    반영해야 앱이 실시간으로 볼 수 있다 - 이게 없으면 앱→기기 방향만 동작하고
    기기→앱 방향은 영원히 반영 안 된다.

    isCooking 은 앱 전용 개념이라 ESP32는 모르지만, 전원 켜진 채 화력>0이면
    실제로 조리 중인 게 맞으므로 그렇게 유추해서 같이 쓴다.
    """
    try:
        _induction_ref.set(
            {
                "powerOn": power,
                "heatLevel": heat,
                "isCooking": power and heat > 0,
                "updatedAt": firestore.SERVER_TIMESTAMP,
            },
            merge=True,
        )
    except Exception as e:
        print(f"\n[Firebase] ESP32 상태 반영 실패: {e}\n> ", end="", flush=True)


def write_manual_command(data):
    """CLI에서 수동으로 보낸 명령을 Firestore에도 반영 (앱 화면과 동기화)."""
    _induction_ref.set({**data, "updatedAt": firestore.SERVER_TIMESTAMP}, merge=True)


def start_cloud_listener(get_esp_state, on_remote_command):
    """
    Firestore inductions 문서를 구독한다. get_esp_state() 는 (power, heat)
    를 반환해야 하고, on_remote_command(target_power, target_heat) 는
    Firestore의 powerOn/heatLevel 이 "진짜로 바뀌었을 때"만 호출된다.

    sensor_reader_thread 가 같은 문서에 센서값을 계속 써서 이 콜백이 자주
    재발화되지만, powerOn/heatLevel 자체가 바뀌지 않았으면 무시한다 - 안
    그러면 버튼으로 바꾼 ESP32 상태를 계속 옛날 Firestore 값으로 덮어써
    버리는 버그가 생긴다.
    """

    def on_snapshot(doc_snapshot, changes, read_time):
        global _last_heartbeat_seen, _timer_ends_at
        global _last_seen_cloud_power, _last_seen_cloud_heat

        for doc in doc_snapshot:
            data = doc.to_dict() or {}
            cloud_power = data.get("powerOn")
            cloud_heat = data.get("heatLevel")
            if cloud_heat is not None and not (0 <= cloud_heat <= 9):
                cloud_heat = None

            if data.get("appHeartbeat") is not None:
                with _lock:
                    _last_heartbeat_seen = time.time()

            with _lock:
                _timer_ends_at = data.get("timerEndsAt")

            with _lock:
                prev_power = _last_seen_cloud_power
                prev_heat = _last_seen_cloud_heat
                _last_seen_cloud_power = cloud_power if cloud_power is not None else prev_power
                _last_seen_cloud_heat = int(cloud_heat) if cloud_heat is not None else prev_heat

            power_changed = cloud_power is not None and cloud_power != prev_power
            heat_changed = cloud_heat is not None and int(cloud_heat) != prev_heat
            if not power_changed and not heat_changed:
                continue

            esp_power, esp_heat = get_esp_state()
            target_power = cloud_power if power_changed else esp_power
            target_heat = int(cloud_heat) if heat_changed else esp_heat
            if target_power is None or target_heat is None:
                continue  # ESP32와 아직 한 번도 통신 못 한 상태 - 뭘 보내야 할지 모름

            print(
                f"\n[Firebase] 원격 명령 수신: powerOn={target_power} heatLevel={target_heat} -> ESP32에 전송\n> ",
                end="", flush=True,
            )
            on_remote_command(target_power, target_heat)

    # 최초 스냅샷은 문서의 "현재값"으로 한 번 호출되므로, 라즈베리파이가
    # 시작할 때 Firestore에 저장된 마지막 상태로 자동 동기화된다.
    _induction_ref.on_snapshot(on_snapshot)


def heartbeat_watchdog_thread(get_power, shutdown, is_running):
    """
    앱이 살아있는 동안 5초마다 보내는 appHeartbeat가 일정 시간 이상 끊기면
    (강제종료, 크래시, 와이파이 단절 등) 인덕션이 켜진 채로 방치되지 않도록
    자동으로 전원을 끈다.

    아직 heartbeat를 한 번도 못 받았다면 아무것도 하지 않는다 - 라즈베리파이가
    방금 재시작돼서 앱이 아직 안 열려있는 경우까지 오작동으로 꺼버리는 걸
    막기 위함이다. get_power()/shutdown()/is_running() 은 combine.py 가
    mqtt_bridge 와 연결해서 넘겨주는 콜백이다.
    """
    while is_running():
        with _lock:
            heartbeat_seen = _last_heartbeat_seen

        if heartbeat_seen is not None and get_power():
            elapsed = time.time() - heartbeat_seen
            if elapsed > HEARTBEAT_TIMEOUT_SECONDS:
                print(
                    f"\n[워치독] 앱 heartbeat가 {elapsed:.0f}초간 끊김 -> "
                    f"안전을 위해 인덕션을 자동으로 끕니다.\n> ",
                    end="", flush=True,
                )
                shutdown()
                try:
                    _induction_ref.set(
                        {"powerOn": False, "heatLevel": 0, "updatedAt": firestore.SERVER_TIMESTAMP},
                        merge=True,
                    )
                except Exception as e:
                    print(f"\n[Firebase] 자동 종료 상태 기록 실패: {e}\n> ", end="", flush=True)

        time.sleep(2.0)


def timer_watchdog_thread(get_power, shutdown, is_running):
    """
    앱에서 설정한 자동 종료 타이머(timerEndsAt)가 끝나면, 앱이 꺼져있거나
    강제종료된 상태라도 라즈베리파이가 스스로 감지해서 인덕션을 끈다.
    """
    global _timer_ends_at
    while is_running():
        with _lock:
            timer_ends_at = _timer_ends_at

        if timer_ends_at is not None and get_power():
            try:
                expired = time.time() >= timer_ends_at.timestamp()
            except AttributeError:
                expired = False

            if expired:
                print(
                    "\n[타이머] 자동 종료 타이머가 끝나 인덕션을 자동으로 끕니다.\n> ",
                    end="", flush=True,
                )
                shutdown()
                with _lock:
                    _timer_ends_at = None
                try:
                    _induction_ref.set(
                        {
                            "powerOn": False,
                            "isCooking": False,
                            "heatLevel": 0,
                            "timerEndsAt": firestore.DELETE_FIELD,
                            "cookingStartedAt": firestore.DELETE_FIELD,
                            "updatedAt": firestore.SERVER_TIMESTAMP,
                        },
                        merge=True,
                    )
                    _db.collection("notifications").add({
                        "deviceId": _device_id,
                        "type": "timerFinished",
                        "severity": "info",
                        "title": "타이머가 끝나 조리를 종료했어요",
                        "body": "설정한 시간이 끝나 가열을 멈추고 대기 상태로 전환했습니다.",
                        "isRead": False,
                        "isDeleted": False,
                        "sessionId": None,
                        "createdAt": firestore.SERVER_TIMESTAMP,
                    })
                except Exception as e:
                    print(f"\n[Firebase] 타이머 종료 상태 기록 실패: {e}\n> ", end="", flush=True)

        time.sleep(1.0)
