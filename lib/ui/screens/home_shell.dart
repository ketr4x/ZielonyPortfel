import 'package:flutter/material.dart';

import '../../state/wallet_controller.dart';
import 'cards_screen.dart';
import 'checkout_screen.dart';
import 'promo_codes_screen.dart';
import 'settings_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.controller});

  final WalletController controller;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final pendingCodes = widget.controller.promoCodes
            .where((c) => c.status.dbValue == 'pending')
            .length;

        return Scaffold(
          body: IndexedStack(
            index: _tabIndex,
            children: [
              CardsScreen(controller: widget.controller),
              PromoCodesScreen(controller: widget.controller),
              CheckoutScreen(
                controller: widget.controller,
                isActiveTab: _tabIndex == 2,
              ),
              SettingsScreen(controller: widget.controller),
            ],
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: _tabIndex,
            onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.credit_card_outlined),
                selectedIcon: Icon(Icons.credit_card),
                label: 'Karty',
              ),
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: pendingCodes > 0,
                  label: Text('$pendingCodes'),
                  child: const Icon(Icons.confirmation_number_outlined),
                ),
                selectedIcon: Badge(
                  isLabelVisible: pendingCodes > 0,
                  label: Text('$pendingCodes'),
                  child: const Icon(Icons.confirmation_number),
                ),
                label: 'Kody',
              ),
              const NavigationDestination(
                icon: Icon(Icons.qr_code_2_outlined),
                selectedIcon: Icon(Icons.qr_code_2),
                label: 'Kasa',
              ),
              const NavigationDestination(
                icon: Icon(Icons.settings_outlined),
                selectedIcon: Icon(Icons.settings),
                label: 'Ustawienia',
              ),
            ],
          ),
        );
      },
    );
  }
}
