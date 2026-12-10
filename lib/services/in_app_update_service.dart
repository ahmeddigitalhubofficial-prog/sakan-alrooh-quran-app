import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/theme_manager.dart';
import 'cloud_sync_service.dart';
import 'device_ecosystem_service.dart';
import 'platform_service_hub.dart';

class InAppUpdateService {
  static final InAppUpdateService _instance = InAppUpdateService._internal();
  factory InAppUpdateService() => _instance;
  InAppUpdateService._internal();

  static const String _appleItunesLookupUrl = 'https://itunes.apple.com/lookup?id=6838852673';
  static const String _dismissedVersionKey = 'dismissed_store_update_version';
  static const String _dismissedAtKey = 'dismissed_store_update_at';
  static const Duration _dismissCooldown = Duration(hours: 48);

  AppUpdateInfo? _updateInfo;
  bool _isChecking = false;

  /// فحص ثابت سريع
  static Future<void> checkForUpdates(BuildContext context, {bool showNoUpdateToast = false}) =>
      _instance.checkForUpdate(context: context, showNoUpdateToast: showNoUpdateToast);

  /// فحص يدوي للمتجر مع إشعار المستخدم
  static Future<void> manualCheckForUpdate(BuildContext context) =>
      checkForUpdates(context, showNoUpdateToast: true);

  /// فحص تلقائي ذكي موجه بحسب بيئة المنصة
  Future<void> checkForUpdate({BuildContext? context, bool showNoUpdateToast = false}) async {
    if (_isChecking) return;
    _isChecking = true;

    try {
      final ecosystem = DeviceEcosystemService();

      // 1. للأجهزة التي لا تعمل بمتجر Google Play (Apple / Huawei):
      if (!ecosystem.isGoogle || !Platform.isAndroid || PlatformServiceHub.isCompileTimeApple || PlatformServiceHub.isCompileTimeHuawei) {
        await _checkNonGoogleStoreUpdate(context: context, showNoUpdateToast: showNoUpdateToast);
        return;
      }

      // 2. أجهزة Google Play (Android):
      _updateInfo = await InAppUpdate.checkForUpdate();

      if (_updateInfo?.updateAvailability == UpdateAvailability.updateAvailable) {
        // إذا كان التحديث مرن ومتاح، نقوم بطلب التحديث المرن في الخلفية
        if (_updateInfo!.flexibleUpdateAllowed) {
          await InAppUpdate.startFlexibleUpdate();
          // عند اكتمال التنزيل في الخلفية
          await InAppUpdate.completeFlexibleUpdate();
        } else if (_updateInfo!.immediateUpdateAllowed) {
          // إذا كان التحديث إجباري وفوري
          await InAppUpdate.performImmediateUpdate();
        }
      } else if (showNoUpdateToast && context != null && context.mounted) {
        _showUpToDateSnackBar(context);
      }
    } catch (e) {
      debugPrint('InAppUpdate check error (ignored on dev/local builds): $e');
      if (showNoUpdateToast && context != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'أنت على أحدث إصدار متاح حالياً.',
              style: GoogleFonts.cairo(color: Colors.white),
            ),
            backgroundColor: const Color(0xFF1E293B),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      _isChecking = false;
    }
  }

  /// فحص التحديثات لأجهزة Apple (iOS) و Huawei عبر Firestore + iTunes Lookup API
  Future<void> _checkNonGoogleStoreUpdate({
    BuildContext? context,
    required bool showNoUpdateToast,
  }) async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      final currentVersion = packageInfo.version;
      final platformKey = PlatformServiceHub.isApple ? 'apple' : 'huawei';

      String? targetVersion;
      String releaseNotes = '';
      bool isMandatory = false;

      // 1. فحص لوحة تحكم المالك (Firestore) أولاً للاستجابة الفورية أو التحديث الإجباري
      final remoteConfig = await CloudSyncService.getRemoteUpdateConfig(platformKey);
      if (remoteConfig != null) {
        final remoteVer = (remoteConfig['latest_version'] as String?)?.trim() ?? '';
        if (remoteVer.isNotEmpty && _isVersionNewer(remoteVer, currentVersion)) {
          targetVersion = remoteVer;
          releaseNotes = (remoteConfig['release_notes'] as String?)?.trim() ?? '';
          isMandatory = remoteConfig['is_mandatory'] == true;
        }
      }

      // 2. إذا لم يوجد تحديث في Firestore وكان الجهاز Apple، نفحص App Store تلقائياً عبر iTunes API
      if (targetVersion == null && PlatformServiceHub.isApple) {
        final itunesInfo = await _fetchAppleStoreInfo();
        if (itunesInfo != null) {
          final storeVersion = itunesInfo['version'] ?? '';
          if (storeVersion.isNotEmpty && _isVersionNewer(storeVersion, currentVersion)) {
            targetVersion = storeVersion;
            releaseNotes = itunesInfo['releaseNotes'] ?? '';
          }
        }
      }

      // 3. لا يوجد تحديث أحدث متاح
      if (targetVersion == null) {
        if (showNoUpdateToast && context != null && context.mounted) {
          _showUpToDateSnackBar(context);
        }
        return;
      }

      // 4. التحقق من فترة السماح للتحديثات الاختيارية في الفحص التلقائي
      if (!showNoUpdateToast && !isMandatory) {
        final prefs = await SharedPreferences.getInstance();
        final dismissedVer = prefs.getString(_dismissedVersionKey);
        final dismissedAtMs = prefs.getInt(_dismissedAtKey) ?? 0;
        if (dismissedVer == targetVersion && dismissedAtMs > 0) {
          final elapsed = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(dismissedAtMs));
          if (elapsed < _dismissCooldown) {
            return;
          }
        }
      }

      if (context != null && context.mounted) {
        await _showStoreUpdateDialog(
          context,
          newVersion: targetVersion,
          currentVersion: currentVersion,
          releaseNotes: releaseNotes,
          isMandatory: isMandatory,
        );
      }
    } catch (e) {
      debugPrint('Non-Google store update check error: $e');
      if (showNoUpdateToast && context != null && context.mounted) {
        _showUpToDateSnackBar(context);
      }
    }
  }

  /// جلب بيانات أحدث نسخة من App Store عبر iTunes Lookup API
  Future<Map<String, String>?> _fetchAppleStoreInfo() async {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 5);
    try {
      final uri = Uri.parse('$_appleItunesLookupUrl&t=${DateTime.now().millisecondsSinceEpoch}');
      final request = await client.getUrl(uri).timeout(const Duration(seconds: 5));
      final response = await request.close().timeout(const Duration(seconds: 5));
      if (response.statusCode != 200) return null;

      final body = await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 5));
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final results = decoded['results'];
        if (results is List && results.isNotEmpty && results.first is Map<String, dynamic>) {
          final item = results.first as Map<String, dynamic>;
          return {
            'version': (item['version'] as String?)?.trim() ?? '',
            'releaseNotes': (item['releaseNotes'] as String?)?.trim() ?? '',
          };
        }
      }
    } catch (e) {
      debugPrint('Apple iTunes Lookup error: $e');
    } finally {
      client.close(force: true);
    }
    return null;
  }

  /// مقارنة رقمية دقيقة للإصدارات (مثل 1.3.3 > 1.3.2)
  bool _isVersionNewer(String storeVersion, String currentVersion) {
    final storeParts = storeVersion
        .split('+')[0]
        .split('.')
        .map((e) => int.tryParse(e.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
    final currentParts = currentVersion
        .split('+')[0]
        .split('.')
        .map((e) => int.tryParse(e.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();

    final maxLen = storeParts.length > currentParts.length ? storeParts.length : currentParts.length;
    for (int i = 0; i < maxLen; i++) {
      final s = i < storeParts.length ? storeParts[i] : 0;
      final c = i < currentParts.length ? currentParts[i] : 0;
      if (s > c) return true;
      if (s < c) return false;
    }
    return false;
  }

  void _showUpToDateSnackBar(BuildContext context) {
    final palette = _resolveDialogPalette(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.check_circle_rounded, color: Colors.greenAccent),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'أنت تستخدم أحدث إصدار رسمي من التطبيق ✨',
                style: GoogleFonts.cairo(color: palette.textColor, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        backgroundColor: palette.backgroundColor,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: palette.accentColor.withValues(alpha: 0.35)),
        ),
      ),
    );
  }

  _UpdateDialogPalette _resolveDialogPalette(BuildContext context) {
    final systemIsDark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    AppTheme? appTheme;
    try {
      appTheme = Provider.of<AppThemeManager>(context, listen: false).currentTheme;
    } catch (_) {}

    if (appTheme != null) {
      // إذا كان الهاتف نفسه في الوضع الداكن بينما ثيم التطبيق فاتح، نستخدم خلفية داكنة متناسقة مع لون التمييز للثيم
      if (systemIsDark && !appTheme.isDark) {
        return _UpdateDialogPalette(
          isDark: true,
          backgroundColor: const Color(0xFF131D29),
          notesBoxColor: Colors.white.withValues(alpha: 0.06),
          accentColor: appTheme.accentColor,
          textColor: Colors.white,
          subtitleColor: Colors.white70,
          borderColor: appTheme.accentColor.withValues(alpha: 0.45),
        );
      }

      return _UpdateDialogPalette(
        isDark: appTheme.isDark,
        backgroundColor: appTheme.cardColor,
        notesBoxColor: appTheme.isDark
            ? Colors.black.withValues(alpha: 0.24)
            : appTheme.scaffoldBackgroundColor.withValues(alpha: 0.75),
        accentColor: appTheme.accentColor,
        textColor: appTheme.textColor,
        subtitleColor: appTheme.subtitleColor,
        borderColor: appTheme.accentColor.withValues(alpha: 0.45),
      );
    }

    if (systemIsDark) {
      return _UpdateDialogPalette(
        isDark: true,
        backgroundColor: const Color(0xFF0F2636),
        notesBoxColor: Colors.black.withValues(alpha: 0.25),
        accentColor: const Color(0xFFD4AF37),
        textColor: Colors.white,
        subtitleColor: Colors.white70,
        borderColor: const Color(0xFFD4AF37).withValues(alpha: 0.45),
      );
    }

    return _UpdateDialogPalette(
      isDark: false,
      backgroundColor: Colors.white,
      notesBoxColor: const Color(0xFFF3F6F9),
      accentColor: const Color(0xFF0F5A3E),
      textColor: const Color(0xFF1A202C),
      subtitleColor: const Color(0xFF4A5568),
      borderColor: const Color(0xFF0F5A3E).withValues(alpha: 0.3),
    );
  }

  Future<void> _showStoreUpdateDialog(
    BuildContext context, {
    required String newVersion,
    required String currentVersion,
    required String releaseNotes,
    required bool isMandatory,
  }) async {
    final storeName = PlatformServiceHub.currentStoreName;
    final storeIcon = PlatformServiceHub.isApple ? Icons.apple_rounded : Icons.storefront_rounded;
    final palette = _resolveDialogPalette(context);
    final buttonForeground = ThemeData.estimateBrightnessForColor(palette.accentColor) == Brightness.dark
        ? Colors.white
        : Colors.black;

    await showDialog<void>(
      context: context,
      barrierDismissible: !isMandatory,
      builder: (dialogCtx) {
        return PopScope(
          canPop: !isMandatory,
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              backgroundColor: palette.backgroundColor,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide(
                  color: palette.borderColor,
                  width: 1.4,
                ),
              ),
              contentPadding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: palette.accentColor.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.auto_awesome_rounded,
                      color: palette.accentColor,
                      size: 32,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    isMandatory ? 'تحديث إلزامي متاح الآن' : 'تحديث جديد متاح الآن ✨',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.cairo(
                      color: palette.textColor,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'الإصدار الجديد v$newVersion على $storeName (إصدارك الحالي v$currentVersion)',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.cairo(
                      color: palette.accentColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (releaseNotes.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(maxHeight: 150),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: palette.notesBoxColor,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: palette.textColor.withValues(alpha: 0.08),
                        ),
                      ),
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'ما الجديد في هذا التحديث:',
                              style: GoogleFonts.cairo(
                                color: palette.accentColor,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              releaseNotes,
                              style: GoogleFonts.cairo(
                                color: palette.textColor.withValues(alpha: 0.88),
                                fontSize: 12,
                                height: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: palette.accentColor,
                        foregroundColor: buttonForeground,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: Icon(storeIcon, size: 22),
                      label: Text(
                        'تحديث الآن ($storeName)',
                        style: GoogleFonts.cairo(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      onPressed: () async {
                        await PlatformServiceHub.openCurrentStoreListing();
                        if (!isMandatory && dialogCtx.mounted) {
                          Navigator.of(dialogCtx).pop();
                        }
                      },
                    ),
                  ),
                  if (!isMandatory) ...[
                    const SizedBox(height: 6),
                    TextButton(
                      onPressed: () async {
                        final prefs = await SharedPreferences.getInstance();
                        await prefs.setString(_dismissedVersionKey, newVersion);
                        await prefs.setInt(_dismissedAtKey, DateTime.now().millisecondsSinceEpoch);
                        if (dialogCtx.mounted) {
                          Navigator.of(dialogCtx).pop();
                        }
                      },
                      child: Text(
                        'تذكيري لاحقاً',
                        style: GoogleFonts.cairo(
                          color: palette.subtitleColor,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _UpdateDialogPalette {
  final bool isDark;
  final Color backgroundColor;
  final Color notesBoxColor;
  final Color accentColor;
  final Color textColor;
  final Color subtitleColor;
  final Color borderColor;

  const _UpdateDialogPalette({
    required this.isDark,
    required this.backgroundColor,
    required this.notesBoxColor,
    required this.accentColor,
    required this.textColor,
    required this.subtitleColor,
    required this.borderColor,
  });
}
