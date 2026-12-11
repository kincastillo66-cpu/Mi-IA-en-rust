import 'dart:async';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:fllama/fllama.dart';

void main() => runApp(const MiIAApp());

class MiIAApp extends StatelessWidget {
  const MiIAApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Mi IA Local (32 bits)',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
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
  String _status = 'Selecciona tu modelo .gguf para comenzar.';
  bool _isLoading = false;
  String? _modelPath;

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
      _status = 'Modelo seleccionado. Preparando para cargar...';
      _modelPath = path;
    });

    // Simplemente guardamos la ruta y pasamos al chat.
    // fllama se encargará de cargar el modelo en la pantalla del chat.
    setState(() => _isLoading = false);
    if (mounted) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (context) => ChatScreen(modelPath: _modelPath!)),
      );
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
  final String modelPath;
  const ChatScreen({super.key, required this.modelPath});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _textController = TextEditingController();
  final List<Map<String, String>> _messages = [
    {'role': 'assistant', 'text': '¡Hola! Soy tu IA local. ¿De qué hablamos?'}
  ];
  bool _isThinking = false;
  String _modelStatus = 'Cargando modelo...';

  @override
  void initState() {
    super.initState();
    // No cargamos el modelo aquí para no bloquear la interfaz.
    // fllama lo cargará internamente en la primera llamada a fllamaChat.
    setState(() {
      _modelStatus = 'Modelo listo: ${widget.modelPath.split('/').last}';
    });
  }

  Future<void> _sendMessage() async {
    if (_textController.text.trim().isEmpty || _isThinking) return;

    final userText = _textController.text;
    setState(() {
      _messages.add({'role': 'user', 'text': userText});
      _messages.add({'role': 'assistant', 'text': ''}); // Placeholder para el streaming
      _isThinking = true;
    });
    _textController.clear();

    // Creamos la petición para fllama
    final request = OpenAiRequest(
      maxTokens: 150,
      messages: [
        Message(Role.system, 'Eres un asistente útil y conciso.'),
        Message(Role.user, userText),
      ],
      modelPath: widget.modelPath,
      contextSize: 2048, // Ajustado para 2GB de RAM
      temperature: 0.7,
      frequencyPenalty: 1.1, // Evita repeticiones
      presencePenalty: 0.1,
      topP: 0.95,
      logger: (log) => print('[fllama] $log'),
    );

    // Llamada a fllamaChat que devuelve el texto en streaming
    fllamaChat(request, (response, done) {
      if (mounted) {
        setState(() {
          _messages.last['text'] = response;
        });
      }
      if (done) {
        setState(() {
          _isThinking = false;
        });
      }
    });
  }

  @override
  void dispose() {
    // Liberamos los recursos de fllama al salir
    Fllama.instance?.releaseAllContexts();
    _textController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Chat con IA Local')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Text(
              _modelStatus,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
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