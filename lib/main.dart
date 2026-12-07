import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:llama_flutter_android/llama_flutter_android.dart';
import 'dart:async';

void main() => runApp(const MiIAApp());

class MiIAApp extends StatelessWidget {
  const MiIAApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mi IA Local (llama.cpp)',
      theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple), useMaterial3: true),
      home: const ConfigScreen(),
    );
  }
}

class ConfigScreen extends StatefulWidget {
  const ConfigScreen({super.key});
  @override
  State<ConfigScreen> createState() => _ConfigScreenState();
}

class _ConfigScreenState extends State<ConfigScreen> {
  final LlamaController _llamaController = LlamaController();
  String _status = 'Selecciona un modelo .gguf para comenzar.';
  bool _isLoading = false;

  Future<void> _seleccionarModelo() async {
    FilePickerResult? result = await FilePicker.platform.pickFiles(type: FileType.any);
    if (result == null) return;
    
    String path = result.files.single.path!;
    if (!path.toLowerCase().endsWith('.gguf')) {
      setState(() => _status = 'Error: El archivo debe ser .gguf');
      return;
    }

    setState(() {
      _isLoading = true;
      _status = 'Cargando modelo en memoria...\n(Esto puede tardar un poco)';
    });

    try {
      // El plugin se encarga de todo. Solo le pasamos la ruta.
      await _llamaController.loadModel(
        modelPath: path,
        nThreads: 4,       // Usa 4 hilos para tu procesador
        contextSize: 2048, // Contexto de 2048 tokens
      );

      setState(() => _isLoading = false);
      
      // Si carga bien, pasamos a la pantalla del chat
      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (context) => ChatScreen(controller: _llamaController)),
        );
      }
    } catch (e) {
      setState(() {
        _isLoading = false;
        _status = 'Error al cargar el modelo: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Configuración')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.memory, size: 80, color: Colors.deepPurple),
              const SizedBox(height: 20),
              Text(_status, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
              const SizedBox(height: 30),
              if (_isLoading) const CircularProgressIndicator(),
              if (!_isLoading)
                ElevatedButton.icon(
                  onPressed: _seleccionarModelo,
                  icon: const Icon(Icons.folder_open),
                  label: const Text('Buscar Modelo .gguf'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class ChatScreen extends StatefulWidget {
  final LlamaController controller;
  const ChatScreen({super.key, required this.controller});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _textController = TextEditingController();
  final List<Map<String, String>> _messages = [
    {'role': 'assistant', 'text': '¡Hola! Soy tu IA local. ¿De qué hablamos?'}
  ];
  bool _isThinking = false;
  StreamSubscription? _subscription;

  Future<void> _sendMessage() async {
    if (_textController.text.trim().isEmpty || _isThinking) return;

    final userText = _textController.text;
    setState(() {
      _messages.add({'role': 'user', 'text': userText});
      _messages.add({'role': 'assistant', 'text': ''}); // Placeholder para streaming
      _isThinking = true;
    });
    _textController.clear();

    final prompt = "User: $userText\nAssistant:";
    
    // Generación en tiempo real (streaming)
    _subscription = widget.controller.generate(
      prompt: prompt,
      maxTokens: 256,
      temperature: 0.7,
    ).listen(
      (token) {
        // Cada vez que llega una palabra, la añadimos al último mensaje
        setState(() {
          _messages.last['text'] = (_messages.last['text'] ?? '') + token;
        });
      },
      onDone: () {
        setState(() => _isThinking = false);
      },
      onError: (error) {
        setState(() {
          _messages.removeLast();
          _messages.add({'role': 'assistant', 'text': 'Error: $error'});
          _isThinking = false;
        });
      },
    );
  }

  @override
  void dispose() {
    _subscription?.cancel();
    widget.controller.dispose(); // Liberar memoria al salir
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Chat Local')),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _messages.length,
              itemBuilder: (context, index) {
                final msg = _messages[index];
                final isUser = msg['role'] == 'user';
                return Align(
                  alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isUser ? Colors.deepPurple.shade100 : Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(msg['text'] ?? '', style: const TextStyle(fontSize: 16)),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _textController,
                    decoration: const InputDecoration(hintText: 'Escribe un mensaje...', border: OutlineInputBorder()),
                    onSubmitted: (_) => _sendMessage(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(onPressed: _sendMessage, icon: const Icon(Icons.send)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}