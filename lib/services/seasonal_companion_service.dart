import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/localization/app_translations.dart';
import '../models/task_manager.dart';
import 'cloud_sync_service.dart';
import 'notification_service.dart';
import 'prayer_service.dart';
import 'world_location_service.dart';

enum SpiritualPathLevel {
  gentle,   // مسار الخطوة الهادئة
  balanced, // مسار السقي المتوازن
  high,     // مسار الهمة والنفحات
}

class SpiritualPathItem {
  final String id;
  final String title;
  final String subtitle;
  final String emoji;

  const SpiritualPathItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.emoji,
  });
}

/// خدمة الرفيق الموسمي (رفيق الصائم + مساري الإيماني الاختياري)
class SeasonalCompanionService extends ChangeNotifier {
  static final SeasonalCompanionService _instance = SeasonalCompanionService._internal();
  factory SeasonalCompanionService() => _instance;
  SeasonalCompanionService._internal() {
    load();
  }

  static const String _fastingHistoryKey = 'fasting_history_days';
  static const String _iftarReminderKey = 'companion_iftar_reminder_enabled';
  static const String _suhoorReminderKey = 'companion_suhoor_reminder_enabled';
  static const String _khalwaReminderKey = 'companion_khalwa_reminder_enabled';
  static const String _secretDeedPrefix = 'companion_secret_deed_';
  static const String _pathLevelKey = 'spiritual_path_level';
  static const String _lightDayPrefix = 'spiritual_path_light_';
  static const String _completedPrefix = 'spiritual_path_done_';

  static const int _iftarNotifId = 7101;
  static const int _suhoorNotifId = 7102;
  static const int _khalwaNotifId = 7103;

  bool _loaded = false;
  bool get loaded => _loaded;

  bool _isFastingToday = false;
  bool get isFastingToday => _isFastingToday;

  bool _iftarReminderEnabled = true;
  bool get iftarReminderEnabled => _iftarReminderEnabled;

  bool _suhoorReminderEnabled = false;
  bool get suhoorReminderEnabled => _suhoorReminderEnabled;

  bool _khalwaReminderEnabled = false;
  bool get khalwaReminderEnabled => _khalwaReminderEnabled;

  bool _secretDeedDoneThisWeek = false;
  bool get secretDeedDoneThisWeek => _secretDeedDoneThisWeek;

  SpiritualPathLevel _pathLevel = SpiritualPathLevel.gentle;
  SpiritualPathLevel get pathLevel => _pathLevel;

  bool _isLightDay = false;
  bool get isLightDay => _isLightDay;

  Set<String> _completedIdsToday = {};
  Set<String> get completedIdsToday => _completedIdsToday;

  String get _todayKey => DateFormat('yyyy-MM-dd').format(DateTime.now());

  String get _currentWeekKey {
    final now = DateTime.now();
    final dayOfYear = int.tryParse(DateFormat('D').format(now)) ?? 1;
    final week = ((dayOfYear - 1) ~/ 7) + 1;
    return '${now.year}_$week';
  }

  static const List<Map<String, String>> khalwaDuas = [
    {
      'title': 'سيد الاستغفار في الأسحار',
      'text': 'اللَّهُمَّ أَنْتَ رَبِّي لَا إِلَهَ إِلَّا أَنْتَ، خَلَقْتَنِي وَأَنَا عَبْدُكَ، وَأَنَا عَلَى عَهْدِكَ وَوَعْدِكَ مَا اسْتَطَعْتُ، أَعُوذُ بِكَ مِنْ شَرِّ مَا صَنَعْتُ، أَبُوءُ لَكَ بِنِعْمَتِكَ عَلَيَّ، وَأَبُوءُ بِذَنْبِي فَاغْفِرْ لِي فَإِنَّهُ لَا يَغْفِرُ الذُّنُوبَ إِلَّا أَنْتَ.',
    },
    {
      'title': 'مناجاة جوف الليل',
      'text': 'اللَّهُمَّ إِنِّي أَسْأَلُكَ حُبَّكَ، وَحُبَّ مَنْ يُحِبُّكَ، وَحُبَّ عَمَلٍ يُقَرِّبُنِي إِلَى حُبِّكَ، وَأَنْ تَجْعَلَ فِي قَلْبِي نُوراً وَسَكِينَةً.',
    },
  ];

  static const List<Map<String, String>> secretDeeds = [
    {
      'title': 'دعوةٌ صادقة بظهر الغيب 🤲',
      'desc': 'اختر شخصاً مهموماً أو مريضاً وادعُ له بصدق دون أن يعلم، فلك بمثلها.',
    },
    {
      'title': 'صدقةُ سرٍّ خفية 🤍',
      'desc': 'أخرج شيئاً يسيراً لا يعلم به أحد إلا الله، بنية تفريج كربة أو دفع بلاء.',
    },
    {
      'title': 'عفوٌ وصفحٌ لوجه الله 🕊️',
      'desc': 'سامح في قلبك من أساء إليك طلباً لمغفرة الله ورحمته في الأشهر الحرم.',
    },
    {
      'title': 'صلةُ رحمٍ منقطعة 🌿',
      'desc': 'أرسل رسالة دافئة أو اتصل بقريب لم تتواصل معه منذ مدة.',
    },
    {
      'title': 'إدخال سرورٍ بصمت ✨',
      'desc': 'أدخل السعادة على والديك أو أهل بيتك بكلمة طيبة أو خدمة غير منتظرة.',
    },
    {
      'title': 'سقيا ماءٍ أو إطعامٌ يسير 💧',
      'desc': 'قدّم شربة ماء أو طعاماً يسيراً لمحتاج أو عامل بنية خالصة لله.',
    },
  ];

  Map<String, String> get currentSecretDeed {
    final now = DateTime.now();
    final dayOfYear = int.tryParse(DateFormat('D').format(now)) ?? 1;
    final week = ((dayOfYear - 1) ~/ 7);
    return secretDeeds[week % secretDeeds.length];
  }

  static const List<String> fastingReflections = [
    '«من صام يوماً في سبيل الله باعد الله وجهه عن النار سبعين خريفاً» — احتسب صيامك اليوم خالصاً لله.',
    'الصيام في الأشهر الحرم تربيةٌ للقلب وتهيئةٌ للروح قبل دخول شهر رمضان المبارك.',
    'للصائم فرحتان: فرحةٌ عند فطره، وفرحةٌ عند لقاء ربه.. اجعل لسانك رطباً بذكر الله.',
    'أجمل ما في صيامك اليوم حفظ اللسان، وجبر الخواطر، وصدقةٌ خفية لا يعلمها إلا الله.',
    'تذكّر أن للصائم عند فطره دعوةً لا تُرد؛ اجمع همومك وأمنياتك وارفعها إلى الله قبل الغروب.',
  ];

  static const List<Map<String, String>> fastingDuas = [
    {
      'title': 'دعاء الإفطار المأثور',
      'text': 'ذَهَبَ الظَّمَأُ وَابْتَلَّتِ الْعُرُوقُ، وَثَبَتَ الْأَجْرُ إِنْ شَاءَ اللَّهُ.',
    },
    {
      'title': 'دعاء قبل الغروب (وقت الاستجابة)',
      'text': 'اللَّهُمَّ إِنِّي أَسْأَلُكَ بِرَحْمَتِكَ الَّتِي وَسِعَتْ كُلَّ شَيْءٍ أَنْ تَغْفِرَ لِي، وَتُبَارِكَ لَنَا فِي رَجَبَ وَشَعْبَانَ، وَتُبَلِّغَنَا رَمَضَانَ.',
    },
    {
      'title': 'دعاء القبول والسكينة',
      'text': 'اللَّهُمَّ لَكَ صُمْتُ، وَعَلَى رِزْقِكَ أَفْطَرْتُ، فَتَقَبَّلْ مِنِّي إِنَّكَ أَنْتَ السَّمِيعُ الْعَلِيمُ.',
    },
  ];

  String get todayFastingReflection {
    final dayOfYear = int.tryParse(DateFormat('D').format(DateTime.now())) ?? 0;
    return fastingReflections[dayOfYear % fastingReflections.length];
  }

  List<SpiritualPathItem> get currentPathItems {
    if (_isLightDay) {
      return const [
        SpiritualPathItem(
          id: 'light_dhikr',
          title: 'ذكرٌ يسير ودعاء من القلب',
          subtitle: 'يكفيك اليوم تسبيحٌ خفيف وآية واحدة بنية صادقة — أحب الأعمال أدومها وإن قل',
          emoji: '🕊️',
        ),
      ];
    }

    switch (_pathLevel) {
      case SpiritualPathLevel.gentle:
        return const [
          SpiritualPathItem(
            id: 'gentle_azkar',
            title: 'أذكار الصباح أو المساء',
            subtitle: 'حصنٌ يومي للقلب والسكينة',
            emoji: '🌿',
          ),
          SpiritualPathItem(
            id: 'gentle_quran',
            title: 'صفحة واحدة من القرآن',
            subtitle: 'بتمهل وتدبر لآية واحدة',
            emoji: '📖',
          ),
          SpiritualPathItem(
            id: 'gentle_dua',
            title: 'دعوة بظهر الغيب لأحد تحبه',
            subtitle: 'ولك مثلها بإذن الله',
            emoji: '🤲',
          ),
        ];
      case SpiritualPathLevel.balanced:
        return const [
          SpiritualPathItem(
            id: 'bal_azkar',
            title: 'أذكار الصباح والمساء كاملة',
            subtitle: 'حفظٌ وتوفيقٌ طوال اليوم',
            emoji: '🌿',
          ),
          SpiritualPathItem(
            id: 'bal_quran',
            title: 'ورد قرآني (4 صفحات أو نصف جزء)',
            subtitle: 'تهيئة القلب لختمات رمضان',
            emoji: '📖',
          ),
          SpiritualPathItem(
            id: 'bal_nafila',
            title: 'ركعتا الضحى أو صلاة الوتر',
            subtitle: 'صلاة الأوابين وختام اليوم',
            emoji: '🕌',
          ),
          SpiritualPathItem(
            id: 'bal_istighfar',
            title: 'استغفار 100 مرة في جوف اليوم',
            subtitle: 'تخلية القلب قبل رمضان',
            emoji: '📿',
          ),
        ];
      case SpiritualPathLevel.high:
        return const [
          SpiritualPathItem(
            id: 'high_fasting',
            title: 'صيام تطوع أو حفظ الجوارح',
            subtitle: 'لمن نوى صيام النوافل في رجب وشعبان',
            emoji: '🌙',
          ),
          SpiritualPathItem(
            id: 'high_quran',
            title: 'ورد جزء كامل من القرآن',
            subtitle: 'سَقْي القلب استعداداً للحصاد',
            emoji: '📖',
          ),
          SpiritualPathItem(
            id: 'high_qiyam',
            title: 'قيام الليل ولو بركعتين في السَّحَر',
            subtitle: 'خلوة هادئة قبل الفجر',
            emoji: '✨',
          ),
          SpiritualPathItem(
            id: 'high_secret',
            title: 'عبادة سرّ لا يطلع عليها إلا الله',
            subtitle: 'صدقة خفية، عفو، أو جبر خاطر',
            emoji: '🤍',
          ),
        ];
    }
  }

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final history = prefs.getStringList(_fastingHistoryKey) ?? [];
      _isFastingToday = history.contains(_todayKey);
      _iftarReminderEnabled = prefs.getBool(_iftarReminderKey) ?? true;
      _suhoorReminderEnabled = prefs.getBool(_suhoorReminderKey) ?? false;
      _khalwaReminderEnabled = prefs.getBool(_khalwaReminderKey) ?? false;
      _secretDeedDoneThisWeek =
          prefs.getBool('$_secretDeedPrefix$_currentWeekKey') ?? false;

      final levelIndex = prefs.getInt(_pathLevelKey) ?? 0;
      _pathLevel = SpiritualPathLevel.values[
          levelIndex.clamp(0, SpiritualPathLevel.values.length - 1)];

      _isLightDay = prefs.getBool('$_lightDayPrefix$_todayKey') ?? false;
      final doneList = prefs.getStringList('$_completedPrefix$_todayKey') ?? [];
      _completedIdsToday = doneList.toSet();
      _loaded = true;
      notifyListeners();
    } catch (e) {
      debugPrint('SeasonalCompanionService load error: $e');
    }
  }

  Future<void> toggleFastingToday() async {
    final prefs = await SharedPreferences.getInstance();
    final history = (prefs.getStringList(_fastingHistoryKey) ?? []).toSet();
    if (_isFastingToday) {
      history.remove(_todayKey);
      _isFastingToday = false;
    } else {
      history.add(_todayKey);
      _isFastingToday = true;
    }
    await prefs.setStringList(_fastingHistoryKey, history.toList());
    CloudSyncService.autoSyncOnDataChange();
    await SpiritualTaskManager().applySeasonalPathUpdate();
    notifyListeners();
    await _syncFastingNotifications();
  }

  Future<void> setIftarReminder(bool enabled) async {
    _iftarReminderEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_iftarReminderKey, enabled);
    notifyListeners();
    await _syncFastingNotifications();
  }

  Future<void> setSuhoorReminder(bool enabled) async {
    _suhoorReminderEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_suhoorReminderKey, enabled);
    notifyListeners();
    await _syncFastingNotifications();
  }

  Future<void> setKhalwaReminder(bool enabled) async {
    _khalwaReminderEnabled = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_khalwaReminderKey, enabled);
    notifyListeners();
    await _syncFastingNotifications();
  }

  Future<void> toggleSecretDeedDone() async {
    _secretDeedDoneThisWeek = !_secretDeedDoneThisWeek;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(
      '$_secretDeedPrefix$_currentWeekKey',
      _secretDeedDoneThisWeek,
    );
    notifyListeners();
  }

  Future<void> setPathLevel(SpiritualPathLevel level) async {
    _pathLevel = level;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_pathLevelKey, level.index);
    await SpiritualTaskManager().applySeasonalPathUpdate();
    notifyListeners();
  }

  Future<void> toggleLightDay() async {
    _isLightDay = !_isLightDay;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('$_lightDayPrefix$_todayKey', _isLightDay);
    await SpiritualTaskManager().applySeasonalPathUpdate();
    notifyListeners();
  }

  Future<void> togglePathItem(String itemId) async {
    if (_completedIdsToday.contains(itemId)) {
      _completedIdsToday.remove(itemId);
    } else {
      _completedIdsToday.add(itemId);
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      '$_completedPrefix$_todayKey',
      _completedIdsToday.toList(),
    );
    notifyListeners();
  }

  Future<void> _syncFastingNotifications() async {
    try {
      final notif = NotificationService();
      await notif.cancelNotification(_iftarNotifId);
      await notif.cancelNotification(_suhoorNotifId);
      await notif.cancelNotification(_khalwaNotifId);

      final coords = await WorldLocationService.getSavedCoordinates();
      final prefs = await SharedPreferences.getInstance();
      final localeCode = prefs.getString('app_language') ?? 'ar';
      final now = DateTime.now();

      if (_isFastingToday && _iftarReminderEnabled) {
        final todayTimes = PrayerService.getPrayerTimes(coords, now);
        final preMaghrib = todayTimes.maghrib.subtract(const Duration(minutes: 10));
        if (preMaghrib.isAfter(now)) {
          await notif.scheduleNotification(
            id: _iftarNotifId,
            title: AppTranslations.get('notif_iftar_title', localeCode),
            body: AppTranslations.get('notif_iftar_body', localeCode),
            time: preMaghrib,
            payload: 'daily_reflection',
          );
        }
      }

      if (_suhoorReminderEnabled) {
        final tomorrow = now.add(const Duration(days: 1));
        final tomorrowTimes = PrayerService.getPrayerTimes(coords, tomorrow);
        final preFajr = tomorrowTimes.fajr.subtract(const Duration(minutes: 30));
        if (preFajr.isAfter(now)) {
          await notif.scheduleNotification(
            id: _suhoorNotifId,
            title: AppTranslations.get('notif_suhoor_title', localeCode),
            body: AppTranslations.get('notif_suhoor_body', localeCode),
            time: preFajr,
            payload: 'daily_reflection',
          );
        }
      }

      if (_khalwaReminderEnabled) {
        final tomorrow = now.add(const Duration(days: 1));
        final tomorrowTimes = PrayerService.getPrayerTimes(coords, tomorrow);
        final khalwaTime = tomorrowTimes.fajr.subtract(const Duration(minutes: 20));
        if (khalwaTime.isAfter(now)) {
          await notif.scheduleNotification(
            id: _khalwaNotifId,
            title: AppTranslations.get('notif_khalwa_title', localeCode),
            body: AppTranslations.get('notif_khalwa_body', localeCode),
            time: khalwaTime,
            payload: 'daily_reflection',
          );
        }
      }
    } catch (e) {
      debugPrint('SeasonalCompanionService notif sync error: $e');
    }
  }
}
