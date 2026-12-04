import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Handles launching native device schemes (`tel:`, `mailto:`, WhatsApp, social links).
class UrlRouterService {
  UrlRouterService._();

  static Future<bool> openExternal(Uri uri, {BuildContext? context}) async {
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && context != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not open ${uri.toString()}'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return launched;
    } catch (_) {
      if (context != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No compatible app found on this device.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return false;
    }
  }
}

