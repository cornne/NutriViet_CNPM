import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:nutriviet_mobile/l10n/app_locale.dart';
import 'package:nutriviet_mobile/main.dart';
import 'package:nutriviet_mobile/screens/allergy_profile_screen.dart';
import 'package:nutriviet_mobile/screens/community_feed_screen.dart';
import 'package:nutriviet_mobile/screens/home_screen.dart';
import 'package:nutriviet_mobile/screens/login_screen.dart';
import 'package:nutriviet_mobile/screens/register_screen.dart';
import 'package:nutriviet_mobile/screens/settings_screen.dart';
import 'package:nutriviet_mobile/services/auth_service.dart';
import 'package:nutriviet_mobile/services/local_guest_store.dart';
import 'package:nutriviet_mobile/services/perf_monitor.dart';
import 'package:nutriviet_mobile/services/profile_service.dart';
import 'package:nutriviet_mobile/theme/nutriviet_glass.dart';
import 'package:nutriviet_mobile/theme/nutriviet_liquid_glass.dart';
import 'package:nutriviet_mobile/theme/nutriviet_route.dart';
import 'package:nutriviet_mobile/widgets/nutriviet_glass_modal.dart';
import 'package:nutriviet_mobile/widgets/nutriviet_notice.dart';
import 'package:nutriviet_mobile/widgets/nutriviet_shimmer.dart';
import 'package:nutriviet_mobile/widgets/nutriviet_ui.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppLocale.setLanguage('vi');
  });

  testWidgets('NutriVietApp smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const NutriVietApp());
    expect(find.byType(NutriVietApp), findsOneWidget);
  });

  testWidgets('NutriVietShimmer skeletons render and animate cleanly', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(16),
            child: Column(
              children: [
                NutriVietHomeStatsSkeleton(),
                SizedBox(height: 12),
                NutriVietConceptListSkeleton(itemCount: 2),
                SizedBox(height: 12),
                NutriVietHistoryListSkeleton(itemCount: 2),
                SizedBox(height: 12),
                NutriVietFoodSearchSkeleton(itemCount: 2),
                SizedBox(height: 12),
                NutriVietAllergyProfileSkeleton(),
                SizedBox(height: 12),
                NutriVietShimmerGroup(
                  child: NutriVietSettingsRowSkeleton(),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    expect(find.byType(NutriVietShimmerGroup), findsWidgets);
    expect(find.byType(NutriVietShimmerBox), findsWidgets);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });

  testWidgets('NutriVietGlassCard and NutriVietGlassActionButton states work', (
    WidgetTester tester,
  ) async {
    var tapped = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NutriVietGlassBackdrop(
            child: NutriVietGlassScrollArea(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const NutriVietGlassCard(
                    child: Text('Frosted Card Content'),
                  ),
                  const SizedBox(height: 12),
                  NutriVietGlassActionButton(
                    label: 'Primary Action',
                    icon: Icons.check,
                    onPressed: () => tapped = true,
                  ),
                  const SizedBox(height: 12),
                  const NutriVietGlassActionButton(
                    label: 'Loading Action',
                    isLoading: true,
                    onPressed: null,
                  ),
                  const SizedBox(height: 12),
                  NutriVietGlassActionButton(
                    label: 'Secondary Action',
                    isPrimary: false,
                    onPressed: () {},
                  ),
                  const SizedBox(height: 12),
                  NutriVietGlassActionButton(
                    label: 'Danger Action',
                    isDanger: true,
                    onPressed: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text('Frosted Card Content'), findsOneWidget);
    expect(find.text('Primary Action'), findsOneWidget);
    expect(find.byType(NutriVietShimmerBox), findsWidgets);

    await tester.tap(find.text('Primary Action'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tapped, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('LoginScreen renders in VI and toggles strictly to EN', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: LoginScreen(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Chào mừng trở lại'), findsOneWidget);
    expect(find.text('Tiếng Việt'), findsOneWidget);
    expect(find.text('Ghi nhớ đăng nhập'), findsNothing);
    expect(find.text('Welcome back'), findsNothing);

    await tester.tap(find.text('Tiếng Việt'));
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Welcome back'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);
    expect(find.text('Remember me'), findsNothing);
    expect(find.text('Chào mừng trở lại'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AllergyProfileScreen focuses on allergies and health without body metrics clutter', (
    WidgetTester tester,
  ) async {
    await AppLocale.setLanguage('vi');
    await tester.pumpWidget(
      const MaterialApp(
        home: AllergyProfileScreen(
          userId: 0,
          userName: 'Khách',
          isGuest: true,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Hồ Sơ Dị Ứng & Sức Khỏe'), findsOneWidget);
    expect(find.text('Nhóm dị ứng thực phẩm'), findsOneWidget);
    expect(find.text('Đậu phộng'), findsOneWidget);
    expect(find.text('Sữa & Chế phẩm'), findsOneWidget);

    // Tapping an allergen card activates it and shows severity pill
    await tester.tap(find.text('Đậu phộng'));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Sốc phản vệ'), findsOneWidget);

    // Lazy Sliver CustomScrollView builds lower sections smoothly as user scrolls
    await tester.scrollUntilVisible(
      find.text('Tình trạng sức khỏe'),
      250.0,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Tình trạng sức khỏe'), findsOneWidget);

    // Must NOT contain gender, height, weight, age, or BMI form clutter
    expect(find.text('Giới tính'), findsNothing);
    expect(find.text('Chiều cao'), findsNothing);
    expect(find.text('Cân nặng'), findsNothing);
    expect(find.text('Tuổi'), findsNothing);
    expect(find.textContaining('BMI'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('SettingsScreen renders in VI and EN with shimmer loading', (
    WidgetTester tester,
  ) async {
    await AppLocale.setLanguage('vi');
    await tester.pumpWidget(
      const MaterialApp(
        home: SettingsScreen(
          key: ValueKey('settings_vi'),
          userId: 1,
          userName: 'An Nguyễn',
          userEmail: 'an@example.com',
        ),
      ),
    );

    expect(find.text('Cài đặt'), findsOneWidget);
    expect(find.byType(NutriVietSettingsRowSkeleton), findsWidgets);
    expect(find.text('Dị ứng & sức khỏe'), findsOneWidget);
    expect(find.text('Hồ sơ gia đình'), findsOneWidget);
    expect(find.text('Tình trạng của tôi'), findsNothing);
    expect(find.text('Quản lý hồ sơ'), findsNothing);
    expect(find.text('Quản lý dị ứng'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Ngôn ngữ'),
      200.0,
      scrollable: find.byType(Scrollable),
    );
    expect(find.text('Ngôn ngữ'), findsOneWidget);
    expect(find.text('Chúc mừng huy hiệu'), findsNothing);
    expect(tester.takeException(), isNull);

    await AppLocale.setLanguage('en');
    await tester.pumpWidget(
      const MaterialApp(
        home: SettingsScreen(
          key: ValueKey('settings_en'),
          userId: 1,
          userName: 'An Nguyễn',
          userEmail: 'an@example.com',
        ),
      ),
    );

    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Allergies & health'), findsOneWidget);
    expect(find.text('Family profiles'), findsOneWidget);
    expect(find.text('My conditions'), findsNothing);
    expect(find.text('Manage profiles'), findsNothing);
    expect(find.text('Manage allergies'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Language'),
      200.0,
      scrollable: find.byType(Scrollable),
    );
    expect(find.text('Language'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('SettingsScreen summarizes health profile and manages family members in Guest mode', (
    WidgetTester tester,
  ) async {
    await AppLocale.setLanguage('vi');
    await LocalGuestStore.saveAllergens([
      {'code': 'peanuts', 'name': 'Đậu phộng', 'severity': 'high'},
    ]);
    await LocalGuestStore.saveChronics([
      {'code': 'diabetes', 'name': 'Tiểu đường'},
    ]);

    var callbackCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsScreen(
            userId: 0,
            userName: 'Khách',
            userEmail: '',
            isGuest: true,
            onProfileUpdated: () => callbackCount++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('1 dị ứng · 1 bệnh nền'), findsOneWidget);
    expect(find.text('Hồ sơ gia đình'), findsOneWidget);

    await tester.tap(find.text('Hồ sơ gia đình'));
    await tester.pumpAndSettle();

    expect(find.text('Thành viên (1)'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Bé An');
    await tester.tap(find.text('Con cái'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thêm thành viên'));
    await tester.pumpAndSettle();

    expect(find.text('Thành viên (2)'), findsOneWidget);
    expect(find.text('Bé An'), findsOneWidget);
    expect(callbackCount, greaterThanOrEqualTo(1));

    await tester.tap(find.byTooltip('Xóa thành viên'));
    await tester.pumpAndSettle();

    expect(find.text('Thành viên (1)'), findsOneWidget);
    expect(find.text('Bé An'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('NutriVietHorizontalFadeScroll fades only overflowing edges', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: NutriVietHorizontalFadeScroll(
              child: Row(
                children: [
                  SizedBox(width: 80, height: 40),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(ShaderMask), findsNothing);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: NutriVietHorizontalFadeScroll(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  SizedBox(width: 120, height: 40, child: Text('Đường')),
                  SizedBox(width: 10),
                  SizedBox(width: 120, height: 40, child: Text('Muối')),
                  SizedBox(width: 10),
                  SizedBox(width: 120, height: 40, child: Text('Chất béo')),
                  SizedBox(width: 10),
                  SizedBox(width: 120, height: 40, child: Text('Dị ứng')),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(ShaderMask), findsOneWidget);

    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(-160, 0),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ShaderMask), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('showNutriVietGlassSheet toggles check rows and dismisses cleanly', (
    WidgetTester tester,
  ) async {
    final ValueNotifier<Set<String>> selected = ValueNotifier<Set<String>>({});
    addTearDown(selected.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  showNutriVietGlassSheet<void>(
                    context: context,
                    builder: (ctx) => Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('Tình trạng của tôi'),
                        ValueListenableBuilder<Set<String>>(
                          valueListenable: selected,
                          builder: (_, items, __) => NutriVietGlassCheckRow(
                            title: 'Tiểu đường',
                            subtitle: 'Cảnh báo đường tinh luyện',
                            checked: items.contains('diabetes'),
                            onTap: () {
                              final next = Set<String>.from(items);
                              if (!next.add('diabetes')) {
                                next.remove('diabetes');
                              }
                              selected.value = next;
                            },
                          ),
                        ),
                        const NutriVietGlassOptionRow(
                          title: 'Tiếng Việt',
                          subtitle: 'Giao diện tiếng Việt',
                          selected: true,
                          onTap: _noop,
                        ),
                        NutriVietGlassPillButton(
                          label: 'Xong',
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                      ],
                    ),
                  );
                },
                child: const Text('Mở sheet'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Mở sheet'));
    await tester.pumpAndSettle();

    expect(find.text('Tình trạng của tôi'), findsOneWidget);
    expect(selected.value, isEmpty);

    await tester.tap(find.text('Tiểu đường'));
    await tester.pumpAndSettle();
    expect(selected.value, contains('diabetes'));

    await tester.tap(find.text('Xong'));
    await tester.pumpAndSettle();
    expect(find.text('Tình trạng của tôi'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('showNutriVietGlassDialog renders and dismisses cleanly', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  showNutriVietGlassDialog<void>(
                    context: context,
                    builder: (ctx) => NutriVietGlassDialog(
                      title: const Text('Đổi mật khẩu tài khoản'),
                      content: const TextField(
                        decoration: InputDecoration(
                          hintText: 'Mật khẩu hiện tại',
                        ),
                      ),
                      actions: [
                        NutriVietGlassPillButton(
                          label: 'Hủy',
                          variant: NutriVietGlassButtonVariant.neutral,
                          onPressed: () => Navigator.of(ctx).pop(),
                        ),
                        const NutriVietGlassPillButton(
                          label: 'Lưu mật khẩu',
                          onPressed: _noop,
                        ),
                      ],
                    ),
                  );
                },
                child: const Text('Mở dialog'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Mở dialog'));
    await tester.pumpAndSettle();

    expect(find.text('Đổi mật khẩu tài khoản'), findsOneWidget);
    expect(find.text('Lưu mật khẩu'), findsOneWidget);

    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(find.text('Đổi mật khẩu tài khoản'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('ProfileService targets Cloudflare Workers HTTPS exclusively without localhost probes', () {
    final releaseRoots = ProfileService.buildApiRoots(
      isReleaseMode: true,
      platform: TargetPlatform.android,
      isWeb: false,
    );
    expect(releaseRoots, [ProfileService.cloudApiRoot]);
    expect(releaseRoots, isNot(contains('http://127.0.0.1:8050/api/v1')));
    expect(releaseRoots, isNot(contains('http://192.168.1.15:8050/api/v1')));
    expect(releaseRoots, isNot(contains('http://10.0.2.2:8050/api/v1')));

    final debugRoots = ProfileService.buildApiRoots(
      isReleaseMode: false,
      platform: TargetPlatform.android,
      isWeb: false,
    );
    expect(debugRoots, [ProfileService.cloudApiRoot]);
  });

  test('LocalGuestStore persists locally and survives AuthService.logout until cleared', () async {
    expect(await LocalGuestStore.hasLocalData(), isFalse);

    final guest = await AuthService.enterGuestMode();
    expect(AuthService.isGuest(guest), isTrue);
    expect(AuthService.isAdmin(guest), isFalse);

    final session = await AuthService.getSession();
    expect(AuthService.isGuest(session), isTrue);

    await LocalGuestStore.saveAllergens([
      {'code': 'milk', 'name': 'Milk', 'severity': 'high'},
    ]);
    await LocalGuestStore.saveChronics([
      {'code': 'diabetes', 'name': 'Diabetes'},
    ]);
    await LocalGuestStore.addFamilyMember(
      memberName: 'Bé An',
      relationship: 'Con',
    );
    final defaultSettings = await LocalGuestStore.getSettings();
    expect((defaultSettings['settings'] as Map)['scan_derivatives'], isTrue);
    expect((defaultSettings['settings'] as Map)['warn_traces'], isTrue);

    await LocalGuestStore.saveSettings({
      'language': 'vi',
      'notify_badges': true,
      'notify_reminders': false,
      'scan_derivatives': false,
      'warn_traces': false,
    });

    expect(await LocalGuestStore.hasLocalData(), isTrue);
    final alRes = await LocalGuestStore.getAllergens();
    expect((alRes['allergens'] as List).length, 1);
    final famRes = await LocalGuestStore.getFamilyMembers();
    expect((famRes['members'] as List).length, 2);
    final savedSettings = await LocalGuestStore.getSettings();
    expect((savedSettings['settings'] as Map)['scan_derivatives'], isFalse);
    expect((savedSettings['settings'] as Map)['warn_traces'], isFalse);

    // Guest has no Bearer token
    expect(await AuthService.getToken(), isEmpty);

    // Logout removes only auth session keys so Guest local data can be synced on login
    await AuthService.logout();
    expect(await AuthService.getSession(), isNull);
    expect(await LocalGuestStore.hasLocalData(), isTrue);

    await LocalGuestStore.clearAll();
    expect(await LocalGuestStore.hasLocalData(), isFalse);
  });

  test('AuthService.getToken returns Bearer token for signed-in accounts and empty for guests', () async {
    SharedPreferences.setMockInitialValues({
      'auth_token': 'nv_live_session_token_abc',
      'is_guest': false,
    });
    expect(await AuthService.getToken(), 'nv_live_session_token_abc');

    await AuthService.enterGuestMode();
    expect(await AuthService.getToken(), isEmpty);
  });

  test('LocalGuestStore deleteScan and clearScans update local scan history accurately', () async {
    final nowIso = DateTime.now().toIso8601String();
    SharedPreferences.setMockInitialValues({
      'nv_guest_scans':
          '[{"id":101,"label_title":"Sữa tươi","raw_text":"milk","risk_level":"safe","warning_count":0,"additive_count":1,"created_at":"$nowIso"},'
          '{"id":102,"label_title":"Bánh quy","raw_text":"peanut, E102","risk_level":"high","warning_count":2,"additive_count":2,"created_at":"$nowIso"}]',
    });

    final before = await LocalGuestStore.getScans();
    expect(before['total_scans'], 2);
    expect(before['warning_scans'], 1);
    expect(before['monthly_warnings'], 2);

    final afterDelete = await LocalGuestStore.deleteScan(102);
    expect(afterDelete['success'], isTrue);
    expect(afterDelete['total_scans'], 1);
    expect(afterDelete['warning_scans'], 0);
    expect(afterDelete['monthly_warnings'], 0);
    expect(((afterDelete['scans'] as List).first as Map)['id'], 101);

    final afterClear = await LocalGuestStore.clearScans();
    expect(afterClear['success'], isTrue);
    expect(afterClear['deleted_count'], 1);
    expect(afterClear['total_scans'], 0);
    expect(afterClear['scans'], isEmpty);
  });

  test('AuthService role helpers distinguish guest, user, and admin strictly', () {
    expect(AuthService.isAdmin({'id': 1, 'role': 'admin', 'token': 'tok', 'is_guest': false}), isTrue);
    expect(AuthService.isAdmin({'id': 2, 'role': 'user', 'token': 'tok', 'is_guest': false}), isFalse);
    expect(AuthService.isAdmin({'id': 0, 'role': 'admin', 'token': '', 'is_guest': true}), isFalse);
    expect(AuthService.isGuest({'id': 0, 'role': 'guest', 'token': '', 'is_guest': true}), isTrue);
    expect(AuthService.isGuest({'id': 2, 'role': 'user', 'token': 'tok', 'is_guest': false}), isFalse);
  });

  testWidgets('CommunityFeedScreen blocks Guests with Sign-In gate and hides Admin UI', (
    WidgetTester tester,
  ) async {
    await AppLocale.setLanguage('vi');
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CommunityFeedScreen(
            embedded: true,
            user: {
              'id': 0,
              'full_name': 'Khách',
              'role': 'guest',
              'token': '',
              'is_guest': true,
            },
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Mạng xã hội Cộng đồng'), findsOneWidget);
    expect(find.text('Đăng nhập để mở khóa'), findsOneWidget);
    expect(find.text('+ Đăng bài'), findsNothing);
    expect(find.byIcon(PhosphorIconsFill.shieldCheck), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CommunityFeedScreen shows Admin Shield ONLY for admin role', (
    WidgetTester tester,
  ) async {
    await AppLocale.setLanguage('vi');
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CommunityFeedScreen(
            key: ValueKey('community_user'),
            embedded: true,
            user: {
              'id': 10,
              'full_name': 'Normal User',
              'role': 'user',
              'token': 'fake-user-token',
              'is_guest': false,
            },
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Cộng đồng'), findsOneWidget);
    expect(find.text('+ Đăng bài'), findsOneWidget);
    expect(find.byIcon(PhosphorIconsFill.shieldCheck), findsNothing);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CommunityFeedScreen(
            key: ValueKey('community_admin'),
            embedded: true,
            user: {
              'id': 1,
              'full_name': 'Admin',
              'role': 'admin',
              'token': 'fake-admin-token',
              'is_guest': false,
            },
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byIcon(PhosphorIconsFill.shieldCheck), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('SettingsScreen exposes hidden Admin row only to admin and Cloud Sync to Guest', (
    WidgetTester tester,
  ) async {
    await AppLocale.setLanguage('vi');
    // Standard user must NOT see Admin Moderation
    await tester.pumpWidget(
      const MaterialApp(
        home: SettingsScreen(
          key: ValueKey('settings_user_rbac'),
          userId: 10,
          userName: 'Alice',
          userEmail: 'alice@example.com',
          userRole: 'user',
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('Tài khoản'),
      250.0,
      scrollable: find.byType(Scrollable),
    );
    expect(find.text('Quản trị Cộng đồng'), findsNothing);
    expect(find.text('Đăng xuất'), findsOneWidget);

    // Admin user MUST see hidden Admin Moderation row
    await tester.pumpWidget(
      const MaterialApp(
        home: SettingsScreen(
          key: ValueKey('settings_admin_rbac'),
          userId: 1,
          userName: 'Admin',
          userEmail: 'admin@nutriviet.vn',
          userRole: 'admin',
          authToken: 'admin-token',
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('Quản trị Cộng đồng'),
      250.0,
      scrollable: find.byType(Scrollable),
    );
    expect(find.text('Quản trị Cộng đồng'), findsOneWidget);

    // Guest user MUST see Sign In & Cloud Sync, never Admin Moderation
    await tester.pumpWidget(
      const MaterialApp(
        home: SettingsScreen(
          key: ValueKey('settings_guest_rbac'),
          userId: 0,
          userName: 'Khách',
          userEmail: '',
          isGuest: true,
          userRole: 'guest',
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.text('Đăng nhập & Đồng bộ Cloud'),
      250.0,
      scrollable: find.byType(Scrollable),
    );
    expect(find.text('Đăng nhập & Đồng bộ Cloud'), findsOneWidget);
    expect(find.text('Quản trị Cộng đồng'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('HomeScreen replaces Additives tab with Community tab on bottom navigation', (
    WidgetTester tester,
  ) async {
    await AppLocale.setLanguage('vi');
    await tester.pumpWidget(
      const MaterialApp(
        home: HomeScreen(
          user: {
            'id': 0,
            'full_name': 'Khách',
            'email': '',
            'role': 'guest',
            'token': '',
            'is_guest': true,
          },
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.text('Cộng đồng'), findsWidgets);
    expect(find.text('Phụ gia'), findsNothing);
    expect(find.text('Huy hiệu'), findsNothing);
    expect(find.text('Badges'), findsNothing);
    expect(find.textContaining('miễn phí'), findsNothing);
    expect(find.textContaining('free scan'), findsNothing);
    expect(find.byIcon(PhosphorIconsDuotone.chatsCircle), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('showNutriVietNotice renders floating frosted pill toast cleanly', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () => showNutriVietNotice(
                ctx,
                'Đã lưu hồ sơ sức khỏe thành công.',
                tone: NutriVietNoticeTone.success,
              ),
              child: const Text('Trigger'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Trigger'));
    await tester.pumpAndSettle();

    expect(find.text('Đã lưu hồ sơ sức khỏe thành công.'), findsOneWidget);
    expect(find.byIcon(PhosphorIconsFill.checkCircle), findsOneWidget);
    final snack = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(snack.behavior, SnackBarBehavior.floating);
    expect(snack.backgroundColor, Colors.transparent);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'NutriVietFloatingBottomBar aligns tab bar and scan orb on Android 16 edge-to-edge inset',
    (WidgetTester tester) async {
      int selected = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(434, 964),
              padding: EdgeInsets.only(top: 41, bottom: 24),
            ),
            child: Scaffold(
              body: Stack(
                children: [
                  const SizedBox.expand(),
                  NutriVietFloatingBottomBar(
                    selectedIndex: selected,
                    onChanged: (i) => selected = i,
                    onScanTap: () {},
                    items: const [
                      NutriVietBottomTabItem(
                        icon: PhosphorIconsRegular.house,
                        selectedIcon: PhosphorIconsFill.house,
                        label: 'Trang chủ',
                      ),
                      NutriVietBottomTabItem(
                        icon: PhosphorIconsRegular.usersThree,
                        selectedIcon: PhosphorIconsFill.usersThree,
                        label: 'Cộng đồng',
                      ),
                      NutriVietBottomTabItem(
                        icon: PhosphorIconsRegular.clockCounterClockwise,
                        selectedIcon: PhosphorIconsFill.clockCounterClockwise,
                        label: 'Lịch sử',
                      ),
                      NutriVietBottomTabItem(
                        icon: PhosphorIconsRegular.slidersHorizontal,
                        selectedIcon: PhosphorIconsFill.slidersHorizontal,
                        label: 'Cài đặt',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final tabBarRect = tester.getRect(find.byType(AnimatedAlign));
      final scanOrbRect = tester.getRect(find.byIcon(PhosphorIconsBold.scan));
      // Vertical centers of the tab bar and scan orb must match within 2dp (no double bottomInset!)
      expect((tabBarRect.center.dy - scanOrbRect.center.dy).abs(), lessThanOrEqualTo(2.0));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SettingsScreen bounces cleanly past overscroll limits instead of sticking flat',
    (WidgetTester tester) async {
      await AppLocale.setLanguage('vi');
      await tester.pumpWidget(
        const MaterialApp(
          scrollBehavior: NutriVietScrollBehavior(),
          home: Scaffold(
            body: SettingsScreen(
              userId: 0,
              userName: 'Khách',
              userEmail: '',
              isGuest: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final listFinder = find.byType(ListView);
      expect(listFinder, findsOneWidget);
      final listView = tester.widget<ListView>(listFinder);
      expect(listView.physics, isA<BouncingScrollPhysics>());

      final scrollableState = tester.state<ScrollableState>(find.byType(Scrollable).first);
      // Drag downward past the top limit — must overscroll smoothly (< 0) then spring back to 0.
      final gesture = await tester.startGesture(tester.getCenter(listFinder));
      await gesture.moveBy(const Offset(0, 180));
      await tester.pump();
      expect(scrollableState.position.pixels, lessThan(0.0));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(scrollableState.position.pixels, closeTo(0.0, 0.5));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'NutriVietTabView lazily mounts tabs on first visit and preserves state across switches',
    (WidgetTester tester) async {
      int activeTab = 0;
      late StateSetter outerSetState;

      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              outerSetState = setState;
              return NutriVietTabView(
                index: activeTab,
                children: const [
                  Center(child: Text('TabZeroBody')),
                  Center(child: Text('TabOneLazyBody')),
                  Center(child: Text('TabTwoLazyBody')),
                ],
              );
            },
          ),
        ),
      );

      // Only Tab 0 is mounted initially; Tabs 1 & 2 are not built yet
      expect(find.text('TabZeroBody'), findsOneWidget);
      expect(find.text('TabOneLazyBody', skipOffstage: false), findsNothing);
      expect(find.text('TabTwoLazyBody', skipOffstage: false), findsNothing);

      // Switch to Tab 1 -> lazily mounts Tab 1 while keeping Tab 0 alive offstage
      outerSetState(() => activeTab = 1);
      await tester.pumpAndSettle();
      expect(find.text('TabOneLazyBody'), findsOneWidget);
      expect(find.text('TabZeroBody', skipOffstage: false), findsOneWidget);
      expect(find.text('TabTwoLazyBody', skipOffstage: false), findsNothing);

      // Switch back to Tab 0 -> Tab 1 stays alive offstage
      outerSetState(() => activeTab = 0);
      await tester.pumpAndSettle();
      expect(find.text('TabZeroBody'), findsOneWidget);
      expect(find.text('TabOneLazyBody', skipOffstage: false), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'NutriVietPageRoute transitions cleanly without M3 saveLayer zoom route',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            pageTransitionsTheme: const PageTransitionsTheme(
              builders: {
                TargetPlatform.android: NutriVietPageTransitionsBuilder(),
                TargetPlatform.iOS: NutriVietPageTransitionsBuilder(),
                TargetPlatform.windows: NutriVietPageTransitionsBuilder(),
                TargetPlatform.linux: NutriVietPageTransitionsBuilder(),
                TargetPlatform.macOS: NutriVietPageTransitionsBuilder(),
                TargetPlatform.fuchsia: NutriVietPageTransitionsBuilder(),
              },
            ),
          ),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  Navigator.push(
                    ctx,
                    NutriVietPageRoute(
                      builder: (_) => Scaffold(
                        body: ElevatedButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('SecondRoute'),
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('OpenRoute'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('OpenRoute'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      // Both incoming and outgoing routes must use zero-saveLayer GPU
      // SlideTransition rather than full-screen FadeTransition / M3 zoom.
      expect(
        find.ancestor(
          of: find.text('SecondRoute'),
          matching: find.byType(SlideTransition),
        ),
        findsOneWidget,
      );
      expect(find.byType(FadeTransition), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('SecondRoute'), findsOneWidget);

      await tester.tap(find.text('SecondRoute'));
      await tester.pumpAndSettle();
      expect(find.text('OpenRoute'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'NutriVietShimmerGroup uses a single shared RepaintBoundary across all bones',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: NutriVietShimmerGroup(
              child: Column(
                children: [
                  NutriVietShimmerBox(width: 100, height: 14),
                  NutriVietShimmerBox(width: 140, height: 14),
                  NutriVietShimmerBox(width: 80, height: 14),
                  NutriVietShimmerBox.circle(size: 32),
                ],
              ),
            ),
          ),
        ),
      );

      final groupFinder = find.byType(NutriVietShimmerGroup);
      final boundariesInsideGroup = find.descendant(
        of: groupFinder,
        matching: find.byType(RepaintBoundary),
      );
      expect(find.byType(NutriVietShimmerBox), findsNWidgets(4));
      // Exactly 1 shared RepaintBoundary on the group, never 1 per bone.
      expect(boundariesInsideGroup, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'HomeScreen hydrates Stale-While-Revalidate snapshot immediately without waiting for network',
    (WidgetTester tester) async {
      await AppLocale.setLanguage('vi');
      SharedPreferences.setMockInitialValues({
        'nv_home_snapshot_v1_u_42': jsonEncode({
          'allergens': [],
          'family_members': [
            {'id': 1, 'member_name': 'Me', 'is_primary': 1},
            {'id': 2, 'member_name': 'Bé An', 'is_primary': 0},
          ],
          'scans': [],
          'monthly_scans': 7,
          'monthly_warnings': 2,
          'selected_member': 'Bé An',
          'category': 'salt',
          'category_items': [
            {
              'id': 'salt_1',
              'code': 'FOODON:00001111',
              'title_en': 'Refined Table Salt',
              'description_en': 'High sodium food seasoning.',
              'risk_level': 'high',
            },
          ],
        }),
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: HomeScreen(
            user: {
              'id': 42,
              'full_name': 'Minh Anh',
              'email': 'minh@example.com',
              'role': 'user',
              'token': 'test-token',
              'is_guest': false,
            },
          ),
        ),
      );

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Bé An'), findsOneWidget);
      expect(find.text('Refined Table Salt'), findsOneWidget);
      expect(find.textContaining('Đã đọc 7 nhãn'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  test('NutriVietPerfMonitor tracks frame build/raster stats and 120Hz budget misses', () {
    NutriVietPerfMonitor.reset();
    NutriVietPerfMonitor.recordSample(buildUs: 1200, rasterUs: 2400); // 3.6ms OK
    NutriVietPerfMonitor.recordSample(buildUs: 2500, rasterUs: 3000); // 5.5ms OK
    NutriVietPerfMonitor.recordSample(buildUs: 4500, rasterUs: 5500); // 10.0ms >8.33ms
    NutriVietPerfMonitor.recordSample(buildUs: 8000, rasterUs: 11000); // 19.0ms >16.67ms

    final snap = NutriVietPerfMonitor.snapshot();
    expect(snap['frames'], 4);
    expect(snap['over_120hz'], 2);
    expect(snap['over_60hz'], 1);
    expect(snap['build_avg_ms'], closeTo(4.05, 0.01));
    expect(snap['raster_avg_ms'], closeTo(5.475, 0.01));
  });

  testWidgets(
    'Design system uses zero-violet clinical teal palette and vector allergen icons',
    (WidgetTester tester) async {
      await tester.pumpWidget(const NutriVietApp());
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.theme?.colorScheme.secondary, NutriVietGlass.brandTeal);
      expect(app.theme?.colorScheme.secondary, isNot(const Color(0xFF4F37C8)));

      await tester.pumpWidget(
        const MaterialApp(
          home: AllergyProfileScreen(
            userId: 0,
            userName: 'Khách',
            isGuest: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Primary 8 allergen cards must render cohesive Phosphor vector icons,
      // never raw OS cartoon emoji text.
      expect(find.byIcon(PhosphorIconsDuotone.acorn), findsOneWidget);
      expect(find.byIcon(PhosphorIconsDuotone.shrimp), findsOneWidget);
      expect(find.text('🥜'), findsNothing);
      expect(find.text('🦐'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'RegisterScreen isolates live password requirements and allows tapping full Terms row',
    (WidgetTester tester) async {
      await AppLocale.setLanguage('vi');
      await tester.pumpWidget(
        const MaterialApp(
          home: RegisterScreen(),
        ),
      );
      await tester.pumpAndSettle();

      // Password requirements appear reactively when typing without form errors.
      final passwordField = find.widgetWithText(TextFormField, 'Tối thiểu 8 ký tự');
      await tester.enterText(passwordField, 'Abc12345');
      await tester.pump();
      expect(find.text('8+ ký tự'), findsOneWidget);
      expect(find.text('Chữ hoa'), findsOneWidget);
      expect(find.text('Số'), findsOneWidget);
      expect(find.text('Rất mạnh'), findsOneWidget);

      // Tapping the Terms label text toggles the checkbox cleanly.
      final termsText = find.text('Tôi đồng ý với Điều khoản & Cam kết bảo mật y tế');
      await tester.ensureVisible(termsText);
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
      await tester.tap(termsText);
      await tester.pump();
      expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'NutriVietLiquidRimCache caches compiled 96-stop polar SweepGradient by geometry',
    () {
      NutriVietLiquidRimCache.clear();
      expect(NutriVietLiquidRimCache.cachedEntryCount, 0);

      final first = NutriVietLiquidRimCache.resolve(
        size: const Size(240, 62),
        cornerRadius: 31,
        strokeWidth: 1.15,
        tone: NutriVietLiquidRimTone.light,
      );
      final second = NutriVietLiquidRimCache.resolve(
        size: const Size(240, 62),
        cornerRadius: 31,
        strokeWidth: 1.15,
        tone: NutriVietLiquidRimTone.light,
      );
      expect(identical(first, second), isTrue);
      expect(NutriVietLiquidRimCache.cachedEntryCount, 1);

      NutriVietLiquidRimCache.resolve(
        size: const Size(62, 62),
        cornerRadius: 31,
        strokeWidth: 1.15,
        tone: NutriVietLiquidRimTone.emerald,
      );
      expect(NutriVietLiquidRimCache.cachedEntryCount, 2);
    },
  );

  testWidgets(
    'NutriVietLiquidGlassSurface defaults to zero-BackdropFilter 120Hz Green SM texture mode and gates opt-in blur on API >= 31',
    (WidgetTester tester) async {
      addTearDown(() => NutriVietGlassConfig.setForTest(liveBlurEnabled: true));

      NutriVietGlassConfig.setForTest(
        liveBlurEnabled: true,
        androidApiLevel: 34,
      );
      // Default 120Hz scrolling mode uses Green SM 9-patch texture + 96-stop rim, 0 BackdropFilter!
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: NutriVietGlassBackdrop(
              child: Center(
                child: NutriVietLiquidGlassSurface(
                  width: 240,
                  height: 64,
                  cornerRadius: 32,
                  child: Center(child: Text('Green SM 120Hz Glass')),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(NutriVietGsmTextureOverlay), findsOneWidget);

      // Opt-in live blur works on API >= 31...
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: NutriVietLiquidGlassSurface(
                width: 240,
                height: 64,
                cornerRadius: 32,
                enableLiveBlur: true,
                child: Center(child: Text('Opt-in Blur')),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(BackdropFilter), findsOneWidget);

      // ...and cleanly downgrades to 0 BackdropFilter on Android < 12 (API < 31).
      NutriVietGlassConfig.setForTest(
        liveBlurEnabled: false,
        androidApiLevel: 29,
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: NutriVietLiquidGlassSurface(
                width: 240,
                height: 64,
                cornerRadius: 32,
                enableLiveBlur: true,
                child: Center(child: Text('Fallback Opaque')),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.text('Fallback Opaque'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'NutriVietFloatingBottomBar renders 120Hz zero-BackdropFilter Green SM dock with 76x64 DSActionTab',
    (WidgetTester tester) async {
      int selected = 0;
      int scanTaps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NutriVietGlassBackdrop(
              child: StatefulBuilder(
                builder: (context, setState) {
                  return Stack(
                    children: [
                      const SizedBox.expand(),
                      NutriVietFloatingBottomBar(
                        selectedIndex: selected,
                        onChanged: (idx) => setState(() => selected = idx),
                        onScanTap: () => scanTaps++,
                        items: const [
                          NutriVietBottomTabItem(
                            icon: PhosphorIconsRegular.house,
                            selectedIcon: PhosphorIconsFill.house,
                            label: 'Trang chủ',
                          ),
                          NutriVietBottomTabItem(
                            icon: PhosphorIconsRegular.usersThree,
                            selectedIcon: PhosphorIconsFill.usersThree,
                            label: 'Cộng đồng',
                          ),
                          NutriVietBottomTabItem(
                            icon: PhosphorIconsRegular.clockCounterClockwise,
                            selectedIcon: PhosphorIconsFill.clockCounterClockwise,
                            label: 'Lịch sử',
                          ),
                          NutriVietBottomTabItem(
                            icon: PhosphorIconsRegular.slidersHorizontal,
                            selectedIcon: PhosphorIconsFill.slidersHorizontal,
                            label: 'Cài đặt',
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      // Zero BackdropFilter on the floating dock guarantees locked 120Hz scrolling!
      expect(find.byType(BackdropFilter), findsNothing);
      expect(find.byType(NutriVietGsmTextureOverlay), findsNWidgets(2));
      final bar = tester.widget<NutriVietFloatingBottomBar>(
        find.byType(NutriVietFloatingBottomBar),
      );
      expect(bar.selectedColor, NutriVietGlass.brandGreen);

      await tester.tap(find.text('Cài đặt'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      await tester.pumpAndSettle();
      expect(selected, 3);

      await tester.tap(find.byIcon(PhosphorIconsBold.scan));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 125));
      await tester.pumpAndSettle();
      expect(scanTaps, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'showNutriVietGlassSheet opens with zero PathMetrics LiquidRim compilations and zero BackdropFilter',
    (WidgetTester tester) async {
      NutriVietLiquidRimCache.clear();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () {
                    showNutriVietGlassSheet<void>(
                      context: ctx,
                      builder: (_) => const SizedBox(
                        height: 220,
                        child: Center(child: Text('Chi tiết chất')),
                      ),
                    );
                  },
                  child: const Text('Mở sheet'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Mở sheet'));
      await tester.pumpAndSettle();

      expect(find.text('Chi tiết chất'), findsOneWidget);
      expect(
        find.ancestor(
          of: find.text('Chi tiết chất'),
          matching: find.byType(SlideTransition),
        ),
        findsOneWidget,
      );
      expect(find.byType(BackdropFilter), findsNothing);
      expect(NutriVietLiquidRimCache.cachedEntryCount, 0);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'showNutriVietGlassSheet tracks vertical drag 1:1 with zero release jump and closes at weighted speed',
    (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(434, 964));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () {
                    showNutriVietGlassSheet<void>(
                      context: ctx,
                      builder: (_) => const SizedBox(
                        key: ValueKey('sheet_body'),
                        height: 300,
                        child: Center(child: Text('Kéo thử sheet')),
                      ),
                    );
                  },
                  child: const Text('Mở sheet vật lý'),
                ),
              ),
            ),
          ),
        ),
      );

      // 1. Open sheet and measure resting top Y0 and height H.
      await tester.tap(find.text('Mở sheet vật lý'));
      await tester.pumpAndSettle();

      final sheetFinder = find.byKey(const ValueKey('sheet_body'));
      expect(sheetFinder, findsOneWidget);
      final double y0 = tester.getTopLeft(sheetFinder).dy;

      // 2. Drag down 60dp slowly -> must track 1:1 (60dp +- 2dp, NOT 3x!).
      final TestGesture dragShort = await tester.startGesture(
        tester.getCenter(sheetFinder),
      );
      await dragShort.moveBy(const Offset(0, 60));
      await tester.pump();
      final double yDragged60 = tester.getTopLeft(sheetFinder).dy;
      expect(yDragged60 - y0, closeTo(60.0, 2.0));

      // 3. Release before threshold (< 34%) -> must spring back to Y0 and stay open.
      await dragShort.up();
      await tester.pumpAndSettle();
      expect(sheetFinder, findsOneWidget);
      expect(tester.getTopLeft(sheetFinder).dy, closeTo(y0, 1.5));

      // 4. Drag down 150dp (past 34% dismiss threshold) -> tracks 1:1, zero jump on release, then dismisses.
      final TestGesture dragDismiss = await tester.startGesture(
        tester.getCenter(sheetFinder),
      );
      await dragDismiss.moveBy(const Offset(0, 150));
      await tester.pump();
      final double yDragged150 = tester.getTopLeft(sheetFinder).dy;
      expect(yDragged150 - y0, closeTo(150.0, 2.0));

      await dragDismiss.up();
      await tester.pump(); // Immediate frame after release must NOT teleport!
      final double yImmediateAfterRelease = tester.getTopLeft(sheetFinder).dy;
      expect((yImmediateAfterRelease - yDragged150).abs(), lessThan(8.0));

      await tester.pumpAndSettle();
      expect(sheetFinder, findsNothing);

      // 5. Programmatic close (tap scrim) must glide smoothly over ~230ms (still visible at 100ms!).
      await tester.tap(find.text('Mở sheet vật lý'));
      await tester.pumpAndSettle();
      expect(sheetFinder, findsOneWidget);

      await tester.tapAt(const Offset(200, 120)); // tap dark barrier above sheet
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final double yMidClose = tester.getTopLeft(sheetFinder).dy;
      expect(yMidClose, greaterThan(y0 + 20.0));
      expect(yMidClose, lessThan(964.0 - 40.0));

      await tester.pumpAndSettle();
      expect(sheetFinder, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'LocalGuestStore self-heals legacy GREEN/high scans and NutriVietRiskPill renders all 3 tiers',
    (WidgetTester tester) async {
      await AppLocale.setLanguage('vi');
      SharedPreferences.setMockInitialValues({
        'nv_guest_scans': jsonEncode([
          {
            'id': 101,
            'label_title': 'Bánh quy thường',
            'raw_text': 'Water, wheat flour, sugar, salt, citric acid',
            'verdict': 'GREEN',
            'risk_level': 'high',
            'risk_label_vi': 'Nguy cơ cao',
            'warning_count': 0,
            'additive_count': 1,
            'created_at': DateTime.now().toIso8601String(),
          },
          {
            'id': 102,
            'label_title': 'Sữa đậu phộng',
            'raw_text': 'Peanuts, sugar',
            'verdict': 'RED',
            'risk_level': 'high',
            'risk_label_vi': 'Nguy cơ cao',
            'warning_count': 1,
            'additive_count': 1,
            'created_at': DateTime.now().toIso8601String(),
          },
        ]),
      });

      final res = await LocalGuestStore.getScans();
      final scans = List<Map<String, dynamic>>.from(res['scans'] as List);
      expect(scans[0]['risk_level'], 'safe');
      expect(scans[0]['risk_label_vi'], 'An toàn');
      expect(scans[1]['risk_level'], 'high');
      expect(res['warning_scans'], 1);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                NutriVietRiskPill(riskLevel: 'safe'),
                NutriVietRiskPill(riskLevel: 'low'),
                NutriVietRiskPill(riskLevel: 'high'),
              ],
            ),
          ),
        ),
      );
      expect(find.text('An toàn'), findsOneWidget);
      expect(find.text('Nguy cơ thấp'), findsOneWidget);
      expect(find.text('Nguy cơ cao'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'NutriVietFloatingBottomBar clears systemGestureInsets.bottom and shields background scroll from bottom-edge swipes',
    (WidgetTester tester) async {
      int selected = 0;
      final ScrollController scrollCtrl = ScrollController();

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(434, 964),
              padding: EdgeInsets.only(top: 41, bottom: 20),
              systemGestureInsets: EdgeInsets.only(top: 41, bottom: 36),
            ),
            child: Scaffold(
              body: Stack(
                children: [
                  ListView.builder(
                    controller: scrollCtrl,
                    itemCount: 40,
                    itemBuilder: (_, i) => SizedBox(
                      height: 60,
                      child: Center(child: Text('Row $i')),
                    ),
                  ),
                  NutriVietFloatingBottomBar(
                    selectedIndex: selected,
                    onChanged: (i) => selected = i,
                    onScanTap: () {},
                    items: const [
                      NutriVietBottomTabItem(
                        icon: PhosphorIconsRegular.house,
                        selectedIcon: PhosphorIconsFill.house,
                        label: 'Trang chủ',
                      ),
                      NutriVietBottomTabItem(
                        icon: PhosphorIconsRegular.usersThree,
                        selectedIcon: PhosphorIconsFill.usersThree,
                        label: 'Cộng đồng',
                      ),
                      NutriVietBottomTabItem(
                        icon: PhosphorIconsRegular.clockCounterClockwise,
                        selectedIcon: PhosphorIconsFill.clockCounterClockwise,
                        label: 'Lịch sử',
                      ),
                      NutriVietBottomTabItem(
                        icon: PhosphorIconsRegular.slidersHorizontal,
                        selectedIcon: PhosphorIconsFill.slidersHorizontal,
                        label: 'Cài đặt',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Floating dock must sit cleanly above the 36dp systemGestureInsets.bottom (+ 4dp = 40dp clearance)
      final tabBarRect = tester.getRect(find.byType(AnimatedAlign));
      expect(964.0 - tabBarRect.bottom, greaterThanOrEqualTo(40.0));

      // Swiping up from inside the bottom gesture zone (y = 950 -> y = 750) must NOT scroll the background list
      expect(scrollCtrl.offset, 0.0);
      await tester.dragFrom(const Offset(217, 950), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(scrollCtrl.offset, 0.0);

      // Tapping tabs above the gesture shield still works immediately
      await tester.tap(find.text('Lịch sử'));
      await tester.pumpAndSettle();
      expect(selected, 2);

      scrollCtrl.dispose();
      expect(tester.takeException(), isNull);
    },
  );
}

void _noop() {}
