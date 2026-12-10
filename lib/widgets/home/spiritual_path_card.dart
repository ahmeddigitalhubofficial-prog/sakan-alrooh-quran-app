// ignore_for_file: deprecated_member_use

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import '../../core/localization/app_translations.dart';
import '../../models/task_manager.dart';
import '../../models/theme_manager.dart';
import '../../screens/fasting_tracker_screen.dart';
import '../../screens/khatma_planner_screen.dart';
import '../../screens/quran_index_screen.dart';
import '../../screens/ward_tracker_screen.dart';
import '../../services/seasonal_companion_service.dart';

class SpiritualPathCard extends StatefulWidget {
  final AppTheme theme;

  const SpiritualPathCard({
    super.key,
    required this.theme,
  });

  @override
  State<SpiritualPathCard> createState() => _SpiritualPathCardState();
}

class _SpiritualPathCardState extends State<SpiritualPathCard> {
  final SeasonalCompanionService _companion = SeasonalCompanionService();
  bool _expanded = false;
  bool _showKhalwaDuas = false;

  @override
  void initState() {
    super.initState();
    _companion.addListener(_onChanged);
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _companion.removeListener(_onChanged);
    super.dispose();
  }

  String _levelLabel(BuildContext context, SpiritualPathLevel level) {
    switch (level) {
      case SpiritualPathLevel.gentle:
        return context.tr('sp_level_gentle');
      case SpiritualPathLevel.balanced:
        return context.tr('sp_level_balanced');
      case SpiritualPathLevel.high:
        return context.tr('sp_level_high');
    }
  }

  String _levelSummary(
    BuildContext context,
    SpiritualPathLevel level,
    bool isLightDay,
  ) {
    if (isLightDay) return context.tr('sp_summary_light');
    switch (level) {
      case SpiritualPathLevel.gentle:
        return context.tr('sp_summary_gentle');
      case SpiritualPathLevel.balanced:
        return context.tr('sp_summary_balanced');
      case SpiritualPathLevel.high:
        return context.tr('sp_summary_high');
    }
  }

  Future<void> _confirmAndSwitchLevel(SpiritualPathLevel targetLevel) async {
    if (!_companion.isLightDay && _companion.pathLevel == targetLevel) return;

    final theme = widget.theme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.cardColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18.r),
        ),
        title: Text(
          context.tr('sp_dialog_title'),
          style: GoogleFonts.cairo(
            color: theme.textColor,
            fontWeight: FontWeight.bold,
            fontSize: 15.sp,
          ),
        ),
        content: Text(
          '${context.tr('sp_dialog_body_prefix')} «${_levelLabel(context, targetLevel)}»?\n\n${context.tr('sp_dialog_body_suffix')}',
          style: GoogleFonts.cairo(
            color: theme.subtitleColor,
            fontSize: 12.5.sp,
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              context.tr('sp_cancel'),
              style: GoogleFonts.cairo(color: theme.subtitleColor),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: theme.accentColor,
              foregroundColor: Colors.black,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10.r),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              context.tr('sp_confirm'),
              style: GoogleFonts.cairo(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      if (_companion.isLightDay) {
        await _companion.toggleLightDay();
      }
      await _companion.setPathLevel(targetLevel);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${context.tr('sp_switched_toast')} «${_levelLabel(context, targetLevel)}» ✨',
              style: GoogleFonts.cairo(fontWeight: FontWeight.bold),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final taskManager = Provider.of<SpiritualTaskManager>(context);
    final todayTasks = taskManager.todayTasks;
    final wardDone = todayTasks.where((t) => t.isCompleted).length;
    final wardTotal = todayTasks.length;

    return Container(
      padding: EdgeInsets.all(14.w),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(20.r),
        border: Border.all(
          color: theme.accentColor.withOpacity(0.22),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.06),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _expanded = !_expanded);
            },
            borderRadius: BorderRadius.circular(14.r),
            child: Row(
              children: [
                Container(
                  padding: EdgeInsets.all(8.w),
                  decoration: BoxDecoration(
                    color: theme.accentColor.withOpacity(0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Text('🌱', style: TextStyle(fontSize: 18.sp)),
                ),
                SizedBox(width: 10.w),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.tr('sp_title'),
                        style: GoogleFonts.cairo(
                          color: theme.textColor,
                          fontSize: 13.5.sp,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        _companion.isLightDay
                            ? '${context.tr('sp_light_day_short')} • ${context.tr('sp_ward_label')}: $wardDone/$wardTotal'
                            : '${_levelLabel(context, _companion.pathLevel)} • ${context.tr('sp_ward_label')}: $wardDone/$wardTotal',
                        style: GoogleFonts.cairo(
                          color: theme.subtitleColor,
                          fontSize: 11.sp,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  _expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: theme.accentColor,
                ),
              ],
            ),
          ),
          if (_expanded) ...[
            SizedBox(height: 12.h),
            Text(
              context.tr('sp_choose_hint'),
              style: GoogleFonts.cairo(
                color: theme.subtitleColor,
                fontSize: 11.sp,
              ),
            ),
            SizedBox(height: 8.h),
            Wrap(
              spacing: 6.w,
              runSpacing: 6.h,
              children: [
                ...SpiritualPathLevel.values.map((level) {
                  final selected =
                      !_companion.isLightDay && _companion.pathLevel == level;
                  return GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      _confirmAndSwitchLevel(level);
                    },
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: 10.w,
                        vertical: 5.h,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? theme.accentColor
                            : theme.accentColor.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(12.r),
                      ),
                      child: Text(
                        _levelLabel(context, level),
                        style: GoogleFonts.cairo(
                          color: selected ? Colors.black : theme.textColor,
                          fontSize: 11.sp,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  );
                }),
                GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    _companion.toggleLightDay();
                  },
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: 10.w,
                      vertical: 5.h,
                    ),
                    decoration: BoxDecoration(
                      color: _companion.isLightDay
                          ? Colors.tealAccent.withOpacity(0.25)
                          : Colors.white.withOpacity(0.06),
                      borderRadius: BorderRadius.circular(12.r),
                      border: Border.all(
                        color: _companion.isLightDay
                            ? Colors.tealAccent
                            : theme.subtitleColor.withOpacity(0.25),
                      ),
                    ),
                    child: Text(
                      context.tr('sp_light_day_btn'),
                      style: GoogleFonts.cairo(
                        color: _companion.isLightDay
                            ? Colors.tealAccent
                            : theme.subtitleColor,
                        fontSize: 11.sp,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 10.h),
            Container(
              padding: EdgeInsets.all(11.w),
              decoration: BoxDecoration(
                color: theme.accentColor.withOpacity(0.08),
                borderRadius: BorderRadius.circular(14.r),
                border: Border.all(color: theme.accentColor.withOpacity(0.22)),
              ),
              child: Text(
                _levelSummary(
                  context,
                  _companion.pathLevel,
                  _companion.isLightDay,
                ),
                style: GoogleFonts.cairo(
                  color: theme.textColor,
                  fontSize: 11.5.sp,
                  height: 1.5,
                ),
              ),
            ),
            SizedBox(height: 10.h),
            // أزرار الوصول السريع للعبادات المترابطة
            Wrap(
              spacing: 8.w,
              runSpacing: 6.h,
              children: [
                _buildQuickLink(
                  label: '${context.tr('sp_link_ward')} ($wardDone/$wardTotal) ✅',
                  theme: theme,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const WardTrackerScreen(),
                    ),
                  ),
                ),
                _buildQuickLink(
                  label: context.tr('sp_link_quran'),
                  theme: theme,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const QuranIndexScreen(),
                    ),
                  ),
                ),
                _buildQuickLink(
                  label: context.tr('sp_link_khatma'),
                  theme: theme,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const KhatmaPlannerScreen(),
                    ),
                  ),
                ),
                _buildQuickLink(
                  label: context.tr('sp_link_fasting'),
                  theme: theme,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const FastingTrackerScreen(),
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 10.h),
            // عبادة السر الأسبوعية (بينك وبين الله فقط)
            Builder(
              builder: (context) {
                final deed = _companion.currentSecretDeed;
                final secretDone = _companion.secretDeedDoneThisWeek;
                return GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    _companion.toggleSecretDeedDone();
                  },
                  child: Container(
                    padding: EdgeInsets.all(12.w),
                    decoration: BoxDecoration(
                      color: secretDone
                          ? const Color(0xFF0E3B2E).withOpacity(0.55)
                          : Colors.black.withOpacity(0.14),
                      borderRadius: BorderRadius.circular(14.r),
                      border: Border.all(
                        color: secretDone
                            ? const Color(0xFFFFD700).withOpacity(0.45)
                            : theme.accentColor.withOpacity(0.2),
                      ),
                    ),
                    child: Row(
                      children: [
                        Text('🤍', style: TextStyle(fontSize: 18.sp)),
                        SizedBox(width: 10.w),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${context.tr('sp_secret_deed_prefix')} ${deed['title']}',
                                style: GoogleFonts.cairo(
                                  color: theme.textColor,
                                  fontSize: 11.5.sp,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              SizedBox(height: 2.h),
                              Text(
                                deed['desc'] ?? '',
                                style: GoogleFonts.cairo(
                                  color: theme.subtitleColor,
                                  fontSize: 10.5.sp,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          secretDone
                              ? Icons.check_circle_rounded
                              : Icons.radio_button_unchecked_rounded,
                          color: secretDone
                              ? const Color(0xFFFFD700)
                              : theme.subtitleColor,
                          size: 20.sp,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            SizedBox(height: 8.h),
            // خلوة الأسحار (اختيارية)
            Container(
              padding: EdgeInsets.all(12.w),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.14),
                borderRadius: BorderRadius.circular(14.r),
                border: Border.all(color: Colors.white10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text('🌌', style: TextStyle(fontSize: 16.sp)),
                      SizedBox(width: 8.w),
                      Expanded(
                        child: Text(
                          context.tr('sp_khalwa_title'),
                          style: GoogleFonts.cairo(
                            color: theme.textColor,
                            fontSize: 11.5.sp,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      Switch.adaptive(
                        value: _companion.khalwaReminderEnabled,
                        activeColor: theme.accentColor,
                        onChanged: (val) => _companion.setKhalwaReminder(val),
                      ),
                    ],
                  ),
                  GestureDetector(
                    onTap: () =>
                        setState(() => _showKhalwaDuas = !_showKhalwaDuas),
                    child: Text(
                      _showKhalwaDuas
                          ? context.tr('sp_khalwa_hide')
                          : context.tr('sp_khalwa_show'),
                      style: GoogleFonts.cairo(
                        color: theme.accentColor,
                        fontSize: 11.sp,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (_showKhalwaDuas) ...[
                    SizedBox(height: 8.h),
                    ...SeasonalCompanionService.khalwaDuas.map(
                      (d) => Padding(
                        padding: EdgeInsets.only(bottom: 8.h),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              d['title']!,
                              style: GoogleFonts.cairo(
                                color: theme.accentColor,
                                fontSize: 11.sp,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              d['text']!,
                              style: GoogleFonts.amiri(
                                color: theme.textColor,
                                fontSize: 14.5.sp,
                                height: 1.55,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildQuickLink({
    required String label,
    required AppTheme theme,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 10.w, vertical: 6.h),
        decoration: BoxDecoration(
          color: theme.accentColor.withOpacity(0.14),
          borderRadius: BorderRadius.circular(12.r),
          border: Border.all(color: theme.accentColor.withOpacity(0.35)),
        ),
        child: Text(
          label,
          style: GoogleFonts.cairo(
            color: theme.textColor,
            fontSize: 11.sp,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }
}
