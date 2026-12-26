import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

enum _ArchiveResult { sent, retry, drop }

/// Fila persistente das conversas antigas que precisam ser enviadas ao servidor.
///
/// O envio é idempotente do lado do servidor: o mesmo `(device, dia, conversa)`
/// apenas reescreve o arquivo e não gera nova ingestão de memória.
class ConversationArchiveOutbox {
  static const String _pendingKey = 'pending_conversation_archives';
  static const Duration _requestTimeout = Duration(seconds: 20);

  final List<Map<String, dynamic>> _pending = [];
  bool _flushing = false;
  bool _flushRequested = false;

  /// Converte a URL do WebSocket do perfil na URL do endpoint de arquivamento.
  static String? archiveUrlForWebsocket(String websocketUrl) {
    final uri = Uri.tryParse(websocketUrl);
    if (uri == null || uri.host.isEmpty) return null;
    final scheme = uri.scheme == 'wss' ? 'https' : 'http';
    // O servidor xiaozhi expõe o WebSocket em :8000 e o HTTP em :8010.
    final port = uri.hasPort ? (uri.port == 8000 ? 8010 : uri.port) : 8010;
    return Uri(
      scheme: scheme,
      host: uri.host,
      port: port,
      path: '/jose/conversations/archive',
    ).toString();
  }

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final pendingJson = prefs.getStringList(_pendingKey) ?? const [];
    _pending
      ..clear()
      ..addAll(
        pendingJson.map(_decodeItem).whereType<Map<String, dynamic>>(),
      );
  }

  static Map<String, dynamic>? _decodeItem(String json) {
    try {
      final decoded = jsonDecode(json);
      if (decoded is Map<String, dynamic>) return decoded;
    } catch (_) {}
    return null;
  }

  static String _itemKey(Map<String, dynamic> item) {
    final payload = item['payload'];
    if (payload is! Map) return '${item['url']}';
    return '${item['url']}|${payload['device_id']}|${payload['day']}|${payload['conversation_id']}';
  }

  void enqueue(Map<String, dynamic> item) {
    final key = _itemKey(item);
    _pending.removeWhere((existing) => _itemKey(existing) == key);
    _pending.add(item);
  }

  Future<void> save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _pendingKey,
      _pending.map(jsonEncode).toList(),
    );
  }

  /// Envia os itens pendentes em ordem; para no primeiro erro transitório.
  Future<void> flush() async {
    if (_flushing) {
      _flushRequested = true;
      return;
    }
    if (_pending.isEmpty) return;
    _flushing = true;
    try {
      final snapshot = List<Map<String, dynamic>>.from(_pending);
      final handledKeys = snapshot.map(_itemKey).toSet();
      final remaining = <Map<String, dynamic>>[];
      var stop = false;
      for (final item in snapshot) {
        if (stop) {
          remaining.add(item);
          continue;
        }
        final result = await _post(item);
        if (result == _ArchiveResult.retry) {
          remaining.add(item);
          stop = true;
        } else if (result == _ArchiveResult.drop) {
          debugPrint(
            'ConversationArchiveOutbox: arquivo descartado: ${_itemKey(item)}',
          );
        }
      }
      // Preserva itens enfileirados enquanto o envio estava em andamento.
      final newItems = _pending.where(
        (item) => !handledKeys.contains(_itemKey(item)),
      );
      _pending
        ..clear()
        ..addAll([...remaining, ...newItems]);
      await save();
    } finally {
      _flushing = false;
    }
    if (_flushRequested) {
      _flushRequested = false;
      unawaited(flush());
    }
  }

  Future<_ArchiveResult> _post(Map<String, dynamic> item) async {
    final url = item['url']?.toString() ?? '';
    final token = item['token']?.toString() ?? '';
    final payload = item['payload'];
    if (url.isEmpty || payload is! Map) return _ArchiveResult.drop;
    try {
      final response = await http
          .post(
            Uri.parse(url),
            headers: {
              'Content-Type': 'application/json',
              if (token.isNotEmpty) 'Authorization': 'Bearer $token',
            },
            body: jsonEncode(payload),
          )
          .timeout(_requestTimeout);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return _ArchiveResult.sent;
      }
      debugPrint(
        'ConversationArchiveOutbox: servidor respondeu ${response.statusCode}: ${response.body}',
      );
      if (response.statusCode == 408 ||
          response.statusCode == 429 ||
          response.statusCode >= 500) {
        return _ArchiveResult.retry;
      }
      return _ArchiveResult.drop;
    } catch (error) {
      debugPrint('ConversationArchiveOutbox: falha de rede: $error');
      return _ArchiveResult.retry;
    }
  }
}
