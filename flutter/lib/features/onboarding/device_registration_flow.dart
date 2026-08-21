import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../app/theme/app_theme.dart';

enum _SetupPage { welcome, registration, qrScanner }

enum _RegistrationStage { idle, verifying, completed }

typedef QrScannerBuilder = Widget Function(ValueChanged<String> onCodeDetected);

class DeviceRegistrationFlow extends StatefulWidget {
  const DeviceRegistrationFlow({
    super.key,
    required this.onCompleted,
    this.qrScannerBuilder,
  });

  /// 등록 완료 시 호출된다. QR/직접입력으로 등록한 기기 키를 정규화한 값을
  /// 넘겨주고, 사용자가 등록을 건너뛰면 null을 넘긴다.
  final ValueChanged<String?> onCompleted;
  final QrScannerBuilder? qrScannerBuilder;

  @override
  State<DeviceRegistrationFlow> createState() => _DeviceRegistrationFlowState();
}

class _DeviceRegistrationFlowState extends State<DeviceRegistrationFlow> {
  final TextEditingController _keyController = TextEditingController();
  _SetupPage _page = _SetupPage.welcome;
  _RegistrationStage _stage = _RegistrationStage.idle;
  Timer? _stageTimer;
  bool _isScanning = false;
  String _registeredKey = '';
  String? _qrError;

  bool get _isKeyValid {
    return _isValidDeviceKey(_keyController.text);
  }

  @override
  void initState() {
    super.initState();
    _keyController.addListener(_refreshKeyState);
  }

  @override
  void dispose() {
    _stageTimer?.cancel();
    _keyController
      ..removeListener(_refreshKeyState)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _page == _SetupPage.welcome,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _goBack();
      },
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 350),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) {
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0.035, 0),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          );
        },
        child: switch (_page) {
          _SetupPage.welcome => _WelcomeScreen(
            key: const ValueKey('welcome'),
            onStart: _showRegistration,
            onSkip: _skip,
          ),
          _SetupPage.registration => _RegistrationScreen(
            key: ValueKey('registration-$_stage'),
            stage: _stage,
            keyController: _keyController,
            isKeyValid: _isKeyValid,
            maskedKey: _maskedKey(_registeredKey),
            onBack: _goBack,
            onSkip: _skip,
            onOpenQrScanner: _openQrScanner,
            onRegisterWithKey: _registerWithTypedKey,
            onContinue: _continue,
          ),
          _SetupPage.qrScanner => _QrScannerScreen(
            key: const ValueKey('qr-scanner'),
            isScanning: _isScanning,
            errorMessage: _qrError,
            scannerBuilder: widget.qrScannerBuilder,
            onBack: _goBack,
            onCodeDetected: _handleQrCode,
          ),
        },
      ),
    );
  }

  void _refreshKeyState() {
    if (mounted && _stage == _RegistrationStage.idle) setState(() {});
  }

  void _showRegistration() {
    setState(() => _page = _SetupPage.registration);
  }

  void _openQrScanner() {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _page = _SetupPage.qrScanner;
      _qrError = null;
    });
  }

  void _goBack() {
    _stageTimer?.cancel();
    if (_page == _SetupPage.qrScanner) {
      setState(() {
        _page = _SetupPage.registration;
        _isScanning = false;
        _qrError = null;
      });
      return;
    }
    setState(() {
      _page = _SetupPage.welcome;
      _stage = _RegistrationStage.idle;
      _registeredKey = '';
    });
  }

  void _registerWithTypedKey() {
    if (!_isKeyValid) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _verifyKey(_keyController.text);
  }

  void _handleQrCode(String payload) {
    if (_isScanning) return;
    final deviceKey = _extractDeviceKey(payload);
    if (deviceKey == null) {
      setState(() => _qrError = '헤스티아 기기 키가 포함된 QR 코드가 아닙니다.');
      return;
    }
    setState(() {
      _isScanning = true;
      _qrError = null;
    });
    _verifyKey(deviceKey);
  }

  void _verifyKey(String key) {
    _stageTimer?.cancel();
    setState(() {
      _page = _SetupPage.registration;
      _stage = _RegistrationStage.verifying;
      _isScanning = false;
      _registeredKey = _normalizeDeviceKey(key);
    });
    _stageTimer = Timer(const Duration(milliseconds: 1300), () {
      if (mounted) setState(() => _stage = _RegistrationStage.completed);
    });
  }

  void _skip() => widget.onCompleted(null);

  void _continue() => widget.onCompleted(_registeredKey);

  String _maskedKey(String key) {
    final clean = key.replaceAll('-', '');
    if (clean.length < 4) return '••••••••';
    return 'KG-••••-${clean.substring(clean.length - 4)}';
  }
}

class _WelcomeScreen extends StatelessWidget {
  const _WelcomeScreen({
    super.key,
    required this.onStart,
    required this.onSkip,
  });

  final VoidCallback onStart;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.navy,
      body: Stack(
        children: [
          const Positioned(
            top: -110,
            right: -95,
            child: _AmbientCircle(size: 280, color: Color(0x1AFFFFFF)),
          ),
          const Positioned(
            left: -110,
            bottom: 105,
            child: _AmbientCircle(size: 230, color: Color(0x12FF8A3D)),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: constraints.maxHeight - 44,
                    ),
                    child: IntrinsicHeight(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const _BrandMark(),
                          const Spacer(),
                          const Center(child: _SafetyHeroIllustration()),
                          const Spacer(),
                          const Text(
                            '우리 집 주방을\n더 안전하게',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 34,
                              height: 1.18,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -1.2,
                            ),
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            '기기 키를 등록하면 헤스티아가\n우리 집 주방 상태를 안전하게 살펴드려요.',
                            style: TextStyle(
                              color: Color(0xFFB8C2D8),
                              fontSize: 15,
                              height: 1.55,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 28),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              key: const Key('start-device-setup-button'),
                              onPressed: onStart,
                              style: FilledButton.styleFrom(
                                foregroundColor: AppColors.navy,
                                backgroundColor: Colors.white,
                                minimumSize: const Size.fromHeight(58),
                              ),
                              child: const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text('기기 등록 시작'),
                                  SizedBox(width: 8),
                                  Icon(Icons.arrow_forward_rounded, size: 20),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            width: double.infinity,
                            child: TextButton(
                              key: const Key('skip-onboarding-button'),
                              onPressed: onSkip,
                              style: TextButton.styleFrom(
                                foregroundColor: Colors.white70,
                              ),
                              child: const Text('이미 등록했어요'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _RegistrationScreen extends StatelessWidget {
  const _RegistrationScreen({
    super.key,
    required this.stage,
    required this.keyController,
    required this.isKeyValid,
    required this.maskedKey,
    required this.onBack,
    required this.onSkip,
    required this.onOpenQrScanner,
    required this.onRegisterWithKey,
    required this.onContinue,
  });

  final _RegistrationStage stage;
  final TextEditingController keyController;
  final bool isKeyValid;
  final String maskedKey;
  final VoidCallback onBack;
  final VoidCallback onSkip;
  final VoidCallback onOpenQrScanner;
  final VoidCallback onRegisterWithKey;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final isIdle = stage == _RegistrationStage.idle;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        child: Column(
          children: [
            _SetupTopBar(onBack: onBack, onSkip: onSkip),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 260),
                  child: switch (stage) {
                    _RegistrationStage.idle => _RegistrationMethods(
                      key: const ValueKey('methods'),
                      keyController: keyController,
                      isKeyValid: isKeyValid,
                      onOpenQrScanner: onOpenQrScanner,
                      onRegisterWithKey: onRegisterWithKey,
                    ),
                    _RegistrationStage.verifying => _VerifyingContent(
                      key: const ValueKey('verifying'),
                      maskedKey: maskedKey,
                    ),
                    _RegistrationStage.completed => _CompletedContent(
                      key: const ValueKey('completed'),
                      maskedKey: maskedKey,
                    ),
                  },
                ),
              ),
            ),
            if (!isIdle)
              _BottomAction(
                isCompleted: stage == _RegistrationStage.completed,
                onPressed: onContinue,
              ),
          ],
        ),
      ),
    );
  }
}

class _RegistrationMethods extends StatelessWidget {
  const _RegistrationMethods({
    super.key,
    required this.keyController,
    required this.isKeyValid,
    required this.onOpenQrScanner,
    required this.onRegisterWithKey,
  });

  final TextEditingController keyController;
  final bool isKeyValid;
  final VoidCallback onOpenQrScanner;
  final VoidCallback onRegisterWithKey;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('기기를 등록해 주세요', style: Theme.of(context).textTheme.headlineLarge),
        const SizedBox(height: 9),
        const Text(
          '제품에 표시된 QR 코드를 촬영하거나\n기기 키를 직접 입력할 수 있어요.',
          style: TextStyle(color: AppColors.muted, fontSize: 14, height: 1.5),
        ),
        const SizedBox(height: 28),
        Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          child: InkWell(
            key: const Key('open-qr-scanner-button'),
            onTap: onOpenQrScanner,
            borderRadius: BorderRadius.circular(22),
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.line),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Row(
                children: [
                  Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      color: const Color(0xFFE8EDFF),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Icon(
                      Icons.qr_code_scanner_rounded,
                      color: Color(0xFF5477E8),
                      size: 30,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'QR 코드로 등록',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 5),
                        const Text(
                          '카메라로 빠르고 간편하게',
                          style: TextStyle(
                            color: AppColors.muted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.arrow_forward_ios_rounded,
                    color: AppColors.muted,
                    size: 17,
                  ),
                ],
              ),
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Row(
            children: [
              Expanded(child: Divider()),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 14),
                child: Text(
                  '또는',
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ),
              Expanded(child: Divider()),
            ],
          ),
        ),
        Text('기기 키 직접 입력', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        TextField(
          key: const Key('device-key-field'),
          controller: keyController,
          textCapitalization: TextCapitalization.characters,
          autocorrect: false,
          enableSuggestions: false,
          maxLength: 23,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9-]')),
            _UpperCaseTextFormatter(),
          ],
          onSubmitted: (_) {
            if (isKeyValid) onRegisterWithKey();
          },
          decoration: InputDecoration(
            hintText: '예: KG-AB12-CD34',
            counterText: '',
            prefixIcon: const Icon(Icons.key_rounded),
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 18,
              vertical: 18,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: AppColors.line),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: AppColors.line),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: AppColors.navy, width: 1.6),
            ),
          ),
        ),
        const SizedBox(height: 9),
        const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline_rounded, size: 16, color: AppColors.muted),
            SizedBox(width: 6),
            Expanded(
              child: Text(
                '기기 키는 제품 하단 또는 동봉된 안내 카드에서 확인할 수 있어요.',
                style: TextStyle(
                  color: AppColors.muted,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            key: const Key('register-with-key-button'),
            onPressed: isKeyValid ? onRegisterWithKey : null,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
            ),
            icon: const Icon(Icons.link_rounded),
            label: const Text('이 키로 기기 등록'),
          ),
        ),
      ],
    );
  }
}

class _VerifyingContent extends StatelessWidget {
  const _VerifyingContent({super.key, required this.maskedKey});

  final String maskedKey;

  @override
  Widget build(BuildContext context) {
    return _StatusContent(
      icon: Icons.manage_search_rounded,
      iconColor: const Color(0xFF5477E8),
      iconBackground: const Color(0xFFE8EDFF),
      title: '기기를 확인하고 있어요',
      description: '입력한 키와 일치하는 기기를 찾고 있습니다.\n잠시만 기다려 주세요.',
      keyLabel: maskedKey,
      trailing: const SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(
          strokeWidth: 2.5,
          color: Color(0xFF5477E8),
        ),
      ),
    );
  }
}

class _CompletedContent extends StatelessWidget {
  const _CompletedContent({super.key, required this.maskedKey});

  final String maskedKey;

  @override
  Widget build(BuildContext context) {
    return _StatusContent(
      icon: Icons.check_rounded,
      iconColor: Colors.white,
      iconBackground: AppColors.green,
      title: '기기 등록이 완료됐어요',
      description: '이제 헤스티아에서 우리 집 주방 상태를\n확인하고 안전 기능을 사용할 수 있어요.',
      keyLabel: maskedKey,
      trailing: const Icon(Icons.check_circle_rounded, color: AppColors.green),
      completed: true,
    );
  }
}

class _StatusContent extends StatelessWidget {
  const _StatusContent({
    required this.icon,
    required this.iconColor,
    required this.iconBackground,
    required this.title,
    required this.description,
    required this.keyLabel,
    required this.trailing,
    this.completed = false,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconBackground;
  final String title;
  final String description;
  final String keyLabel;
  final Widget trailing;
  final bool completed;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SizedBox(height: 48),
        Container(
          width: 132,
          height: 132,
          decoration: BoxDecoration(
            color: iconBackground.withValues(alpha: completed ? 0.12 : 1),
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              color: iconBackground,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: iconBackground.withValues(alpha: 0.24),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Icon(icon, color: iconColor, size: 42),
          ),
        ),
        const SizedBox(height: 32),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineLarge,
        ),
        const SizedBox(height: 11),
        Text(
          description,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AppColors.muted,
            fontSize: 14,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 32),
        _DeviceCard(
          keyLabel: keyLabel,
          trailing: trailing,
          completed: completed,
        ),
      ],
    );
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({
    required this.keyLabel,
    required this.trailing,
    required this.completed,
  });

  final String keyLabel;
  final Widget trailing;
  final bool completed;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: completed
              ? AppColors.green.withValues(alpha: 0.35)
              : AppColors.line,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: completed
                  ? const Color(0xFFE4F5ED)
                  : const Color(0xFFFFEFE5),
              borderRadius: BorderRadius.circular(15),
            ),
            child: Icon(
              Icons.sensors_rounded,
              color: completed ? AppColors.green : AppColors.orange,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'HESTIA KG-01',
                  style: TextStyle(
                    color: AppColors.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  keyLabel,
                  style: const TextStyle(
                    color: AppColors.muted,
                    fontSize: 12,
                    letterSpacing: 0.4,
                  ),
                ),
              ],
            ),
          ),
          trailing,
        ],
      ),
    );
  }
}

class _QrScannerScreen extends StatelessWidget {
  const _QrScannerScreen({
    super.key,
    required this.isScanning,
    required this.errorMessage,
    required this.scannerBuilder,
    required this.onBack,
    required this.onCodeDetected,
  });

  final bool isScanning;
  final String? errorMessage;
  final QrScannerBuilder? scannerBuilder;
  final VoidCallback onBack;
  final ValueChanged<String> onCodeDetected;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0C1427),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
              child: Row(
                children: [
                  IconButton(
                    tooltip: '뒤로',
                    onPressed: onBack,
                    color: Colors.white,
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  const Expanded(
                    child: Text(
                      'QR 코드 스캔',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 48),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              '제품의 QR 코드를 사각형 안에 맞춰주세요',
              style: TextStyle(color: Colors.white70, fontSize: 14),
            ),
            const SizedBox(height: 28),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: Center(
                  child: AspectRatio(
                    aspectRatio: 1,
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 330),
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: const Color(0xFF17223A),
                        borderRadius: BorderRadius.circular(28),
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Positioned.fill(
                            child:
                                scannerBuilder?.call(onCodeDetected) ??
                                _LiveQrCamera(onDetected: onCodeDetected),
                          ),
                          const Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter: _ScannerFramePainter(),
                              ),
                            ),
                          ),
                          if (errorMessage != null)
                            Positioned(
                              left: 18,
                              right: 18,
                              bottom: 18,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.red.withValues(alpha: 0.94),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  errorMessage!,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          if (isScanning)
                            Positioned.fill(
                              child: ColoredBox(
                                color: const Color(0x990C1427),
                                child: Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const CircularProgressIndicator(
                                        color: Colors.white,
                                      ),
                                      const SizedBox(height: 14),
                                      Text(
                                        '기기 키 확인 중…',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium
                                            ?.copyWith(color: Colors.white),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 26, 24, 24),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.camera_alt_outlined,
                    color: Colors.white70,
                    size: 18,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'QR 코드를 인식하면 자동으로 기기 키를 확인합니다. 카메라 권한을 허용해 주세요.',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LiveQrCamera extends StatefulWidget {
  const _LiveQrCamera({required this.onDetected});

  final ValueChanged<String> onDetected;

  @override
  State<_LiveQrCamera> createState() => _LiveQrCameraState();
}

class _LiveQrCameraState extends State<_LiveQrCamera> {
  late final MobileScannerController _controller;
  String? _lastValue;
  DateTime? _lastDetectedAt;

  @override
  void initState() {
    super.initState();
    _controller = MobileScannerController(
      formats: const [BarcodeFormat.qrCode],
      detectionSpeed: DetectionSpeed.noDuplicates,
      autoZoom: true,
    );
  }

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MobileScanner(
      key: const Key('live-qr-camera'),
      controller: _controller,
      fit: BoxFit.cover,
      tapToFocus: true,
      onDetect: (capture) {
        for (final barcode in capture.barcodes) {
          final value = barcode.rawValue?.trim();
          if (value == null || value.isEmpty) continue;
          final now = DateTime.now();
          if (_lastValue == value &&
              _lastDetectedAt != null &&
              now.difference(_lastDetectedAt!) < const Duration(seconds: 2)) {
            return;
          }
          _lastValue = value;
          _lastDetectedAt = now;
          widget.onDetected(value);
          return;
        }
      },
      errorBuilder: (context, error) {
        return Container(
          color: const Color(0xFF17223A),
          padding: const EdgeInsets.all(24),
          alignment: Alignment.center,
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.no_photography_outlined,
                color: Colors.white,
                size: 42,
              ),
              SizedBox(height: 12),
              Text(
                '카메라를 열 수 없습니다.\n휴대폰 설정에서 카메라 권한을 허용해 주세요.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, height: 1.45),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ScannerFramePainter extends CustomPainter {
  const _ScannerFramePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2),
      width: size.width * 0.62,
      height: size.height * 0.62,
    );
    final paint = Paint()
      ..color = Colors.white
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    const length = 34.0;

    final path = Path()
      ..moveTo(rect.left, rect.top + length)
      ..lineTo(rect.left, rect.top)
      ..lineTo(rect.left + length, rect.top)
      ..moveTo(rect.right - length, rect.top)
      ..lineTo(rect.right, rect.top)
      ..lineTo(rect.right, rect.top + length)
      ..moveTo(rect.right, rect.bottom - length)
      ..lineTo(rect.right, rect.bottom)
      ..lineTo(rect.right - length, rect.bottom)
      ..moveTo(rect.left + length, rect.bottom)
      ..lineTo(rect.left, rect.bottom)
      ..lineTo(rect.left, rect.bottom - length);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _SetupTopBar extends StatelessWidget {
  const _SetupTopBar({required this.onBack, required this.onSkip});

  final VoidCallback onBack;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Row(
        children: [
          IconButton(
            tooltip: '뒤로',
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          Expanded(
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: AppColors.navy.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text(
                  '기기 등록  2/2',
                  style: TextStyle(
                    color: AppColors.navy,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
          TextButton(onPressed: onSkip, child: const Text('나중에')),
        ],
      ),
    );
  }
}

class _BottomAction extends StatelessWidget {
  const _BottomAction({required this.isCompleted, required this.onPressed});

  final bool isCompleted;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 20),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.line)),
      ),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          key: const Key('finish-device-setup-button'),
          onPressed: isCompleted ? onPressed : null,
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            backgroundColor: AppColors.green,
          ),
          icon: Icon(
            isCompleted ? Icons.arrow_forward_rounded : Icons.hourglass_top,
          ),
          label: Text(isCompleted ? '헤스티아 시작하기' : '기기 확인 중…'),
        ),
      ),
    );
  }
}

class _BrandMark extends StatelessWidget {
  const _BrandMark();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: const Color(0xFF263555),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: Colors.white12),
          ),
          clipBehavior: Clip.antiAlias,
          child: Image.asset(
            'assets/branding/hestia_logo.png',
            fit: BoxFit.cover,
            semanticLabel: '헤스티아 로고',
          ),
        ),
        const SizedBox(width: 11),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '헤스티아',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
              SizedBox(height: 1),
              Text(
                '우리 집을 안전하게 지키는 인덕션 관리 앱',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Color(0xFFB8C2D8),
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SafetyHeroIllustration extends StatelessWidget {
  const _SafetyHeroIllustration();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 280,
      height: 260,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 226,
            height: 226,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF304264), Color(0xFF1B2947)],
              ),
            ),
          ),
          Container(
            width: 160,
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(28),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x3D000000),
                  blurRadius: 30,
                  offset: Offset(0, 15),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 68,
                  height: 68,
                  decoration: const BoxDecoration(
                    color: Color(0xFFFFEFE5),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.local_fire_department_rounded,
                    color: AppColors.orange,
                    size: 36,
                  ),
                ),
                const SizedBox(height: 15),
                const Text(
                  '안전하게 감시 중',
                  style: TextStyle(
                    color: AppColors.ink,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  width: 86,
                  height: 7,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE9EDF4),
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 25,
            top: 35,
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(15),
              ),
              child: const Icon(
                Icons.qr_code_2_rounded,
                color: Color(0xFF5477E8),
              ),
            ),
          ),
          Positioned(
            right: 18,
            bottom: 34,
            child: Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: AppColors.green,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.navy, width: 5),
              ),
              child: const Icon(
                Icons.check_rounded,
                color: Colors.white,
                size: 30,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AmbientCircle extends StatelessWidget {
  const _AmbientCircle({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

class _UpperCaseTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return newValue.copyWith(text: newValue.text.toUpperCase());
  }
}

bool _isValidDeviceKey(String value) {
  final clean = _normalizeDeviceKey(value).replaceAll('-', '');
  return RegExp(r'^[A-Z0-9]{8,20}$').hasMatch(clean);
}

String _normalizeDeviceKey(String value) {
  return value.trim().replaceAll(RegExp(r'\s+'), '').toUpperCase();
}

String? _extractDeviceKey(String payload) {
  final raw = payload.trim();
  if (raw.isEmpty) return null;

  final candidates = <String>[raw];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) {
      for (final name in const ['key', 'deviceKey', 'device_key']) {
        final value = decoded[name];
        if (value is String) candidates.add(value);
      }
    }
  } on FormatException {
    // Plain keys and URLs are handled below.
  }

  final uri = Uri.tryParse(raw);
  if (uri != null) {
    for (final name in const ['key', 'deviceKey', 'device_key']) {
      final value = uri.queryParameters[name];
      if (value != null) candidates.add(value);
    }
    if (uri.pathSegments.isNotEmpty) candidates.add(uri.pathSegments.last);
    if (uri.fragment.isNotEmpty) candidates.add(uri.fragment);
  }

  for (final candidate in candidates) {
    final normalized = _normalizeDeviceKey(candidate);
    if (_isValidDeviceKey(normalized)) return normalized;
  }
  return null;
}
