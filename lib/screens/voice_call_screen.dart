import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:ai_assistant/models/conversation.dart';
import 'package:ai_assistant/models/message.dart';
import 'package:ai_assistant/models/xiaozhi_config.dart';
import 'package:ai_assistant/providers/conversation_provider.dart';
import 'package:ai_assistant/services/xiaozhi_service.dart';
import 'package:ai_assistant/utils/audio_util.dart';
import 'package:ai_assistant/widgets/pixel_avatar.dart';
import 'dart:async';
import 'dart:io';

class VoiceCallScreen extends StatefulWidget {
  final Conversation conversation;
  final XiaozhiConfig xiaozhiConfig;

  const VoiceCallScreen({
    super.key,
    required this.conversation,
    required this.xiaozhiConfig,
  });

  @override
  State<VoiceCallScreen> createState() => _VoiceCallScreenState();
}

class _VoiceCallScreenState extends State<VoiceCallScreen>
    with SingleTickerProviderStateMixin {
  XiaozhiService? _xiaozhiService;
  bool _isConnected = false;
  bool _isSpeaking = false;
  bool _isPlayingTts = false;
  String _statusText = 'Conectando...';
  Timer? _callTimer;
  Duration _callDuration = Duration.zero;
  bool _serverReady = false;
  JoseMood _mood = JoseMood.idle;
  String _avatarMessage = 'Conectando...';
  String _lastUserText = '';
  final StringBuffer _assistantBuffer = StringBuffer();

  late AnimationController _animationController;
  final List<double> _audioLevels = List.filled(30, 0.05);
  Timer? _audioVisualizerTimer;

  JoseMood get _joseMood {
    if (!_isConnected) return JoseMood.disconnected;
    return _mood;
  }

  void _setJoseState(JoseMood mood, String message) {
    if (!mounted) return;
    setState(() {
      _mood = mood;
      _avatarMessage = message;
    });
  }

  JoseMood _moodFromEmotion(String emotion) {
    switch (emotion) {
      case 'sad':
      case 'crying':
        return JoseMood.sad;
      case 'loving':
      case 'kissy':
        return JoseMood.love;
      case 'confused':
        return JoseMood.confused;
      case 'thinking':
        return JoseMood.thinking;
      case 'sleepy':
        return JoseMood.sleepy;
      case 'funny':
      case 'laughing':
      case 'happy':
        return JoseMood.happy;
      default:
        return JoseMood.listening;
    }
  }

  JoseMood _moodForSpokenText(String text) {
    final lowered = text.toLowerCase();
    if (lowered.contains('desculpe') ||
        lowered.contains('não sei') ||
        lowered.contains('nao sei') ||
        lowered.contains('não encontrei') ||
        lowered.contains('nao encontrei') ||
        lowered.contains('que pena')) {
      return JoseMood.sad;
    }
    if (lowered.contains('te amo') ||
        lowered.contains('amo você') ||
        lowered.contains('amo voce') ||
        lowered.contains('adoro')) {
      return JoseMood.love;
    }
    if (lowered.contains('não entendi') || lowered.contains('nao entendi')) {
      return JoseMood.confused;
    }
    if (lowered.contains('que legal') ||
        lowered.contains('parabéns') ||
        lowered.contains('parabens') ||
        lowered.contains('haha') ||
        lowered.contains('piada')) {
      return JoseMood.happy;
    }
    return JoseMood.speaking;
  }

  @override
  void initState() {
    super.initState();

    // 设置状态栏为透明并使图标为白色
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
        systemNavigationBarDividerColor: Colors.transparent,
      ),
    );

    // 在帧绘制后再次设置系统UI样式，避免被覆盖
    WidgetsBinding.instance.addPostFrameCallback((_) {
      SystemChrome.setSystemUIOverlayStyle(
        const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
          systemNavigationBarColor: Colors.transparent,
          systemNavigationBarIconBrightness: Brightness.light,
          systemNavigationBarDividerColor: Colors.transparent,
        ),
      );
    });

    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat(reverse: true);

    // A instância é criada em _connectToVoiceService com o perfil correto.
    _connectToVoiceService();
    _startAudioVisualizer();
  }

  void _handleServerMessage(dynamic message) {
    if (message is! Map<String, dynamic>) return;
    final type = message['type'];
    final state = message['state'];

    if (type == 'hello') {
      print('收到服务器hello消息: $message');
      if (mounted) setState(() => _serverReady = true);
      _setJoseState(JoseMood.listening, 'Ouvindo...');
      if (_isConnected && !_isSpeaking) {
        Future.delayed(const Duration(milliseconds: 700), () {
          if (mounted && _isConnected && !_isSpeaking) {
            print('准备开始录音...');
            _startSpeaking();
          }
        });
      }
      return;
    }

    if (type == 'stt') {
      final text = (message['text'] ?? '').toString().trim();
      if (text.isNotEmpty) {
        _lastUserText = text;
        _assistantBuffer.clear();
        _addConversationMessage(MessageRole.user, text);
        if (_mood != JoseMood.searching) {
          _setJoseState(JoseMood.thinking, 'Pensando...');
        }
      }
      return;
    }

    if (type == 'state') {
      final label = (message['text'] ?? '').toString();
      switch (state) {
        case 'thinking':
          _setJoseState(JoseMood.thinking, label.isEmpty ? 'Pensando...' : label);
          break;
        case 'searching':
          _setJoseState(JoseMood.searching, label.isEmpty ? 'Buscando...' : label);
          break;
        case 'speaking':
          _setJoseState(JoseMood.speaking, label.isEmpty ? 'Falando...' : label);
          break;
        case 'listening':
          _setJoseState(JoseMood.listening, label.isEmpty ? 'Ouvindo...' : label);
          break;
        case 'error':
          _setJoseState(JoseMood.error, label.isEmpty ? 'Ops!' : label);
          break;
      }
      return;
    }

    if (type == 'llm') {
      final emotion = (message['emotion'] ?? '').toString();
      if (emotion.isNotEmpty) {
        _setJoseState(_moodFromEmotion(emotion), 'Falando...');
      }
      return;
    }

    if (type == 'tts') {
      if (state == 'start' || state == 'sentence_start') {
        final text = (message['text'] ?? '').toString();
        if (text.isNotEmpty) {
          if (_assistantBuffer.isNotEmpty) _assistantBuffer.write(' ');
          _assistantBuffer.write(text);
        }
        final spokenMood = _moodForSpokenText(text);
        _setJoseState(
          spokenMood == JoseMood.speaking ? JoseMood.speaking : spokenMood,
          'Falando...',
        );
      } else if (state == 'stop') {
        final answer = _assistantBuffer.toString().trim();
        if (answer.isNotEmpty) {
          _addConversationMessage(MessageRole.assistant, answer);
        }
        _assistantBuffer.clear();
        _setJoseState(JoseMood.listening, 'Ouvindo...');
      }
      return;
    }

    if (type == 'error') {
      _setJoseState(JoseMood.error, 'Ops!');
    }
  }

  void _addConversationMessage(MessageRole role, String content) {
    if (!mounted || content.trim().isEmpty) return;
    unawaited(
      Provider.of<ConversationProvider>(
        context,
        listen: false,
      ).addMessage(
        conversationId: widget.conversation.id,
        role: role,
        content: content.trim(),
      ),
    );
  }

  @override
  void dispose() {
    _callTimer?.cancel();
    _audioVisualizerTimer?.cancel();
    _animationController.dispose();
    final service = _xiaozhiService;
    _xiaozhiService = null;
    if (service != null) {
      // Fecha o WebSocket da chamada e libera a instância global; antes ele
      // ficava aberto até a próxima tela chamar createFresh.
      unawaited(service.stopPlayback());
      unawaited(XiaozhiService.disposeIfCurrent(service));
    }
    super.dispose();
  }

  void _connectToVoiceService() async {
    setState(() {
      _statusText = 'Preparando...';
      _avatarMessage = 'Conectando...';
    });

    try {
      final service = await XiaozhiService.createFresh(
        websocketUrl: widget.xiaozhiConfig.websocketUrl,
        macAddress: widget.xiaozhiConfig.macAddress,
        token: widget.xiaozhiConfig.token,
        sessionId: widget.conversation.id,
      );
      _xiaozhiService = service;
      service.setMessageListener(_handleServerMessage);
      await service.connect();

      // 切换到语音通话模式
      await service.switchToVoiceCallMode();

      if (!mounted) return;
      setState(() {
        _statusText = 'Conectado';
        _isConnected = true;
      });
      _setJoseState(JoseMood.listening, 'Ouvindo...');

      _showCustomSnackbar(
        message: 'Modo de voz ativado',
        icon: Icons.check_circle,
        iconColor: Colors.greenAccent,
      );

      _startCallTimer();

      // 添加会话消息
      Provider.of<ConversationProvider>(context, listen: false).addMessage(
        conversationId: widget.conversation.id,
        role: MessageRole.assistant,
        content: 'Conversa iniciada',
      );

      // Se o hello chegou antes de _isConnected, começa agora.
      if (_serverReady && !_isSpeaking) {
        _startSpeaking();
      } else {
        Future.delayed(const Duration(seconds: 2), () {
          if (mounted && _isConnected && !_isSpeaking) {
            _startSpeaking();
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _statusText = 'Falha ao preparar';
          _isConnected = false;
        });
      }
      print('准备失败: $e');

      if (mounted) {
        _showCustomSnackbar(
          message: 'Falha ao ativar modo de voz: $e',
          icon: Icons.error_outline,
          iconColor: Colors.redAccent,
        );
      }
    }
  }

  void _startCallTimer() {
    _callTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() {
        _callDuration = Duration(seconds: timer.tick);
      });
    });
  }

  void _startAudioVisualizer() {
    _audioVisualizerTimer = Timer.periodic(const Duration(milliseconds: 100), (
      timer,
    ) {
      if (_isConnected) {
        setState(() {
          // Simulate audio levels
          for (int i = 0; i < _audioLevels.length - 1; i++) {
            _audioLevels[i] = _audioLevels[i + 1];
          }

          _isPlayingTts = AudioUtil.isPlaying;
          if (_isPlayingTts) {
            _audioLevels[_audioLevels.length - 1] =
                0.05 + (0.6 * (0.5 + 0.5 * _animationController.value));
          } else {
            _audioLevels[_audioLevels.length - 1] =
                0.05 + (0.1 * (0.5 + 0.5 * _animationController.value));
          }
        });
      }
    });
  }

  // 开始录音
  void _startSpeaking() {
    final service = _xiaozhiService;
    if (service == null || _isSpeaking) return;
    setState(() {
      _isSpeaking = true;
    });
    _setJoseState(JoseMood.listening, 'Ouvindo...');

    try {
      // 开始录音并订阅音频流
      service
          .startListeningCall()
          .then((_) {
            if (mounted) {
              _setJoseState(JoseMood.listening, 'Ouvindo...');
            }
          })
          .catchError((e) {
            print('开始录音失败: $e');
            // 如果失败，恢复状态
            if (mounted) {
              setState(() {
                _isSpeaking = false;
              });
              _setJoseState(JoseMood.error, 'Não consegui ouvir');
              _showCustomSnackbar(
                message: 'Falha ao ouvir: $e',
                icon: Icons.error,
                iconColor: Colors.redAccent,
              );
            }
          });
    } catch (e) {
      print('开始录音失败: $e');
      // 如果失败，恢复状态
      setState(() {
        _isSpeaking = false;
      });
      _setJoseState(JoseMood.error, 'Não consegui ouvir');

      if (mounted) {
        _showCustomSnackbar(
          message: 'Falha ao ouvir: $e',
          icon: Icons.error,
          iconColor: Colors.redAccent,
        );
      }
    }
  }

  // 发送打断消息
  void _sendAbortMessage() {
    // 发送打断消息
    _xiaozhiService?.sendAbortMessage();

    if (mounted) {
      _showCustomSnackbar(
        message: 'Interrupção enviada',
        icon: Icons.pan_tool,
        iconColor: Colors.orangeAccent,
      );
    }
  }

  String _formatDuration(Duration duration) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final minutes = twoDigits(duration.inMinutes.remainder(60));
    final seconds = twoDigits(duration.inSeconds.remainder(60));
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    // 确保状态栏设置正确
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
        systemNavigationBarDividerColor: Colors.transparent,
      ),
    );

    final screenWidth = MediaQuery.of(context).size.width;
    final avatarSize = (screenWidth * 0.72).clamp(250.0, 320.0).toDouble();

    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.primary,
      extendBody: true,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        systemOverlayStyle: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
        ),
        leading: Container(
          margin: const EdgeInsets.only(left: 8, top: 8),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.2),
            shape: BoxShape.circle,
          ),
          child: IconButton(
            icon: const Icon(Icons.arrow_back, color: Colors.white, size: 24),
            onPressed: () {
              // 返回前停止播放
              _xiaozhiService?.stopPlayback();
              Navigator.pop(context);
            },
          ),
        ),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 渐变背景
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Theme.of(context).colorScheme.primary,
                  Theme.of(context).colorScheme.primary.withOpacity(0.8),
                  Theme.of(context).colorScheme.primary.withOpacity(0.6),
                ],
              ),
            ),
          ),

          // 水波纹背景
          Positioned.fill(
            child: Opacity(
              opacity: 0.1,
              child: Image.asset(
                'assets/images/wave_pattern.png',
                fit: BoxFit.cover,
              ),
            ),
          ),

          // 主要内容
          Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Avatar pixel art do José, maior e com balão de estado.
                SizedBox(
                  width: avatarSize + 20,
                  height: avatarSize + 44,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.bottomCenter,
                    children: [
                      Positioned(
                        bottom: 0,
                        child: Hero(
                          tag: 'avatar_${widget.conversation.id}',
                          child: PixelAvatar(mood: _joseMood, size: avatarSize),
                        ),
                      ),
                      Positioned(
                        top: 0,
                        right: 0,
                        child: JoseStatusBubble(
                          text: _avatarMessage,
                          mood: _joseMood,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),

                // 名称显示
                Text(
                  widget.conversation.title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),

                // 状态显示 - 使用拟物化样式
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color:
                        _isConnected
                            ? Colors.green.withOpacity(0.2)
                            : Colors.red.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color:
                          _isConnected
                              ? Colors.green.withOpacity(0.6)
                              : Colors.red.withOpacity(0.6),
                      width: 1,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color:
                            _isConnected
                                ? Colors.green.withOpacity(0.2)
                                : Colors.red.withOpacity(0.2),
                        blurRadius: 8,
                        spreadRadius: 0,
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _isConnected ? Icons.check_circle : Icons.error_outline,
                        color: _isConnected ? Colors.green : Colors.red,
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _isConnected ? _avatarMessage : _statusText,
                        style: TextStyle(
                          color: _isConnected ? Colors.green : Colors.red,
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // 通话时长
                Text(
                  'Tempo de conversa: ${_formatDuration(_callDuration)}',
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.8),
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 20),

                // 音频可视化
                _buildAudioVisualizer(),
                const SizedBox(height: 24),

                // 通话控制按钮
                Padding(
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.of(context).padding.bottom + 20,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _buildEndCallButton(),
                      const SizedBox(width: 40),
                      _buildControlButton(
                        icon: Icons.pan_tool, // 改为手掌图标表示打断
                        color: Colors.white,
                        backgroundColor: Colors.orange,
                        onPressed: _sendAbortMessage,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAudioVisualizer() {
    return Container(
      width: 220,
      height: 80,
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.2),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withOpacity(0.2), width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.1),
            blurRadius: 10,
            spreadRadius: 0,
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(
          _audioLevels.length,
          (index) => AnimatedContainer(
            duration: const Duration(milliseconds: 50),
            curve: Curves.easeInOut,
            width: 4,
            height: 80 * _audioLevels[index],
            decoration: BoxDecoration(
              color: _getBarColor(index, _audioLevels[index]),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ),
    );
  }

  Color _getBarColor(int index, double level) {
    if (_isSpeaking) {
      // 渐变从蓝色到绿色
      double position = index / _audioLevels.length;
      return Color.lerp(
        Colors.blue.shade400,
        Colors.green.shade400,
        position,
      )!.withOpacity(0.7 + 0.3 * level);
    } else {
      // 非说话状态时使用柔和的蓝色
      return Colors.blue.shade200.withOpacity(0.3 + 0.4 * level);
    }
  }

  Widget _buildControlButton({
    required IconData icon,
    required Color color,
    required Color backgroundColor,
    double size = 56,
    required VoidCallback onPressed,
  }) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: backgroundColor,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.3),
            blurRadius: 10,
            spreadRadius: 0,
            offset: const Offset(0, 4),
          ),
          BoxShadow(
            color: backgroundColor.withOpacity(0.4),
            blurRadius: 12,
            spreadRadius: 0,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: Center(child: Icon(icon, color: color, size: size * 0.45)),
        ),
      ),
    );
  }

  Widget _buildEndCallButton() {
    return GestureDetector(
      onTap: () async {
        // 先发送打断消息
        final service = _xiaozhiService;
        if (service != null) await service.sendAbortMessage();
        // 然后返回上一级页面
        Navigator.pop(context);
      },
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(
          color: Colors.red.shade400,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.red.shade400.withOpacity(0.3),
              blurRadius: 12,
              spreadRadius: 2,
            ),
          ],
        ),
        child: const Icon(
          Icons.call_end_rounded,
          color: Colors.white,
          size: 32,
        ),
      ),
    );
  }

  // 显示自定义Snackbar
  void _showCustomSnackbar({
    required String message,
    required IconData icon,
    required Color iconColor,
  }) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();

    final snackBar = SnackBar(
      content: Row(
        children: [
          Icon(icon, color: iconColor, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w500,
              ),
              overflow: TextOverflow.ellipsis,
              maxLines: 2,
            ),
          ),
        ],
      ),
      behavior: SnackBarBehavior.floating,
      backgroundColor: Colors.black87,
      duration: const Duration(seconds: 3),
      margin: EdgeInsets.only(
        bottom: MediaQuery.of(context).size.height - 120,
        left: 16,
        right: 16,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 8,
    );

    ScaffoldMessenger.of(context).showSnackBar(snackBar);
  }
}
