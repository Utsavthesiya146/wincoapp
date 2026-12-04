import 'package:flutter/material.dart';

/// Central configuration and URL classification helpers for WINCO Connect.
class AppConfig {
  AppConfig._();

  static const String appName = 'WINCO Connect';
  static const String appTagline = 'World Infra Networking Community';
  static const String baseHost = 'wincoconnect.com';
  static const String baseUrl = 'https://wincoconnect.com';

  static const String homeUrl = '$baseUrl/';
  static const String loginUrl = '$baseUrl/member_login';
  static const String blogsUrl = '$baseUrl/blogs';
  static const String contactUrl = '$baseUrl/contact';

  // Exact 5 primary member portal menu routes
  static const String memberDashboardUrl = '$baseUrl/member/dashboard';
  static const String myChapterUrl = '$baseUrl/member/mychapter';
  static const String allChaptersUrl = '$baseUrl/member/chapter';
  static const String referralUrl = '$baseUrl/member/connect';
  static const String topPerformersUrl = '$baseUrl/member/topperformer';

  static const String supportPhone = '+91 9886115993';
  static const String supportEmail = 'info@wincoconnect.com';

  // Official brand palette extracted from https://wincoconnect.com
  static const Color primaryBlue = Color(0xFF1A4D8D);
  static const Color primaryDark = Color(0xFF123665);
  static const Color accentCrimson = Color(0xFFD11C2F);
  static const Color secondarySlate = Color(0xFF2B3944);
  static const Color backgroundLight = Color(0xFFF8F8F9);

  static const Set<String> _externalSchemes = {
    'tel',
    'mailto',
    'sms',
    'whatsapp',
    'tg',
    'geo',
    'facetime',
    'itms-apps',
    'market',
    'intent',
  };

  static const Set<String> _externalHosts = {
    'facebook.com',
    'www.facebook.com',
    'm.facebook.com',
    'instagram.com',
    'www.instagram.com',
    'youtube.com',
    'www.youtube.com',
    'm.youtube.com',
    'youtu.be',
    'wa.me',
    'api.whatsapp.com',
    'maps.google.com',
    'goo.gl',
    'linkedin.com',
    'www.linkedin.com',
    'twitter.com',
    'x.com',
  };

  /// Returns true if the URL belongs to the live wincoconnect.com portal.
  static bool isInternalUrl(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') {
      return false;
    }
    final host = uri.host.toLowerCase();
    return host == baseHost ||
        host == 'www.$baseHost' ||
        host.endsWith('.$baseHost');
  }

  /// Returns true if the URI uses a native device scheme (dialer, email, etc.).
  static bool isExternalScheme(Uri uri) {
    return _externalSchemes.contains(uri.scheme.toLowerCase());
  }

  /// Returns true if the URI points to external social media or maps.
  static bool isExternalHost(Uri uri) {
    final host = uri.host.toLowerCase();
    return _externalHosts.contains(host);
  }

  /// Returns true when the URL is the member login page.
  static bool isLoginPageUrl(String url) {
    final parsed = Uri.tryParse(url);
    if (parsed == null) return false;
    final path = parsed.path.toLowerCase();
    return path.contains('member_login');
  }

  /// Returns true when the URL represents an explicit logout action.
  static bool isLogoutUrl(String url) {
    final parsed = Uri.tryParse(url);
    if (parsed == null) return false;
    final path = parsed.path.toLowerCase();
    return path == '/logout' ||
        path.endsWith('/logout') ||
        path.contains('logout');
  }

  /// Returns true only when the user is on an authenticated `/member/...` page.
  static bool isAuthenticatedMemberPage(String url) {
    final parsed = Uri.tryParse(url);
    if (parsed == null) return false;
    final path = parsed.path.toLowerCase();
    if (path.contains('logout')) return false;
    return path == '/member' || path.startsWith('/member/');
  }

  /// Maps a live URL back to the synchronized 5-button bottom navigation bar:
  /// 0 = My Dashboard, 1 = My Chapter, 2 = All Chapters, 3 = Referral, 4 = Top Performers
  static int resolveTabIndex(String url) {
    final parsed = Uri.tryParse(url);
    if (parsed == null) return 0;
    final path = parsed.path.toLowerCase();

    if (path.contains('/member/mychapter')) {
      return 1;
    }
    if (path.contains('/member/chapter')) {
      return 2;
    }
    if (path.contains('/member/connect')) {
      return 3;
    }
    if (path.contains('/member/topperformer')) {
      return 4;
    }
    return 0;
  }
}
