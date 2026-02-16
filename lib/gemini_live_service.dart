import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:sound_stream/sound_stream.dart';
import 'package:permission_handler/permission_handler.dart';

/// Service to handle Gemini Live API (WebSocket) interactions.
///
/// This service manages:
/// 1. WebSocket connection to Gemini Bidi endpoint.
/// 2. Microphone recording (16kHz PCM) -> WebSocket.
/// 3. WebSocket (PCM) -> Speaker playback.
class GeminiLiveService {
  final String apiKey;
  final String model;
  final String voiceName;
  final String systemInstruction;
  WebSocket? _socket;
  final RecorderStream _recorder = RecorderStream();
  final PlayerStream _player = PlayerStream();

  StreamSubscription? _recorderSubscription;
  StreamSubscription? _wsSubscription;

  bool _isConnected = false;
  bool get isConnected => _isConnected;

  bool _setupComplete = false;
  Completer<void>? _setupCompleter;

  String? _lastServerMessageSnippet;

  void _log(String message) {
    if (kDebugMode) {
      debugPrint(message);
    }
  }

  // Callbacks for UI updates
  Function(bool)? onConnectionStateChanged;
  Function(String)? onTranscript;
  Function(String)? onError;

  GeminiLiveService({
    required this.apiKey,
    // 2.0 Live was shut down Dec 9, 2025. Use 2.5 native-audio preview for Live.
    this.model = 'gemini-2.5-flash-native-audio-preview-12-2025',
    this.voiceName = 'Puck',
    this.systemInstruction =
        'You are Vital, the assistant for a smart hydro-defense and irrigation system. '
            'Be concise and practical. '
            'Respond in natural spoken language.',
  });

  /// Initialize audio streams
  Future<void> init() async {
    // Live API expects: mic 16kHz PCM, output 24kHz PCM.
    await _recorder.initialize(sampleRate: 16000);
    await _player.initialize(sampleRate: 24000);
  }

  /// Connect to Gemini Live API
  Future<void> connect() async {
    if (_isConnected) return;

    if (apiKey.trim().isEmpty) {
      onError?.call(
          'Missing GEMINI_API_KEY. Run with --dart-define=GEMINI_API_KEY=...');
      return;
    }

    try {
      // 1. Request Mic Permission
      var status = await Permission.microphone.request();
      if (status != PermissionStatus.granted) {
        throw Exception('Microphone permission denied');
      }

      // 2. Connect WebSocket (Live API Bidi endpoint)
      final uri = Uri.parse(
        'wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1alpha.GenerativeService.BidiGenerateContent?key=$apiKey',
      );
      final ws = await WebSocket.connect(uri.toString());
      ws.pingInterval = const Duration(seconds: 10);
      _socket = ws;
      _isConnected = true;
      _setupComplete = false;
      _setupCompleter = Completer<void>();
      onConnectionStateChanged?.call(true);

      // 3. Send Setup Message (Handshake)
      _sendSetupMessage();

      // 4. Listen to WebSocket (Audio Output)
      _wsSubscription = _socket!.listen(
        (message) {
          _handleIncomingMessage(message);
        },
        onError: (error) {
          _log('Gemini Live WS Error: $error');
          onError?.call('Connection error: $error');
          disconnect();
        },
        onDone: () {
          _logCloseInfo();
          disconnect();
        },
      );

      // 5. Wait for server setup acknowledgement, then start audio.
      try {
        await _setupCompleter!.future.timeout(const Duration(seconds: 15));
      } catch (_) {
        // If the server already closed the socket, capture code/reason.
        await _logCloseInfo();
        final extra = _lastServerMessageSnippet == null
            ? ''
            : ' Last server msg: ${_lastServerMessageSnippet!}';
        throw Exception(
          'Live setup not acknowledged (setupComplete not received).$extra',
        );
      }

      await _player.start();
      await _recorder.start();
      _recorderSubscription = _recorder.audioStream.listen(_sendAudioChunk);
    } catch (e) {
      _log('Gemini Live Connection Failed: $e');
      onError?.call('Failed to connect: $e');
      disconnect();
    }
  }

  /// Send the initial setup message to configure the session
  void _sendSetupMessage() {
    final Map<String, Object?> setup;

    setup = <String, Object?>{
      'model': 'models/$model',
      'generationConfig': {
        'responseModalities': ['AUDIO'],
        'speechConfig': {
          'voiceConfig': {
            'prebuiltVoiceConfig': {
              'voiceName': voiceName,
            },
          },
        },
      },
      'systemInstruction': {
        'parts': [
          {
            'text': systemInstruction,
          },
        ],
      },
    };

    final setupMsg = <String, Object?>{'setup': setup};
    _socket?.add(jsonEncode(setupMsg));
  }

  /// Send raw PCM audio chunk to Gemini
  void _sendAudioChunk(Uint8List data) {
    if (!_isConnected || !_setupComplete) return;

    final msg = <String, Object?>{
      // Live API uses camelCase fields.
      'realtimeInput': {
        'mediaChunks': [
          {
            'mimeType': 'audio/pcm;rate=16000',
            'data': base64Encode(data),
          }
        ],
      },
    };
    _socket?.add(jsonEncode(msg));
  }

  /// Handle incoming messages from Gemini
  Future<void> _handleIncomingMessage(dynamic message) async {
    try {
      String payload;
      if (message is String) {
        payload = message;
      } else if (message is List<int>) {
        payload = utf8.decode(message);
      } else if (message is Uint8List) {
        payload = utf8.decode(message);
      } else {
        // Unknown frame type; ignore.
        return;
      }

      _lastServerMessageSnippet =
          payload.length > 240 ? payload.substring(0, 240) : payload;

      final decoded = jsonDecode(payload) as Map<String, Object?>;

      // If the server returns an explicit error payload, surface it.
      final err = decoded['error'] as Map<String, Object?>?;
      if (err != null) {
        final code = err['code']?.toString();
        final msg = err['message']?.toString() ?? 'Unknown error';
        onError?.call('Live API error${code != null ? ' ($code)' : ''}: $msg');
        await disconnect();
        return;
      }

      // Setup acknowledgement.
      if (decoded.containsKey('setupComplete')) {
        _setupComplete = true;
        if (_setupCompleter != null && !_setupCompleter!.isCompleted) {
          _setupCompleter!.complete();
        }
        return;
      }

      final serverContent = decoded['serverContent'] as Map<String, Object?>?;
      if (serverContent == null) return;

      if (serverContent['interrupted'] == true) {
        _log('Gemini Live: Interrupted by user');
        // Stop playback to clear buffer
        await _player.stop();
        // Check connection before restarting
        if (_isConnected) {
          await _player.start();
        }
        return;
      }

      final inputTr =
          serverContent['inputTranscription'] as Map<String, Object?>?;
      final outputTr =
          serverContent['outputTranscription'] as Map<String, Object?>?;

      final inputText = inputTr?['text']?.toString();
      if (inputText != null && inputText.isNotEmpty) {
        onTranscript?.call('You: $inputText');
      }

      final outputText = outputTr?['text']?.toString();
      if (outputText != null && outputText.isNotEmpty) {
        onTranscript?.call('Vital: $outputText');
      }

      final modelTurn = serverContent['modelTurn'] as Map<String, Object?>?;
      final parts = modelTurn?['parts'] as List<Object?>?;
      if (parts != null) {
        for (final p in parts) {
          final part = p as Map<String, Object?>?;
          if (part == null) continue;
          final inlineData = part['inlineData'] as Map<String, Object?>?;
          if (inlineData == null) continue;

          // Google responses may use either mimeType or mime_type depending on API.
          final mime =
              (inlineData['mimeType'] ?? inlineData['mime_type'])?.toString();
          final b64 = inlineData['data']?.toString();
          if (mime == null || b64 == null || b64.isEmpty) continue;

          // Live API commonly returns PCM at 24kHz.
          if (mime.startsWith('audio/pcm')) {
            final bytes = base64Decode(b64);
            _player.writeChunk(bytes);
          }
        }
      }
    } catch (e) {
      _log('Error parsing Gemini message: $e');
    }
  }

  Future<void> _logCloseInfo() async {
    final closeCode = _socket?.closeCode;
    final closeReason = _socket?.closeReason;
    _log('Gemini Live WS Closed (code=$closeCode reason=$closeReason)');
    if (closeCode != null || closeReason != null) {
      onError?.call(
        'Disconnected (code=${closeCode ?? 'n/a'}, reason=${closeReason ?? 'n/a'})',
      );
    }
  }

  /// Disconnect and clean up resources
  Future<void> disconnect() async {
    if (!_isConnected) return;

    _isConnected = false;
    _setupComplete = false;
    if (_setupCompleter != null && !_setupCompleter!.isCompleted) {
      _setupCompleter!
          .completeError(StateError('Disconnected before setupComplete'));
    }
    _setupCompleter = null;
    onConnectionStateChanged?.call(false);

    try {
      await _player.stop();
      await _recorder.stop();
      await _recorderSubscription?.cancel();
      await _wsSubscription?.cancel();
      await _socket?.close();
    } catch (e) {
      _log('Error during disconnect: $e');
    }
    _socket = null;
  }

  void dispose() {
    disconnect();
    _recorder.dispose();
    _player.dispose();
  }
}
