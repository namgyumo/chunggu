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
    (timerEndsAt), 온도 자동 차단 설정(threshold)을 감시해서, 앱이
    꺼져있어도 안전하게 자동 종료한다.
  - notifications 컬렉션에 severity: danger 인 알림이 새로 생기면(이 라즈
    베리파이가 직접 쓴 것이든, 앱이 쓴 긴급정지 알림이든) FCM 푸시로 알린다
    - 앱이 완전히 꺼져있어도 위험 상황은 알 수 있어야 하기 때문이다.

이 모듈은 mqtt_bridge 를 직접 모른다 - ESP32에 명령을 보내야 할 때는
호출자가 넘겨준 콜백(publish_cmd_fn)을 통해서만 한다.
"""

import os
import socket
import threading
import time

import firebase_admin
from firebase_admin import credentials, firestore, messaging

# 앱이 살아있는 동안 5초 주기로 보내는 appHeartbeat가 이 시간 이상 끊기면
# (강제종료, 크래시, 와이파이 단절 등) 인덕션이 켜진 채로 방치되지 않도록
# 자동으로 전원을 끈다.
HEARTBEAT_TIMEOUT_SECONDS = 15.0

_device_id = None
_db = None
_induction_ref = None

_lock = threading.Lock()
_last_heartbeat_seen = None       # 마지막으로 heartbeat를 받은 로컬 시각(time.time())
_timer_ends_at = None             # datetime (aware) 또는 None
_last_seen_cloud_power = None     # on_remote_command 콜백이 마지막으로 처리한 값
_last_seen_cloud_heat = None

# 앱의 "온도 자동 차단" 설정 - 기본값은 앱(SafetyPolicy)의 기본값과 동일하게
# 맞춰둔다 (제한 200°C, 보호 켜짐).
_temperature_limit = 200.0
_temperature_protection_enabled = True


def init(device_id, key_path=None):
    global _device_id, _db, _induction_ref
    _device_id = device_id
    if key_path is None:
        key_path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "serviceAccountKey.json")
    cred = credentials.Certificate(key_path)
    firebase_admin.initialize_app(cred)
    _db = firestore.client()
    _induction_ref = _db.collection("inductions").document(device_id)


def _send_danger_push(title, body):
    """등록된 모든 기기(앱을 설치한 폰들)에 FCM 푸시를 보낸다."""
    try:
        tokens = [d.id for d in _induction_ref.collection("deviceTokens").stream()]
    except Exception as e:
        print(f"\n[FCM] 기기 토큰 조회 실패: {e}\n> ", end="", flush=True)
        return

    if not tokens:
        return

    for token in tokens:
        try:
            messaging.send(
                messaging.Message(
                    notification=messaging.Notification(title=title, body=body),
                    token=token,
                )
            )
        except Exception as e:
            print(f"\n[FCM] 푸시 전송 실패: {e}\n> ", end="", flush=True)


def start_danger_push_listener():
    """
    notifications 컬렉션에서 이 기기의 severity: danger 알림을 구독하다가,
    새로 생기는 즉시 FCM 푸시를 보낸다. 시작 시점에 이미 있던(과거) 알림은
    푸시하지 않는다 - 재시작할 때마다 예전 알림을 다시 보내면 안 되니까.
    """
    seen_ids = set()
    state = {"first_call": True}

    def on_notifications_snapshot(query_snapshot, changes, read_time):
        if state["first_call"]:
            for doc in query_snapshot:
                seen_ids.add(doc.id)
            state["first_call"] = False
            return

        for doc in query_snapshot:
            if doc.id in seen_ids:
                continue
            seen_ids.add(doc.id)
            data = doc.to_dict() or {}
            title = data.get("title", "위험 상황이 감지됐어요")
            body = data.get("body", "")
            print(f"\n[FCM] 위험 알림 푸시 발송: {title}\n> ", end="", flush=True)
            _send_danger_push(title, body)

    query = (
        _db.collection("notifications")
        .where(filter=firestore.FieldFilter("deviceId", "==", _device_id))
        .where(filter=firestore.FieldFilter("severity", "==", "danger"))
        .order_by("createdAt", direction=firestore.Query.DESCENDING)
        .limit(20)
    )
    query.on_snapshot(on_notifications_snapshot)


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


def _record_cooking_session(status, max_temp=None):
    """
    라즈베리파이가 스스로(하트비트/타이머/온도 워치독) 인덕션을 끌 때도
    앱에서 "조리 종료"를 눌렀을 때와 동일하게 cooking_sessions에 기록한다.
    이게 없으면 라즈베리파이가 자동으로 끈 경우 이력 화면에서 빠진다.

    cookingStartedAt 이 없으면(=조리 중이 아니었으면) 기록할 게 없으니 넘어간다.
    새로 만든 세션 문서의 ID를 반환한다(실패/건너뜀이면 None) - 같이 남기는
    알림의 sessionId로 이어붙여서 어떤 조리 세션 중에 발생했는지 연결한다.
    """
    try:
        doc = _induction_ref.get()
        data = doc.to_dict() or {}
        started_at = data.get("cookingStartedAt")
        if started_at is None:
            return None
        _update_time, session_ref = _db.collection("cooking_sessions").add({
            "deviceId": _device_id,
            "startedAt": started_at,
            "endedAt": firestore.SERVER_TIMESTAMP,
            "maxPotTemp": max_temp if max_temp is not None else data.get("currentPotTemp", 0),
            "averageHeatLevel": float(data.get("heatLevel", 0)),
            "status": status,
        })
        return session_ref.id
    except Exception as e:
        print(f"\n[Firebase] 조리 이력 기록 실패: {e}\n> ", end="", flush=True)
        return None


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
        global _temperature_limit, _temperature_protection_enabled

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
                if data.get("threshold") is not None:
                    _temperature_limit = float(data["threshold"])
                if data.get("temperatureProtectionEnabled") is not None:
                    _temperature_protection_enabled = bool(data["temperatureProtectionEnabled"])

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
                _record_cooking_session("automaticShutdown")
                try:
                    _induction_ref.set(
                        {"powerOn": False, "isCooking": False, "heatLevel": 0, "updatedAt": firestore.SERVER_TIMESTAMP},
                        merge=True,
                    )
                except Exception as e:
                    print(f"\n[Firebase] 자동 종료 상태 기록 실패: {e}\n> ", end="", flush=True)

        time.sleep(2.0)


def timer_watchdog_thread(get_power, on_timer_finished, is_running):
    """
    앱에서 설정한 자동 종료 타이머(timerEndsAt)가 끝나면, 앱이 꺼져있거나
    강제종료된 상태라도 라즈베리파이가 스스로 감지해서 전원은 유지한 채
    가열을 멈추고 대기 상태로 전환한다.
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
                    "\n[타이머] 타이머가 끝나 가열을 멈추고 대기 상태로 전환합니다.\n> ",
                    end="", flush=True,
                )
                on_timer_finished()
                session_id = _record_cooking_session("completed")
                with _lock:
                    _timer_ends_at = None
                try:
                    _induction_ref.set(
                        {
                            "powerOn": True,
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
                        "sessionId": session_id,
                        "createdAt": firestore.SERVER_TIMESTAMP,
                    })
                except Exception as e:
                    print(f"\n[Firebase] 타이머 종료 상태 기록 실패: {e}\n> ", end="", flush=True)

        time.sleep(1.0)


def temperature_watchdog_thread(get_temperature, get_power, shutdown, is_running):
    """
    앱의 "온도 자동 차단" 설정(threshold / temperatureProtectionEnabled)이
    켜져있고 현재 온도가 그 제한을 넘으면, 앱과 무관하게 라즈베리파이가
    스스로 감지해서 인덕션을 끈다. get_temperature() 는 combine.py 가 방금
    읽은 최신 온도(섭씨, 없으면 None)를 반환하는 콜백이다.
    """
    while is_running():
        with _lock:
            limit = _temperature_limit
            enabled = _temperature_protection_enabled

        if enabled and get_power():
            temperature = get_temperature()
            if temperature is not None and temperature >= limit:
                print(
                    f"\n[온도 워치독] 현재 온도({temperature:.1f}°C)가 제한({limit:.0f}°C)을 "
                    f"넘어 인덕션을 자동으로 끕니다.\n> ",
                    end="", flush=True,
                )
                shutdown()
                session_id = _record_cooking_session("overheat", max_temp=temperature)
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
                        "type": "overheat",
                        "severity": "danger",
                        "title": "제한 온도를 넘어 조리를 종료했어요",
                        "body": f"현재 {temperature:.0f}°C · 설정 {limit:.0f}°C",
                        "isRead": False,
                        "isDeleted": False,
                        "sessionId": session_id,
                        "createdAt": firestore.SERVER_TIMESTAMP,
                    })
                except Exception as e:
                    print(f"\n[Firebase] 과열 종료 상태 기록 실패: {e}\n> ", end="", flush=True)

        time.sleep(1.0)
