import 'package:flutter/material.dart';

import 'models/car_profile.dart';
import 'screens/compare_screen.dart';
import 'screens/drive_screen.dart';
import 'screens/garage_screen.dart';
import 'services/android_auto_bridge.dart';
import 'services/drive_sensor_service.dart';
import 'state/still_store.dart';
import 'theme/still_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const StillApp());
}

class StillApp extends StatefulWidget {
  const StillApp({super.key});

  @override
  State<StillApp> createState() => _StillAppState();
}

class _StillAppState extends State<StillApp> {
  final StillStore _store = StillStore();
  final DriveSensorController _driveController = DriveSensorController();
  late final AndroidAutoBridge _autoBridge;

  @override
  void initState() {
    super.initState();
    _autoBridge = AndroidAutoBridge(
      store: _store,
      controller: _driveController,
    )..attach();
    _store.addListener(_syncActiveCarToController);
    _store.load().then((_) {
      _driveController.setAveragingWindowSeconds(_store.averagingWindowSeconds);
      _syncActiveCarToController();
    });
  }

  void _syncActiveCarToController() {
    final activeCar = _store.activeDriveCar;
    if (activeCar != null) {
      _driveController.syncCar(
        activeCar,
        calibrationDb: _store.micCalibrationDb,
        averagingWindowSeconds: _store.averagingWindowSeconds,
      );
    }
  }

  @override
  void dispose() {
    _store.removeListener(_syncActiveCarToController);
    _autoBridge.dispose();
    _driveController.dispose();
    _store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Car Noise',
      debugShowCheckedModeBanner: false,
      theme: StillTheme.build(),
      builder: (context, child) {
        return LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth > 540 && child != null) {
              return Container(
                color: const Color(0xFFE7E3DA),
                alignment: Alignment.center,
                child: Container(
                  constraints: const BoxConstraints(maxWidth: 460),
                  decoration: BoxDecoration(
                    border: Border.symmetric(
                      vertical: BorderSide(
                        color: StillColors.hairlineStrong.withValues(alpha: 0.7),
                      ),
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x18171715),
                        blurRadius: 32,
                        offset: Offset(0, 8),
                      ),
                    ],
                  ),
                  child: ClipRect(child: child),
                ),
              );
            }
            return child ?? const SizedBox.shrink();
          },
        );
      },
      home: StillShell(
        store: _store,
        driveController: _driveController,
      ),
    );
  }
}

class StillShell extends StatefulWidget {
  const StillShell({
    super.key,
    required this.store,
    required this.driveController,
  });

  final StillStore store;
  final DriveSensorController driveController;

  @override
  State<StillShell> createState() => _StillShellState();
}

class _StillShellState extends State<StillShell> {
  int _tabIndex = 0;
  bool _promptedFirstCar = false;

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_maybePromptFirstCar);
    _maybePromptFirstCar();
  }

  @override
  void dispose() {
    widget.store.removeListener(_maybePromptFirstCar);
    super.dispose();
  }

  void _maybePromptFirstCar() {
    if (_promptedFirstCar) return;
    if (!widget.store.isLoaded) return;
    if (widget.store.cars.isNotEmpty) {
      _promptedFirstCar = true;
      return;
    }
    _promptedFirstCar = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.store.cars.isNotEmpty) return;
      showAddCarDialog(context, widget.store, isFirstCar: true);
    });
  }

  void _jumpToDrive(CarProfile car) {
    widget.store.setActiveDriveCar(car.id);
    widget.driveController.syncCar(
      car,
      calibrationDb: widget.store.micCalibrationDb,
    );
    setState(() => _tabIndex = 0);
  }

  void _handleCarRemoved(CarProfile car) {
    if (widget.driveController.isRecording &&
        widget.store.activeDriveCar?.id == car.id) {
      widget.driveController.stop(discard: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.store, widget.driveController]),
      builder: (context, _) {
        return Scaffold(
          appBar: AppBar(
            toolbarHeight: 48,
            title: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Text(
                      'CAR NOISE',
                      style: StillTheme.monoStyle.copyWith(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.6,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'CABIN ACOUSTICS',
                      style: StillTheme.eyebrow(),
                    ),
                  ],
                ),
                if (widget.driveController.isRecording)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: StillColors.terracottaSoft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: StillColors.terracotta,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          '${widget.driveController.currentDb.toStringAsFixed(0)} dB',
                          style: StillTheme.monoStyle.copyWith(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: StillColors.terracotta,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            bottom: const PreferredSize(
              preferredSize: Size.fromHeight(1),
              child: Divider(height: 1, color: StillColors.hairline),
            ),
          ),
          body: IndexedStack(
            index: _tabIndex,
            children: [
              DriveScreen(
                store: widget.store,
                controller: widget.driveController,
              ),
              CompareScreen(store: widget.store),
              GarageScreen(
                store: widget.store,
                onDriveCar: _jumpToDrive,
                onCarRemoved: _handleCarRemoved,
              ),
            ],
          ),
          bottomNavigationBar: Container(
            decoration: const BoxDecoration(
              color: StillColors.surface,
              border: Border(
                top: BorderSide(color: StillColors.hairline, width: 1),
              ),
            ),
            child: SafeArea(
              top: false,
              child: SizedBox(
                height: 62,
                child: Row(
                  children: [
                    _EditorialNavItem(
                      label: 'DRIVE',
                      icon: Icons.radio_button_checked_rounded,
                      active: _tabIndex == 0,
                      onTap: () => setState(() => _tabIndex = 0),
                    ),
                    _EditorialNavItem(
                      label: 'COMPARE',
                      icon: Icons.show_chart_rounded,
                      active: _tabIndex == 1,
                      onTap: () => setState(() => _tabIndex = 1),
                    ),
                    _EditorialNavItem(
                      label: 'GARAGE',
                      icon: Icons.directions_car_outlined,
                      active: _tabIndex == 2,
                      onTap: () => setState(() => _tabIndex = 2),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _EditorialNavItem extends StatelessWidget {
  const _EditorialNavItem({
    required this.label,
    required this.icon,
    required this.active,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (active)
              Positioned(
                top: 0,
                child: Container(
                  width: 24,
                  height: 2,
                  decoration: BoxDecoration(
                    color: StillColors.terracotta,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 21,
                  color: active ? StillColors.ink : StillColors.inkMuted,
                ),
                const SizedBox(height: 3),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: active ? StillColors.ink : StillColors.inkMuted,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
