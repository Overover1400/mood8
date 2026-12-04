import 'settings/blocked_users_screen.dart';
import '../utils/store_platform.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/intl.dart';

import '../main.dart' show AuthGate;
import '../models/auth_user.dart';
import '../models/effects_intensity.dart';
import '../models/sfx_type.dart';
import '../models/subscription.dart';
import '../models/user_profile.dart';
import '../services/analytics_service.dart';
import '../services/auth_service.dart';
import '../services/badge_service.dart';
import '../services/effects_service.dart';
import '../services/feedback_service.dart';
import '../services/feature_unlock_service.dart';
import '../services/haptic_service.dart';
import '../services/notification_service.dart';
import '../services/onboarding_service.dart';
import '../services/preferences_service.dart';
import '../services/sfx_service.dart';
import '../services/purchase_service.dart';
import '../services/subscription_service.dart';
import '../services/user_repository.dart';
import '../theme/app_theme.dart';
import '../widgets/feedback_dialog.dart';
import '../widgets/responsive_container.dart';
import '../widgets/settings/color_avatar.dart';
import '../widgets/settings/settings_dropdown.dart';
import '../widgets/settings/settings_section.dart';
import '../widgets/settings/settings_tile.dart';
import 'badges_screen.dart';
import 'past_recaps_screen.dart';
import 'patterns_screen.dart';
import 'paywall_screen.dart';
import 'link_device_screen.dart';
import 'premium_screen.dart';
import 'sync_devices_screen.dart';
import 'share_progress_screen.dart';
import 'year_in_review_screen.dart';
import 'challenges/challenges_list_screen.dart';
import 'challenges/my_challenges_screen.dart';
import 'profile/edit_profile_screen.dart';
import 'profile/goals_screen.dart';
import 'classes/classes_screen.dart';
import '../services/coach_consent.dart';
import 'profile/invite_friends_screen.dart';
import 'package:url_launcher/url_launcher.dart';
import 'reminder_settings_screen.dart';
import '../services/sync_service.dart';
import 'auth/register_screen.dart';
import '../widgets/tutorial_overlay.dart';
import '../models/reminder_settings.dart';
import '../services/reminder_service.dart';
import '../services/weekly_recap_service.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../widgets/settings/settings_toggle.dart';
import 'settings/about_screen.dart';
import 'settings/delete_account_screen.dart';
import 'settings/ai_privacy_screen.dart';
import 'settings/data_privacy_screen.dart';
import 'settings/notification_debug_screen.dart';
import '../services/badge_definitions.dart';
import '../services/habit_reminder_service.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final UserRepository _users = UserRepository();
  final PreferencesService _prefs = PreferencesService.instance;
  final FeatureUnlockService _unlock = FeatureUnlockService();

  late final ValueListenable<Box<UserProfile>> _userListenable =
      _users.watchUser();

  int _versionTaps = 0;
  bool _devUnlocked = false;
  DateTime _lastVersionTap = DateTime.fromMillisecondsSinceEpoch(0);

  final SfxService _sfx = SfxService();
  final HapticService _haptic = HapticService();
  final EffectsService _effects = EffectsService();

  bool _euAvailable = false;

  @override
  void initState() {
    super.initState();
    // ignore: discarded_futures
    euCoachAvailable().then((v) {
      if (mounted && v) setState(() => _euAvailable = v);
    });
    _prefs.addListener(_onPrefs);
    _sfx.addListener(_onPrefs);
    _haptic.addListener(_onPrefs);
    _effects.addListener(_onPrefs);
    _prefs.load();
  }

  @override
  void dispose() {
    _prefs.removeListener(_onPrefs);
    _sfx.removeListener(_onPrefs);
    _haptic.removeListener(_onPrefs);
    _effects.removeListener(_onPrefs);
    super.dispose();
  }

  void _onPrefs() {
    if (mounted) setState(() {});
  }

  bool? _weeklyRecapEnabled; // null = unknown / not loaded yet
  bool _weeklyRecapToggleInFlight = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _loadWeeklyRecapPref();
  }

  bool _weeklyRecapLoadAttempted = false;

  Future<void> _loadWeeklyRecapPref() async {
    // didChangeDependencies fires more than once; only attempt the load
    // once per screen instance to avoid duplicate network calls.
    if (_weeklyRecapLoadAttempted) return;
    _weeklyRecapLoadAttempted = true;

    final token = AuthService().token;
    if (token == null) {
      // Bypass-auth user — no backend pref to sync. Default to enabled
      // locally so the toggle becomes interactive immediately.
      if (mounted) setState(() => _weeklyRecapEnabled = true);
      return;
    }
    try {
      final res = await http.get(
        Uri.parse('https://mood8.app/api/auth/me'),
        headers: {'authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        if (mounted) {
          setState(() {
            _weeklyRecapEnabled =
                body['weekly_recap_enabled'] as bool? ?? true;
          });
        }
        return;
      }
    } catch (_) {/* fall through */}
    // Failure path: default to enabled optimistically so the toggle is
    // never stuck on "Loading…". The first successful save will sync to
    // the server.
    if (mounted) setState(() => _weeklyRecapEnabled = true);
  }

  Future<void> _setWeeklyRecapEnabled(bool value) async {
    if (_weeklyRecapToggleInFlight) return;
    // Optimistic UI: flip locally first, sync after.
    setState(() {
      _weeklyRecapToggleInFlight = true;
      _weeklyRecapEnabled = value;
    });
    final token = AuthService().token;
    if (token == null) {
      // Bypass-auth user — no backend to sync to. Local-only state.
      if (mounted) setState(() => _weeklyRecapToggleInFlight = false);
      return;
    }
    try {
      final res = await http.post(
        Uri.parse('https://mood8.app/api/user/preferences'),
        headers: {
          'authorization': 'Bearer $token',
          'content-type': 'application/json',
        },
        body: jsonEncode({'weekly_recap_enabled': value}),
      ).timeout(const Duration(seconds: 10));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        if (mounted) setState(() => _weeklyRecapEnabled = !value);
        _showRecapToggleError();
      }
    } catch (_) {
      if (mounted) setState(() => _weeklyRecapEnabled = !value);
      _showRecapToggleError();
    } finally {
      if (mounted) {
        setState(() => _weeklyRecapToggleInFlight = false);
      }
    }
  }

  void _showRecapToggleError() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text("Couldn't save that — check your connection."),
      ),
    );
  }

  Future<void> _confirmRestoreFromCloud() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: BrandColors.bgCard(context),
        title: Text(
          'Restore from cloud?',
          style: TextStyle(color: BrandColors.ink(context)),
        ),
        content: Text(
          'This re-downloads all your data from the server. Anything on '
          'this device that hasn\'t synced yet will be lost. '
          "It's safe to use if your data ever looks wrong.",
          style: TextStyle(color: BrandColors.inkSoft(context)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(
              'Restore',
              style: TextStyle(color: AppColors.pinkLight),
            ),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    // Show progress via a tiny modal sheet.
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: SizedBox(
          width: 36,
          height: 36,
          child: CircularProgressIndicator(strokeWidth: 2.4),
        ),
      ),
    );
    try {
      final applied = await SyncService().fullRestore();
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Restored $applied records from cloud.')),
      );
    } catch (e) {
      if (!mounted) return;
      Navigator.of(context, rootNavigator: true).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Restore failed: $e')),
      );
    }
  }

  Future<void> _openBillingPortal() async {
    // On native mobile (no in-app purchase surface at launch) route
    // billing management to mood8.app instead of hitting Stripe's
    // hosted portal directly. Web keeps the in-place portal.
    if (!PurchaseService().supportsInAppPurchase) {
      final ok = await openManageInBrowser();
      if (!mounted) return;
      if (!ok) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text(
                  "Couldn't open mood8.app — try opening it in your browser.")),
        );
      }
      return;
    }
    final url = await SubscriptionService().openBillingPortal();
    if (!mounted) return;
    if (url == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text("Couldn't open billing portal. Try again.")),
      );
      return;
    }
    await launchUrl(Uri.parse(url),
        mode: LaunchMode.platformDefault, webOnlyWindowName: '_self');
  }

  Future<void> _playAllSounds() async {
    // 1400ms between plays so each clip has room to breathe through its
    // fade-in → steady → fade-out envelope before the next one starts.
    for (final t in SfxType.values) {
      _sfx.fire(t);
      await Future<void>.delayed(const Duration(milliseconds: 1400));
    }
  }

  void _bumpVersionTaps() {
    final now = DateTime.now();
    if (now.difference(_lastVersionTap) > const Duration(seconds: 3)) {
      _versionTaps = 0;
    }
    _lastVersionTap = now;
    _versionTaps += 1;
    if (_versionTaps >= 7 && !_devUnlocked) {
      HapticFeedback.heavyImpact();
      setState(() => _devUnlocked = true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Developer tools unlocked.'),
          backgroundColor: BrandColors.bgCard(context),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: BrandColors.bgDeep(context),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded,
              color: BrandColors.inkSoft(context), size: 18),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text('Settings',
            style: Theme.of(context).textTheme.headlineSmall),
      ),
      body: SafeArea(
        child: ResponsiveContainer(
          maxWidth: 560,
          child: ValueListenableBuilder<Box<UserProfile>>(
            valueListenable: _userListenable,
            builder: (context, userBox, _) {
              final user = userBox.get(UserRepository.userKey);
              return SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _ProfileCard(
                      user: user,
                      onEditName: _editName,
                      onEditIdentity: _editIdentitySentence,
                    ),
                    const SizedBox(height: 14),
                    _PremiumHeroCard(
                      onUpgrade: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const PaywallScreen(),
                        ),
                      ),
                      onManage: _openBillingPortal,
                    ),
                    // Account section — first thing under the premium
                    // hero card so the user's signed-in identity is
                    // always the top-of-Settings surface.
                    SettingsSection(
                      title: 'Account',
                      children: [
                        ValueListenableBuilder<AuthUser?>(
                          valueListenable:
                              AuthService().currentUserNotifier,
                          builder: (context, authUser, _) {
                            if (authUser != null && authUser.isGuest) {
                              return SettingsTile(
                                icon: Icons.cloud_outlined,
                                title: 'Register your account',
                                subtitle:
                                    "You're using Mood8 as a guest — "
                                    'register to keep your data safe across devices',
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => const RegisterScreen(),
                                  ),
                                ),
                              );
                            }
                            if (authUser != null) {
                              return SettingsTile(
                                icon: Icons.verified_user_outlined,
                                title: authUser.name.isEmpty
                                    ? authUser.email
                                    : authUser.name,
                                subtitle: 'Signed in · ${authUser.email}',
                                onTap: _confirmSignOut,
                              );
                            }
                            return SettingsTile(
                              icon: Icons.login_rounded,
                              title: 'Sign in',
                              subtitle:
                                  'Or create an account to sync later',
                              onTap: _goToWelcome,
                            );
                          },
                        ),
                        SettingsTile(
                          icon: Icons.card_giftcard_rounded,
                          title: 'Invite friends',
                          subtitle: 'Give 7 days of Premium, get 7',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const InviteFriendsScreen(),
                            ),
                          ),
                        ),
                        SettingsTile(
                          icon: Icons.school_rounded,
                          title: 'Classes',
                          subtitle: 'Join a class or set practice for one',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const ClassesScreen(),
                            ),
                          ),
                        ),
                        SettingsTile(
                          icon: Icons.sync_rounded,
                          title: 'Sync across devices',
                          subtitle: 'Sync status, manual sync + linked devices',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const SyncDevicesScreen(),
                            ),
                          ),
                        ),
                        // Delete account intentionally lives at the very
                        // bottom of Settings now (below the footer), as a
                        // small quiet link — see _QuietDeleteAccountLink —
                        // so it's not hit by accident.
                      ],
                    ),
                    SettingsSection(
                      title: 'Devices',
                      children: [
                        SettingsTile(
                          icon: Icons.watch_outlined,
                          title: 'Connect your watch',
                          subtitle:
                              'Enter the code shown on your Wear OS watch',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const LinkDeviceScreen(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    SettingsSection(
                      title: 'Profile',
                      children: [
                        SettingsTile(
                          icon: Icons.person_outline_rounded,
                          title: 'Edit public profile',
                          subtitle: 'Avatar, bio, wellbeing visibility',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const EditProfileScreen(),
                            ),
                          ),
                        ),
                        SettingsTile(
                          icon: Icons.flag_outlined,
                          title: 'Goals & preferences',
                          subtitle:
                              'Your energy time, goals and what gets in the way',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const GoalsScreen(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    SettingsSection(
                      title: 'App preferences',
                      children: [
                        SettingsDropdown<AppThemeMode>(
                          icon: Icons.brightness_6_rounded,
                          title: 'Theme',
                          value: _prefs.themeMode,
                          options: const [
                            DropdownOption(
                              value: AppThemeMode.dark,
                              label: 'Dark',
                              subtitle: 'The Mood8 default',
                            ),
                            DropdownOption(
                              value: AppThemeMode.light,
                              label: 'Light',
                              subtitle: 'Creamy lavender · early preview',
                            ),
                            DropdownOption(
                              value: AppThemeMode.system,
                              label: 'Auto',
                              subtitle: 'Follow device setting',
                            ),
                          ],
                          onChanged: (v) => _prefs.setThemeMode(v),
                        ),
                        SettingsTile(
                          icon: Icons.language_rounded,
                          title: 'Language',
                          trailing: const Text('English'),
                          onTap: () => _comingSoon('Languages'),
                        ),
                        SettingsDropdown<TimeFormat>(
                          icon: Icons.schedule_rounded,
                          title: 'Time format',
                          value: _prefs.timeFormat,
                          options: const [
                            DropdownOption(
                              value: TimeFormat.twentyFourHour,
                              label: '24-hour',
                            ),
                            DropdownOption(
                              value: TimeFormat.twelveHour,
                              label: '12-hour',
                            ),
                          ],
                          onChanged: (v) => _prefs.setTimeFormat(v),
                        ),
                        SettingsDropdown<WeekStart>(
                          icon: Icons.calendar_view_week_rounded,
                          title: 'Week starts on',
                          value: _prefs.weekStart,
                          options: const [
                            DropdownOption(
                              value: WeekStart.monday,
                              label: 'Monday',
                            ),
                            DropdownOption(
                              value: WeekStart.sunday,
                              label: 'Sunday',
                            ),
                          ],
                          onChanged: (v) => _prefs.setWeekStart(v),
                        ),
                        SettingsTile(
                          icon: Icons.alarm_rounded,
                          title: 'Default check-in time',
                          trailing: Text(
                              _prefs.checkinTime.format(_prefs.timeFormat)),
                          onTap: _editCheckinTime,
                        ),
                        SettingsToggle(
                          icon: Icons.wb_sunny_rounded,
                          title: 'Morning intention prompt',
                          subtitle:
                              'Ask once each morning what would make today great',
                          value: _prefs.showMorningIntention,
                          onChanged: (v) =>
                              _prefs.setShowMorningIntention(v),
                        ),
                        SettingsToggle(
                          icon: Icons.favorite_rounded,
                          title: 'Gratitude card on home',
                          subtitle:
                              'Quick access to log three things each day',
                          value: _prefs.showGratitudeCard,
                          onChanged: (v) =>
                              _prefs.setShowGratitudeCard(v),
                        ),
                        // Spec 6 — mandatory escape hatch. Features open
                        // up as the app earns the right to show them, but
                        // nobody is ever locked behind the tutorial.
                        SettingsToggle(
                          icon: Icons.lock_open_rounded,
                          title: 'Show all features now',
                          subtitle:
                              'Progress, Challenges and Coach normally open '
                              'as you build up data. Turn this on to skip '
                              'the wait.',
                          value: _unlock.unlockAllEnabled,
                          onChanged: (v) async {
                            await _unlock.setUnlockAll(v);
                            if (mounted) setState(() {});
                          },
                        ),
                      ],
                    ),
                    SettingsSection(
                      title: 'Notifications',
                      subtitle: NotificationService().isSupported
                          ? (NotificationService().isGranted
                              ? 'enabled'
                              : 'tap to allow')
                          : 'web only',
                      children: [
                        ValueListenableBuilder<Box<ReminderSettings>>(
                          valueListenable: ReminderService().watch(),
                          builder: (context, box, _) {
                            final s = box.get(ReminderSettings.boxKey);
                            final subtitle = s == null || !s.enabled
                                ? 'Off'
                                : '${s.reminderTimes.length} reminder${s.reminderTimes.length == 1 ? '' : 's'} daily';
                            return SettingsTile(
                              icon: Icons.notifications_active_rounded,
                              title: 'Smart reminders',
                              subtitle: subtitle,
                              onTap: () =>
                                  Navigator.of(context).push(MaterialPageRoute(
                                builder: (_) =>
                                    const ReminderSettingsScreen(),
                              )),
                            );
                          },
                        ),
                        SettingsTile(
                          icon: Icons.notifications_active_rounded,
                          title: NotificationService().isGranted
                              ? 'Send a test notification'
                              : 'Enable notifications',
                          subtitle: NotificationService().isSupported
                              ? 'Browser permission · web'
                              : 'Coming to mobile soon',
                          onTap: NotificationService().isSupported
                              ? _onTestNotification
                              : null,
                        ),
                        SettingsToggle(
                          icon: Icons.mail_outline_rounded,
                          title: 'Weekly recap email',
                          subtitle: _weeklyRecapEnabled == null
                              ? 'Loading…'
                              : (_weeklyRecapEnabled!
                                  ? 'Sundays · AI-generated summary'
                                  : 'Off'),
                          value: _weeklyRecapEnabled ?? true,
                          onChanged: _weeklyRecapEnabled == null
                              ? (_) {}
                              : (v) => _setWeeklyRecapEnabled(v),
                        ),
                        SettingsTile(
                          icon: Icons.menu_book_rounded,
                          title: 'Past recaps',
                          subtitle:
                              '${WeeklyRecapService().getAll().length} saved',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const PastRecapsScreen(),
                            ),
                          ),
                        ),
                        SettingsTile(
                          icon: Icons.wb_twilight_rounded,
                          title: 'Schedule morning check-in',
                          subtitle: NotificationService().isGranted
                              ? 'Tap to schedule for 09:00'
                              : 'Allow notifications first',
                          onTap: NotificationService().isGranted
                              ? _scheduleMorning
                              : null,
                        ),
                        SettingsTile(
                          icon: Icons.nightlight_round,
                          title: 'Schedule evening reflection',
                          subtitle: NotificationService().isGranted
                              ? 'Tap to schedule for 21:00'
                              : 'Allow notifications first',
                          onTap: NotificationService().isGranted
                              ? _scheduleEvening
                              : null,
                        ),
                      ],
                    ),
                    SettingsSection(
                      title: 'Pattern alerts',
                      subtitle: 'gentle, opt-in observations',
                      children: [
                        SettingsToggle(
                          icon: Icons.insights_rounded,
                          title: 'Pattern alerts',
                          subtitle:
                              'Mood8 notices things and gently surfaces them',
                          value: _prefs.patternAlertsEnabled,
                          onChanged: (v) =>
                              _prefs.setPatternAlertsEnabled(v),
                        ),
                        SettingsToggle(
                          icon: Icons.local_fire_department_rounded,
                          title: 'Streaks',
                          value: _prefs.patternStreaksEnabled,
                          onChanged: (v) => _prefs
                              .setPatternCategoryEnabled(_prefs.streaksKey, v),
                        ),
                        SettingsToggle(
                          icon: Icons.favorite_rounded,
                          title: 'Mood correlations',
                          value: _prefs.patternMoodEnabled,
                          onChanged: (v) => _prefs
                              .setPatternCategoryEnabled(_prefs.moodKey, v),
                        ),
                        SettingsToggle(
                          icon: Icons.calendar_view_week_rounded,
                          title: 'Day-of-week patterns',
                          value: _prefs.patternDayOfWeekEnabled,
                          onChanged: (v) => _prefs
                              .setPatternCategoryEnabled(_prefs.dayOfWeekKey, v),
                        ),
                        SettingsToggle(
                          icon: Icons.trending_up_rounded,
                          title: 'Growth observations',
                          value: _prefs.patternGrowthEnabled,
                          onChanged: (v) => _prefs
                              .setPatternCategoryEnabled(_prefs.growthKey, v),
                        ),
                        SettingsToggle(
                          icon: Icons.favorite_border_rounded,
                          title: 'Gentle check-ins',
                          subtitle:
                              'Soft nudges when things look off (opt-out anytime)',
                          value: _prefs.patternCheckInsEnabled,
                          onChanged: (v) => _prefs
                              .setPatternCategoryEnabled(_prefs.checkInsKey, v),
                        ),
                        SettingsToggle(
                          icon: Icons.notifications_active_rounded,
                          title: 'Pattern notifications',
                          subtitle:
                              'Push high-relevance patterns (≤ 1 per week)',
                          value: _prefs.patternNotificationsEnabled,
                          onChanged: (v) => _prefs
                              .setPatternCategoryEnabled(
                                  _prefs.notificationsKey, v),
                        ),
                        SettingsTile(
                          icon: Icons.menu_open_rounded,
                          title: 'View patterns history',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const PatternsScreen(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    SettingsSection(
                      title: 'AI Coach',
                      children: [
                        SettingsToggle(
                          icon: Icons.forum_outlined,
                          title: 'Use the AI coach',
                          subtitle: 'Optional. Off means nothing is sent to OpenAI',
                          value: coachEnabled(),
                          onChanged: (v) => _prefs.setCoachEnabled(v),
                        ),
                        if (_euAvailable || _prefs.coachEuRegion)
                          SettingsToggle(
                            icon: Icons.public_rounded,
                            title: 'EU-hosted coach',
                            subtitle: 'Answers come from a model hosted in the EU',
                            value: _prefs.coachEuRegion,
                            onChanged: (v) => _prefs.setCoachEuRegion(v),
                          ),
                        SettingsDropdown<CoachPersonality>(
                          icon: Icons.auto_awesome_rounded,
                          title: 'Coach personality',
                          value: _prefs.coachPersonality,
                          options: const [
                            DropdownOption(
                              value: CoachPersonality.warm,
                              label: 'Warm',
                              subtitle: 'Encouraging and personal',
                            ),
                            DropdownOption(
                              value: CoachPersonality.direct,
                              label: 'Direct',
                              subtitle: 'Short and honest',
                            ),
                            DropdownOption(
                              value: CoachPersonality.analytical,
                              label: 'Analytical',
                              subtitle: 'Focused on numbers and patterns',
                            ),
                          ],
                          onChanged: (v) => _prefs.setCoachPersonality(v),
                        ),
                        SettingsTile(
                          icon: Icons.bedtime_rounded,
                          title: 'Reflection time',
                          trailing: Text(
                              _prefs.reflectionTime.format(_prefs.timeFormat)),
                          onTap: _editReflectionTime,
                        ),
                        SettingsToggle(
                          icon: Icons.lightbulb_outline_rounded,
                          title: 'AI insights',
                          subtitle: 'Use the coach to explain patterns',
                          value: _prefs.aiInsightsEnabled,
                          onChanged: (v) =>
                              _prefs.setAiInsightsEnabled(v),
                        ),
                        SettingsTile(
                          icon: Icons.info_outline_rounded,
                          title: 'AI privacy',
                          subtitle:
                              'What the coach sees, where it goes, what you control',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const AiPrivacyScreen(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    SettingsSection(
                      title: 'Sound & haptics',
                      children: [
                        SettingsToggle(
                          icon: Icons.volume_up_rounded,
                          title: 'Sound effects',
                          subtitle: 'Calming chimes for key moments',
                          value: _sfx.isEnabled,
                          onChanged: (v) => _sfx.setEnabled(v),
                        ),
                        Padding(
                          padding:
                              const EdgeInsets.fromLTRB(14, 4, 14, 8),
                          child: Row(
                            children: [
                              Icon(Icons.volume_down_rounded,
                                  color: BrandColors.inkDim(context), size: 16),
                              Expanded(
                                child: Slider(
                                  value: _sfx.volume,
                                  onChanged: _sfx.isEnabled
                                      ? (v) => _sfx.setVolume(v)
                                      : null,
                                  activeColor: AppColors.pinkLight,
                                  inactiveColor: BrandColors.bg(context),
                                ),
                              ),
                              SizedBox(
                                width: 40,
                                child: Text(
                                  '${(_sfx.volume * 100).round()}%',
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                    color: BrandColors.inkSoft(context),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        SettingsToggle(
                          icon: Icons.vibration_rounded,
                          title: 'Haptic feedback',
                          subtitle: 'Gentle taps on important actions',
                          value: _haptic.isEnabled,
                          onChanged: (v) => _haptic.setEnabled(v),
                        ),
                        SettingsTile(
                          icon: Icons.music_note_rounded,
                          title: 'Test sound',
                          subtitle: 'Play check-in chime',
                          onTap: () => _sfx.fire(SfxType.checkInSuccess),
                        ),
                        SettingsTile(
                          icon: Icons.queue_music_rounded,
                          title: 'Test all sounds',
                          subtitle:
                              'Play every effect (≈8 s) — confirms autoplay unlocked',
                          onTap: _playAllSounds,
                        ),
                        SettingsTile(
                          icon: Icons.touch_app_rounded,
                          title: 'Test haptic',
                          subtitle: 'Trigger medium impact',
                          onTap: () => _haptic.medium(),
                        ),
                      ],
                    ),
                    SettingsSection(
                      title: 'Effects & animations',
                      children: [
                        SettingsDropdown<EffectsIntensity>(
                          icon: Icons.auto_awesome_motion_rounded,
                          title: 'Effects intensity',
                          value: _effects.intensity,
                          options: [
                            for (final i in EffectsIntensity.values)
                              DropdownOption(
                                value: i,
                                label: i.label,
                                subtitle: i.description,
                              ),
                          ],
                          onChanged: (v) => _effects.setIntensity(v),
                        ),
                        SettingsToggle(
                          icon: Icons.celebration_rounded,
                          title: 'Celebrate milestones',
                          subtitle: '7, 30, 100, 365 days · identity unlocks',
                          value: _effects.celebrateMilestones,
                          onChanged: (v) =>
                              _effects.setCelebrateMilestones(v),
                        ),
                        SettingsToggle(
                          icon: Icons.battery_saver_rounded,
                          title: 'Quiet on battery saver',
                          subtitle: 'Reduce effects when battery is low',
                          value: _effects.batterySaverAware,
                          onChanged: (v) =>
                              _effects.setBatterySaverAware(v),
                        ),
                        SettingsTile(
                          icon: Icons.auto_awesome_rounded,
                          title: 'Test effects',
                          subtitle: 'Subtle · notable · milestone',
                          onTap: _testEffects,
                        ),
                      ],
                    ),
                    SettingsSection(
                      title: 'Notifications',
                      subtitle: 'Per-habit reminders + diagnostic tools',
                      children: [
                        _HabitRemindersMasterTile(),
                        SettingsTile(
                          icon: Icons.troubleshoot_rounded,
                          title: 'Notification debug',
                          subtitle:
                              'Live state · permissions · pending queue · 2-min test',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) =>
                                  const NotificationDebugScreen(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    SettingsSection(
                      title: 'Challenges',
                      children: [
                        SettingsTile(
                          icon: Icons.flag_rounded,
                          title: 'Browse challenges',
                          subtitle: 'Discover or create a group challenge',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const ChallengesListScreen(),
                            ),
                          ),
                        ),
                        SettingsTile(
                          icon: Icons.bookmark_rounded,
                          title: 'My challenges',
                          subtitle:
                              'Ones you’ve created or joined',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const MyChallengesScreen(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    SettingsSection(
                      title: 'Data & privacy',
                      children: [
                        SettingsTile(
                          icon: Icons.auto_stories_rounded,
                          title: 'Your Year in Review',
                          subtitle:
                              'A swipeable look back at your year on Mood8',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const YearInReviewScreen(),
                            ),
                          ),
                        ),
                        SettingsTile(
                          icon: Icons.ios_share_rounded,
                          title: 'Share my progress',
                          subtitle:
                              'A beautiful card for your story or feed',
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => const ShareProgressScreen(),
                            ),
                          ),
                        ),
                        SettingsTile(
                          icon: Icons.shield_outlined,
                          title: 'Data & privacy',
                          subtitle:
                              'Export, snapshot, and danger zone',
                          onTap: () =>
                              Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => const DataPrivacyScreen(),
                          )),
                        ),
                        SettingsTile(
                          icon: Icons.block_rounded,
                          title: 'Blocked users',
                          subtitle: 'See and unblock people',
                          onTap: () =>
                              Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => const BlockedUsersScreen(),
                          )),
                        ),
                        SettingsTile(
                          icon: Icons.cloud_download_rounded,
                          title: 'Restore from cloud',
                          subtitle:
                              'Re-download all your data from the server',
                          onTap: _confirmRestoreFromCloud,
                        ),
                      ],
                    ),
                    // The Account section used to live here — moved
                    // to the top of the Settings screen so the
                    // signed-in identity + sign-in/sign-out is the
                    // first thing the user sees.
                    SettingsSection(
                      title: 'Achievements',
                      children: [
                        SettingsTile(
                          icon: Icons.emoji_events_rounded,
                          title: 'Badges',
                          subtitle: 'See what you have earned',
                          trailing: Text(
                            '${BadgeService().earnedCount} / ${BadgeCatalog.count}',
                            style: TextStyle(
                              color: AppColors.pinkLight,
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => const BadgesScreen(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    // Membership: always visible — page shows the
                    // user's current plan + a Manage/Upgrade CTA. Now
                    // a single Premium tier so the copy is simple.
                    SettingsSection(
                      title: 'Membership',
                      children: [
                        ListenableBuilder(
                          listenable: SubscriptionService(),
                          builder: (context, _) {
                            final tier = SubscriptionService().tier;
                            final subtitle = !tier.isPaid
                                ? 'See Premium plans'
                                : 'Premium · manage your plan';
                            return SettingsTile(
                              icon: Icons.workspace_premium_rounded,
                              title: 'Membership',
                              subtitle: subtitle,
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => const PremiumScreen(),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    SettingsSection(
                      title: 'Beta tester',
                      subtitle: 'we read every word',
                      children: [
                        SettingsTile(
                          icon: Icons.bug_report_outlined,
                          title: 'Report a bug',
                          onTap: () => showFeedbackDialog(
                            context,
                            initialKind: FeedbackKind.bug,
                          ),
                        ),
                        SettingsTile(
                          icon: Icons.lightbulb_outline_rounded,
                          title: 'Suggest a feature',
                          onTap: () => showFeedbackDialog(
                            context,
                            initialKind: FeedbackKind.feature,
                          ),
                        ),
                        SettingsTile(
                          icon: Icons.send_rounded,
                          title: 'Send general feedback',
                          subtitle: 'hello@mood8.app',
                          onTap: () => showFeedbackDialog(
                            context,
                            initialKind: FeedbackKind.general,
                          ),
                        ),
                      ],
                    ),
                    SettingsSection(
                      title: 'About',
                      children: [
                        SettingsTile(
                          icon: Icons.info_outline_rounded,
                          title: 'About Mood8',
                          subtitle: 'Version, legal, contact',
                          onTap: () =>
                              Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => const AboutScreen(),
                          )),
                        ),
                        SettingsTile(
                          icon: Icons.school_outlined,
                          title: 'Replay tutorial',
                          subtitle: 'Walk through the app again',
                          onTap: () async {
                            await resetTutorial();
                            if (!context.mounted) return;
                            showTutorial(context);
                          },
                        ),
                        SettingsTile(
                          icon: Icons.tag_rounded,
                          title: 'Version',
                          trailing: const Text('0.1.0'),
                          onTap: _bumpVersionTaps,
                        ),
                      ],
                    ),
                    if (_devUnlocked)
                      SettingsSection(
                        title: 'Developer',
                        subtitle: 'unlocked',
                        children: [
                          SettingsTile(
                            icon: Icons.restart_alt_rounded,
                            title: 'Reset onboarding',
                            subtitle: 'Clears profile/routines/habits',
                            onTap: _confirmResetOnboarding,
                          ),
                          SettingsTile(
                            icon: Icons.cleaning_services_rounded,
                            title: 'Clear analytics cache',
                            subtitle: 'Forces insights/progress to recompute',
                            onTap: () {
                              AnalyticsService().invalidate();
                              HapticFeedback.lightImpact();
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('Analytics cache cleared.'),
                                  backgroundColor: BrandColors.bgCard(context),
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            },
                          ),
                          SettingsTile(
                            icon: Icons.bug_report_outlined,
                            title: 'Show debug info',
                            onTap: () => _showDebugInfo(context, user),
                          ),
                          SettingsTile(
                            icon: Icons.error_outline_rounded,
                            title: 'Trigger test crash',
                            destructive: true,
                            onTap: () {
                              throw StateError('Mood8 test crash');
                            },
                          ),
                        ],
                      ),
                    const SizedBox(height: 28),
                    Center(
                      child: Text(
                        'Made with 💜 for people becoming.',
                        style: TextStyle(
                          color: BrandColors.inkDim(context),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    // Delete account — the very last thing on the screen and
                    // deliberately quiet (small, muted destructive text) so
                    // it's never tapped by accident. Behaviour is unchanged.
                    Center(
                      child: TextButton(
                        onPressed: _openDeleteAccount,
                        style: TextButton.styleFrom(
                          foregroundColor:
                              const Color(0xFFFF6B81).withValues(alpha: 0.7),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 8),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text(
                          'Delete account',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.2,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _editName() async {
    final user = _users.getCurrentUser();
    final ctrl = TextEditingController(text: user?.name ?? '');
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: BrandColors.bgCard(context),
        title: Text('Your name',
            style: TextStyle(color: BrandColors.ink(context))),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          cursorColor: AppColors.pinkLight,
          textCapitalization: TextCapitalization.words,
          style: TextStyle(color: BrandColors.ink(context)),
          decoration: InputDecoration(
            hintText: 'Your name',
            hintStyle: TextStyle(color: BrandColors.inkDim(context)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (newName == null || newName.isEmpty || user == null) return;
    user.name = newName;
    await _users.saveUser(user);
    HapticFeedback.lightImpact();
  }

  /// Spec 1.3.2 — lets everyone who onboarded before this shipped (i.e.
  /// every current Play user) still set their identity sentence, rather
  /// than locking it behind a one-time onboarding screen they already saw.
  Future<void> _editIdentitySentence() async {
    final user = _users.getCurrentUser();
    final ctrl = TextEditingController(text: user?.identitySentence ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: BrandColors.bgCard(context),
        title: Text('Who are you becoming?',
            style: TextStyle(color: BrandColors.ink(context))),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 80,
          cursorColor: AppColors.pinkLight,
          textCapitalization: TextCapitalization.sentences,
          style: TextStyle(color: BrandColors.ink(context)),
          decoration: InputDecoration(
            hintText: 'I’m becoming a runner',
            counterText: '',
            hintStyle: TextStyle(color: BrandColors.inkDim(context)),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result == null || user == null) return;
    // Empty clears it — the sentence is optional by design.
    user.identitySentence = result.isEmpty ? null : result;
    await _users.saveUser(user);
    HapticFeedback.lightImpact();
    if (mounted) setState(() {});
  }

  Future<void> _editCheckinTime() async {
    final v = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: _prefs.checkinTime.hour,
        minute: _prefs.checkinTime.minute,
      ),
    );
    if (v == null) return;
    await _prefs.setCheckinTime(v.hour, v.minute);
  }

  Future<void> _editReflectionTime() async {
    final v = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: _prefs.reflectionTime.hour,
        minute: _prefs.reflectionTime.minute,
      ),
    );
    if (v == null) return;
    await _prefs.setReflectionTime(v.hour, v.minute);
  }

  Future<void> _testEffects() async {
    _haptic.light();
    final user = _users.getCurrentUser();
    final size = MediaQuery.sizeOf(context);
    final origin = Offset(size.width / 2, size.height * 0.45);

    // 1. PremiumBloom — habit complete
    await _effects.celebrateHabitComplete(context: context, origin: origin);
    await Future<void>.delayed(
        _effects.intensity.durationScale > 0.9
            ? const Duration(milliseconds: 2400)
            : const Duration(milliseconds: 1400));
    if (!mounted) return;

    // 2. PhoenixRise — streak milestone
    await _effects.celebrateStreakMilestone(
      context: context,
      days: 7,
      flameOrigin: Offset(size.width / 2, size.height * 0.35),
    );
    await Future<void>.delayed(
        _effects.intensity.durationScale > 0.9
            ? const Duration(milliseconds: 3000)
            : const Duration(milliseconds: 1800));
    if (!mounted) return;

    // 3. IdentityConstellation — identity level-up
    await _effects.celebrateIdentityLevelUp(
      context: context,
      identity: 'Athlete',
      progress: 0.5,
    );
    await Future<void>.delayed(
        _effects.intensity.durationScale > 0.9
            ? const Duration(milliseconds: 3400)
            : const Duration(milliseconds: 2000));
    if (!mounted) return;

    // 4. CosmicBloom — perfect day finale
    await _effects.celebrateAllRoutinesComplete(
      context: context,
      userName: user?.name,
    );
  }

  void _comingSoon(String label) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label is coming soon.'),
        backgroundColor: BrandColors.bgCard(context),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
    );
  }

  Future<void> _onTestNotification() async {
    final ok = await NotificationService().requestPermission();
    if (!mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
              'Notification permission denied. Enable it in browser settings.'),
          backgroundColor: BrandColors.bgCard(context),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      );
      return;
    }
    await NotificationService().testNotification();
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _scheduleMorning() async {
    final user = _users.getCurrentUser();
    await NotificationService().scheduleMorningCheckIn(
      name: user?.name ?? 'friend',
      hour: 9,
      minute: 0,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Morning reminder scheduled for 09:00.'),
        backgroundColor: BrandColors.bgCard(context),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
    );
  }

  Future<void> _scheduleEvening() async {
    await NotificationService().scheduleEveningReflection(
      hour: 21,
      minute: 0,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Evening reflection scheduled for 21:00.'),
        backgroundColor: BrandColors.bgCard(context),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
    );
  }

  Future<void> _goToWelcome() async {
    HapticService().selection();
    await AuthGate.resetAuth();
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Future<void> _confirmSignOut() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: BrandColors.bgCard(context),
        title: Text('Sign out?',
            style: TextStyle(color: BrandColors.ink(context))),
        content: Text(
          "Your local data stays on this device.",
          style: TextStyle(color: BrandColors.inkSoft(context)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await AuthGate.resetAuth();
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  /// Route the delete-account tap. Signed-in users (including guest
  /// accounts, which have a real user row + JWT server-side) go
  /// through the full DeleteAccountScreen → DELETE /api/account
  /// flow. Truly-anonymous local-only users (no JWT at all — rare
  /// in prod since "Try without account" creates a guest row) fall
  /// back to the legacy local-wipe dialog so they aren't stuck.
  Future<void> _openDeleteAccount() async {
    if (AuthService().isAuthenticated) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const DeleteAccountScreen(),
        ),
      );
      return;
    }
    await _confirmLocalWipe();
  }

  /// Legacy local-only wipe. Only reachable when there's no JWT (no
  /// server-side row to delete) — Onboarding reset returns the user
  /// to the welcome flow. Kept behind [_openDeleteAccount] so the
  /// canonical path is always the server delete.
  Future<void> _confirmLocalWipe() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: BrandColors.bgCard(context),
        title: Text('Delete local data?',
            style: TextStyle(color: BrandColors.ink(context))),
        content: Text(
          'This erases everything stored on this device. '
          'You can re-onboard right after.',
          style: TextStyle(color: BrandColors.inkSoft(context)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Continue',
                style: TextStyle(color: Color(0xFFFF6B81))),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (!mounted) return;
    final ok2 = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: BrandColors.bgCard(context),
        title: Text('Are you sure?',
            style: TextStyle(color: BrandColors.ink(context))),
        content: Text(
          'This cannot be undone.',
          style: TextStyle(color: BrandColors.inkSoft(context)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Yes, delete',
                style: TextStyle(color: Color(0xFFFF6B81))),
          ),
        ],
      ),
    );
    if (ok2 != true) return;
    await OnboardingService().reset();
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Future<void> _confirmResetOnboarding() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: BrandColors.bgCard(context),
        title: Text('Reset onboarding?',
            style: TextStyle(color: BrandColors.ink(context))),
        content: Text(
          'Clears profile, routines, and habits.',
          style: TextStyle(color: BrandColors.inkSoft(context)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await OnboardingService().reset();
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
  }

  void _showDebugInfo(BuildContext context, UserProfile? user) {
    final info = StringBuffer()
      ..writeln('User: ${user?.name ?? '—'}')
      ..writeln('Identities: ${user?.identities.join(', ') ?? '—'}')
      ..writeln('Chronotype: ${user?.chronotype.name ?? '—'}')
      ..writeln('Theme: ${_prefs.themeMode.name}')
      ..writeln('TimeFormat: ${_prefs.timeFormat.name}')
      ..writeln('CoachPersonality: ${_prefs.coachPersonality.name}');
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: BrandColors.bgCard(context),
        title: Text('Debug',
            style: TextStyle(color: BrandColors.ink(context))),
        content: SingleChildScrollView(
          child: Text(
            info.toString(),
            style: TextStyle(color: BrandColors.inkSoft(context), fontSize: 12),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.user,
    required this.onEditName,
    required this.onEditIdentity,
  });
  final UserProfile? user;
  final VoidCallback onEditName;
  final VoidCallback onEditIdentity;

  @override
  Widget build(BuildContext context) {
    final name = user?.name ?? 'friend';
    final memberSince = user == null
        ? '—'
        : DateFormat.yMMMd().format(user!.createdAt);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.purple.withValues(alpha: 0.22),
            AppColors.pink.withValues(alpha: 0.12),
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.pinkLight.withValues(alpha: 0.40),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ColorAvatar(
                name: name,
                size: 52,
                onTap: onEditName,
                avatarUrl: AuthService().currentUser?.avatarAbsoluteUrl(),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    GestureDetector(
                      onTap: onEditName,
                      child: Text(
                        name,
                        style: GoogleFonts.bricolageGrotesque(
                          color: BrandColors.ink(context),
                          fontSize: 24,
                          height: 1.0,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Member since $memberSince',
                      style: TextStyle(
                        color: BrandColors.inkDim(context),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onEditName,
                tooltip: 'Edit name',
                icon: Icon(Icons.edit_outlined,
                    color: AppColors.purpleLight, size: 18),
              ),
            ],
          ),
          // Spec 1.3.2 — always offered, including to users who onboarded
          // before the sentence existed. Tapping the placeholder is how
          // they set it for the first time.
          const SizedBox(height: 12),
          GestureDetector(
            onTap: onEditIdentity,
            behavior: HitTestBehavior.opaque,
            child: Row(
              children: [
                Icon(Icons.auto_awesome_rounded,
                    size: 15, color: AppColors.purpleLight),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    (user?.identitySentence ?? '').trim().isEmpty
                        ? 'Who are you becoming?'
                        : user!.identitySentence!.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: (user?.identitySentence ?? '').trim().isEmpty
                          ? BrandColors.inkDim(context)
                          : BrandColors.inkSoft(context),
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                      fontStyle: (user?.identitySentence ?? '').trim().isEmpty
                          ? FontStyle.normal
                          : FontStyle.italic,
                    ),
                  ),
                ),
                Icon(Icons.chevron_right_rounded,
                    size: 18, color: BrandColors.inkDim(context)),
              ],
            ),
          ),
          if (user != null && user!.identities.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final id in user!.identities)
                  _IdentityPill(label: id),
                _IdentityPill(label: 'Chronotype: ${user!.chronotype.label}'),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _IdentityPill extends StatelessWidget {
  const _IdentityPill({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.purple.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColors.purpleLight.withValues(alpha: 0.40),
        ),
      ),
      child: Text(
        label,
        style: GoogleFonts.bricolageGrotesque(
          color: BrandColors.ink(context),
          fontSize: 13,
        ),
      ),
    );
  }
}

/// Promoted Premium entry that sits right under the profile card at
/// the top of Settings. Free users see a gradient "Upgrade" pitch;
/// premium users see an "Active" status pill with a Manage Billing
/// trailing action. Listens to SubscriptionService so a checkout that
/// flips premium while this screen is open updates without a rebuild.
class _PremiumHeroCard extends StatelessWidget {
  const _PremiumHeroCard({
    required this.onUpgrade,
    required this.onManage,
  });

  final VoidCallback onUpgrade;
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SubscriptionService(),
      builder: (context, _) {
        final svc = SubscriptionService();
        if (svc.isPremium) return _PremiumActiveCard(onManage: onManage);
        // During the promo, hide the upgrade hero entirely — the free-mode
        // line surfaces elsewhere; Settings just doesn't nag.
        if (svc.freeModeActive) return const SizedBox.shrink();
        if (isAppStoreBuild) return const SizedBox.shrink();
        return _PremiumUpgradeCard(onTap: onUpgrade);
      },
    );
  }
}

/// Free user variant — a vivid gradient pitch tile that taps through
/// to the paywall. Designed to feel like a hero CTA, not a list row.
class _PremiumUpgradeCard extends StatelessWidget {
  const _PremiumUpgradeCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          HapticFeedback.lightImpact();
          onTap();
        },
        borderRadius: BorderRadius.circular(24),
        child: Container(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFFA855F7),
                Color(0xFFEC4899),
                Color(0xFFF472B6),
              ],
            ),
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFEC4899).withValues(alpha: 0.42),
                blurRadius: 28,
                spreadRadius: -6,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.18),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.45),
                    width: 1.4,
                  ),
                ),
                child: const Icon(
                  Icons.workspace_premium_rounded,
                  color: Colors.white,
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Upgrade to Premium',
                      style: GoogleFonts.bricolageGrotesque(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Unlimited habits, AI Coach, cinematic celebrations',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.92),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.22),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.5),
                  ),
                ),
                child: const Text(
                  'See plans',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Premium user variant — a calm tinted card showing the active
/// status with a Manage subscription trailing action that opens the
/// Stripe billing portal.
class _PremiumActiveCard extends StatelessWidget {
  const _PremiumActiveCard({required this.onManage});
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    final tier = SubscriptionService().tier;
    final tierLabel = tier == SubscriptionTier.premiumLifetime
        ? 'Lifetime'
        : 'Premium · monthly';
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.purple.withValues(alpha: 0.28),
            AppColors.pink.withValues(alpha: 0.18),
          ],
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: AppColors.pinkLight.withValues(alpha: 0.40),
        ),
        boxShadow: [
          BoxShadow(
            color: AppColors.pink.withValues(alpha: 0.22),
            blurRadius: 22,
            spreadRadius: -8,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: AppColors.buttonGradient,
              boxShadow: [
                BoxShadow(
                  color: AppColors.pink.withValues(alpha: 0.40),
                  blurRadius: 14,
                ),
              ],
            ),
            child: const Icon(Icons.workspace_premium_rounded,
                color: Colors.white, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'Mood8 Premium',
                      style: GoogleFonts.bricolageGrotesque(
                        color: BrandColors.ink(context),
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        height: 1.1,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(Icons.check_circle_rounded,
                        size: 14, color: AppColors.pinkLight),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  tierLabel,
                  style: TextStyle(
                    color: BrandColors.inkSoft(context),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.2,
                  ),
                ),
              ],
            ),
          ),
          // An iPhone must not point at any payment page outside the store.
          if (!isAppStoreBuild) const SizedBox(width: 8),
          if (!isAppStoreBuild) TextButton(
            onPressed: () {
              HapticFeedback.lightImpact();
              onManage();
            },
            style: TextButton.styleFrom(
              foregroundColor: BrandColors.ink(context),
              backgroundColor:
                  BrandColors.bgCard(context).withValues(alpha: 0.65),
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(
                  color: AppColors.purple.withValues(alpha: 0.35),
                ),
              ),
            ),
            child: const Text(
              'Manage',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}


/// Master switch for habit reminders. Off → cancels every per-habit
/// slot at the OS level via [HabitReminderService.cancelAll] without
/// touching per-habit `remindersEnabled` fields, so flipping back on
/// restores the user's choices.
class _HabitRemindersMasterTile extends StatefulWidget {
  @override
  State<_HabitRemindersMasterTile> createState() =>
      _HabitRemindersMasterTileState();
}

class _HabitRemindersMasterTileState extends State<_HabitRemindersMasterTile> {
  bool _value = HabitReminderService().globallyEnabled;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    HabitReminderService().loadGlobalSetting().then((v) {
      if (!mounted) return;
      setState(() => _value = v);
    });
  }

  Future<void> _onChanged(bool v) async {
    setState(() {
      _value = v;
      _busy = true;
    });
    try {
      if (v && !NotificationService().isGranted) {
        await NotificationService().requestPermission();
      }
      await HabitReminderService().setGloballyEnabled(v);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsToggle(
      icon: Icons.notifications_active_rounded,
      title: 'Habit reminders',
      subtitle: _busy
          ? 'Updating…'
          : _value
              ? 'Per-habit reminders are armed'
              : 'Master switch off — no habit reminders fire',
      value: _value,
      onChanged: _busy ? null : _onChanged,
    );
  }
}
