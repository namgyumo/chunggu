import 'package:flutter/material.dart';

import '../core/repositories/device_repository.dart';
import '../data/mock/mock_device_repository.dart';
import '../features/shell/app_shell.dart';
import 'theme/app_theme.dart';

class KitchenGuardApp extends StatefulWidget {
  const KitchenGuardApp({super.key, this.repository});

  final DeviceRepository? repository;

  @override
  State<KitchenGuardApp> createState() => _KitchenGuardAppState();
}

class _KitchenGuardAppState extends State<KitchenGuardApp> {
  late final DeviceRepository _repository;
  late final bool _ownsRepository;

  @override
  void initState() {
    super.initState();
    _ownsRepository = widget.repository == null;
    _repository = widget.repository ?? MockDeviceRepository();
  }

  @override
  void dispose() {
    if (_ownsRepository) {
      _repository.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '키친가드',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: AppShell(repository: _repository),
    );
  }
}
