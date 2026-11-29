import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'home_screen.dart';
import 'khata_screen.dart';
import 'munim_screen.dart';
import 'payments_screen.dart';
import 'profile_screen.dart';

/// Lets any screen jump to another tab.
class ShellNav extends InheritedWidget {
  final void Function(int) go;
  const ShellNav({super.key, required this.go, required super.child});

  static ShellNav? of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<ShellNav>();

  @override
  bool updateShouldNotify(ShellNav old) => false;
}

class Shell extends StatefulWidget {
  final int initialIndex;
  const Shell({super.key, this.initialIndex = 0});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late int _index = widget.initialIndex;

  final _pages = const [
    HomeScreen(),
    PaymentsScreen(),
    MunimScreen(),
    KhataScreen(),
    ProfileScreen(),
  ];

  void _go(int i) => setState(() => _index = i);

  @override
  Widget build(BuildContext context) {
    final unread = context.select<AppState, int>(
      (s) => s.actions.where((a) => a.status == ActionStatus.escalated).length,
    );

    return ShellNav(
      go: _go,
      child: Scaffold(
        body: IndexedStack(index: _index, children: _pages),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            border: const Border(top: BorderSide(color: AppColors.line)),
            boxShadow: [
              BoxShadow(
                color: AppColors.navy.withValues(alpha: .06),
                blurRadius: 16,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: 66,
              child: Row(
                children: [
                  _tab(0, Icons.home_rounded, Icons.home_outlined, 'Home'),
                  _tab(1, Icons.receipt_long_rounded, Icons.receipt_long_outlined, 'Payments'),
                  _munimTab(unread),
                  _tab(3, Icons.menu_book_rounded, Icons.menu_book_outlined, 'Khata'),
                  _tab(4, Icons.person_rounded, Icons.person_outline_rounded, 'Profile'),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _tab(int i, IconData active, IconData idle, String label) {
    final on = _index == i;
    return Expanded(
      child: InkWell(
        onTap: () => _go(i),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(on ? active : idle,
                size: 23, color: on ? AppColors.navy : AppColors.inkFaint),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: on ? FontWeight.w800 : FontWeight.w600,
                color: on ? AppColors.navy : AppColors.inkFaint,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _munimTab(int badge) {
    final on = _index == 2;
    return Expanded(
      child: InkWell(
        onTap: () => _go(2),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  padding: EdgeInsets.all(on ? 3 : 2),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: on ? AppColors.munim : Colors.transparent,
                      width: 2,
                    ),
                  ),
                  child: MunimAvatar(size: on ? 28 : 26, active: on),
                ),
                if (badge > 0)
                  Positioned(
                    right: -3,
                    top: -2,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: AppColors.danger,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      child: Text('$badge',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.w800)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              'Munim',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: on ? FontWeight.w800 : FontWeight.w700,
                color: on ? AppColors.munim : AppColors.inkFaint,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
