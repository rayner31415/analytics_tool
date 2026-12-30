import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

enum AppMessageSeverity { info, success, warning, error }

/// Modular frontend messaging helper that turns raw backend/Dio exceptions
/// into clear, safe, user-friendly notifications without exposing server paths.
class AppMessaging {
  AppMessaging._();

  static final RegExp _serverPathRe = RegExp(
    r'(?:/var/home/|/home/|/root/|/app/|/usr/(?:local/)?lib(?:64)?/|/tmp/|[A-Za-z]:[\\/])\S+',
  );

  /// Redacts any leftover server/local filesystem paths from a message string.
  static String sanitize(String raw) {
    return raw.replaceAll(_serverPathRe, '<server>').trim();
  }

  /// Extracts a clean, user-friendly message from any thrown error object.
  static String extractMessage(
    Object error, {
    String fallback = 'Não foi possível concluir a operação. Tente novamente.',
  }) {
    if (error is DioException) {
      final data = error.response?.data;
      final statusCode = error.response?.statusCode;

      if (data is Map) {
        final msg = (data['message'] ?? data['detail'])?.toString().trim();
        if (msg != null && msg.isNotEmpty) {
          return sanitize(msg);
        }
        final parts = <String>[];
        data.forEach((key, val) {
          final text = val is List
              ? val.map((e) => e.toString()).join('; ')
              : val.toString();
          if (text.trim().isNotEmpty) {
            parts.add('$key: ${sanitize(text)}');
          }
        });
        if (parts.isNotEmpty) {
          return parts.join(' | ');
        }
      } else if (data is String &&
          data.trim().isNotEmpty &&
          !data.trimLeft().startsWith('<')) {
        return sanitize(data);
      }

      switch (statusCode) {
        case 400:
          return 'Verifique os dados informados e tente novamente.';
        case 401:
          return 'Sessão expirada ou credenciais inválidas. Faça login novamente.';
        case 403:
          return 'Você não tem permissão para realizar esta ação.';
        case 404:
          return 'O recurso solicitado não foi encontrado.';
        case 409:
          return 'Registro duplicado ou conflito de dados.';
        case 429:
          return 'Muitas requisições em sequência. Aguarde um instante.';
        case 500:
        case 502:
        case 503:
          return 'Serviço temporariamente indisponível. Tente novamente em instantes.';
      }

      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout) {
        return 'A conexão demorou mais que o esperado. Tente novamente.';
      }
      if (error.type == DioExceptionType.connectionError) {
        return 'Sem conexão com o servidor. Verifique sua rede e tente novamente.';
      }
      return fallback;
    }

    // Also unwrap JSON error envelopes embedded inside `Exception: HTTP 400: {...}`
    final rawText = error.toString();
    final jsonStart = rawText.indexOf('{');
    final jsonEnd = rawText.lastIndexOf('}');
    if (jsonStart >= 0 && jsonEnd > jsonStart) {
      try {
        final decoded = jsonDecode(rawText.substring(jsonStart, jsonEnd + 1));
        if (decoded is Map) {
          final msg = (decoded['message'] ?? decoded['detail'])
              ?.toString()
              .trim();
          if (msg != null && msg.isNotEmpty) {
            return sanitize(msg);
          }
        }
      } catch (_) {}
    }

    final text = sanitize(rawText);
    return text.isNotEmpty ? text : fallback;
  }

  /// Displays a themed [SnackBar] according to [severity].
  static void show(
    BuildContext context,
    String message, {
    AppMessageSeverity severity = AppMessageSeverity.info,
    Duration duration = const Duration(seconds: 4),
  }) {
    if (!context.mounted) return;
    final cs = Theme.of(context).colorScheme;
    final (IconData icon, Color bg, Color fg) = switch (severity) {
      AppMessageSeverity.success => (
          Icons.check_circle_outline_rounded,
          const Color(0xFF15803D),
          Colors.white,
        ),
      AppMessageSeverity.warning => (
          Icons.warning_amber_rounded,
          const Color(0xFFB45309),
          Colors.white,
        ),
      AppMessageSeverity.error => (
          Icons.error_outline_rounded,
          cs.error,
          cs.onError,
        ),
      AppMessageSeverity.info => (
          Icons.info_outline_rounded,
          cs.inverseSurface,
          cs.onInverseSurface,
        ),
    };

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: duration,
          backgroundColor: bg,
          behavior: SnackBarBehavior.floating,
          content: Row(
            children: [
              Icon(icon, color: fg, size: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  sanitize(message),
                  style: TextStyle(color: fg),
                ),
              ),
            ],
          ),
        ),
      );
  }

  /// Convenience wrapper that formats and shows an error notification.
  static void showError(
    BuildContext context,
    Object error, {
    String fallback = 'Não foi possível concluir a operação. Tente novamente.',
  }) {
    show(
      context,
      extractMessage(error, fallback: fallback),
      severity: AppMessageSeverity.error,
    );
  }
}

