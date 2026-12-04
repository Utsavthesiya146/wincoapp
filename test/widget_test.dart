import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:winco_connect/config/app_config.dart';
import 'package:winco_connect/widgets/offline_view.dart';
import 'package:winco_connect/widgets/splash_overlay.dart';

void main() {
  group('AppConfig URL classification', () {
    test('recognizes wincoconnect.com internal URLs', () {
      expect(
        AppConfig.isInternalUrl(Uri.parse('https://wincoconnect.com/')),
        isTrue,
      );
      expect(
        AppConfig.isInternalUrl(Uri.parse('https://www.wincoconnect.com/blogs')),
        isTrue,
      );
      expect(
        AppConfig.isInternalUrl(
          Uri.parse('https://wincoconnect.com/member/dashboard'),
        ),
        isTrue,
      );
    });

    test('distinguishes login, logout, and authenticated member pages', () {
      expect(
        AppConfig.isLoginPageUrl('https://wincoconnect.com/member_login'),
        isTrue,
      );
      expect(
        AppConfig.isAuthenticatedMemberPage(
          'https://wincoconnect.com/member_login',
        ),
        isFalse,
      );
      expect(
        AppConfig.isAuthenticatedMemberPage(
          'https://wincoconnect.com/member/dashboard',
        ),
        isTrue,
      );
      expect(
        AppConfig.isLogoutUrl('https://wincoconnect.com/member/logout'),
        isTrue,
      );
      expect(
        AppConfig.isAuthenticatedMemberPage(
          'https://wincoconnect.com/member/logout',
        ),
        isFalse,
      );
    });

    test('rejects external URLs and schemes from internal classification', () {
      expect(
        AppConfig.isInternalUrl(Uri.parse('https://facebook.com/wincoconnect')),
        isFalse,
      );
      expect(
        AppConfig.isInternalUrl(Uri.parse('tel:+919886115993')),
        isFalse,
      );
      expect(
        AppConfig.isExternalScheme(Uri.parse('tel:+919886115993')),
        isTrue,
      );
      expect(
        AppConfig.isExternalScheme(Uri.parse('mailto:info@wincoconnect.com')),
        isTrue,
      );
      expect(
        AppConfig.isExternalHost(
          Uri.parse('https://www.instagram.com/wincoconnect'),
        ),
        isTrue,
      );
    });

    test('resolves synchronized 5-button bottom navigation tab indexes', () {
      expect(
        AppConfig.resolveTabIndex('https://wincoconnect.com/member/dashboard'),
        0,
      );
      expect(
        AppConfig.resolveTabIndex('https://wincoconnect.com/member/mychapter'),
        1,
      );
      expect(
        AppConfig.resolveTabIndex('https://wincoconnect.com/member/chapter'),
        2,
      );
      expect(
        AppConfig.resolveTabIndex('https://wincoconnect.com/member/connect'),
        3,
      );
      expect(
        AppConfig.resolveTabIndex(
          'https://wincoconnect.com/member/topperformer',
        ),
        4,
      );
    });
  });

  group('Core UI widgets', () {
    testWidgets('OfflineView renders message and triggers retry callback', (
      tester,
    ) async {
      var retried = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OfflineView(onRetry: () => retried = true),
          ),
        ),
      );

      expect(find.text('Unable to Connect to WINCO Connect'), findsOneWidget);
      await tester.tap(find.text('Retry Connection'));
      await tester.pump();
      expect(retried, isTrue);
    });

    testWidgets('SplashOverlay displays brand title and status text', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SplashOverlay(
              visible: true,
              statusText: 'Restoring your member session...',
            ),
          ),
        ),
      );

      expect(find.text('WINCO CONNECT'), findsOneWidget);
      expect(find.text('World Infra Networking Community'), findsOneWidget);
      expect(find.text('Restoring your member session...'), findsOneWidget);
    });
  });
}
