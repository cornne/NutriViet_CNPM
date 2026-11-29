import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../l10n/app_locale.dart';
import '../services/auth_service.dart';
import '../services/local_guest_store.dart';
import '../services/profile_service.dart';
import '../theme/nutriviet_glass.dart';
import '../theme/nutriviet_liquid_glass.dart';
import '../theme/nutriviet_route.dart';
import '../widgets/nutriviet_glass_modal.dart';
import '../widgets/nutriviet_notice.dart';
import '../widgets/nutriviet_shimmer.dart';
import '../widgets/nutriviet_ui.dart';
import 'allergy_profile_screen.dart';
import 'community_feed_screen.dart';
import 'login_screen.dart';
import 'packaging_scanner_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  final Map<String, dynamic>? user;

  const HomeScreen({super.key, this.user});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const Color _brandGreen = Color(0xFF14803C);
  static const Color _riskHighRed = Color(0xFFDC2626);

  final ValueNotifier<int> _tabNotifier = ValueNotifier<int>(0); // 0: Home, 1: Community, 2: History, 3: Settings

  int _userId = 0;
  String _userName = '';
  String _userEmail = '';
  String _userRole = 'user';
  String _authToken = '';
  bool _isGuest = false;
  int _communityRefreshTick = 0;
  String _langPref = AppLocale.code;

  // Real data from Backend SQLite DB & FoodOn Hybrid Engine (or LocalGuestStore for Guest)
  List<Map<String, dynamic>> _allergens = [];
  List<Map<String, dynamic>> _chronics = [];
  List<Map<String, dynamic>> _familyMembers = [];

  List<Map<String, dynamic>> _scans = [];
  int _monthlyScans = 0;
  int _monthlyWarnings = 0;
  bool _loadingInitialData = true;

  // Granular ValueNotifiers isolate high-frequency Home/History UI interactions
  // so tapping avatars, categories, or scan cards never rebuilds all 4 tabs.
  final ValueNotifier<String> _selectedMemberNotifier = ValueNotifier<String>('');
  final ValueNotifier<String> _selectedCategoryNotifier =
      ValueNotifier<String>('sugar');
  final ValueNotifier<bool> _loadingCategoryNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<List<Map<String, dynamic>>> _categoryItemsNotifier =
      ValueNotifier<List<Map<String, dynamic>>>(const []);
  final ValueNotifier<Set<int>> _expandedScansNotifier =
      ValueNotifier<Set<int>>(<int>{});

  String get _selectedMemberName => _selectedMemberNotifier.value;
  String get _selectedCategory => _selectedCategoryNotifier.value;

  late final VoidCallback _localeListener;
  Map<String, dynamic>? _cachedUserMap;

  static String _snapshotKey(bool isGuest, int userId) =>
      isGuest ? 'nv_home_snapshot_v1_guest' : 'nv_home_snapshot_v1_u_$userId';

  String _allergenSignature() {
    final alCodes = _allergens
        .map((a) => (a['code'] ?? '').toString())
        .where((s) => s.isNotEmpty)
        .toList()
      ..sort();
    final chCodes = _chronics
        .map((c) => (c['code'] ?? c['chronic_code'] ?? '').toString())
        .where((s) => s.isNotEmpty)
        .toList()
      ..sort();
    return '${alCodes.join(',')}|${chCodes.join(',')}';
  }

  Map<String, dynamic> get _activeUserMap {
    final existing = _cachedUserMap;
    final resolvedRole = _isGuest ? 'guest' : _userRole;
    final resolvedToken = _isGuest ? '' : _authToken;
    if (existing != null &&
        existing['id'] == _userId &&
        existing['full_name'] == _userName &&
        existing['email'] == _userEmail &&
        existing['role'] == resolvedRole &&
        existing['token'] == resolvedToken &&
        existing['is_guest'] == _isGuest) {
      return existing;
    }
    final next = <String, dynamic>{
      'id': _userId,
      'full_name': _userName,
      'email': _userEmail,
      'role': resolvedRole,
      'token': resolvedToken,
      'is_guest': _isGuest,
    };
    _cachedUserMap = next;
    return next;
  }

  void _openLoginFromGuest() {
    Navigator.push(
      context,
      NutriVietPageRoute(builder: (_) => const LoginScreen()),
    );
  }

  @override
  void initState() {
    super.initState();
    final initial = widget.user;
    if (initial != null) {
      final uid = initial['id'] ?? 0;
      _userId = uid is int ? uid : (int.tryParse(uid.toString()) ?? 0);
      _userName = (initial['full_name'] ?? '').toString();
      _userEmail = (initial['email'] ?? '').toString();
      _userRole = (initial['role'] ?? 'user').toString();
      _authToken = (initial['token'] ?? '').toString();
      _isGuest = AuthService.isGuest(initial);
    }
    _localeListener = () {
      if (!mounted) return;
      final newLang = AppLocale.code;
      if (_langPref != newLang) {
        setState(() {
          _langPref = newLang;
        });
        _loadCategoryConcepts(_selectedCategory);
      } else {
        setState(() {});
      }
    };
    AppLocale.current.addListener(_localeListener);
    _initSessionAndData();
  }

  @override
  void dispose() {
    AppLocale.current.removeListener(_localeListener);
    _tabNotifier.dispose();
    _selectedMemberNotifier.dispose();
    _selectedCategoryNotifier.dispose();
    _loadingCategoryNotifier.dispose();
    _categoryItemsNotifier.dispose();
    _expandedScansNotifier.dispose();
    super.dispose();
  }

  String get _shortName {
    if (_selectedMemberName.isNotEmpty) {
      return AppLocale.translateMemberName(_selectedMemberName);
    }
    if (_isGuest) {
      return AppLocale.t('Khách', 'Guest');
    }
    final trimmed = _userName.trim();
    if (trimmed.isEmpty) return AppLocale.t('Tôi', 'Me');
    final parts = trimmed.split(RegExp(r'\s+'));
    final target = parts.length > 3 ? parts.first : parts.last;
    return target[0].toUpperCase() + (target.length > 1 ? target.substring(1) : '');
  }

  Future<bool> _hydrateHomeSnapshot(bool isGuest, int userId) async {
    if (!isGuest && userId <= 0) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_snapshotKey(isGuest, userId));
      if (raw == null || raw.isEmpty) return false;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return false;
      final snap = Map<String, dynamic>.from(decoded);
      if (!mounted) return false;

      final cachedAllergens = (snap['allergens'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final cachedChronics = (snap['chronics'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final cachedMembers = (snap['family_members'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final cachedScans = (snap['scans'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final cachedCategoryItems = (snap['category_items'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final cachedCategory = (snap['category'] ?? 'sugar').toString();
      final cachedMember = (snap['selected_member'] ?? '').toString();

      final initialExpanded = <int>{};
      for (final sc in cachedScans) {
        final ev = sc['evaluation'];
        if (ev is Map && ev['red_triggers'] is List && (ev['red_triggers'] as List).isNotEmpty) {
          final sid = sc['id'];
          if (sid is int) initialExpanded.add(sid);
        }
      }
      if (initialExpanded.isEmpty && cachedScans.isNotEmpty) {
        final firstId = cachedScans.first['id'];
        if (firstId is int) initialExpanded.add(firstId);
      }

      _selectedMemberNotifier.value = cachedMember.isNotEmpty
          ? cachedMember
          : (cachedMembers.isNotEmpty
              ? (cachedMembers.first['member_name'] ?? '').toString()
              : '');
      if (const {'sugar', 'salt', 'fat', 'allergen'}.contains(cachedCategory)) {
        _selectedCategoryNotifier.value = cachedCategory;
      }
      if (cachedCategoryItems.isNotEmpty) {
        _categoryItemsNotifier.value = cachedCategoryItems;
        _loadingCategoryNotifier.value = false;
      }
      _expandedScansNotifier.value = initialExpanded;

      setState(() {
        _allergens = cachedAllergens;
        _chronics = cachedChronics;
        _familyMembers = cachedMembers;
        _scans = cachedScans;
        _monthlyScans = (snap['monthly_scans'] as num?)?.toInt() ?? 0;
        _monthlyWarnings = (snap['monthly_warnings'] as num?)?.toInt() ?? 0;
        _loadingInitialData = false;
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _saveHomeSnapshot() async {
    if (!_isGuest && _userId <= 0) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final payload = <String, dynamic>{
        'allergens': _allergens,
        'chronics': _chronics,
        'family_members': _familyMembers,
        'scans': _scans.take(20).toList(),
        'monthly_scans': _monthlyScans,
        'monthly_warnings': _monthlyWarnings,
        'selected_member': _selectedMemberName,
        'category': _selectedCategory,
        'category_items': _categoryItemsNotifier.value.take(6).toList(),
      };
      await prefs.setString(
        _snapshotKey(_isGuest, _userId),
        jsonEncode(payload),
      );
    } catch (_) {
      // Best-effort instant-launch cache; never interrupt user flow.
    }
  }

  Future<void> _initSessionAndData() async {
    final session = await AuthService.getSession();
    final merged = <String, dynamic>{
      if (session != null) ...session,
      if (widget.user != null) ...widget.user!,
    };
    if ((merged['token'] ?? '').toString().isEmpty &&
        session != null &&
        (session['token'] ?? '').toString().isNotEmpty &&
        merged['is_guest'] != true) {
      merged['token'] = session['token'];
    }
    final uid = merged['id'] ?? 0;
    final parsedUid = uid is int ? uid : (int.tryParse(uid.toString()) ?? 0);
    final isGuestMode = AuthService.isGuest(merged);
    final name = (merged['full_name'] ?? '').toString();
    final email = (merged['email'] ?? '').toString();
    final role = (merged['role'] ?? (isGuestMode ? 'guest' : 'user')).toString();
    final token = isGuestMode ? '' : (merged['token'] ?? '').toString();

    if (!mounted) return;
    setState(() {
      _userId = parsedUid;
      _userName = name;
      _userEmail = email;
      _userRole = role;
      _authToken = token;
      _isGuest = isGuestMode;
      _langPref = AppLocale.code;
    });

    // Stale-While-Revalidate: show cached Home data immediately at ~0ms,
    // then refresh profile & category concepts in parallel in the background.
    await _hydrateHomeSnapshot(isGuestMode, parsedUid);
    final allergenSigBefore = _allergenSignature();

    await Future.wait([
      _refreshUserData(skipCategoryReloadIfSigMatches: allergenSigBefore),
      _loadCategoryConcepts(_selectedCategory),
    ]);
    if (mounted && _loadingInitialData) {
      setState(() => _loadingInitialData = false);
    }
  }

  Future<void> _refreshUserData({String? skipCategoryReloadIfSigMatches}) async {
    if (!_isGuest && _userId <= 0) {
      if (mounted && _loadingInitialData) {
        setState(() => _loadingInitialData = false);
      }
      return;
    }
    final results = _isGuest
        ? await Future.wait([
            LocalGuestStore.getAllergens(),
            LocalGuestStore.getChronics(),
            LocalGuestStore.getFamilyMembers(),
            LocalGuestStore.getScans(),
            LocalGuestStore.getSettings(),
          ])
        : await Future.wait([
            ProfileService.getAllergens(_userId),
            ProfileService.getChronics(_userId),
            ProfileService.getFamilyMembers(_userId),
            ProfileService.getScans(_userId),
            ProfileService.getSettings(_userId),
          ]);
    if (!mounted) return;

    String? backendLang;
    if (results[4]['success'] == true && results[4]['settings'] is Map) {
      final s = results[4]['settings'] as Map;
      final l = (s['language'] ?? '').toString();
      if (l == 'vi' || l == 'en') {
        backendLang = l;
      }
    }
    if (backendLang != null && backendLang != AppLocale.code) {
      await AppLocale.setLanguage(backendLang);
    }

    String? refreshedUserName;
    if (!_isGuest) {
      final session = await AuthService.getSession();
      final storedName = (session?['full_name'] ?? '').toString().trim();
      if (storedName.isNotEmpty) {
        refreshedUserName = storedName;
      }
    }

    if (!mounted) return;
    final nextExpanded = Set<int>.from(_expandedScansNotifier.value);
    String nextSelectedMember = _selectedMemberName;

    setState(() {
      _loadingInitialData = false;
      _langPref = AppLocale.code;
      if (refreshedUserName != null) {
        _userName = refreshedUserName;
      }
      if (results[0]['success'] == true) {
        _allergens = List<Map<String, dynamic>>.from(results[0]['allergens'] ?? []);
      }
      if (results[1]['success'] == true) {
        _chronics = List<Map<String, dynamic>>.from(results[1]['chronics'] ?? []);
      }
      if (results[2]['success'] == true) {
        _familyMembers = List<Map<String, dynamic>>.from(results[2]['members'] ?? []);
        final hasSelected = _familyMembers.any(
          (m) => (m['member_name'] ?? '').toString() == nextSelectedMember,
        );
        if (_familyMembers.isNotEmpty && (nextSelectedMember.isEmpty || !hasSelected)) {
          nextSelectedMember = (_familyMembers.first['member_name'] ?? '').toString();
        }
      }
      if (results[3]['success'] == true) {
        _scans = List<Map<String, dynamic>>.from(results[3]['scans'] ?? []);
        _monthlyScans = (results[3]['monthly_scans'] ?? 0) as int;
        _monthlyWarnings = (results[3]['monthly_warnings'] ?? 0) as int;
        for (final sc in _scans) {
          final ev = sc['evaluation'];
          if (ev is Map) {
            final reds = ev['red_triggers'];
            if (reds is List && reds.isNotEmpty) {
              final sid = sc['id'];
              if (sid is int) {
                nextExpanded.add(sid);
              }
            }
          }
        }
        if (nextExpanded.isEmpty && _scans.isNotEmpty) {
          final firstId = _scans.first['id'];
          if (firstId is int) {
            nextExpanded.add(firstId);
          }
        }
      }
    });

    if (_selectedMemberNotifier.value != nextSelectedMember) {
      _selectedMemberNotifier.value = nextSelectedMember;
    }
    _expandedScansNotifier.value = nextExpanded;

    final allergenSigAfter = _allergenSignature();
    if (skipCategoryReloadIfSigMatches == null ||
        allergenSigAfter != skipCategoryReloadIfSigMatches) {
      await _loadCategoryConcepts(_selectedCategory);
    }
    _saveHomeSnapshot();
  }

  Future<void> _loadCategoryConcepts(String category) async {
    if (!mounted) return;
    final alCodes = _allergens
        .map((a) => (a['code'] ?? '').toString())
        .where((s) => s.isNotEmpty)
        .toList();
    final chCodes = _chronics
        .map((c) => (c['code'] ?? c['chronic_code'] ?? '').toString())
        .where((s) => s.isNotEmpty)
        .toList();

    final cached = ProfileService.peekCachedCategoryConcepts(
      category: category,
      allergens: alCodes,
      chronics: chCodes,
      limit: 12,
    );
    if (cached != null) {
      _selectedCategoryNotifier.value = category;
      _loadingCategoryNotifier.value = false;
      _categoryItemsNotifier.value =
          List<Map<String, dynamic>>.from(cached['items'] ?? []);
      return;
    }

    final switchingCategory = _selectedCategoryNotifier.value != category;
    _selectedCategoryNotifier.value = category;
    // Keep hydrated SWR items visible on first launch while refreshing quietly.
    if (switchingCategory || _categoryItemsNotifier.value.isEmpty) {
      _loadingCategoryNotifier.value = true;
    }

    final res = await ProfileService.getCategoryConcepts(
      category: category,
      allergens: alCodes,
      chronics: chCodes,
      lang: AppLocale.code,
      limit: 12,
    );

    if (!mounted || _selectedCategoryNotifier.value != category) return;
    _loadingCategoryNotifier.value = false;
    if (res['success'] == true) {
      _categoryItemsNotifier.value =
          List<Map<String, dynamic>>.from(res['items'] ?? []);
      _saveHomeSnapshot();
    }
  }

  Future<void> _openAllergyProfile() async {
    final result = await Navigator.push(
      context,
      NutriVietPageRoute(
        builder: (_) => AllergyProfileScreen(
          userId: _userId,
          userName: _userName,
          userEmail: _userEmail,
          isGuest: _isGuest,
        ),
      ),
    );
    if (result != null && result is Map) {
      final updatedName = result['full_name'] ?? result['name'];
      if (updatedName != null && updatedName.toString().isNotEmpty) {
        setState(() => _userName = updatedName.toString());
      }
    }
    await _refreshUserData();
  }

  Future<void> _openAddFamilyMemberDialog() async {
    final nameCtrl = TextEditingController();
    final relCtrl = TextEditingController(
      text: AppLocale.t('Người thân', 'Family'),
    );

    await showNutriVietGlassDialog(
      context: context,
      builder: (ctx) {
        return NutriVietGlassDialog(
          title: Text(
            AppLocale.t('Thêm hồ sơ gia đình', 'Add Family Profile'),
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: Color(0xFF111827),
            ),
          ),
          content: DefaultTextStyle(
            style: const TextStyle(color: Color(0xFF111827)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  style: const TextStyle(color: Color(0xFF111827)),
                  decoration: InputDecoration(
                    labelText: AppLocale.t(
                      'Tên thành viên (VD: Mẹ, Bé An)',
                      'Member name (e.g., Mom, Leo)',
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: relCtrl,
                  style: const TextStyle(color: Color(0xFF111827)),
                  decoration: InputDecoration(
                    labelText: AppLocale.t('Mối quan hệ', 'Relationship'),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            NutriVietGlassPillButton(
              height: 42,
              variant: NutriVietGlassButtonVariant.neutral,
              label: AppLocale.t('Hủy', 'Cancel'),
              onPressed: () => Navigator.pop(ctx),
            ),
            NutriVietGlassPillButton(
              height: 42,
              label: AppLocale.t('Lưu hồ sơ', 'Save profile'),
              onPressed: () async {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;
                final res = _isGuest
                    ? await LocalGuestStore.addFamilyMember(
                        memberName: name,
                        relationship: relCtrl.text.trim(),
                      )
                    : await ProfileService.addFamilyMember(
                        userId: _userId,
                        memberName: name,
                        relationship: relCtrl.text.trim(),
                      );
                if (!ctx.mounted) return;
                Navigator.pop(ctx);
                if (res['success'] == true) {
                  setState(() {
                    _familyMembers = List<Map<String, dynamic>>.from(res['members'] ?? []);
                  });
                  _selectedMemberNotifier.value = name;
                  _saveHomeSnapshot();
                } else if (mounted) {
                  showNutriVietNotice(
                    context,
                    (res['message'] ??
                            AppLocale.t(
                              'Không thể thêm hồ sơ.',
                              'Unable to add profile.',
                            ))
                        .toString(),
                    tone: NutriVietNoticeTone.error,
                  );
                }
              },
            ),
          ],
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Screen 3: Full-Screen Camera / Packaging Label Scanner
  // ---------------------------------------------------------------------------
  Future<void> _openScannerScreen() async {
    HapticFeedback.lightImpact();
    final scanRes = await Navigator.push<Map<String, dynamic>>(
      context,
      PageRouteBuilder(
        fullscreenDialog: true,
        transitionDuration: const Duration(milliseconds: 240),
        reverseTransitionDuration: const Duration(milliseconds: 200),
        pageBuilder: (_, __, ___) => PackagingScannerScreen(
          userId: _userId,
          memberName: _shortName,
          isGuest: _isGuest,
        ),
        transitionsBuilder: (_, animation, __, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 1.0),
              end: Offset.zero,
            ).animate(curved),
            child: RepaintBoundary(child: child),
          );
        },
      ),
    );

    if (scanRes != null && scanRes['success'] == true) {
      await _refreshUserData();
      if (!mounted) return;
      final latest = scanRes['latest_scan'];
      if (latest is Map<String, dynamic>) {
        _tabNotifier.value = 2;
        if (latest['id'] is int) {
          _expandedScansNotifier.value = {
            ..._expandedScansNotifier.value,
            latest['id'] as int,
          };
        }
      }
    }
  }

  Widget _buildRiskPill(String riskLevel, {String? customLabel}) {
    return NutriVietRiskPill(riskLevel: riskLevel, customLabel: customLabel);
  }

  // ---------------------------------------------------------------------------
  // Concept Detail Bottom Sheet (Pure Official English FoodOn — Zero Fallback)
  // ---------------------------------------------------------------------------
  void _showConceptDetailSheet(Map<String, dynamic> item) {
    final code = (item['code'] ?? item['curie'] ?? '').toString();
    final curie = (item['curie'] ?? '').toString();
    final title = (item['title_en'] ?? item['label_en'] ?? item['title'] ?? curie).toString();
    final desc = (item['description_en'] ?? item['definition_en'] ?? item['description'] ?? '').toString();
    final riskLevel = (item['risk_level'] ?? 'low').toString();
    final lineageNodes = List<Map<String, dynamic>>.from(item['lineage_nodes'] ?? []);
    final enTerms = List<String>.from(item['terms_en'] ?? []);
    final ecodes = List<String>.from(item['ecodes'] ?? []);

    showNutriVietGlassSheet(
      context: context,
      isScrollControlled: true,
      anchor: NutriVietGlassSheetAnchor.attached,
      grabber: true,
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      builder: (ctx) {
        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE5EDE7),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      code,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                        color: Color(0xFF111827),
                      ),
                    ),
                  ),
                  _buildRiskPill(riskLevel),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                desc,
                style: const TextStyle(
                  fontSize: 14.5,
                  color: Color(0xFF4B5563),
                  height: 1.45,
                ),
              ),
              if (ecodes.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  AppLocale.t(
                    'Mã phụ gia quốc tế: ${ecodes.join(", ")}',
                    'International additive code: ${ecodes.join(", ")}',
                  ),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _brandGreen,
                  ),
                ),
              ],
              if (enTerms.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  AppLocale.t(
                    'Tên gọi gốc FoodOn: ${enTerms.join(", ")}',
                    'FoodOn synonyms: ${enTerms.join(", ")}',
                  ),
                  style: const TextStyle(fontSize: 13, color: Color(0xFF374151)),
                ),
              ],
              if (lineageNodes.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  AppLocale.t(
                    'Phân cấp nhóm chất thực phẩm:',
                    'Food Classification Hierarchy:',
                  ),
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF111827),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: lineageNodes.map((n) {
                    final lbl = (n['display_label_en'] ?? n['label_en'] ?? '').toString();
                    if (lbl.isEmpty) return const SizedBox.shrink();
                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        lbl,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF374151),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ] else ...[
                const SizedBox(height: 8),
                Text(
                  AppLocale.t('Mã định danh: $curie', 'Identifier: $curie'),
                  style: const TextStyle(fontSize: 12, color: Color(0xFF9CA3AF)),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 0: Trang chủ / Home
  // ---------------------------------------------------------------------------
  Widget _buildHomeTab() {
    final members = _familyMembers.isNotEmpty
        ? _familyMembers
        : [
            {'id': 0, 'member_name': _shortName, 'is_primary': 1}
          ];

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        color: _brandGreen,
        onRefresh: _refreshUserData,
        child: NutriVietGlassScrollArea(
          child: ListView(
            scrollCacheExtent: const ScrollCacheExtent.pixels(900),
            physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics()),
            addRepaintBoundaries: false,
            padding: const EdgeInsets.fromLTRB(0, 18, 0, 120),
            children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                AppLocale.t('Trang chủ', 'Home'),
                style: const TextStyle(
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF111827),
                  letterSpacing: -0.5,
                ),
              ),
            ),
            const SizedBox(height: 14),

            // Main Hero Emerald Card (zero blur shadow, zero sheen sweep,
            // isolated RepaintBoundary for locked 120 Hz scrolling)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: RepaintBoundary(
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF188843),
                      Color(0xFF116A33),
                    ],
                  ),
                  border: Border.all(
                    color: const Color(0xFF219650),
                    width: 1.0,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: _openAllergyProfile,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.24),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  PhosphorIcon(
                                    _allergens.isNotEmpty
                                        ? PhosphorIconsFill.shieldCheck
                                        : PhosphorIconsBold.shieldWarning,
                                    color: Colors.white,
                                    size: 13,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    _allergens.isNotEmpty
                                        ? AppLocale.t(
                                            'THÁNG NÀY · ${_allergens.length} DỊ ỨNG',
                                            'THIS MONTH · ${_allergens.length} ALLERGIES',
                                          )
                                        : AppLocale.t(
                                            'THÁNG NÀY · CHƯA CÀI DỊ ỨNG',
                                            'THIS MONTH · SET ALLERGIES',
                                          ),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          NutriVietPressScale(
                            pressedScale: 0.90,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                showNutriVietNotice(
                                  context,
                                  AppLocale.t(
                                    'Thống kê số nhãn thực phẩm đã quét và số cảnh báo phát hiện trong tháng hiện tại.',
                                    'Summary of food labels scanned and warnings detected in the current month.',
                                  ),
                                  tone: NutriVietNoticeTone.info,
                                );
                              },
                              child: const Padding(
                                padding: EdgeInsets.all(4),
                                child: PhosphorIcon(
                                  PhosphorIconsDuotone.info,
                                  color: Colors.white,
                                  size: 21,
                                  duotoneSecondaryOpacity: 0.28,
                                  duotoneSecondaryColor: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                          const SizedBox(height: 6),
                          if (_loadingInitialData && _scans.isEmpty)
                            NutriVietShimmerGroup(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const SizedBox(height: 6),
                                  NutriVietShimmerBox(
                                    width: 72,
                                    height: 46,
                                    borderRadius: 14,
                                    baseColor:
                                        Colors.white.withValues(alpha: 0.24),
                                    highlightColor: Colors.white,
                                  ),
                                  const SizedBox(height: 12),
                                  NutriVietShimmerBox(
                                    width: 230,
                                    height: 14,
                                    borderRadius: 7,
                                    baseColor:
                                        Colors.white.withValues(alpha: 0.22),
                                    highlightColor: Colors.white,
                                  ),
                                ],
                              ),
                            )
                          else ...[
                            TweenAnimationBuilder<double>(
                              tween: Tween<double>(
                                  begin: 0, end: _monthlyScans.toDouble()),
                              duration: const Duration(milliseconds: 620),
                              curve: Curves.easeOutCubic,
                              builder: (context, val, _) {
                                return Text(
                                  '${val.round()}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 56,
                                    fontWeight: FontWeight.w800,
                                    height: 1.05,
                                  ),
                                );
                              },
                            ),
                            const SizedBox(height: 6),
                            Text(
                              AppLocale.t(
                                'Đã đọc $_monthlyScans nhãn · Phát hiện $_monthlyWarnings cảnh báo',
                                'Read $_monthlyScans labels · Detected $_monthlyWarnings warnings',
                              ),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          const SizedBox(height: 22),

                          // HỒ SƠ GIA ĐÌNH / FAMILY PROFILES Header Row
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                AppLocale.t('HỒ SƠ GIA ĐÌNH', 'FAMILY PROFILES'),
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.92),
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.4,
                                ),
                              ),
                              NutriVietPressScale(
                                pressedScale: 0.95,
                                child: GestureDetector(
                                  onTap: _openAllergyProfile,
                                  child: Row(
                                    children: [
                                      Text(
                                        AppLocale.t(
                                            'Quản lý hồ sơ', 'Manage profiles'),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      const PhosphorIcon(
                                        PhosphorIconsBold.caretRight,
                                        color: Colors.white,
                                        size: 15,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),

                          // Family Member Glass Avatars Row (zero ShaderMask saveLayer +
                          // isolated ValueListenableBuilder so taps never rebuild HomeScreen)
                          ValueListenableBuilder<String>(
                            valueListenable: _selectedMemberNotifier,
                            builder: (context, selectedMember, _) {
                              return SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                physics: const BouncingScrollPhysics(),
                                child: Row(
                                  children: [
                                    ...members.map((m) {
                                      final rawName =
                                          (m['member_name'] ?? _shortName)
                                              .toString();
                                      final mName =
                                          AppLocale.translateMemberName(rawName);
                                      final isSelected =
                                          rawName == selectedMember ||
                                              (selectedMember.isEmpty &&
                                                  m == members.first);
                                      return Padding(
                                        padding: const EdgeInsets.only(right: 22),
                                        child: NutriVietPressScale(
                                          pressedScale: 0.93,
                                          enableHaptic: true,
                                          child: GestureDetector(
                                            onTap: () {
                                              if (_selectedMemberNotifier.value !=
                                                  rawName) {
                                                _selectedMemberNotifier.value =
                                                    rawName;
                                                _saveHomeSnapshot();
                                              }
                                            },
                                            child: Column(
                                              children: [
                                                AnimatedScale(
                                                  scale:
                                                      isSelected ? 1.06 : 0.96,
                                                  duration: const Duration(
                                                      milliseconds: 220),
                                                  curve: Curves.easeOutBack,
                                                  child: AnimatedContainer(
                                                    duration: const Duration(
                                                        milliseconds: 220),
                                                    curve: Curves.easeOutCubic,
                                                    width: 54,
                                                    height: 54,
                                                    decoration: BoxDecoration(
                                                      shape: BoxShape.circle,
                                                      gradient: LinearGradient(
                                                        begin:
                                                            Alignment.topLeft,
                                                        end: Alignment
                                                            .bottomRight,
                                                        colors: isSelected
                                                            ? [
                                                                Colors.white
                                                                    .withValues(
                                                                        alpha:
                                                                            0.34),
                                                                const Color(
                                                                        0xFF86EFAC)
                                                                    .withValues(
                                                                        alpha:
                                                                            0.22),
                                                              ]
                                                            : [
                                                                Colors.white
                                                                    .withValues(
                                                                        alpha:
                                                                            0.18),
                                                                Colors.white
                                                                    .withValues(
                                                                        alpha:
                                                                            0.08),
                                                              ],
                                                      ),
                                                      border: Border.all(
                                                        color: isSelected
                                                            ? Colors.white
                                                            : Colors.white
                                                                .withValues(
                                                                    alpha: 0.45),
                                                        width: isSelected
                                                            ? 2.4
                                                            : 1.3,
                                                      ),
                                                    ),
                                                    child: Center(
                                                      child: PhosphorIcon(
                                                        PhosphorIconsDuotone
                                                            .user,
                                                        color: Colors.white,
                                                        size: 27,
                                                        duotoneSecondaryOpacity:
                                                            isSelected
                                                                ? 0.38
                                                                : 0.24,
                                                        duotoneSecondaryColor:
                                                            Colors.white,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(height: 6),
                                                Text(
                                                  mName,
                                                  style: TextStyle(
                                                    color: Colors.white
                                                        .withValues(
                                                            alpha: isSelected
                                                                ? 1.0
                                                                : 0.85),
                                                    fontSize: 13.5,
                                                    fontWeight: isSelected
                                                        ? FontWeight.w700
                                                        : FontWeight.w500,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      );
                                    }),

                                    // Dashed "+ Thêm / Add" button
                                    NutriVietPressScale(
                                      pressedScale: 0.93,
                                      enableHaptic: true,
                                      child: GestureDetector(
                                        onTap: _openAddFamilyMemberDialog,
                                        child: Column(
                                          children: [
                                            CustomPaint(
                                              painter: _DashedCirclePainter(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.85)),
                                              child: const SizedBox(
                                                width: 54,
                                                height: 54,
                                                child: Center(
                                                  child: PhosphorIcon(
                                                    PhosphorIconsBold.plus,
                                                    color: Colors.white,
                                                    size: 24,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              AppLocale.t('Thêm', 'Add'),
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 18),

                          // Bottom Liquid Glass Pill Button "[ ] Quét nhãn / Scan label"
                          NutriVietPressScale(
                            pressedScale: 0.965,
                            enableHaptic: true,
                            child: GestureDetector(
                              onTap: _openScannerScreen,
                              child: Container(
                                width: double.infinity,
                                height: 50,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(24),
                                  gradient: const LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Color(0xFCFFFFFF),
                                      Color(0xECF4FBF6),
                                    ],
                                  ),
                                  border: Border.all(
                                    color: Colors.white,
                                    width: 1.2,
                                  ),
                                ),
                                child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const PhosphorIcon(
                                        PhosphorIconsDuotone.scan,
                                        color: _brandGreen,
                                        size: 22,
                                        duotoneSecondaryOpacity: 0.25,
                                        duotoneSecondaryColor: _brandGreen,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        AppLocale.t('Quét nhãn', 'Scan label'),
                                        style: const TextStyle(
                                          color: _brandGreen,
                                          fontSize: 16.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                        ],
                      ),
                    ),
              ),
              ),
            ),

            const SizedBox(height: 20),

            // Category Pills Row (isolated via ValueListenableBuilder so
            // category switches never rebuild Hero card or sibling tabs)
            ValueListenableBuilder<String>(
              valueListenable: _selectedCategoryNotifier,
              builder: (context, selectedCategory, _) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      Expanded(
                        child: _buildCategoryPill(
                          id: 'sugar',
                          selectedCategory: selectedCategory,
                          icon: PhosphorIconsDuotone.cube,
                          label: AppLocale.t('Đường', 'Sugar'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildCategoryPill(
                          id: 'salt',
                          selectedCategory: selectedCategory,
                          icon: PhosphorIconsDuotone.grains,
                          label: AppLocale.t('Muối', 'Salt'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildCategoryPill(
                          id: 'fat',
                          selectedCategory: selectedCategory,
                          icon: PhosphorIconsDuotone.drop,
                          label: AppLocale.t('Chất béo', 'Fat'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _buildCategoryPill(
                          id: 'allergen',
                          selectedCategory: selectedCategory,
                          icon: PhosphorIconsDuotone.shieldWarning,
                          label: AppLocale.t('Dị ứng', 'Allergens'),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),

            const SizedBox(height: 16),

            // Active Category Knowledge Section (isolated ListenableBuilder so
            // switching Sugar/Salt/Fat/Allergen never rebuilds HomeScreen/tabs)
            ListenableBuilder(
              listenable: Listenable.merge([
                _selectedCategoryNotifier,
                _loadingCategoryNotifier,
                _categoryItemsNotifier,
              ]),
              builder: (context, _) {
                final selectedCategory = _selectedCategoryNotifier.value;
                final loadingCategory = _loadingCategoryNotifier.value;
                final categoryItems = _categoryItemsNotifier.value;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        child: Align(
                          key: ValueKey(
                            'cat_title_${selectedCategory}_${AppLocale.code}',
                          ),
                          alignment: Alignment.centerLeft,
                          child: Text(
                            selectedCategory == 'sugar'
                                ? AppLocale.t('Đường', 'Sugar')
                                : (selectedCategory == 'salt'
                                    ? AppLocale.t('Muối', 'Salt')
                                    : (selectedCategory == 'fat'
                                        ? AppLocale.t('Chất béo', 'Fat')
                                        : AppLocale.t('Dị ứng', 'Allergens'))),
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF111827),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (selectedCategory == 'allergen') ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                        child: NutriVietGlassCard(
                          cornerRadius: 20,
                          padding: const EdgeInsets.all(14),
                          onTap: _openAllergyProfile,
                          child: Row(
                            children: [
                              const NutriVietGlassIconTile(
                                icon: PhosphorIconsDuotone.shieldWarning,
                                color: _riskHighRed,
                                size: 44,
                                isCircle: true,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      AppLocale.t(
                                        'Bạn ăn món gì bị dị ứng? (VD: Bơ, Phô mai, Tôm...)',
                                        'Which food caused your allergy? (e.g. Butter, Cheese...)',
                                      ),
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFFB91C1C),
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      AppLocale.t(
                                        'Chạm để tìm món ăn bạn bị dị ứng — Cây FoodOn sẽ tự động BÁO ĐỎ các thành phần liên quan (như Sữa bột, Đạm váng sữa) khi quét nhãn!',
                                        'Tap to search trigger foods — FoodOn automatically triggers a RED ALERT on related label ingredients (like Milk powder, Whey)!',
                                      ),
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Color(0xFF4B5563),
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              const PhosphorIcon(
                                PhosphorIconsBold.caretRight,
                                size: 16,
                                color: _riskHighRed,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (loadingCategory)
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 20),
                        child: NutriVietConceptListSkeleton(itemCount: 3),
                      )
                    else if (categoryItems.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: NutriVietGlassCard(
                          cornerRadius: 22,
                          padding: const EdgeInsets.all(18),
                          child: Text(
                            AppLocale.t(
                              'Không có dữ liệu cho danh mục này.',
                              'No data available for this category.',
                            ),
                            style: const TextStyle(color: Color(0xFF6B7280)),
                          ),
                        ),
                      )
                    else
                      ...categoryItems.take(6).map((item) => Padding(
                            key: ValueKey(
                              'cat_item_${item['id'] ?? item['code'] ?? item['name']}',
                            ),
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                            child: _buildAdditiveOrConceptCard(item),
                          )),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    ),
    );
  }

  Widget _buildCategoryPill({
    required String id,
    required String selectedCategory,
    required IconData icon,
    required String label,
  }) {
    final isSelected = selectedCategory == id;
    return NutriVietPressScale(
      pressedScale: 0.94,
      enableHaptic: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          _loadCategoryConcepts(id);
        },
        child: NutriVietSimulatedGlassRim(
          cornerRadius: 22,
          tone: isSelected
              ? NutriVietLiquidRimTone.emerald
              : NutriVietLiquidRimTone.light,
          strokeWidth: isSelected ? 1.15 : 1.0,
          showSpecularSheen: isSelected,
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: isSelected
                    ? const [Color(0xF0E2F8EB), Color(0xDCD0EEDF)]
                    : const [Color(0xF2FFFFFF), Color(0xDCF3F6F9)],
              ),
              border: Border.all(
                color: isSelected
                    ? _brandGreen.withValues(alpha: 0.34)
                    : const Color(0xFFE2ECE6),
                width: 1.0,
              ),
            ),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PhosphorIcon(
                      icon,
                      size: 16,
                      color: isSelected ? _brandGreen : const Color(0xFF4B5563),
                      duotoneSecondaryOpacity: 0.30,
                      duotoneSecondaryColor: _brandGreen,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      label,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: isSelected ? _brandGreen : const Color(0xFF1F2937),
                        letterSpacing: -0.1,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAdditiveOrConceptCard(Map<String, dynamic> item) {
    final code = (item['code'] ?? item['curie'] ?? '').toString();
    final title = (item['title_en'] ?? item['label_en'] ?? item['title'] ?? code).toString();
    final desc = (item['description_en'] ?? item['definition_en'] ?? item['description'] ?? '').toString();
    final riskLevel = (item['risk_level'] ?? 'low').toString();

    return NutriVietGlassCard(
      cornerRadius: 22,
      padding: const EdgeInsets.all(18),
      onTap: () => _showConceptDetailSheet(item),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFE5ECE7),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  code,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF1F2937),
                  ),
                ),
              ),
              _buildRiskPill(riskLevel),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF111827),
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      desc,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Color(0xFF6B7280),
                        height: 1.38,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              const PhosphorIcon(
                PhosphorIconsBold.caretRight,
                color: Color(0xFF6B7280),
                size: 17,
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Resolve official English FoodOn display name for a scanned ingredient detail entry
  String _localizedDetailName(Map<String, dynamic> detail) {
    final matches = List<Map<String, dynamic>>.from(detail['matches'] ?? []);
    if (matches.isNotEmpty) {
      final first = matches.first;
      final enTitle = (first['title_en'] ?? '').toString().trim();
      if (enTitle.isNotEmpty) return enTitle;
      final labelEn = (first['label_en'] ?? '').toString().trim();
      if (labelEn.isNotEmpty) {
        return labelEn[0].toUpperCase() + (labelEn.length > 1 ? labelEn.substring(1) : '');
      }
    }
    final rawInput = (detail['input'] ?? '').toString().trim();
    return rawInput;
  }

  void _applyScanSummary(Map<String, dynamic> res) {
    final updatedScans = List<Map<String, dynamic>>.from(res['scans'] ?? []);
    final validIds = updatedScans.map((s) => s['id']).whereType<int>().toSet();
    final prunedExpanded = _expandedScansNotifier.value
        .where((id) => validIds.contains(id))
        .toSet();
    setState(() {
      _scans = updatedScans;
      _monthlyScans = (res['monthly_scans'] ?? 0) as int;
      _monthlyWarnings = (res['monthly_warnings'] ?? 0) as int;
    });
    _expandedScansNotifier.value = prunedExpanded;
    _saveHomeSnapshot();
  }

  Future<bool> _confirmAndDeleteScan(int scanId, String title) async {
    final confirmed = await showNutriVietGlassDialog<bool>(
      context: context,
      builder: (ctx) => NutriVietGlassDialog(
        title: Text(
          AppLocale.t('Xóa bản ghi lịch sử?', 'Delete scan record?'),
        ),
        content: Text(
          AppLocale.t(
            'Bạn có chắc muốn xóa "$title" khỏi lịch sử quét nhãn không?',
            'Are you sure you want to remove "$title" from scan history?',
          ),
          style: const TextStyle(
            fontSize: 14,
            color: Color(0xFF4B5563),
            height: 1.4,
          ),
        ),
        actions: [
          NutriVietGlassPillButton(
            label: AppLocale.t('Hủy', 'Cancel'),
            variant: NutriVietGlassButtonVariant.neutral,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          NutriVietGlassPillButton(
            label: AppLocale.t('Xóa', 'Delete'),
            variant: NutriVietGlassButtonVariant.danger,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return false;

    final res = _isGuest
        ? await LocalGuestStore.deleteScan(scanId)
        : await ProfileService.deleteScan(userId: _userId, scanId: scanId);
    if (!mounted) return false;

    if (res['success'] == true) {
      HapticFeedback.mediumImpact();
      _applyScanSummary(res);
      showNutriVietNotice(
        context,
        AppLocale.t('Đã xóa bản ghi khỏi lịch sử.', 'Removed from scan history.'),
        tone: NutriVietNoticeTone.success,
        duration: const Duration(seconds: 2),
      );
      return true;
    }

    showNutriVietNotice(
      context,
      (res['message'] ??
              AppLocale.t('Không thể xóa lịch sử quét.', 'Unable to delete scan.'))
          .toString(),
      tone: NutriVietNoticeTone.error,
    );
    return false;
  }

  Future<void> _confirmAndClearAllScans() async {
    if (_scans.isEmpty) return;
    final count = _scans.length;
    final confirmed = await showNutriVietGlassDialog<bool>(
      context: context,
      builder: (ctx) => NutriVietGlassDialog(
        title: Text(
          AppLocale.t('Xóa toàn bộ lịch sử?', 'Clear all scan history?'),
        ),
        content: Text(
          AppLocale.t(
            'Hành động này sẽ xóa vĩnh viễn tất cả $count lần quét nhãn của bạn.',
            'This will permanently delete all $count saved label scans.',
          ),
          style: const TextStyle(
            fontSize: 14,
            color: Color(0xFF4B5563),
            height: 1.4,
          ),
        ),
        actions: [
          NutriVietGlassPillButton(
            label: AppLocale.t('Hủy', 'Cancel'),
            variant: NutriVietGlassButtonVariant.neutral,
            onPressed: () => Navigator.of(ctx).pop(false),
          ),
          NutriVietGlassPillButton(
            label: AppLocale.t('Xóa tất cả', 'Clear all'),
            variant: NutriVietGlassButtonVariant.danger,
            onPressed: () => Navigator.of(ctx).pop(true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final res = _isGuest
        ? await LocalGuestStore.clearScans()
        : await ProfileService.clearScans(userId: _userId);
    if (!mounted) return;

    if (res['success'] == true) {
      HapticFeedback.mediumImpact();
      _applyScanSummary(res);
      showNutriVietNotice(
        context,
        AppLocale.t('Đã xóa toàn bộ lịch sử quét.', 'Cleared all scan history.'),
        tone: NutriVietNoticeTone.success,
        duration: const Duration(seconds: 2),
      );
    } else {
      showNutriVietNotice(
        context,
        (res['message'] ??
                AppLocale.t(
                  'Không thể xóa toàn bộ lịch sử quét.',
                  'Unable to clear scan history.',
                ))
            .toString(),
        tone: NutriVietNoticeTone.error,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Tab 2: Lịch sử / History
  // ---------------------------------------------------------------------------
  Widget _buildHistoryTab() {
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        color: _brandGreen,
        onRefresh: _refreshUserData,
        child: NutriVietGlassScrollArea(
          child: CustomScrollView(
            scrollCacheExtent: const ScrollCacheExtent.pixels(450),
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Text(
                            AppLocale.t('Lịch sử', 'History'),
                            style: const TextStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF111827),
                              letterSpacing: -0.5,
                            ),
                          ),
                          if (_scans.isNotEmpty)
                            NutriVietPressScale(
                              pressedScale: 0.95,
                              enableHaptic: true,
                              child: GestureDetector(
                                onTap: _confirmAndClearAllScans,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEE2E2).withValues(alpha: 0.92),
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: _riskHighRed.withValues(alpha: 0.35),
                                      width: 1.1,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const PhosphorIcon(
                                        PhosphorIconsBold.trash,
                                        size: 15,
                                        color: _riskHighRed,
                                      ),
                                      const SizedBox(width: 5),
                                      Text(
                                        AppLocale.t('Xóa tất cả', 'Clear all'),
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: _riskHighRed,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (_isGuest) ...[
                        const SizedBox(height: 12),
                        NutriVietGlassCard(
                          cornerRadius: 18,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          onTap: _openLoginFromGuest,
                          child: Row(
                            children: [
                              const PhosphorIcon(
                                PhosphorIconsDuotone.deviceMobile,
                                color: _brandGreen,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  AppLocale.t(
                                    'Chế độ Khách: Lịch sử quét lưu cục bộ trên máy. Nhấn để đăng nhập & đồng bộ đám mây.',
                                    'Guest Mode: Scans are saved locally on this device. Tap to sign in & sync to cloud.',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: Color(0xFF334155),
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (_loadingInitialData && _scans.isEmpty)
                const SliverPadding(
                  padding: EdgeInsets.fromLTRB(20, 0, 20, 128),
                  sliver: SliverToBoxAdapter(
                    child: NutriVietHistoryListSkeleton(itemCount: 3),
                  ),
                )
              else if (_scans.isEmpty)
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 128),
                  sliver: SliverToBoxAdapter(
                    child: NutriVietGlassCard(
                      cornerRadius: 22,
                      padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 20),
                      child: Column(
                        children: [
                          const NutriVietGlassIconTile(
                            icon: PhosphorIconsDuotone.clockCounterClockwise,
                            color: _brandGreen,
                            size: 74,
                            isCircle: true,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            AppLocale.t('Chưa có lịch sử quét nhãn', 'No scan history yet'),
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF111827),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            AppLocale.t(
                              'Hãy nhấn nút "Quét nhãn" để kiểm tra thành phần và phụ gia trên bao bì thực phẩm.',
                              'Tap "Scan label" to inspect ingredients and additives on food packaging.',
                            ),
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 14, color: Color(0xFF6B7280), height: 1.4),
                          ),
                          const SizedBox(height: 20),
                          NutriVietGlassActionButton(
                            height: 46,
                            icon: PhosphorIconsBold.scan,
                            label: AppLocale.t('Quét nhãn ngay', 'Scan label now'),
                            onPressed: _openScannerScreen,
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 128),
                  sliver: SliverList.builder(
                    itemCount: _scans.length,
                    itemBuilder: (context, idx) {
                      final scan = _scans[idx];
                      final scanId = (scan['id'] ?? 0) as int;
                      final title = AppLocale.translateScanTitle(
                        (scan['label_title'] ?? '').toString(),
                      );
                      final additiveCount = (scan['additive_count'] ?? 0) as int;
                      final warningCount = (scan['warning_count'] ?? 0) as int;
                      final riskLevel = (scan['risk_level'] ?? 'low').toString();
                      final rawText = (scan['raw_text'] ?? '').toString();
                      final evaluation = (scan['evaluation'] is Map)
                          ? Map<String, dynamic>.from(scan['evaluation'] as Map)
                          : <String, dynamic>{};
                      final details = List<Map<String, dynamic>>.from(evaluation['details'] ?? []);
                      final redTriggers = List<Map<String, dynamic>>.from(evaluation['red_triggers'] ?? []);
                      final yellowTriggers = List<Map<String, dynamic>>.from(evaluation['yellow_triggers'] ?? []);

                      final localizedSummaryList = details.isNotEmpty
                          ? details.map(_localizedDetailName).where((s) => s.isNotEmpty).join(', ')
                          : rawText;

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Dismissible(
                          key: ValueKey('history_scan_$scanId'),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            alignment: Alignment.centerRight,
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(22),
                              gradient: const LinearGradient(
                                colors: [Color(0xFFEF4444), Color(0xFFB91C1C)],
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  AppLocale.t('Xóa', 'Delete'),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const PhosphorIcon(
                                  PhosphorIconsBold.trash,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ],
                            ),
                          ),
                          confirmDismiss: (_) async {
                            await _confirmAndDeleteScan(scanId, title);
                            return false;
                          },
                          child: NutriVietGlassCard(
                            cornerRadius: 22,
                            padding: const EdgeInsets.all(16),
                            child: ValueListenableBuilder<Set<int>>(
                              valueListenable: _expandedScansNotifier,
                              builder: (context, expandedIds, _) {
                                final isExpanded = expandedIds.contains(scanId);
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        final next = Set<int>.from(expandedIds);
                                        if (!next.remove(scanId)) {
                                          next.add(scanId);
                                        }
                                        _expandedScansNotifier.value = next;
                                      },
                                      child: Row(
                                    children: [
                                        NutriVietGlassIconTile(
                                          icon: riskLevel == 'high'
                                              ? PhosphorIconsDuotone.warningOctagon
                                              : (riskLevel == 'safe'
                                                  ? PhosphorIconsDuotone.shieldCheck
                                                  : PhosphorIconsDuotone.warning),
                                          color: riskLevel == 'high'
                                              ? _riskHighRed
                                              : (riskLevel == 'safe'
                                                  ? _brandGreen
                                                  : const Color(0xFFD97706)),
                                          size: 50,
                                        ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              title,
                                              style: const TextStyle(
                                                fontSize: 18,
                                                fontWeight: FontWeight.w800,
                                                color: Color(0xFF111827),
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              redTriggers.isNotEmpty
                                                  ? AppLocale.t(
                                                      'Phát hiện $additiveCount phụ gia · ${redTriggers.length} BÁO ĐỎ dị ứng',
                                                      'Detected $additiveCount additives · ${redTriggers.length} RED allergy alerts',
                                                    )
                                                  : (warningCount > 0
                                                      ? AppLocale.t(
                                                          'Phát hiện $additiveCount phụ gia · $warningCount cảnh báo',
                                                          'Detected $additiveCount additives · $warningCount warnings',
                                                        )
                                                      : AppLocale.t(
                                                          'Phát hiện $additiveCount phụ gia',
                                                          'Detected $additiveCount additives',
                                                        )),
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: redTriggers.isNotEmpty
                                                    ? FontWeight.w700
                                                    : FontWeight.w500,
                                                color: redTriggers.isNotEmpty
                                                    ? _riskHighRed
                                                    : const Color(0xFF6B7280),
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            _buildRiskPill(riskLevel),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      AnimatedContainer(
                                        duration: const Duration(milliseconds: 200),
                                        curve: Curves.easeOutCubic,
                                        width: 38,
                                        height: 38,
                                        decoration: BoxDecoration(
                                          color: isExpanded
                                              ? _brandGreen.withValues(alpha: 0.14)
                                              : const Color(0xFFF0EFEA),
                                          shape: BoxShape.circle,
                                        ),
                                        child: Center(
                                          child: AnimatedRotation(
                                            turns: isExpanded ? 0.5 : 0.0,
                                            duration: const Duration(milliseconds: 200),
                                            curve: Curves.easeOutCubic,
                                            child: PhosphorIcon(
                                              PhosphorIconsBold.caretDown,
                                              color: isExpanded ? _brandGreen : const Color(0xFF4B5563),
                                              size: 18,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                AnimatedSize(
                                  duration: const Duration(milliseconds: 220),
                                  curve: Curves.easeOutCubic,
                                  alignment: Alignment.topCenter,
                                  child: isExpanded
                                      ? Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            const SizedBox(height: 14),
                                            const Divider(height: 1, color: Color(0xFFE5E7EB)),
                                            const SizedBox(height: 12),
                                            Text(
                                              AppLocale.t(
                                                'Thành phần đã phân tích: $localizedSummaryList',
                                                'Analyzed ingredients: $localizedSummaryList',
                                              ),
                                              style: const TextStyle(
                                                fontSize: 13,
                                                color: Color(0xFF4B5563),
                                                height: 1.4,
                                              ),
                                            ),
                                            if (redTriggers.isNotEmpty) ...[
                                              const SizedBox(height: 10),
                                              Container(
                                                padding: const EdgeInsets.all(11),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFFFEF2F2),
                                                  borderRadius: BorderRadius.circular(14),
                                                  border: Border.all(
                                                    color: const Color(0xFFEF4444),
                                                    width: 1.4,
                                                  ),
                                                ),
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: redTriggers.map((t) {
                                                    final alLabel =
                                                        (t['allergen_name_en'] ?? t['allergen_name'] ?? t['allergen_code'])
                                                            .toString();
                                                    final matchedName =
                                                        (t['matched_en'] ?? t['label_en'] ?? t['matched'] ?? t['token'])
                                                            .toString();
                                                    final srcFood =
                                                        (t['source_food_en'] ?? t['source_food'] ?? '')
                                                            .toString()
                                                            .trim();
                                                    final hasSrcFood =
                                                        srcFood.isNotEmpty && srcFood.toLowerCase() != alLabel.toLowerCase();

                                                    return Padding(
                                                      padding: const EdgeInsets.only(bottom: 6),
                                                      child: Row(
                                                        crossAxisAlignment: CrossAxisAlignment.start,
                                                        children: [
                                                          const Padding(
                                                            padding: EdgeInsets.only(top: 1),
                                                            child: PhosphorIcon(
                                                              PhosphorIconsFill.warningOctagon,
                                                              size: 17,
                                                              color: _riskHighRed,
                                                            ),
                                                          ),
                                                          const SizedBox(width: 7),
                                                          Expanded(
                                                            child: Text(
                                                              hasSrcFood
                                                                  ? AppLocale.t(
                                                                      'BÁO ĐỎ (Từ dị ứng "$srcFood"): Phát hiện "$matchedName" thuộc cùng nhóm $alLabel trên cây FoodOn!',
                                                                      'RED ALERT (From "$srcFood" allergy): Detected "$matchedName" in the $alLabel family via FoodOn!',
                                                                    )
                                                                  : AppLocale.t(
                                                                      'BÁO ĐỎ DỊ ỨNG: Phát hiện "$matchedName" → Nhóm $alLabel',
                                                                      'ALLERGY RED ALERT: Detected "$matchedName" → $alLabel',
                                                                    ),
                                                              style: const TextStyle(
                                                                fontSize: 12.8,
                                                                fontWeight: FontWeight.w800,
                                                                color: Color(0xFFB91C1C),
                                                                height: 1.35,
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    );
                                                  }).toList(),
                                                ),
                                              ),
                                            ],
                                            if (yellowTriggers.isNotEmpty) ...[
                                              const SizedBox(height: 8),
                                              ...yellowTriggers.map((t) {
                                                final chLabel = AppLocale.translateChronicCode(
                                                  t['chronic_code']?.toString(),
                                                  fallback: (t['chronic_name_en'] ?? t['chronic_code']).toString(),
                                                );
                                                final matchedName =
                                                    (t['matched_en'] ?? t['label_en'] ?? t['matched'] ?? t['token'])
                                                        .toString();
                                                return Padding(
                                                  padding: const EdgeInsets.only(bottom: 6),
                                                  child: Row(
                                                    children: [
                                                      const PhosphorIcon(
                                                        PhosphorIconsFill.warning,
                                                        size: 16,
                                                        color: Color(0xFFD97706),
                                                      ),
                                                      const SizedBox(width: 6),
                                                      Expanded(
                                                        child: Text(
                                                          AppLocale.t(
                                                            'Lưu ý: $matchedName → $chLabel',
                                                            'Health note: $matchedName → $chLabel',
                                                          ),
                                                          style: const TextStyle(
                                                            fontSize: 13,
                                                            fontWeight: FontWeight.w700,
                                                            color: Color(0xFFB45309),
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                );
                                              }),
                                            ],
                                            if (details.isNotEmpty) ...[
                                              const SizedBox(height: 10),
                                              Builder(
                                                builder: (context) {
                                                  final triggeredAlCodes = redTriggers
                                                      .map((t) => (t['allergen_code'] ?? '').toString())
                                                      .where((s) => s.isNotEmpty)
                                                      .toSet();
                                                  final triggeredChCodes = yellowTriggers
                                                      .map((t) => (t['chronic_code'] ?? '').toString())
                                                      .where((s) => s.isNotEmpty)
                                                      .toSet();

                                                  return Wrap(
                                                    spacing: 6,
                                                    runSpacing: 6,
                                                    children: details.map((d) {
                                                      final matched = d['matched'] == true;
                                                      final dispName = _localizedDetailName(d);
                                                      final dAls = (d['allergens'] as List? ?? [])
                                                          .map((x) => x.toString())
                                                          .toSet();
                                                      final dChs = (d['chronics'] as List? ?? [])
                                                          .map((x) => x.toString())
                                                          .toSet();
                                                      final isRedChip = (d['is_allergy_trigger'] == true) ||
                                                          dAls.intersection(triggeredAlCodes).isNotEmpty;
                                                      final isYellowChip = !isRedChip &&
                                                          ((d['is_chronic_trigger'] == true) ||
                                                              dChs.intersection(triggeredChCodes).isNotEmpty);

                                                      return GestureDetector(
                                                        onTap: () {
                                                          final matches = d['matches'];
                                                          if (matches is List &&
                                                              matches.isNotEmpty &&
                                                              matches.first is Map) {
                                                            _showConceptDetailSheet(
                                                              Map<String, dynamic>.from(matches.first as Map),
                                                            );
                                                          }
                                                        },
                                                        child: Container(
                                                          padding: const EdgeInsets.symmetric(
                                                            horizontal: 10,
                                                            vertical: 5,
                                                          ),
                                                          decoration: BoxDecoration(
                                                            color: isRedChip
                                                                ? const Color(0xFFFEE2E2)
                                                                : (isYellowChip
                                                                    ? const Color(0xFFFEF3C7)
                                                                    : (matched
                                                                        ? const Color(0xFFE2ECE5)
                                                                        : const Color(0xFFF3F4F6))),
                                                            borderRadius: BorderRadius.circular(10),
                                                            border: isRedChip
                                                                ? Border.all(
                                                                    color: const Color(0xFFDC2626),
                                                                    width: 1.5,
                                                                  )
                                                                : (isYellowChip
                                                                    ? Border.all(
                                                                        color: const Color(0xFFD97706),
                                                                        width: 1.1,
                                                                      )
                                                                    : null),
                                                          ),
                                                          child: Row(
                                                            mainAxisSize: MainAxisSize.min,
                                                            children: [
                                                              if (isRedChip) ...[
                                                                const PhosphorIcon(
                                                                  PhosphorIconsFill.warningOctagon,
                                                                  size: 13.5,
                                                                  color: Color(0xFFDC2626),
                                                                ),
                                                                const SizedBox(width: 4),
                                                              ] else if (isYellowChip) ...[
                                                                const PhosphorIcon(
                                                                  PhosphorIconsFill.warning,
                                                                  size: 13.5,
                                                                  color: Color(0xFFD97706),
                                                                ),
                                                                const SizedBox(width: 4),
                                                              ],
                                                              Flexible(
                                                                child: Text(
                                                                  dispName,
                                                                  style: TextStyle(
                                                                    fontSize: 12,
                                                                    fontWeight: isRedChip
                                                                        ? FontWeight.w800
                                                                        : FontWeight.w600,
                                                                    color: isRedChip
                                                                        ? const Color(0xFFB91C1C)
                                                                        : (isYellowChip
                                                                            ? const Color(0xFFB45309)
                                                                            : (matched
                                                                                ? _brandGreen
                                                                                : const Color(0xFF6B7280))),
                                                                  ),
                                                                ),
                                                              ),
                                                            ],
                                                          ),
                                                        ),
                                                      );
                                                    }).toList(),
                                                  );
                                                },
                                              ),
                                            ],
                                            const SizedBox(height: 14),
                                            Row(
                                              mainAxisAlignment: MainAxisAlignment.end,
                                              children: [
                                                NutriVietGlassPillButton(
                                                  height: 38,
                                                  variant: NutriVietGlassButtonVariant.danger,
                                                  label: AppLocale.t('Xóa', 'Delete'),
                                                  onPressed: () => _confirmAndDeleteScan(scanId, title),
                                                ),
                                                const SizedBox(width: 8),
                                                NutriVietGlassPillButton(
                                                  height: 38,
                                                  label: AppLocale.t('Chia sẻ lên Cộng đồng', 'Share to Community'),
                                                  onPressed: () async {
                                                    final evalVerdict =
                                                        (evaluation['verdict'] ??
                                                                scan['verdict'] ??
                                                                (riskLevel == 'high'
                                                                    ? 'RED'
                                                                    : (riskLevel == 'low' ? 'YELLOW' : 'GREEN')))
                                                            .toString();
                                                    final published =
                                                        await CommunityFeedScreen.openComposeSheet(
                                                      context: context,
                                                      user: _activeUserMap,
                                                      initialProductName: title,
                                                      initialVerdict: evalVerdict,
                                                      initialIngredients: rawText,
                                                    );
                                                    if (published && mounted) {
                                                      setState(() => _communityRefreshTick++);
                                                      _tabNotifier.value = 1;
                                                    }
                                                  },
                                                ),
                                              ],
                                            ),
                                          ],
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ],
                            );
                              },
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Unified Pixel-Aligned 120 Hz Floating Tab Bar + Detached Scan Action Orb
  // ---------------------------------------------------------------------------
  List<Widget> _buildLiquidGlassBottomChrome(BuildContext context) {
    return [
      ValueListenableBuilder<int>(
        valueListenable: _tabNotifier,
        builder: (context, currentTab, _) => NutriVietFloatingBottomBar(
          selectedIndex: currentTab,
          selectedColor: _brandGreen,
          unselectedColor: const Color(0xFF1F2937),
          onChanged: (idx) {
            if (_tabNotifier.value != idx) {
              _tabNotifier.value = idx;
            }
          },
          onScanTap: _openScannerScreen,
          items: [
            NutriVietBottomTabItem(
              icon: PhosphorIconsRegular.house,
              selectedIcon: PhosphorIconsFill.house,
              label: AppLocale.t('Trang chủ', 'Home'),
            ),
            NutriVietBottomTabItem(
              icon: PhosphorIconsRegular.usersThree,
              selectedIcon: PhosphorIconsFill.usersThree,
              label: AppLocale.t('Cộng đồng', 'Community'),
            ),
            NutriVietBottomTabItem(
              icon: PhosphorIconsRegular.clockCounterClockwise,
              selectedIcon: PhosphorIconsFill.clockCounterClockwise,
              label: AppLocale.t('Lịch sử', 'History'),
            ),
            NutriVietBottomTabItem(
              icon: PhosphorIconsRegular.slidersHorizontal,
              selectedIcon: PhosphorIconsFill.slidersHorizontal,
              label: AppLocale.t('Cài đặt', 'Settings'),
            ),
          ],
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tabChildren = <Widget>[
      _buildHomeTab(),
      CommunityFeedScreen(
        user: _activeUserMap,
        embedded: true,
        refreshTick: _communityRefreshTick,
        onRequireAuth: _openLoginFromGuest,
      ),
      _buildHistoryTab(),
      SettingsScreen(
        userId: _userId,
        userName: _userName,
        userEmail: _userEmail,
        isGuest: _isGuest,
        userRole: _userRole,
        authToken: _authToken,
        onProfileUpdated: _refreshUserData,
      ),
    ];
    return NutriVietGlassBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Stack(
          children: [
            Positioned.fill(
              child: ValueListenableBuilder<int>(
                valueListenable: _tabNotifier,
                builder: (context, currentTab, _) => NutriVietTabView(
                  index: currentTab,
                  children: tabChildren,
                ),
              ),
            ),
            ..._buildLiquidGlassBottomChrome(context),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// Dashed Circle Painter for "+ Thêm / Add" Family Profile Avatar
// =============================================================================
class _DashedCirclePainter extends CustomPainter {
  final Color color;

  _DashedCirclePainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;

    final radius = (math.min(size.width, size.height) / 2) - 1;
    final center = Offset(size.width / 2, size.height / 2);
    const int dashCount = 16;
    const double step = (2 * math.pi) / dashCount;
    const double dashArc = step * 0.55;

    for (int i = 0; i < dashCount; i++) {
      final startAngle = i * step;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        dashArc,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DashedCirclePainter oldDelegate) => oldDelegate.color != color;
}
