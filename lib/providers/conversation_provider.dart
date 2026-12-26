import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:ai_assistant/models/conversation.dart';
import 'package:ai_assistant/models/message.dart';
import 'package:ai_assistant/models/xiaozhi_config.dart';
import 'package:path_provider/path_provider.dart';

enum _ArchiveResult { sent, retry, drop }

class ConversationProvider extends ChangeNotifier {
  static const String _pendingArchivesKey = 'pending_conversation_archives';

  List<Conversation> _conversations = [];
  Map<String, List<Message>> _messages = {};
  late final Future<void> _ready;
  List<Map<String, dynamic>> _pendingArchives = [];
  bool _flushingArchives = false;
  bool _flushRequested = false;
  Future<void> _dailyQueue = Future<void>.value();

  // 保存最后删除的会话及其消息，用于撤销删除
  Conversation? _lastDeletedConversation;
  List<Message>? _lastDeletedMessages;

  List<Conversation> get conversations => _conversations;
  List<Conversation> get pinnedConversations =>
      _conversations.where((conv) => conv.isPinned).toList();
  List<Conversation> get unpinnedConversations =>
      _conversations.where((conv) => !conv.isPinned).toList();

  ConversationProvider() {
    _ready = _loadConversations();
    _ready.then((_) => flushPendingArchives());
  }

  Future<void> _loadConversations() async {
    final prefs = await SharedPreferences.getInstance();

    // Load conversations
    final conversationsJson = prefs.getStringList('conversations') ?? [];
    _conversations =
        conversationsJson
            .map((json) => Conversation.fromJson(jsonDecode(json)))
            .toList();

    // Load messages for each conversation
    for (final conversation in _conversations) {
      final messagesJson =
          prefs.getStringList('messages_${conversation.id}') ?? [];

      try {
        _messages[conversation.id] =
            messagesJson.map((json) {
              final decoded = jsonDecode(json);
              return Message.fromJson(decoded);
            }).toList();

        // 打印图片消息的信息
        for (final message in _messages[conversation.id] ?? []) {
          if (message.isImage) {
            // 检查图片文件是否存在
            if (message.imageLocalPath != null) {
              final imageFile = File(message.imageLocalPath!);
              final exists = await imageFile.exists();
            }
          }
        }

        // 确保每个会话的图片目录存在
        final appDir = await getApplicationDocumentsDirectory();
        final conversationDir = Directory(
          '${appDir.path}/conversations/${conversation.id}/images',
        );
        if (!await conversationDir.exists()) {
          await conversationDir.create(recursive: true);
        }
      } catch (e, stackTrace) {
        print('加载会话 ${conversation.id} 的消息时出错: $e');
        print('堆栈跟踪: $stackTrace');
        // 如果某个会话的消息加载失败，继续加载其他会话
        _messages[conversation.id] = [];
      }
    }

    final pendingJson = prefs.getStringList(_pendingArchivesKey) ?? [];
    _pendingArchives =
        pendingJson
            .map((json) {
              try {
                final decoded = jsonDecode(json);
                if (decoded is Map<String, dynamic>) return decoded;
              } catch (_) {}
              return null;
            })
            .whereType<Map<String, dynamic>>()
            .toList();

    notifyListeners();
  }

  Future<void> _saveConversations() async {
    final prefs = await SharedPreferences.getInstance();

    // Save conversations
    final conversationsJson =
        _conversations
            .map((conversation) => jsonEncode(conversation.toJson()))
            .toList();
    await prefs.setStringList('conversations', conversationsJson);

    // Save messages for each conversation
    for (final entry in _messages.entries) {
      final messagesJson =
          entry.value.map((message) => jsonEncode(message.toJson())).toList();
      await prefs.setStringList('messages_${entry.key}', messagesJson);

      // 打印图片消息的信息
      for (final message in entry.value) {
        if (message.isImage) {}
      }
    }
  }

  String? _archiveUrlFromWebsocket(String websocketUrl) {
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

  String _archiveItemKey(Map<String, dynamic> item) {
    final payload = item['payload'];
    if (payload is! Map) return '${item['url']}';
    return '${item['url']}|${payload['device_id']}|${payload['day']}|${payload['conversation_id']}';
  }

  Future<void> _savePendingArchives() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _pendingArchivesKey,
      _pendingArchives.map((item) => jsonEncode(item)).toList(),
    );
  }

  bool _enqueueArchive({
    required Conversation conversation,
    required XiaozhiConfig config,
    required String day,
    required List<Message> messages,
  }) {
    final clean =
        messages.where((message) {
          final content = message.content.trim();
          if (content.isEmpty) return false;
          if (message.role == MessageRole.assistant &&
              content == 'Conversa iniciada') {
            return false;
          }
          return message.role == MessageRole.user ||
              message.role == MessageRole.assistant;
        }).toList();
    if (clean.isEmpty) return false;

    final archiveUrl = _archiveUrlFromWebsocket(config.websocketUrl);
    if (archiveUrl == null) return false;

    final payload = {
      'device_id': config.macAddress,
      'profile_name': config.name,
      'conversation_id': conversation.id,
      'day': day,
      'messages': [
        for (final message in clean)
          {
            'role': message.role == MessageRole.user ? 'user' : 'assistant',
            'content': message.content.trim(),
            'timestamp': message.timestamp.toIso8601String(),
          },
      ],
    };
    final item = {'url': archiveUrl, 'token': config.token, 'payload': payload};
    final key = _archiveItemKey(item);
    _pendingArchives.removeWhere((existing) => _archiveItemKey(existing) == key);
    _pendingArchives.add(item);
    return true;
  }

  Future<_ArchiveResult> _postArchive(Map<String, dynamic> item) async {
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
          .timeout(const Duration(seconds: 20));
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return _ArchiveResult.sent;
      }
      debugPrint(
        'ConversationProvider: arquivo rejeitado (${response.statusCode}): ${response.body}',
      );
      if (response.statusCode == 408 ||
          response.statusCode == 429 ||
          response.statusCode >= 500) {
        return _ArchiveResult.retry;
      }
      return _ArchiveResult.drop;
    } catch (error) {
      debugPrint('ConversationProvider: falha ao arquivar conversa: $error');
      return _ArchiveResult.retry;
    }
  }

  /// Envia ao servidor as conversas antigas que ficaram na fila local.
  Future<void> flushPendingArchives() async {
    await _ready;
    if (_flushingArchives) {
      _flushRequested = true;
      return;
    }
    if (_pendingArchives.isEmpty) return;
    _flushingArchives = true;
    try {
      final snapshot = List<Map<String, dynamic>>.from(_pendingArchives);
      final handledKeys = snapshot.map(_archiveItemKey).toSet();
      final remaining = <Map<String, dynamic>>[];
      var stop = false;
      for (final item in snapshot) {
        if (stop) {
          remaining.add(item);
          continue;
        }
        final result = await _postArchive(item);
        if (result == _ArchiveResult.retry) {
          remaining.add(item);
          stop = true;
        } else if (result == _ArchiveResult.drop) {
          debugPrint(
            'ConversationProvider: arquivo descartado pelo servidor: ${_archiveItemKey(item)}',
          );
        }
      }
      // Preserva itens que tenham sido enfileirados durante o envio.
      final newItems = _pendingArchives.where(
        (item) => !handledKeys.contains(_archiveItemKey(item)),
      );
      _pendingArchives = [...remaining, ...newItems];
      await _savePendingArchives();
    } finally {
      _flushingArchives = false;
    }
    if (_flushRequested) {
      _flushRequested = false;
      unawaited(flushPendingArchives());
    }
  }

  Conversation _createDailyXiaozhiConversationInMemory(
    XiaozhiConfig config,
    String dayKey,
  ) {
    final conversationId = const Uuid().v4();
    final conversation = Conversation(
      id: conversationId,
      title: 'Conversa com ${config.name}',
      type: ConversationType.xiaozhi,
      configId: config.id,
      lastMessageTime: DateTime.now(),
      lastMessage: '',
      unreadCount: 0,
      isPinned: false,
      dayKey: dayKey,
    );
    _conversations.add(conversation);
    _messages[conversationId] = [];
    return conversation;
  }

  /// Mantém uma única conversa xiaozhi por perfil e por dia.
  ///
  /// Conversas de dias anteriores são enfileiradas para o servidor (que as
  /// guarda e usa na memória) e removidas do app. Mensagens antigas que ainda
  /// estejam dentro da conversa de hoje também são separadas por dia.
  Future<void> ensureDailyXiaozhiConversations(
    List<XiaozhiConfig> configs,
  ) {
    final snapshot = List<XiaozhiConfig>.from(configs);
    final result = _dailyQueue.then(
      (_) => _ensureDailyXiaozhiConversations(snapshot),
    );
    _dailyQueue = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<void> _ensureDailyXiaozhiConversations(
    List<XiaozhiConfig> configs,
  ) async {
    await _ready;
    if (configs.isEmpty) {
      await flushPendingArchives();
      return;
    }

    final today = todayDayKey();
    final configById = {for (final config in configs) config.id: config};
    var changed = false;
    var archived = false;

    // 1) Separa o que é de dias anteriores em cada conversa xiaozhi gerida.
    final toRemoveIds = <String>{};
    for (final conversation in List<Conversation>.from(_conversations)) {
      if (conversation.type != ConversationType.xiaozhi) continue;
      final config = configById[conversation.configId];
      if (config == null) continue;

      final messages = List<Message>.from(
        _messages[conversation.id] ?? const <Message>[],
      );

      if (conversation.dayKey != today) {
        final byDay = <String, List<Message>>{};
        for (final message in messages) {
          byDay
              .putIfAbsent(calendarDayKey(message.timestamp), () => [])
              .add(message);
        }
        for (final day in (byDay.keys.toList()..sort())) {
          if (_enqueueArchive(
            conversation: conversation,
            config: config,
            day: day,
            messages: byDay[day]!,
          )) {
            archived = true;
          }
        }
        toRemoveIds.add(conversation.id);
        changed = true;
        continue;
      }

      final oldByDay = <String, List<Message>>{};
      final todays = <Message>[];
      for (final message in messages) {
        final day = calendarDayKey(message.timestamp);
        if (day == today) {
          todays.add(message);
        } else {
          oldByDay.putIfAbsent(day, () => []).add(message);
        }
      }
      if (oldByDay.isNotEmpty) {
        for (final day in (oldByDay.keys.toList()..sort())) {
          if (_enqueueArchive(
            conversation: conversation,
            config: config,
            day: day,
            messages: oldByDay[day]!,
          )) {
            archived = true;
          }
        }
        _messages[conversation.id] = todays;
        final index = _conversations.indexWhere(
          (item) => item.id == conversation.id,
        );
        if (index != -1) {
          if (todays.isNotEmpty) {
            final last = todays.last;
            _conversations[index] = _conversations[index].copyWith(
              lastMessage: last.content,
              lastMessageTime: last.timestamp,
            );
          } else {
            _conversations[index] = _conversations[index].copyWith(
              lastMessage: '',
            );
          }
        }
        changed = true;
      }
    }

    if (toRemoveIds.isNotEmpty) {
      _conversations.removeWhere((item) => toRemoveIds.contains(item.id));
      for (final id in toRemoveIds) {
        _messages.remove(id);
        await _removeSavedMessages(id);
      }
    }

    // 2) Se houver mais de uma conversa de hoje para o mesmo perfil, mantém a
    // mais recente e arquiva/remove as duplicadas.
    final byConfigToday = <String, List<Conversation>>{};
    for (final conversation in _conversations) {
      if (conversation.type != ConversationType.xiaozhi) continue;
      if (conversation.dayKey != today) continue;
      if (!configById.containsKey(conversation.configId)) continue;
      byConfigToday
          .putIfAbsent(conversation.configId, () => [])
          .add(conversation);
    }
    for (final entry in byConfigToday.entries) {
      if (entry.value.length <= 1) continue;
      final config = configById[entry.key]!;
      entry.value.sort(
        (a, b) => b.lastMessageTime.compareTo(a.lastMessageTime),
      );
      final duplicateIds = <String>{};
      for (final duplicate in entry.value.skip(1)) {
        final byDay = <String, List<Message>>{};
        for (final message in _messages[duplicate.id] ?? const <Message>[]) {
          byDay
              .putIfAbsent(calendarDayKey(message.timestamp), () => [])
              .add(message);
        }
        for (final day in (byDay.keys.toList()..sort())) {
          if (_enqueueArchive(
            conversation: duplicate,
            config: config,
            day: day,
            messages: byDay[day]!,
          )) {
            archived = true;
          }
        }
        duplicateIds.add(duplicate.id);
      }
      if (duplicateIds.isNotEmpty) {
        _conversations.removeWhere((item) => duplicateIds.contains(item.id));
        for (final id in duplicateIds) {
          _messages.remove(id);
          await _removeSavedMessages(id);
        }
        changed = true;
      }
    }

    // 3) Garante que cada perfil tenha a conversa de hoje.
    final todayConfigIds = _conversations
        .where(
          (item) =>
              item.type == ConversationType.xiaozhi && item.dayKey == today,
        )
        .map((item) => item.configId)
        .toSet();
    for (final config in configs) {
      if (todayConfigIds.contains(config.id)) continue;
      _createDailyXiaozhiConversationInMemory(config, today);
      changed = true;
    }

    if (changed) {
      await _saveConversations();
    }
    if (archived) {
      await _savePendingArchives();
    }
    if (changed) notifyListeners();
    if (archived) unawaited(flushPendingArchives());
  }

  /// Retorna a conversa de hoje do perfil, criando-a se ainda não existir.
  Future<Conversation> getOrCreateDailyXiaozhiConversation(
    XiaozhiConfig config,
  ) async {
    await ensureDailyXiaozhiConversations([config]);
    await _ready;
    final today = todayDayKey();
    final index = _conversations.indexWhere(
      (item) =>
          item.type == ConversationType.xiaozhi &&
          item.configId == config.id &&
          item.dayKey == today,
    );
    if (index != -1) return _conversations[index];
    final conversation = _createDailyXiaozhiConversationInMemory(config, today);
    await _saveConversations();
    notifyListeners();
    return conversation;
  }

  Future<void> _removeSavedMessages(String conversationId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('messages_$conversationId');
    } catch (_) {}
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final conversationDir = Directory(
        '${appDir.path}/conversations/$conversationId',
      );
      if (await conversationDir.exists()) {
        await conversationDir.delete(recursive: true);
      }
    } catch (_) {}
  }

  Future<Conversation> createConversation({
    required String title,
    required ConversationType type,
    String configId = '',
  }) async {
    await _ready;
    final uuid = const Uuid();
    final conversationId = uuid.v4();

    final newConversation = Conversation(
      id: conversationId,
      title: title,
      type: type,
      configId: configId,
      lastMessageTime: DateTime.now(),
      lastMessage: '',
      unreadCount: 0,
      isPinned: false,
    );

    _conversations.add(newConversation);
    _messages[newConversation.id] = [];

    await _saveConversations();
    notifyListeners();

    print('ConversationProvider: 创建新会话，ID = $conversationId');
    return newConversation;
  }

  Future<void> deleteConversation(String id) async {
    await _ready;
    // 寻找要删除的会话
    final conversationIndex = _conversations.indexWhere(
      (conversation) => conversation.id == id,
    );

    if (conversationIndex != -1) {
      // 保存最后删除的会话和消息用于恢复
      _lastDeletedConversation = _conversations[conversationIndex];
      _lastDeletedMessages = _messages[id]?.toList();

      // 清理图片文件
      try {
        final appDir = await getApplicationDocumentsDirectory();
        final conversationDir = Directory('${appDir.path}/conversations/$id');
        if (await conversationDir.exists()) {
          await conversationDir.delete(recursive: true);
          print('已清理会话相关的图片文件: ${conversationDir.path}');
        }
      } catch (e) {
        print('清理图片文件失败: $e');
      }

      // 从列表中移除
      _conversations.removeAt(conversationIndex);
      _messages.remove(id);
      await _removeSavedMessages(id);

      await _saveConversations();
      notifyListeners();
    }
  }

  // 恢复最后删除的会话
  Future<void> restoreLastDeletedConversation() async {
    if (_lastDeletedConversation != null) {
      // 恢复图片文件
      if (_lastDeletedMessages != null) {
        for (final message in _lastDeletedMessages!) {
          if (message.isImage && message.imageLocalPath != null) {
            try {
              final imageFile = File(message.imageLocalPath!);
              if (!await imageFile.parent.exists()) {
                await imageFile.parent.create(recursive: true);
              }
              // 如果文件不存在，说明已被删除，无法恢复
              print('注意：图片文件 ${message.imageLocalPath} 已被删除，无法恢复');
            } catch (e) {
              print('恢复图片文件失败: $e');
            }
          }
        }
      }

      _conversations.add(_lastDeletedConversation!);
      if (_lastDeletedMessages != null) {
        _messages[_lastDeletedConversation!.id] = _lastDeletedMessages!;
      } else {
        _messages[_lastDeletedConversation!.id] = [];
      }

      // 重置删除记录
      _lastDeletedConversation = null;
      _lastDeletedMessages = null;

      await _saveConversations();
      notifyListeners();
    }
  }

  Future<void> togglePinConversation(String id) async {
    final index = _conversations.indexWhere(
      (conversation) => conversation.id == id,
    );
    if (index != -1) {
      final updatedConversation = _conversations[index].copyWith(
        isPinned: !_conversations[index].isPinned,
      );
      _conversations[index] = updatedConversation;

      await _saveConversations();
      notifyListeners();
    }
  }

  List<Message> getMessages(String conversationId) {
    return _messages[conversationId] ?? [];
  }

  Future<void> addMessage({
    required String conversationId,
    required MessageRole role,
    required String content,
    String? id,
    bool isImage = false,
    String? imageLocalPath,
    String? fileId,
  }) async {
    final messageId = id ?? const Uuid().v4();

    // 如果是图片消息，确保目录存在
    if (isImage && imageLocalPath != null) {
      try {
        final appDir = await getApplicationDocumentsDirectory();
        final conversationDir = Directory(
          '${appDir.path}/conversations/$conversationId/images',
        );
        if (!await conversationDir.exists()) {
          await conversationDir.create(recursive: true);
        }

        // 检查图片文件是否存在
        final imageFile = File(imageLocalPath);
        if (!await imageFile.exists()) {
          print('警告：添加图片消息时文件不存在: $imageLocalPath');
        }
      } catch (e) {
        print('创建图片目录失败: $e');
      }
    }

    final newMessage = Message(
      id: messageId,
      conversationId: conversationId,
      role: role,
      content: content,
      timestamp: DateTime.now(),
      isRead: role == MessageRole.user,
      isImage: isImage,
      imageLocalPath: imageLocalPath,
      fileId: fileId,
    );

    _messages[conversationId] = [
      ...(_messages[conversationId] ?? []),
      newMessage,
    ];

    // Update conversation last message
    final index = _conversations.indexWhere(
      (conversation) => conversation.id == conversationId,
    );
    if (index != -1) {
      final updatedConversation = _conversations[index].copyWith(
        lastMessage: content,
        lastMessageTime: DateTime.now(),
        unreadCount:
            role == MessageRole.assistant
                ? _conversations[index].unreadCount + 1
                : _conversations[index].unreadCount,
      );
      _conversations[index] = updatedConversation;
    }

    await _saveConversations();
    notifyListeners();
  }

  // 更新最后一条用户消息，用于图片上传后更新fileId等信息
  Future<void> updateLastUserMessage({
    required String conversationId,
    required String content,
    bool isImage = false,
    String? imageLocalPath,
    String? fileId,
  }) async {
    if (!_messages.containsKey(conversationId) ||
        _messages[conversationId]!.isEmpty) {
      print('警告：找不到会话 $conversationId 或会话为空');
      return;
    }

    // 找到最后一条用户消息
    final messages = _messages[conversationId]!;
    int lastUserMessageIndex = -1;

    // 从后向前找最后一条用户消息
    for (int i = messages.length - 1; i >= 0; i--) {
      if (messages[i].role == MessageRole.user) {
        lastUserMessageIndex = i;
        break;
      }
    }

    // 如果找到了用户消息，则更新它
    if (lastUserMessageIndex != -1) {
      final oldMessage = messages[lastUserMessageIndex];

      // 如果是图片消息，保留原有的图片相关字段
      final updatedMessage = Message(
        id: oldMessage.id,
        conversationId: oldMessage.conversationId,
        role: oldMessage.role,
        content: content,
        timestamp: oldMessage.timestamp,
        isRead: oldMessage.isRead,
        isImage: isImage || oldMessage.isImage,
        imageLocalPath: imageLocalPath ?? oldMessage.imageLocalPath,
        fileId: fileId ?? oldMessage.fileId,
      );

      // 替换消息
      _messages[conversationId]![lastUserMessageIndex] = updatedMessage;

      // 如果这是最后一条消息，也更新会话的lastMessage
      if (lastUserMessageIndex == messages.length - 1) {
        final conversationIndex = _conversations.indexWhere(
          (conversation) => conversation.id == conversationId,
        );

        if (conversationIndex != -1) {
          final updatedConversation = _conversations[conversationIndex]
              .copyWith(lastMessage: content);
          _conversations[conversationIndex] = updatedConversation;
        }
      }

      await _saveConversations();
      notifyListeners();
    } else {
      print('警告：在会话 $conversationId 中找不到用户消息');
    }
  }

  Future<void> updateMessage({
    required String messageId,
    required String content,
  }) async {
    // 查找包含该消息的会话
    String? targetConversationId;
    int messageIndex = -1;

    for (final entry in _messages.entries) {
      final index = entry.value.indexWhere(
        (message) => message.id == messageId,
      );
      if (index != -1) {
        targetConversationId = entry.key;
        messageIndex = index;
        break;
      }
    }

    if (targetConversationId != null && messageIndex != -1) {
      // 更新消息内容
      final oldMessage = _messages[targetConversationId]![messageIndex];
      final updatedMessage = Message(
        id: oldMessage.id,
        conversationId: oldMessage.conversationId,
        role: oldMessage.role,
        content: content,
        timestamp: oldMessage.timestamp,
        isRead: oldMessage.isRead,
        isImage: oldMessage.isImage,
        imageLocalPath: oldMessage.imageLocalPath,
        fileId: oldMessage.fileId,
      );

      _messages[targetConversationId]![messageIndex] = updatedMessage;

      // 更新会话的最后一条消息
      final conversationIndex = _conversations.indexWhere(
        (conversation) => conversation.id == targetConversationId,
      );

      if (conversationIndex != -1) {
        final updatedConversation = _conversations[conversationIndex].copyWith(
          lastMessage: content,
        );
        _conversations[conversationIndex] = updatedConversation;
      }

      await _saveConversations();
      notifyListeners();
    } else {
      print('警告：找不到消息 $messageId');
    }
  }

  Future<void> markConversationAsRead(String conversationId) async {
    final index = _conversations.indexWhere(
      (conversation) => conversation.id == conversationId,
    );
    if (index != -1) {
      final updatedConversation = _conversations[index].copyWith(
        unreadCount: 0,
      );
      _conversations[index] = updatedConversation;

      // Mark all messages as read
      if (_messages.containsKey(conversationId)) {
        _messages[conversationId] =
            _messages[conversationId]!.map((message) {
              return Message(
                id: message.id,
                conversationId: message.conversationId,
                role: message.role,
                content: message.content,
                timestamp: message.timestamp,
                isRead: true,
                isImage: message.isImage,
                imageLocalPath: message.imageLocalPath,
                fileId: message.fileId,
              );
            }).toList();
      }

      await _saveConversations();
      notifyListeners();
    }
  }
}
