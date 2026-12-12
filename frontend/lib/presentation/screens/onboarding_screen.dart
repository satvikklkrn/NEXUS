import 'package:flutter/material.dart';

import '../../core/app_theme.dart';
import '../widgets/fintech_widgets.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.onComplete});

  final VoidCallback onComplete;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _pageIndex = 0;

  static const _slides = [
    _OnboardingSlide(
      icon: Icons.cloud_off_rounded,
      title: 'Offline-First Billing & Ledger',
      description:
          'Record sales, expenses, and customer credit even without internet. Your store never stops when connectivity drops.',
      badge: 'Works Anywhere',
    ),
    _OnboardingSlide(
      icon: Icons.people_alt_rounded,
      title: 'Smart Customer Khata',
      description:
          'Track every customer balance, partial payments, and credit history with transparent, tamper-safe records.',
      badge: 'Customer Credit',
    ),
    _OnboardingSlide(
      icon: Icons.inventory_2_rounded,
      title: 'Real-Time Inventory Control',
      description:
          'Monitor stock quantities, get automatic low-stock alerts, and adjust inventory right from your phone or browser.',
      badge: 'Stock Alerts',
    ),
    _OnboardingSlide(
      icon: Icons.sync_rounded,
      title: 'Trusted Cloud Synchronization',
      description:
          'Pending transactions queue safely and synchronize automatically when online, with duplicate protection and conflict checks.',
      badge: 'Sync it, Trust it....',
    ),
  ];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _next() {
    if (_pageIndex < _slides.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeInOut,
      );
    } else {
      widget.onComplete();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLast = _pageIndex == _slides.length - 1;

    return Scaffold(
      backgroundColor: VyaPoraTheme.surfaceBg,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const VyaPoraLogo(size: 36),
                      TextButton(
                        onPressed: widget.onComplete,
                        child: const Text('Skip'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Expanded(
                    child: Card(
                      child: PageView.builder(
                        controller: _pageController,
                        itemCount: _slides.length,
                        onPageChanged: (i) => setState(() => _pageIndex = i),
                        itemBuilder: (context, index) {
                          final slide = _slides[index];
                          return Padding(
                            padding: const EdgeInsets.all(28),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(20),
                                  decoration: BoxDecoration(
                                    color: VyaPoraTheme.primaryNavy
                                        .withValues(alpha: 0.08),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    slide.icon,
                                    size: 48,
                                    color: VyaPoraTheme.primaryNavy,
                                  ),
                                ),
                                const SizedBox(height: 20),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: VyaPoraTheme.accentTeal
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    slide.badge,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: VyaPoraTheme.accentTeal,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  slide.title,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w800,
                                    color: VyaPoraTheme.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  slide.description,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 14.5,
                                    height: 1.5,
                                    color: VyaPoraTheme.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(
                      _slides.length,
                      (index) => AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        margin: const EdgeInsets.symmetric(horizontal: 4),
                        width: _pageIndex == index ? 24 : 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: _pageIndex == index
                              ? VyaPoraTheme.primaryNavy
                              : VyaPoraTheme.borderGrey,
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _next,
                      child: Text(isLast ? 'Open Dashboard' : 'Continue'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OnboardingSlide {
  const _OnboardingSlide({
    required this.icon,
    required this.title,
    required this.description,
    required this.badge,
  });

  final IconData icon;
  final String title;
  final String description;
  final String badge;
}

