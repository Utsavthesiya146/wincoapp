import 'dart:async';
import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';
import '../config/app_config.dart';
import '../services/session_persistence_service.dart';
import '../services/url_router_service.dart';
import '../widgets/offline_view.dart';
import '../widgets/splash_overlay.dart';

/// Main live-synchronized shell hosting https://wincoconnect.com with persistent
/// single-sign-on session restoration, native navigation, file uploads, JS dialogs,
/// and external app routing for both Android and iOS.
class WincoWebShell extends StatefulWidget {
  const WincoWebShell({super.key});

  @override
  State<WincoWebShell> createState() => _WincoWebShellState();
}

class _WincoWebShellState extends State<WincoWebShell> {
  final SessionPersistenceService _session = SessionPersistenceService.instance;
  late final WebViewController _webController;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  // ValueNotifiers prevent full Scaffold/WebView rebuilds during progress ticks
  final ValueNotifier<double> _progressNotifier = ValueNotifier<double>(0.0);
  final ValueNotifier<bool> _canGoBackNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<int> _selectedTabNotifier = ValueNotifier<int>(0);

  bool _showSplash = true;
  String _splashStatus = 'Syncing live portal...';
  bool _hasError = false;
  bool _isOffline = false;
  String _currentUrl = AppConfig.homeUrl;
  DateTime? _lastBackPress;
  String? _polishInjectedUrl;

  // Pending credentials captured when the user manually submits the login form
  String? _pendingEmail;
  String? _pendingPassword;

  // Prevents infinite auto-login loops if server rejects stale credentials
  bool _isRestoringSession = false;
  DateTime? _lastAutoLoginAttempt;

  @override
  void initState() {
    super.initState();

    final startLoggedIn = _session.isLoggedIn;
    final initialUrl =
        startLoggedIn ? _session.lastMemberUrl : AppConfig.homeUrl;
    _currentUrl = initialUrl;
    _selectedTabNotifier.value = AppConfig.resolveTabIndex(initialUrl);
    if (startLoggedIn) {
      _splashStatus = 'Restoring your member session...';
    }

    // Fallback timeout so splash never blocks the user on slower networks
    Timer(const Duration(milliseconds: 3500), () {
      if (mounted && _showSplash && !_isRestoringSession) {
        setState(() => _showSplash = false);
      }
    });

    _initWebView(initialUrl);
    _initConnectivityMonitoring();
  }

  void _initWebView(String initialUrl) {
    late final PlatformWebViewControllerCreationParams params;
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      params = WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
      );
    } else {
      params = const PlatformWebViewControllerCreationParams();
    }

    final controller = WebViewController.fromPlatformCreationParams(params);

    controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..addJavaScriptChannel(
        'WincoSessionBridge',
        onMessageReceived: _handleSessionBridgeMessage,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (int progress) {
            _progressNotifier.value = progress / 100.0;
            if (progress >= 65 && _polishInjectedUrl != _currentUrl) {
              _polishInjectedUrl = _currentUrl;
              _injectMobileAppPolish();
            }
            if (progress >= 75 && _showSplash && !_isRestoringSession && mounted) {
              setState(() => _showSplash = false);
            }
          },
          onPageStarted: (String url) async {
            _currentUrl = url;
            _polishInjectedUrl = null;
            if (AppConfig.isLogoutUrl(url)) {
              await _handleExplicitLogout();
            }
            if (_hasError && mounted) {
              setState(() => _hasError = false);
            }
            _updateSelectedTabFromUrl(url);
          },
          onPageFinished: (String url) async {
            _currentUrl = url;
            await _injectMobileAppPolish();
            await _refreshNavigationHistoryState(url);
            await _handlePageFinishedSessionLogic(url);
          },
          onUrlChange: (UrlChange change) async {
            final url = change.url;
            if (url != null) {
              _currentUrl = url;
              if (AppConfig.isLogoutUrl(url)) {
                await _handleExplicitLogout();
              }
              _updateSelectedTabFromUrl(url);
            }
          },
          onWebResourceError: (WebResourceError error) {
            if (error.isForMainFrame == true && mounted) {
              setState(() {
                _hasError = true;
                _showSplash = false;
                _isRestoringSession = false;
              });
            }
          },
          onNavigationRequest: (NavigationRequest request) async {
            final uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.navigate;

            if (AppConfig.isLogoutUrl(request.url)) {
              await _handleExplicitLogout();
              return NavigationDecision.navigate;
            }

            if (AppConfig.isExternalScheme(uri) ||
                AppConfig.isExternalHost(uri) ||
                !AppConfig.isInternalUrl(uri)) {
              await UrlRouterService.openExternal(uri, context: context);
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
        ),
      )
      ..setOnJavaScriptAlertDialog((request) async {
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text(AppConfig.appName),
            content: Text(request.message),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      })
      ..setOnJavaScriptConfirmDialog((request) async {
        if (!mounted) return false;
        final result = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text(AppConfig.appName),
            content: Text(request.message),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppConfig.primaryBlue,
                  foregroundColor: Colors.white,
                ),
                child: const Text('Confirm'),
              ),
            ],
          ),
        );
        return result ?? false;
      })
      ..setOnJavaScriptTextInputDialog((request) async {
        if (!mounted) return '';
        final inputController = TextEditingController(
          text: request.defaultText ?? '',
        );
        final result = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text(AppConfig.appName),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(request.message),
                const SizedBox(height: 12),
                TextField(
                  controller: inputController,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(''),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(inputController.text),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppConfig.primaryBlue,
                  foregroundColor: Colors.white,
                ),
                child: const Text('Submit'),
              ),
            ],
          ),
        );
        return result ?? '';
      });

    final platformController = controller.platform;
    if (platformController is AndroidWebViewController) {
      platformController
        ..setTextZoom(100)
        ..setMediaPlaybackRequiresUserGesture(false)
        ..setOnShowFileSelector(_handleAndroidFileSelector);
      AndroidWebViewController.enableDebugging(kDebugMode);
    } else if (platformController is WebKitWebViewController) {
      platformController.setAllowsBackForwardNavigationGestures(true);
    }

    _webController = controller;
    _webController.loadRequest(Uri.parse(initialUrl));
  }

  /// Injects lightweight mobile-native CSS:
  /// - Cleans #page-topbar alignment (Menu pill left, Search + Settings right)
  /// - Restores the Hosting Baba copyright footer cleanly inside page scroll flow
  /// - Switches `background-attachment: fixed` to `scroll` for smooth 60fps mobile scrolling
  Future<void> _injectMobileAppPolish() async {
    try {
      await _webController.runJavaScript(r'''
        (function() {
          var styleId = 'winco-mobile-app-polish';
          if (!document.getElementById(styleId) && document.head) {
            var style = document.createElement('style');
            style.id = styleId;
            style.textContent = `
              * { -webkit-tap-highlight-color: transparent !important; }
              html, body {
                overflow-x: hidden !important;
                max-width: 100% !important;
                background-attachment: scroll !important;
                -webkit-overflow-scrolling: touch !important;
                -webkit-text-size-adjust: 100% !important;
                text-size-adjust: 100% !important;
              }
              body[data-sidebar], body[data-layout] {
                background-attachment: scroll !important;
              }
              .rs-header-one .header-wrapper.has-bg-gradient {
                backdrop-filter: none !important;
              }

              /* 1. Member Portal Topbar: remove duplicate dark logo, align Menu pill + right icons */
              #page-topbar {
                height: 52px !important;
                left: 0 !important;
                box-shadow: 0 4px 14px -4px rgba(22, 63, 122, 0.45) !important;
              }
              #page-topbar .navbar-header {
                height: 52px !important;
                padding: 0 12px !important;
                display: flex !important;
                align-items: center !important;
                justify-content: space-between !important;
              }
              #page-topbar .navbar-header > .d-flex:first-child {
                display: flex !important;
                align-items: center !important;
                gap: 8px !important;
              }
              #page-topbar .navbar-header .navbar-brand-box {
                display: none !important;
              }
              #page-topbar #vertical-menu-btn {
                display: inline-flex !important;
                align-items: center !important;
                justify-content: center !important;
                gap: 7px !important;
                height: 36px !important;
                padding: 0 13px !important;
                margin: 0 !important;
                border-radius: 10px !important;
                background: rgba(255, 255, 255, 0.16) !important;
                color: #ffffff !important;
                line-height: 1 !important;
              }
              #page-topbar #vertical-menu-btn i {
                font-size: 19px !important;
                line-height: 1 !important;
              }
              #page-topbar .navbar-header > .d-flex:last-child {
                display: flex !important;
                align-items: center !important;
                gap: 8px !important;
              }
              #page-topbar .navbar-header > .d-flex:last-child .dropdown {
                margin: 0 !important;
              }
              #page-topbar .navbar-header > .d-flex:last-child .header-item {
                height: 36px !important;
                width: 36px !important;
                padding: 0 !important;
                display: inline-flex !important;
                align-items: center !important;
                justify-content: center !important;
                border-radius: 10px !important;
                background: rgba(255, 255, 255, 0.14) !important;
              }
              #page-topbar .navbar-header > .d-flex:last-child .header-item i {
                font-size: 18px !important;
                line-height: 1 !important;
              }

              /* 2. Align sidebar drawer & page content spacing cleanly */
              .vertical-menu {
                top: 52px !important;
                padding-bottom: 14px !important;
              }
              .page-content {
                margin-top: 0 !important;
                padding-top: 60px !important;
                padding-bottom: 12px !important;
                padding-left: 4px !important;
                padding-right: 4px !important;
              }
              .page-content > .container-fluid {
                padding-left: 8px !important;
                padding-right: 8px !important;
              }

              /* Protect stat cards & headings from horizontal clipping on mobile */
              .stat-card {
                padding: 14px 8px !important;
              }
              .stat-card h6,
              .stat-card small {
                font-size: clamp(11.5px, 3.2vw, 13.5px) !important;
              }
              .stat-card .stat-value,
              .stat-card h3,
              .stat-card h4,
              .stat-card h5 {
                font-size: clamp(16px, 4.6vw, 21px) !important;
                white-space: nowrap !important;
              }
              .page-content h4 > a.btn {
                margin-left: 6px !important;
              }

              /* 3. Restore Hosting Baba copyright footer cleanly inside scroll flow without overlap */
              footer.footer,
              #layout-wrapper footer.footer {
                display: block !important;
                position: relative !important;
                bottom: auto !important;
                left: 0 !important;
                right: 0 !important;
                height: auto !important;
                margin: 14px 10px 16px 10px !important;
                padding: 14px 12px !important;
                border-radius: 14px !important;
                text-align: center !important;
                box-shadow: 0 6px 16px -6px rgba(22, 63, 122, 0.4) !important;
              }
              footer.footer p,
              footer.footer .underline {
                margin: 0 !important;
                font-size: 12px !important;
                line-height: 1.55 !important;
                text-align: center !important;
              }
              .rs-header-top {
                display: none !important;
              }
              .rs-footer-copyright-area {
                display: block !important;
                text-align: center !important;
                padding: 12px 10px !important;
              }
            `;
            document.head.appendChild(style);
          }

          var menuBtn = document.getElementById('vertical-menu-btn');
          if (menuBtn && !document.getElementById('winco-menu-label')) {
            var lbl = document.createElement('span');
            lbl.id = 'winco-menu-label';
            lbl.textContent = 'Menu';
            lbl.style.fontSize = '13.5px';
            lbl.style.fontWeight = '600';
            lbl.style.letterSpacing = '0.2px';
            lbl.style.color = '#ffffff';
            menuBtn.appendChild(lbl);
          }
        })();
      ''');
    } catch (_) {}
  }

  void _handleSessionBridgeMessage(JavaScriptMessage message) {
    try {
      final data = jsonDecode(message.message);
      if (data is Map<String, dynamic> && data['type'] == 'credentials') {
        final email = (data['email'] ?? '').toString().trim();
        final password = (data['password'] ?? '').toString();
        if (email.isNotEmpty && password.isNotEmpty) {
          _pendingEmail = email;
          _pendingPassword = password;
        }
      }
    } catch (_) {}
  }

  Future<void> _handlePageFinishedSessionLogic(String url) async {
    if (AppConfig.isAuthenticatedMemberPage(url)) {
      _isRestoringSession = false;
      _lastAutoLoginAttempt = null;
      await _session.saveConfirmedSession(
        email: _pendingEmail,
        password: _pendingPassword,
        memberUrl: url,
      );
      _pendingEmail = null;
      _pendingPassword = null;

      if (mounted && _showSplash) {
        setState(() => _showSplash = false);
      }
      return;
    }

    if (AppConfig.isLoginPageUrl(url)) {
      if (_isRestoringSession) {
        final pageHasInvalidAlert = await _checkLoginPageHasError();
        if (pageHasInvalidAlert) {
          _isRestoringSession = false;
          await _session.clearSession();
          if (mounted) {
            setState(() => _showSplash = false);
          }
          await _injectLoginFormListener();
          return;
        }
      }

      final canAutoLogin = _session.isLoggedIn &&
          _session.hasCredentials &&
          (_lastAutoLoginAttempt == null ||
              DateTime.now().difference(_lastAutoLoginAttempt!) >
                  const Duration(minutes: 2));

      if (canAutoLogin) {
        _lastAutoLoginAttempt = DateTime.now();
        _isRestoringSession = true;
        if (mounted) {
          setState(() {
            _showSplash = true;
            _splashStatus = 'Restoring your member session...';
          });
        }
        final submitted = await _submitSavedCredentials();
        if (submitted) {
          return;
        }
      }

      _isRestoringSession = false;
      if (mounted && _showSplash) {
        setState(() => _showSplash = false);
      }
      await _injectLoginFormListener();
      return;
    }

    if (mounted && _showSplash) {
      setState(() => _showSplash = false);
    }
  }

  Future<bool> _checkLoginPageHasError() async {
    try {
      final result = await _webController.runJavaScriptReturningResult('''
        (function() {
          var text = (document.body ? document.body.innerText : '').toLowerCase();
          return text.includes('invalid') || text.includes('incorrect') || text.includes('wrong password');
        })();
      ''');
      return result.toString().toLowerCase() == 'true';
    } catch (_) {
      return false;
    }
  }

  Future<bool> _submitSavedCredentials() async {
    final email = _session.savedEmail;
    final password = _session.savedPassword;
    if (email == null || password == null) return false;

    try {
      final result = await _webController.runJavaScriptReturningResult('''
        (function() {
          var form = document.querySelector('form[action*="loginCheck"]');
          var emailEl = document.querySelector('#email, input[name="email"]');
          var passEl = document.querySelector('#password-input, input[name="password"]');
          if (form && emailEl && passEl) {
            emailEl.value = ${jsonEncode(email)};
            passEl.value = ${jsonEncode(password)};
            form.submit();
            return "submitted";
          }
          return "not_found";
        })();
      ''');
      return result.toString().contains('submitted');
    } catch (_) {
      return false;
    }
  }

  Future<void> _injectLoginFormListener() async {
    try {
      await _webController.runJavaScript('''
        (function() {
          if (window.__wincoHooked) return;
          window.__wincoHooked = true;
          var form = document.querySelector('form[action*="loginCheck"]');
          if (!form) return;
          function sendCreds() {
            var emailEl = document.querySelector('#email, input[name="email"]');
            var passEl = document.querySelector('#password-input, input[name="password"]');
            if (emailEl && passEl && emailEl.value && passEl.value) {
              WincoSessionBridge.postMessage(JSON.stringify({
                type: 'credentials',
                email: emailEl.value,
                password: passEl.value
              }));
            }
          }
          var emailEl = document.querySelector('#email, input[name="email"]');
          var passEl = document.querySelector('#password-input, input[name="password"]');
          if (emailEl) {
            emailEl.addEventListener('input', sendCreds);
            emailEl.addEventListener('change', sendCreds);
          }
          if (passEl) {
            passEl.addEventListener('input', sendCreds);
            passEl.addEventListener('change', sendCreds);
          }
          form.addEventListener('submit', sendCreds);
          var btn = form.querySelector('button[type="submit"], input[type="submit"]');
          if (btn) btn.addEventListener('click', sendCreds);
        })();
      ''');
    } catch (_) {}
  }

  Future<void> _handleExplicitLogout() async {
    _pendingEmail = null;
    _pendingPassword = null;
    _isRestoringSession = false;
    _lastAutoLoginAttempt = null;
    await _session.clearSession();
    try {
      await WebViewCookieManager().clearCookies();
    } catch (_) {}
  }

  Future<List<String>> _handleAndroidFileSelector(
    FileSelectorParams params,
  ) async {
    try {
      final isMultiple = params.mode == FileSelectorMode.openMultiple;
      final isImageOnly = params.acceptTypes.isNotEmpty &&
          params.acceptTypes.every((t) => t.toLowerCase().contains('image'));

      if (isMultiple) {
        final files = await FilePicker.pickFiles(
          type: isImageOnly ? FileType.image : FileType.any,
        );
        return files
            .where((f) => f.path != null)
            .map((f) => Uri.file(f.path!).toString())
            .toList();
      } else {
        final file = await FilePicker.pickFile(
          type: isImageOnly ? FileType.image : FileType.any,
        );
        if (file?.path != null) {
          return [Uri.file(file!.path!).toString()];
        }
      }
    } catch (_) {}
    return [];
  }

  Future<void> _initConnectivityMonitoring() async {
    final initial = await Connectivity().checkConnectivity();
    _updateConnectivity(initial);
    _connectivitySub =
        Connectivity().onConnectivityChanged.listen(_updateConnectivity);
  }

  void _updateConnectivity(List<ConnectivityResult> results) {
    final offline =
        results.isEmpty || results.every((r) => r == ConnectivityResult.none);
    if (!mounted) return;
    final wasOffline = _isOffline || _hasError;
    if (_isOffline != offline || (offline && _showSplash)) {
      setState(() {
        _isOffline = offline;
        if (offline) {
          _showSplash = false;
        }
      });
    }
    if (!offline && wasOffline) {
      _retryLoad();
    }
  }

  Future<void> _retryLoad() async {
    if (_hasError || _isOffline) {
      setState(() {
        _hasError = false;
        _isOffline = false;
      });
    }
    final current = await _webController.currentUrl();
    if (current != null && current.startsWith('http')) {
      await _webController.reload();
    } else {
      await _loadUrl(
        _session.isLoggedIn ? _session.lastMemberUrl : AppConfig.homeUrl,
      );
    }
  }

  Future<void> _loadUrl(String url) async {
    if (_hasError) {
      setState(() => _hasError = false);
    }
    await _webController.loadRequest(Uri.parse(url));
  }

  void _onTabTapped(int index) {
    _selectedTabNotifier.value = index;

    late final String targetUrl;
    switch (index) {
      case 0:
        targetUrl = AppConfig.memberDashboardUrl;
        break;
      case 1:
        targetUrl = AppConfig.myChapterUrl;
        break;
      case 2:
        targetUrl = AppConfig.allChaptersUrl;
        break;
      case 3:
        targetUrl = AppConfig.referralUrl;
        break;
      case 4:
        targetUrl = AppConfig.topPerformersUrl;
        break;
      default:
        targetUrl = AppConfig.memberDashboardUrl;
    }

    _loadUrl(targetUrl);
  }

  void _updateSelectedTabFromUrl(String urlStr) {
    _selectedTabNotifier.value = AppConfig.resolveTabIndex(urlStr);
  }

  Future<void> _refreshNavigationHistoryState(String urlStr) async {
    if (!mounted) return;
    final canBack = await _webController.canGoBack();
    if (!mounted) return;

    _canGoBackNotifier.value = canBack;
    _selectedTabNotifier.value = AppConfig.resolveTabIndex(urlStr);

    if (AppConfig.isAuthenticatedMemberPage(urlStr)) {
      await _session.updateLastMemberUrl(urlStr);
    }
  }

  Future<void> _handleBackNavigation() async {
    if (await _webController.canGoBack()) {
      await _webController.goBack();
      return;
    }

    final now = DateTime.now();
    if (_lastBackPress == null ||
        now.difference(_lastBackPress!) > const Duration(seconds: 2)) {
      _lastBackPress = now;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Press back again to exit WINCO Connect'),
            duration: Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    await SystemNavigator.pop();
  }

  void _shareCurrentPage() {
    final shareUrl =
        _currentUrl.startsWith('http') ? _currentUrl : AppConfig.baseUrl;
    SharePlus.instance.share(
      ShareParams(
        text: 'WINCO Connect - World Infra Networking Community\n$shareUrl',
        subject: 'WINCO Connect',
      ),
    );
  }

  void _showQuickActionsMenu() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              ListTile(
                leading: const Icon(
                  Icons.speed_outlined,
                  color: AppConfig.primaryBlue,
                ),
                title: Text(
                  _session.isLoggedIn ? 'My Dashboard' : 'Member Login',
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _loadUrl(
                    _session.isLoggedIn
                        ? AppConfig.memberDashboardUrl
                        : AppConfig.loginUrl,
                  );
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.public_outlined,
                  color: AppConfig.primaryBlue,
                ),
                title: const Text('Public Website (Home)'),
                onTap: () {
                  Navigator.pop(ctx);
                  _loadUrl(AppConfig.homeUrl);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.article_outlined,
                  color: AppConfig.primaryBlue,
                ),
                title: const Text('Blogs'),
                onTap: () {
                  Navigator.pop(ctx);
                  _loadUrl(AppConfig.blogsUrl);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.support_agent_outlined,
                  color: AppConfig.primaryBlue,
                ),
                title: const Text('Contact Us'),
                onTap: () {
                  Navigator.pop(ctx);
                  _loadUrl(AppConfig.contactUrl);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.refresh_rounded,
                  color: AppConfig.primaryBlue,
                ),
                title: const Text('Refresh Current Page'),
                onTap: () {
                  Navigator.pop(ctx);
                  _webController.reload();
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.share_outlined,
                  color: AppConfig.primaryBlue,
                ),
                title: const Text('Share Page Link'),
                onTap: () {
                  Navigator.pop(ctx);
                  _shareCurrentPage();
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.phone_outlined,
                  color: AppConfig.primaryBlue,
                ),
                title: const Text('Call WINCO Support'),
                subtitle: const Text(AppConfig.supportPhone),
                onTap: () {
                  Navigator.pop(ctx);
                  UrlRouterService.openExternal(
                    Uri.parse('tel:+919886115993'),
                    context: context,
                  );
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.open_in_browser_rounded,
                  color: AppConfig.primaryBlue,
                ),
                title: const Text('Open in System Browser'),
                onTap: () {
                  Navigator.pop(ctx);
                  final uri =
                      Uri.tryParse(_currentUrl) ?? Uri.parse(AppConfig.homeUrl);
                  UrlRouterService.openExternal(uri, context: context);
                },
              ),
              if (_session.isLoggedIn)
                ListTile(
                  leading: const Icon(
                    Icons.logout_rounded,
                    color: AppConfig.accentCrimson,
                  ),
                  title: const Text(
                    'Log Out',
                    style: TextStyle(
                      color: AppConfig.accentCrimson,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await _handleExplicitLogout();
                    await _loadUrl(AppConfig.loginUrl);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _connectivitySub?.cancel();
    _progressNotifier.dispose();
    _canGoBackNotifier.dispose();
    _selectedTabNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop) {
          await _handleBackNavigation();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          elevation: 0,
          scrolledUnderElevation: 0,
          toolbarHeight: 50,
          leadingWidth: 44,
          leading: ValueListenableBuilder<bool>(
            valueListenable: _canGoBackNotifier,
            builder: (context, canGoBack, _) {
              if (!canGoBack) {
                return const SizedBox.shrink();
              }
              return IconButton(
                icon: const Icon(
                  Icons.arrow_back_ios_new_rounded,
                  size: 18,
                  color: AppConfig.secondarySlate,
                ),
                tooltip: 'Back',
                onPressed: () async {
                  if (await _webController.canGoBack()) {
                    await _webController.goBack();
                  }
                },
              );
            },
          ),
          titleSpacing: 0,
          title: GestureDetector(
            onTap: () => _onTabTapped(0),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    color: AppConfig.primaryBlue.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Image.asset(
                    'assets/images/favicon.png',
                    fit: BoxFit.contain,
                  ),
                ),
                const SizedBox(width: 9),
                const Text(
                  AppConfig.appName,
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: AppConfig.primaryBlue,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            IconButton(
              icon: const Icon(
                Icons.refresh_rounded,
                size: 21,
                color: AppConfig.secondarySlate,
              ),
              tooltip: 'Refresh',
              onPressed: () => _webController.reload(),
            ),
            IconButton(
              icon: const Icon(
                Icons.share_outlined,
                size: 20,
                color: AppConfig.secondarySlate,
              ),
              tooltip: 'Share',
              onPressed: _shareCurrentPage,
            ),
            IconButton(
              icon: const Icon(
                Icons.more_vert_rounded,
                size: 21,
                color: AppConfig.secondarySlate,
              ),
              tooltip: 'More Options',
              onPressed: _showQuickActionsMenu,
            ),
            const SizedBox(width: 4),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(2.5),
            child: ValueListenableBuilder<double>(
              valueListenable: _progressNotifier,
              builder: (context, progress, _) {
                if (progress > 0 && progress < 1.0) {
                  return LinearProgressIndicator(
                    value: progress,
                    minHeight: 2.5,
                    backgroundColor: const Color(0xFFE9EDF4),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      AppConfig.primaryBlue,
                    ),
                  );
                }
                return Container(
                  height: 1,
                  color: const Color(0xFFE9EDF4),
                );
              },
            ),
          ),
        ),
        body: Stack(
          children: [
            WebViewWidget(controller: _webController),
            if (_isOffline || _hasError)
              OfflineView(
                onRetry: _retryLoad,
                errorMessage: _isOffline
                    ? 'You are currently offline. Please turn on Wi-Fi or mobile data to sync with WINCO Connect.'
                    : null,
              ),
            SplashOverlay(
              visible: _showSplash,
              statusText: _splashStatus,
            ),
          ],
        ),
        bottomNavigationBar: ValueListenableBuilder<int>(
          valueListenable: _selectedTabNotifier,
          builder: (context, selectedTab, _) {
            return Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(
                  top: BorderSide(color: Color(0xFFE6ECF5), width: 1),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Color(0x141A4D8D),
                    blurRadius: 16,
                    offset: Offset(0, -4),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: MediaQuery(
                  // Lock text scaling inside the 5-tab bar so all 5 labels maintain
                  // an identical font size without clipping across device font sizes.
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.noScaling,
                  ),
                  child: SizedBox(
                    height: 66,
                    child: Row(
                      children: [
                        _buildNavTab(
                          index: 0,
                          selectedTab: selectedTab,
                          label: 'Dashboard',
                          icon: Icons.speed_outlined,
                          activeIcon: Icons.speed_rounded,
                        ),
                        _buildNavTab(
                          index: 1,
                          selectedTab: selectedTab,
                          label: 'My Chapter',
                          icon: Icons.account_balance_outlined,
                          activeIcon: Icons.account_balance_rounded,
                        ),
                        _buildNavTab(
                          index: 2,
                          selectedTab: selectedTab,
                          label: 'Chapters',
                          icon: Icons.account_tree_outlined,
                          activeIcon: Icons.account_tree_rounded,
                        ),
                        _buildNavTab(
                          index: 3,
                          selectedTab: selectedTab,
                          label: 'Referral',
                          icon: Icons.handshake_outlined,
                          activeIcon: Icons.handshake_rounded,
                        ),
                        _buildNavTab(
                          index: 4,
                          selectedTab: selectedTab,
                          label: 'Performers',
                          icon: Icons.emoji_events_outlined,
                          activeIcon: Icons.emoji_events_rounded,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildNavTab({
    required int index,
    required int selectedTab,
    required String label,
    required IconData icon,
    required IconData activeIcon,
  }) {
    final isSelected = selectedTab == index;
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _onTabTapped(index),
          borderRadius: BorderRadius.circular(14),
          splashColor: AppConfig.primaryBlue.withValues(alpha: 0.08),
          highlightColor: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    gradient: isSelected
                        ? const LinearGradient(
                            colors: [
                              AppConfig.primaryBlue,
                              Color(0xFF2B67B2),
                            ],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          )
                        : null,
                    color: isSelected ? null : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: isSelected
                        ? [
                            BoxShadow(
                              color: AppConfig.primaryBlue.withValues(
                                alpha: 0.28,
                              ),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ]
                        : null,
                  ),
                  child: Icon(
                    isSelected ? activeIcon : icon,
                    size: 19,
                    color: isSelected
                        ? Colors.white
                        : const Color(0xFF64748B),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 10.5,
                    letterSpacing: -0.2,
                    height: 1.1,
                    fontWeight:
                        isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected
                        ? AppConfig.primaryBlue
                        : const Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
