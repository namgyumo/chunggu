#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
MCP3008을 통한 화염/연기(MQ-7)/온도(NTC) 아날로그 센서 읽기.

배선:
  [MCP3008]           VDD/VREF → 3.3V, AGND/DGND → GND
                       CLK → GPIO11, DOUT → GPIO9, DIN → GPIO10, CS → GPIO8
  [NTC 온도센서]       AOUT → MCP3008 CH0
  [화염감지센서]       AOUT → MCP3008 CH1
  [MQ-7 연기감지센서]  AOUT → MCP3008 CH2

주의: FLAME_PERCENT_THRESHOLD / SMOKE_PPM_THRESHOLD 는 임시값이다.
실제 센서와 환경에서 값을 확인하며 재조정(캘리브레이션)해야 한다.
"""

import math
import time
import spidev

SPI_BUS = 0
SPI_DEVICE = 0
SPI_SPEED_HZ = 1350000

TEMP_ADC_CHANNEL = 0   # NTC 온도센서 AO
FLAME_ADC_CHANNEL = 1  # 화염센서 AO
SMOKE_ADC_CHANNEL = 2  # MQ-7 연기센서 AO
VREF = 3.3

R_FIXED = 10000.0        # 모듈의 고정 저항값 (Ω)
NTC_NOMINAL = 4467.28    # NTC의 25도 기준 저항값 (Ω), 실측 보정값
B_COEFFICIENT = 3950.0   # NTC의 B값
T_NOMINAL = 25.0

FLAME_PERCENT_THRESHOLD = 50.0

MQ7_RL = 10000.0
SMOKE_PPM_THRESHOLD = 50.0
_mq7_ro = None  # 캘리브레이션으로 채워질 기준 저항값 (깨끗한 공기 기준)

_spi = spidev.SpiDev()
_spi.open(SPI_BUS, SPI_DEVICE)
_spi.max_speed_hz = SPI_SPEED_HZ
_spi.mode = 0b00


def close():
    _spi.close()


def read_adc(channel):
    """MCP3008의 지정 채널(0~7)에서 10비트 ADC 값(0~1023)을 읽는다."""
    cmd = [1, (8 + channel) << 4, 0]
    reply = _spi.xfer2(cmd)
    value = ((reply[1] & 0x03) << 8) | reply[2]
    return value


def adc_to_voltage(adc_value, vref=VREF):
    return (adc_value / 1023.0) * vref


def voltage_to_temperature_c(voltage, vcc=VREF):
    if voltage <= 0 or voltage >= vcc:
        raise ValueError(f"측정 전압이 비정상적입니다: {voltage:.3f}V (배선을 확인하세요)")

    r_ntc = R_FIXED * (voltage / (vcc - voltage))

    steinhart = math.log(r_ntc / NTC_NOMINAL) / B_COEFFICIENT
    steinhart += 1.0 / (T_NOMINAL + 273.15)
    temp_kelvin = 1.0 / steinhart
    temp_celsius = temp_kelvin - 273.15
    return temp_celsius


def voltage_to_flame_percent(voltage, vref=VREF):
    """화염이 강할수록(가까울수록) AO 전압이 낮아지는 모듈 기준 -> percent가 커짐."""
    raw_percent = (voltage / vref) * 100
    percent = 100 - raw_percent
    return max(0.0, min(100.0, percent))


def voltage_to_mq7_rs(voltage, vcc=VREF, rl=MQ7_RL):
    """AO 전압으로부터 센서 자체 저항값(Rs)을 계산."""
    if voltage <= 0:
        raise ValueError("전압이 0 이하입니다 (배선 확인 필요)")
    return rl * (vcc - voltage) / voltage


def mq7_rs_to_ppm(rs, ro):
    """
    Rs/Ro 비율로 CO 농도(ppm) 추정.
    MQ-7 데이터시트의 로그-로그 근사 곡선을 사용한 대략적인 값입니다.
    정확한 값이 필요하면 실제 가스 농도를 알고 있는 환경에서 재보정이 필요합니다.
    """
    if ro is None or ro <= 0:
        raise ValueError("아직 캘리브레이션(Ro)이 안 된 상태입니다.")
    ratio = rs / ro
    ppm = 99.042 * (ratio ** -1.518)
    return ppm


def calibrate_mq7(seconds=10):
    """시작 시 깨끗한 공기라고 가정하고 Ro(기준 저항)를 측정."""
    global _mq7_ro
    print(f"MQ-7 캘리브레이션 중... {seconds}초간 깨끗한 공기 상태를 유지해주세요.", flush=True)
    readings = []
    for _ in range(seconds):
        raw = read_adc(SMOKE_ADC_CHANNEL)
        voltage = adc_to_voltage(raw)
        try:
            rs = voltage_to_mq7_rs(voltage)
            readings.append(rs)
        except ValueError:
            pass
        time.sleep(1.0)

    if readings:
        _mq7_ro = sum(readings) / len(readings)
        print(f"캘리브레이션 완료. 기준 Ro = {_mq7_ro:.1f}Ω", flush=True)
    else:
        print("캘리브레이션 실패 (값을 못 읽음). ppm 계산이 제한됩니다.", flush=True)


def read_flame():
    """화염 센서 아날로그 값을 읽어 (감지여부, 세기%, 전압) 을 반환."""
    raw = read_adc(FLAME_ADC_CHANNEL)
    voltage = adc_to_voltage(raw)
    percent = voltage_to_flame_percent(voltage)
    detected = percent >= FLAME_PERCENT_THRESHOLD
    return detected, percent, voltage


def read_smoke():
    """연기(MQ-7) 센서 아날로그 값을 읽어 (감지여부, ppm 또는 None, 전압) 을 반환."""
    raw = read_adc(SMOKE_ADC_CHANNEL)
    voltage = adc_to_voltage(raw)
    rs = voltage_to_mq7_rs(voltage)
    if _mq7_ro is not None:
        ppm = mq7_rs_to_ppm(rs, _mq7_ro)
        detected = ppm >= SMOKE_PPM_THRESHOLD
        return detected, ppm, voltage
    # 캘리브레이션 전이면 Rs 값만으로 대략 판단 (Rs가 낮을수록 가스 농도 높음)
    detected = rs <= MQ7_RL
    return detected, None, voltage


def read_temperature():
    """온도센서 아날로그 값을 읽어 (섭씨 온도, ADC raw, 전압) 을 반환."""
    raw = read_adc(TEMP_ADC_CHANNEL)
    voltage = adc_to_voltage(raw)
    temp_c = voltage_to_temperature_c(voltage)
    return temp_c, raw, voltage
