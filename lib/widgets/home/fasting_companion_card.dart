// ignore_for_file: deprecated_member_use

import 'dart:async';
import 'package:adhan/adhan.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/helpers/app_lifecycle_helper.dart';
import '../../core/localization/app_translations.dart';
import '../../models/theme_manager.dart';
import '../../screens/fasting_tracker_screen.dart';
import '../../services/prayer_service.dart';
import '../../services/seasonal_companion_service.dart';
import '../../services/world_location_service.dart';

class FastingCompanionCard extends StatefulWidget {
  final AppTheme theme;

  const FastingCompanionCard({
    super.key,
    required this.theme,
  });

  @override
  State<FastingCompanionCard> createState() => _FastingCompanionCardState();
}

class _FastingCompanionCardState extends State<FastingCompanionCard>
    with WidgetsBindingObserver {
  final SeasonalCompanionService _companion = SeasonalCompanionService();
  Timer? _timer;
  Coordinates? _coordinates;
  bool _showDuas = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _companion.addListener(_onCompanionChanged);
    _loadCoordinates();
    _syncTimer();
  }

  Future<void> _loadCoordinates() async {
    final coords = await WorldLocationService.getSavedCoordinates();
    if (mounted) {
      setState(() {
        _coordinates = coords;
      });
    }
  }

  void _onCompanionChanged() {
    _syncTimer();
    if (mounted) setState(() {});
  }

  void _syncTimer() {
    if (!_companion.isFastingToday || AppLifecycleHelper.isBackground) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    if (_timer != null && _timer!.isActive) return;

    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_companion.isFastingToday || AppLifecycleHelper.isBackground) {
        _timer?.cancel();
        _timer = null;
        return;
      }
      setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncTimer();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _companion.removeListener(_onCompanionChanged);
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }

  String _formatCountdown(BuildContext context, Duration d) {
    if (d.isNegative) return context.tr('fasting_iftar_time_reached');
    final h = d.inHours.toString().padLeft(2, '0');
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final isFasting = _companion.isFastingToday;

    Duration? remainingToIftar;
    if (isFasting && _coordinates != null) {
      final now = DateTime.now();
      final times = PrayerService.getPrayerTimes(_coordinates!, now);
      remainingToIftar = times.maghrib.difference(now);
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      padding: EdgeInsets.all(14.w),
      decoration: BoxDecoration(
        gradient: isFasting
            ? const LinearGradient(
                colors: [Color(0xFF0E3B2E), Color(0xFF162A4A)],
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
              )
            : null,
        color: isFasting ? null : theme.cardColor,
        borderRadius: BorderRadius.circular(20.r),
        border: Border.all(
          color: isFasting
              ? const Color(0xFFFFD700).withOpacity(0.45)
              : theme.accentColor.withOpacity(0.2),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.08),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: EdgeInsets.all(8.w),
                decoration: BoxDecoration(
                  color: (isFasting ? const Color(0xFFFFD700) : theme.accentColor)
                      .withOpacity(0.15),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  isFasting ? '🌙' : '🌿',
                  style: TextStyle(fontSize: 18.sp),
                ),
              ),
              SizedBox(width: 10.w),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isFasting ? context.tr('fasting_comp_on') : context.tr('fasting_comp_off'),
                      style: GoogleFonts.cairo(
                        color: isFasting ? Colors.white : theme.textColor,
                        fontSize: 13.5.sp,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      isFasting
                          ? context.tr('fasting_comp_on_sub')
                          : context.tr('fasting_comp_off_sub'),
                      style: GoogleFonts.cairo(
                        color: isFasting ? Colors.white70 : theme.subtitleColor,
                        fontSize: 11.sp,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: 8.w),
              GestureDetector(
                onTap: () {
                  HapticFeedback.lightImpact();
                  _companion.toggleFastingToday();
                },
                child: Container(
                  padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 7.h),
                  decoration: BoxDecoration(
                    color: isFasting
                        ? Colors.white.withOpacity(0.16)
                        : theme.accentColor,
                    borderRadius: BorderRadius.circular(14.r),
                    border: isFasting
                        ? Border.all(color: Colors.white30)
                        : null,
                  ),
                  child: Text(
                    isFasting ? context.tr('fasting_btn_cancel') : context.tr('fasting_btn_today'),
                    style: GoogleFonts.cairo(
                      color: isFasting ? Colors.white : Colors.black,
                      fontSize: 11.5.sp,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (isFasting) ...[
            SizedBox(height: 12.h),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 12.w, vertical: 10.h),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.22),
                borderRadius: BorderRadius.circular(14.r),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.nights_stay_rounded, color: Color(0xFFFFD700), size: 20),
                  SizedBox(width: 8.w),
                  Expanded(
                    child: Text(
                      remainingToIftar == null
                          ? context.tr('fasting_enable_loc')
                          : (remainingToIftar.isNegative
                              ? context.tr('fasting_iftar_now')
                              : context.tr('fasting_remaining_iftar')),
                      style: GoogleFonts.cairo(
                        color: Colors.white,
                        fontSize: 12.sp,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (remainingToIftar != null && !remainingToIftar.isNegative)
                    Text(
                      _formatCountdown(context, remainingToIftar),
                      style: GoogleFonts.cairo(
                        color: const Color(0xFFFFD700),
                        fontSize: 14.sp,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(height: 10.h),
            Text(
              _companion.todayFastingReflection,
              style: GoogleFonts.cairo(
                color: Colors.white.withOpacity(0.9),
                fontSize: 11.5.sp,
                height: 1.5,
              ),
            ),
            SizedBox(height: 10.h),
            Wrap(
              spacing: 8.w,
              runSpacing: 6.h,
              children: [
                _buildOptionChip(
                  label: _showDuas ? context.tr('fasting_hide_duas') : context.tr('fasting_show_duas'),
                  active: _showDuas,
                  onTap: () => setState(() => _showDuas = !_showDuas),
                ),
                _buildOptionChip(
                  label: context.tr('fasting_pre_maghrib_10'),
                  active: _companion.iftarReminderEnabled,
                  onTap: () => _companion.setIftarReminder(!_companion.iftarReminderEnabled),
                ),
                _buildOptionChip(
                  label: context.tr('fasting_suhoor_rem'),
                  active: _companion.suhoorReminderEnabled,
                  onTap: () => _companion.setSuhoorReminder(!_companion.suhoorReminderEnabled),
                ),
                _buildOptionChip(
                  label: context.tr('fasting_history_btn'),
                  active: false,
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const FastingTrackerScreen()),
                    );
                  },
                ),
              ],
            ),
            if (_showDuas) ...[
              SizedBox(height: 10.h),
              ...SeasonalCompanionService.fastingDuas.map(
                (dua) => Container(
                  margin: EdgeInsets.only(bottom: 8.h),
                  padding: EdgeInsets.all(10.w),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(12.r),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        dua['title']!,
                        style: GoogleFonts.cairo(
                          color: const Color(0xFFFFD700),
                          fontSize: 11.5.sp,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(height: 4.h),
                      Text(
                        dua['text']!,
                        style: GoogleFonts.amiri(
                          color: Colors.white,
                          fontSize: 15.sp,
                          height: 1.6,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildOptionChip({
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 5.h),
        decoration: BoxDecoration(
          color: active
              ? const Color(0xFFFFD700).withOpacity(0.22)
              : Colors.white.withOpacity(0.08),
          borderRadius: BorderRadius.circular(12.r),
          border: Border.all(
            color: active ? const Color(0xFFFFD700) : Colors.white24,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.cairo(
            color: active ? const Color(0xFFFFD700) : Colors.white70,
            fontSize: 11.sp,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
